//! 请求 / 响应 DTO。对外字段统一小驼峰（serde rename_all + FRB Dart 命名）。
//! JSON 契约的完整定义（QueryPlanDto / CandidateDto / CostComponentDto 等）见
//! 「详细设计03-后端接口 §4」；底层框架阶段先用原始类型承载，避免未校验数据进入领域层。

use crate::db::repositories::app_user_repository::AppUserRow;
use crate::db::repositories::audit_repository::AuditRow;
use crate::db::repositories::customer_repository::CustomerRow;
use crate::db::repositories::inquiry_repository::InquiryRow;
use crate::db::repositories::product_repository::ProductRow;
use crate::db::repositories::task_run_repository::TaskRunRow;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CreateInquiryRequest {
    pub customer_id: Option<i64>,
    pub source_channel: String,
    pub owner_id: Option<i64>,
    pub raw_request: Option<String>,
    pub source_tag: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct InquirySummary {
    pub id: i64,
    pub customer_id: Option<i64>,
    pub source_channel: String,
    pub status: String,
    pub started_at: String,
    pub content_version: i32,
    pub source_tag: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct InquiryDetail {
    pub id: i64,
    pub customer_id: Option<i64>,
    pub source_channel: String,
    pub status: String,
    pub started_at: String,
    pub content_version: i32,
    pub source_tag: String,
    pub raw_request: Option<String>,
    pub created_at: String,
    pub updated_at: String,
}

impl From<InquiryRow> for InquirySummary {
    fn from(row: InquiryRow) -> Self {
        Self {
            id: row.id,
            customer_id: row.customer_id,
            source_channel: row.source_channel,
            status: row.status,
            started_at: row.started_at,
            content_version: row.content_version,
            source_tag: row.source_tag,
        }
    }
}

impl From<InquiryRow> for InquiryDetail {
    fn from(row: InquiryRow) -> Self {
        Self {
            id: row.id,
            customer_id: row.customer_id,
            source_channel: row.source_channel,
            status: row.status,
            started_at: row.started_at,
            content_version: row.content_version,
            source_tag: row.source_tag,
            raw_request: row.raw_request,
            created_at: row.created_at,
            updated_at: row.updated_at,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BootstrapResult {
    pub app_version: String,
    pub schema_version: i64,
    pub database_path: String,
    pub loaded_from_default: bool,
    pub migrations_applied: i32,
    pub trace_id: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HealthResult {
    pub ok: bool,
    pub app_version: String,
    pub schema_version: i64,
    pub trace_id: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConfigInfo {
    pub host: String,
    pub port: u16,
    pub database_path: String,
    pub attachments_dir: String,
    pub worker_threads: i32,
    pub model_enabled: bool,
    pub loaded_from_default: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SpecValueDto {
    pub kind: String,
    pub value: String,
    pub unit_code: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QueryPlanDto {
    pub inquiry_id: i64,
    pub intent: String,
    pub customer_ids: Vec<String>,
    pub product_family: Option<String>,
    pub material: Option<String>,
    pub model_hint: Option<String>,
    pub time_hint: Option<String>,
    pub quantity: Option<String>,
    pub include_inventory: bool,
    pub include_material_price: bool,
    pub max_candidates: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CandidateDto {
    pub source_type: String,
    pub source_id: i64,
    pub score: f64,
    pub matched: Vec<String>,
    pub different: Vec<String>,
    pub unknown: Vec<String>,
    pub warnings: Vec<String>,
    pub evidence_ids: Vec<i64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CostComponentDto {
    pub freight_per_unit: String,
    pub packaging_per_unit: String,
    pub tax_rate: String,
    pub markup_rate: String,
    pub discount_rate: String,
}

// ---- HTTP 接口 DTO（/api/v1）----

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LoginRequest {
    pub username: String,
    pub password: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UserInfo {
    pub id: i64,
    pub username: String,
    pub display_name: String,
    pub role: String,
}

impl From<AppUserRow> for UserInfo {
    fn from(row: AppUserRow) -> Self {
        Self {
            id: row.id,
            username: row.username,
            display_name: row.display_name,
            role: row.role,
        }
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LoginResponse {
    pub token: String,
    pub user: UserInfo,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LogoutResponse {
    pub revoked: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HealthResponse {
    pub status: String,
    pub app_version: String,
    pub schema_version: i64,
    pub trace_id: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct InquiryListResponse {
    pub items: Vec<InquirySummary>,
    pub total: i64,
    pub page: i32,
    pub page_size: i32,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AnalyzeAccepted {
    pub task_run_id: i64,
    pub trace_id: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TaskRunDto {
    pub id: i64,
    pub trace_id: String,
    pub kind: String,
    pub state: String,
    pub inquiry_id: Option<i64>,
    pub attempts: i32,
    pub error_code: Option<String>,
    pub candidate_json: Option<String>,
    pub created_at: String,
}

impl From<TaskRunRow> for TaskRunDto {
    fn from(row: TaskRunRow) -> Self {
        Self {
            id: row.id,
            trace_id: row.trace_id,
            kind: row.kind,
            state: row.state,
            inquiry_id: row.inquiry_id,
            attempts: row.attempts,
            error_code: row.error_code,
            candidate_json: row.candidate_json,
            created_at: row.created_at,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchRequest {
    pub keyword: String,
    pub include_inventory: bool,
    pub include_material_price: bool,
    pub max_candidates: i32,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchResponse {
    pub candidates: Vec<CandidateDto>,
    pub warnings: Vec<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CustomerDto {
    pub id: i64,
    pub customer_code: Option<String>,
    pub name: String,
    pub region: Option<String>,
    pub source_tag: String,
    pub status: String,
}

impl From<CustomerRow> for CustomerDto {
    fn from(row: CustomerRow) -> Self {
        Self {
            id: row.id,
            customer_code: row.customer_code,
            name: row.name,
            region: row.region,
            source_tag: row.source_tag,
            status: row.status,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CreateCustomerRequest {
    pub name: String,
    pub region: Option<String>,
    pub source_tag: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProductDto {
    pub id: i64,
    pub family_id: i64,
    pub erp_code: Option<String>,
    pub model_no: Option<String>,
    pub name: String,
    pub unit_code: String,
    pub source_tag: String,
}

impl From<ProductRow> for ProductDto {
    fn from(row: ProductRow) -> Self {
        Self {
            id: row.id,
            family_id: row.family_id,
            erp_code: row.erp_code,
            model_no: row.model_no,
            name: row.name,
            unit_code: row.unit_code,
            source_tag: row.source_tag,
        }
    }
}

/// 审计条目：不返回 before/after_json，避免把原始请求内容二次外泄。
#[flutter_rust_bridge::frb(ignore)]
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AuditEntryDto {
    pub id: i64,
    pub user_id: Option<i64>,
    pub action: String,
    pub object_type: String,
    pub object_id: Option<i64>,
    pub result: String,
    pub trace_id: Option<String>,
    pub created_at: String,
}

impl From<AuditRow> for AuditEntryDto {
    fn from(row: AuditRow) -> Self {
        Self {
            id: row.id,
            user_id: row.user_id,
            action: row.action,
            object_type: row.object_type,
            object_id: row.object_id,
            result: row.result,
            trace_id: row.trace_id,
            created_at: row.created_at,
        }
    }
}

#[flutter_rust_bridge::frb(ignore)]
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AuditListResponse {
    pub items: Vec<AuditEntryDto>,
    pub total: i64,
    pub page: i32,
    pub page_size: i32,
}
