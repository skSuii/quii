/**
 * 前后端共享的数据模型：后端返回的 camelCase 结构与错误约定。
 *
 * main 进程的 backend 产生这些结构，preload 原样暴露给 renderer；
 * renderer 的 models 只做类型收窄，不再重复定义字段。
 */

export interface BootstrapResult {
  appVersion: string
  schemaVersion: number
  databasePath: string
  loadedFromDefault: boolean
  migrationsApplied: number
  traceId: string
}

export interface HealthResult {
  ok: boolean
  appVersion: string
  schemaVersion: number
  traceId: string
}

export interface ConfigInfo {
  host: string
  port: number
  databasePath: string
  attachmentsDir: string
  workerThreads: number
  modelEnabled: boolean
  loadedFromDefault: boolean
}

export interface InquirySummary {
  id: number
  customerId: number | null
  sourceChannel: string
  status: string
  startedAt: string
  contentVersion: number
  sourceTag: string
}

export interface InquiryDetail extends InquirySummary {
  rawRequest: string | null
  createdAt: string
  updatedAt: string
}

export interface TaskRunInfo {
  id: number
  traceId: string
  kind: string
  state: string
  inquiryId: number | null
  attempts: number
  errorCode: string | null
  candidateJson: string | null
  createdAt: string
}

/** 后端稳定错误码（与旧服务端一致）。 */
export const ERROR_CODES = {
  VALIDATION_FAILED: 400,
  INVALID_UNIT: 400,
  INVALID_COST_BASIS: 422,
  MISSING_COST_INPUT: 422,
  MISSING_REQUIRED_ATTRIBUTE: 422,
  PRICE_EXPIRED: 422,
  NO_RELIABLE_EVIDENCE: 422,
  RULE_NOT_APPLICABLE: 422,
  MODEL_OUTPUT_INVALID: 502,
  MODEL_UNAVAILABLE: 503,
  PERMISSION_DENIED: 403,
  UNAUTHENTICATED: 401,
  CONFLICT_VERSION: 409,
  DUPLICATE_IMPORT: 409,
  RATE_LIMITED: 429,
  INTERNAL_ERROR: 500
} as const

export type ErrorCode = keyof typeof ERROR_CODES

/** 跨进程传递的结构化错误（替代异常对象）。 */
export interface ApiErrorPayload {
  code: ErrorCode
  message: string
  fields: string[]
  statusCode: number
}

export interface CreateInquiryInput {
  customerId?: number | null
  sourceChannel: string
  ownerId?: number | null
  rawRequest?: string | null
  sourceTag?: string | null
}

export interface LanAccessState {
  running: boolean
  url?: string
  urls: string[]
  error?: string
}
