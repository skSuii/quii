//! 桥接层端到端冒烟：配置 → 迁移 → 健康检查 → 询价读写。

use rust_lib_quote::api::bridge;
use rust_lib_quote::api::dto::CreateInquiryRequest;
use rust_lib_quote::config::Config;
use std::fs;
use std::path::PathBuf;

#[test]
fn bootstrap_health_and_inquiry_roundtrip() {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("target")
        .join("bridge_smoke");
    fs::create_dir_all(&root).unwrap();

    let database_path = root.join("pricepair.db");
    let attachments_dir = root.join("attachments");
    let config_path = root.join("server.json");

    let mut config = serde_json::to_value(Config::default()).unwrap();
    config["database"]["path"] = serde_json::json!(database_path.to_string_lossy());
    config["storage"]["attachments_dir"] = serde_json::json!(attachments_dir.to_string_lossy());
    fs::write(
        &config_path,
        serde_json::to_string_pretty(&config).unwrap(),
    )
    .unwrap();

    let config_arg = config_path.to_string_lossy().to_string();
    let boot = bridge::bootstrap(Some(config_arg)).unwrap();
    assert_eq!(boot.schema_version, 1);
    assert!(!boot.loaded_from_default);

    let health = bridge::health().unwrap();
    assert!(health.ok);
    assert!(bridge::config_info().unwrap().port > 0);

    let id = bridge::create_inquiry(CreateInquiryRequest {
        customer_id: None,
        source_channel: "manual".to_string(),
        owner_id: None,
        raw_request: Some(" 需要 2.0mm 铝板 ".to_string()),
        source_tag: None,
    })
    .unwrap();

    let listed = bridge::list_inquiries(10).unwrap();
    assert!(listed.iter().any(|item| item.id == id));
    let detail = bridge::get_inquiry(id).unwrap().unwrap();
    assert_eq!(detail.source_channel, "manual");
    assert_eq!(detail.raw_request.as_deref(), Some("需要 2.0mm 铝板"));
    assert_eq!(detail.status, "DRAFT");

    // 非法来源渠道应返回稳定错误码，而不是内部异常细节。
    let error = bridge::create_inquiry(CreateInquiryRequest {
        customer_id: None,
        source_channel: "unknown".to_string(),
        owner_id: None,
        raw_request: None,
        source_tag: None,
    })
    .unwrap_err();
    assert_eq!(error.code, "VALIDATION_FAILED");
    assert_eq!(error.fields, vec!["sourceChannel"]);
}
