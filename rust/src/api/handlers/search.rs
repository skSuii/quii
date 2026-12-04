use crate::api::dto::{CandidateDto, SearchRequest, SearchResponse};
use crate::api::middlewares::TraceId;
use crate::api::request_context::RequestContext;
use crate::api::response::ApiEnvelope;
use crate::api::state::AppState;
use crate::auth::permission::{self, SEARCH_READ};
use crate::error::AppError;
use crate::services::search_service::SearchService;
use axum::extract::{Extension, State};
use axum::Json;

pub async fn search(
    State(state): State<AppState>,
    ctx: RequestContext,
    Extension(trace): Extension<TraceId>,
    Json(request): Json<SearchRequest>,
) -> Result<ApiEnvelope<SearchResponse>, AppError> {
    permission::require(&ctx, SEARCH_READ)?;
    let service = SearchService::new(&state.inner.database);
    let candidates = service.search(
        &request.keyword,
        if request.max_candidates <= 0 {
            state.inner.config.search.max_candidates as i32
        } else {
            request.max_candidates
        },
    )?;
    let warnings = candidates
        .first()
        .map(|candidate| candidate.warnings.clone())
        .unwrap_or_default();
    Ok(ApiEnvelope::success(
        SearchResponse {
            candidates: candidates
                .into_iter()
                .map(|candidate| CandidateDto {
                    source_type: candidate.source_type,
                    source_id: candidate.source_id,
                    score: candidate.score,
                    matched: candidate.matched,
                    different: Vec::new(),
                    unknown: Vec::new(),
                    warnings: candidate.warnings,
                    evidence_ids: candidate.evidence_ids,
                })
                .collect(),
            warnings,
        },
        trace.0,
    ))
}
