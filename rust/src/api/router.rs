//! 路径 → 处理函数映射；所有接口挂到 `/api/v1`，`/health` 公开。

use crate::api::handlers;
use crate::api::middlewares;
use crate::api::state::AppState;
use axum::http::{header, Method};
use axum::middleware;
use axum::routing::{get, post};
use axum::Router;
use tower_http::cors::{Any, CorsLayer};

pub fn build(state: AppState) -> Router {
    let api = Router::new()
        .route("/auth/login", post(handlers::auth::login))
        .route("/auth/logout", post(handlers::auth::logout))
        .route("/auth/me", get(handlers::auth::me))
        .route(
            "/customers",
            get(handlers::catalog::customers).post(handlers::catalog::create_customer),
        )
        .route(
            "/inquiries",
            get(handlers::inquiry::list).post(handlers::inquiry::create),
        )
        .route("/inquiries/{id}", get(handlers::inquiry::get))
        .route("/inquiries/{id}/analyze", post(handlers::inquiry::analyze))
        .route("/search", post(handlers::search::search))
        .route("/products/{id}", get(handlers::catalog::product))
        .route("/task-runs/{id}", get(handlers::task::get))
        .route("/admin/audit", get(handlers::audit::list))
        .layer(middleware::from_fn_with_state(
            state.clone(),
            middlewares::rate_limit,
        ))
        .with_state(state.clone());

    let cors = CorsLayer::new()
        .allow_origin(Any)
        .allow_methods([Method::GET, Method::POST, Method::PATCH, Method::OPTIONS])
        .allow_headers([header::AUTHORIZATION, header::CONTENT_TYPE]);

    Router::new()
        .route("/health", get(handlers::health::health).with_state(state.clone()))
        .nest("/api/v1", api)
        .layer(middleware::from_fn(middlewares::trace_and_log))
        .layer(cors)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::auth::token_service::TokenService;
    use crate::config::Config;
    use crate::db::connection::Database;
    use crate::db::migrations;
    use crate::services::auth_service::AuthService;
    use crate::services::llm_service::LlmService;
    use crate::services::task_queue::TaskQueue;
    use axum::body::{to_bytes, Body};
    use axum::http::Request;
    use serde_json::{json, Value};
    use std::sync::Arc;
    use tower::ServiceExt;

    fn test_state() -> AppState {
        std::env::set_var("PQ_ADMIN_PASSWORD", "test-pass");
        let mut config = Config::default();
        config.database.path = ":memory:".to_string();
        config.database.read_connections = 0;
        config.security.argon2_mem_kib = 8;
        config.security.argon2_ops = 1;

        let database = Arc::new(Database::open(&config.database, &config.base_dir).unwrap());
        migrations::migrate(&database, None).unwrap();
        let tokens = Arc::new(TokenService::from_config(config.security.token_ttl_min));
        AuthService::new(&database, &tokens, &config)
            .ensure_bootstrap_admin()
            .unwrap();
        let queue = Arc::new(TaskQueue::new(
            Arc::clone(&database),
            config.worker.clone(),
            Arc::new(LlmService::new(None)),
        ));
        AppState::new(config, database, tokens, queue, "test".to_string())
    }

    async fn json_body(response: axum::response::Response) -> Value {
        let bytes = to_bytes(response.into_body(), usize::MAX).await.unwrap();
        serde_json::from_slice(&bytes).unwrap()
    }

    #[tokio::test]
    async fn health_login_and_inquiry_flow() {
        let state = test_state();
        let app = build(state);

        let response = app
            .clone()
            .oneshot(Request::builder().uri("/health").body(Body::empty()).unwrap())
            .await
            .unwrap();
        assert_eq!(response.status(), 200);
        let body = json_body(response).await;
        assert_eq!(body["data"]["status"], "ok");

        // 未登录访问受保护接口 → UNAUTHENTICATED
        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .uri("/api/v1/auth/me")
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), 401);
        assert_eq!(json_body(response).await["error"]["code"], "UNAUTHENTICATED");

        // 登录
        let login = json!({"username": "admin", "password": "test-pass"}).to_string();
        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/api/v1/auth/login")
                    .header("content-type", "application/json")
                    .body(Body::from(login))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), 200);
        let body = json_body(response).await;
        let token = body["data"]["token"].as_str().unwrap().to_string();
        assert_eq!(body["data"]["user"]["role"], "admin");

        let auth_header = format!("Bearer {token}");

        // 创建客户与询价任务
        let customer = json!({"name": "测试客户", "sourceTag": "open"}).to_string();
        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/api/v1/customers")
                    .header("content-type", "application/json")
                    .header("authorization", &auth_header)
                    .body(Body::from(customer))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), 200);
        let customer_id = json_body(response).await["data"]["id"].as_i64().unwrap();

        let inquiry = json!({
            "customerId": customer_id,
            "sourceChannel": "manual",
            "rawRequest": "需要 2.0mm 铝板",
            "sourceTag": "open"
        })
        .to_string();
        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/api/v1/inquiries")
                    .header("content-type", "application/json")
                    .header("authorization", &auth_header)
                    .body(Body::from(inquiry))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), 200);
        let inquiry_id = json_body(response).await["data"]["id"].as_i64().unwrap();

        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .uri(format!("/api/v1/inquiries/{inquiry_id}"))
                    .header("authorization", &auth_header)
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), 200);
        assert_eq!(json_body(response).await["data"]["status"], "DRAFT");

        // 分析入队 → 202 + task_run_id
        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri(format!("/api/v1/inquiries/{inquiry_id}/analyze"))
                    .header("authorization", &auth_header)
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), 202);
        let task_run_id = json_body(response).await["data"]["taskRunId"]
            .as_i64()
            .unwrap();

        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .uri(format!("/api/v1/task-runs/{task_run_id}"))
                    .header("authorization", &auth_header)
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), 200);
        assert_eq!(json_body(response).await["data"]["state"], "queued");
    }

    #[tokio::test]
    async fn schema_validation_rejects_bad_payload() {
        let state = test_state();
        let app = build(state);
        let login = json!({"username": "admin", "password": "test-pass"}).to_string();
        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/api/v1/auth/login")
                    .header("content-type", "application/json")
                    .body(Body::from(login))
                    .unwrap(),
            )
            .await
            .unwrap();
        let token = json_body(response).await["data"]["token"]
            .as_str()
            .unwrap()
            .to_string();

        let bad = json!({"sourceChannel": "carrier-pigeon"}).to_string();
        let response = app
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/api/v1/inquiries")
                    .header("content-type", "application/json")
                    .header("authorization", format!("Bearer {token}"))
                    .body(Body::from(bad))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), 400);
        assert_eq!(json_body(response).await["error"]["code"], "VALIDATION_FAILED");
    }

    #[tokio::test]
    async fn admin_audit_list_enforces_permission() {
        let state = test_state();
        let hash = crate::auth::password_hasher::hash_password("quoter-pass", 8, 1).unwrap();
        state
            .inner
            .database
            .with_write(|connection| {
                crate::db::repositories::app_user_repository::insert(
                    connection,
                    "quoter",
                    "报价员",
                    &hash,
                    "quoter",
                    &crate::util::time::now_iso8601(),
                )
            })
            .unwrap();
        let app = build(state);

        let login = json!({"username": "quoter", "password": "quoter-pass"}).to_string();
        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/api/v1/auth/login")
                    .header("content-type", "application/json")
                    .body(Body::from(login))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), 200);
        let quoter_token = json_body(response).await["data"]["token"]
            .as_str()
            .unwrap()
            .to_string();
        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .uri("/api/v1/admin/audit")
                    .header("authorization", format!("Bearer {quoter_token}"))
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), 403);

        let login = json!({"username": "admin", "password": "test-pass"}).to_string();
        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/api/v1/auth/login")
                    .header("content-type", "application/json")
                    .body(Body::from(login))
                    .unwrap(),
            )
            .await
            .unwrap();
        let admin_token = json_body(response).await["data"]["token"]
            .as_str()
            .unwrap()
            .to_string();
        let response = app
            .oneshot(
                Request::builder()
                    .uri("/api/v1/admin/audit?action=auth.login&page=1&page_size=5")
                    .header("authorization", format!("Bearer {admin_token}"))
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), 200);
        let body = json_body(response).await;
        assert!(body["data"]["items"].is_array());
        assert!(body["data"]["total"].as_i64().is_some());
    }
}
