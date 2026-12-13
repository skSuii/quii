/** SQLite 仓储层：只放 SQL，不放业务判断。 */

import type { DbRow, QuoteDatabase } from './database'
import { AppError } from './errors'

function one(
  db: QuoteDatabase,
  sql: string,
  params: unknown[] = []
): DbRow | null {
  return db.selectOne(sql, params)
}

function all(
  db: QuoteDatabase,
  sql: string,
  params: unknown[] = []
): DbRow[] {
  return db.select(sql, params)
}

// ---- 用户 ----

export function countUsers(db: QuoteDatabase): number {
  const row = one(db, 'SELECT COUNT(*) AS total FROM app_user')
  return (row?.total as number | undefined) ?? 0
}

export function findUserByUsername(
  db: QuoteDatabase,
  username: string
): DbRow | null {
  return one(db, 'SELECT * FROM app_user WHERE username = ?', [username])
}

export function findUserById(db: QuoteDatabase, userId: number): DbRow | null {
  return one(db, 'SELECT * FROM app_user WHERE id = ?', [userId])
}

export function firstActiveAdmin(db: QuoteDatabase): DbRow | null {
  return one(
    db,
    "SELECT * FROM app_user WHERE status = 'active' AND role IN ('admin','owner') " +
      "ORDER BY CASE role WHEN 'owner' THEN 0 ELSE 1 END, id LIMIT 1"
  )
}

export function insertUser(
  db: QuoteDatabase,
  input: {
    username: string
    displayName: string
    passwordHash: string
    role: string
    now: string
  }
): number {
  db.execute(
    "INSERT INTO app_user (username, display_name, password_hash, role, status, failed_login, created_at, updated_at) VALUES (?, ?, ?, ?, 'active', 0, ?, ?)",
    [
      input.username,
      input.displayName,
      input.passwordHash,
      input.role,
      input.now,
      input.now
    ]
  )
  return db.lastInsertRowId
}

export function loginState(
  db: QuoteDatabase,
  userId: number
): [number, string | null] {
  const row = one(
    db,
    'SELECT failed_login, locked_until FROM app_user WHERE id = ?',
    [userId]
  )
  if (row === null) return [0, null]
  return [row.failed_login as number, row.locked_until as string | null]
}

export function recordFailedLogin(
  db: QuoteDatabase,
  userId: number,
  failed: number,
  lockedUntil: string | null
): void {
  db.execute(
    'UPDATE app_user SET failed_login = ?, locked_until = ? WHERE id = ?',
    [failed, lockedUntil, userId]
  )
}

export function resetFailedLogin(db: QuoteDatabase, userId: number): void {
  db.execute(
    'UPDATE app_user SET failed_login = 0, locked_until = NULL WHERE id = ?',
    [userId]
  )
}

// ---- 客户 ----

export function customerExists(
  db: QuoteDatabase,
  customerId: number
): boolean {
  const row = one(
    db,
    'SELECT EXISTS(SELECT 1 FROM customer WHERE id = ?) AS found',
    [customerId]
  )
  return ((row?.found as number | undefined) ?? 0) !== 0
}

export function listCustomers(db: QuoteDatabase, limit: number): DbRow[] {
  return all(db, 'SELECT * FROM customer ORDER BY id DESC LIMIT ?', [limit])
}

export function createCustomer(
  db: QuoteDatabase,
  input: {
    name: string
    region: string | null
    sourceTag: string
    now: string
  }
): number {
  db.execute(
    "INSERT INTO customer (name, region, status, source_tag, created_at, updated_at) VALUES (?, ?, 'active', ?, ?, ?)",
    [input.name, input.region, input.sourceTag, input.now, input.now]
  )
  return db.lastInsertRowId
}

// ---- 询价 ----

const inquiryColumns =
  'id, customer_id, source_channel, started_at, status, content_version, source_tag, ' +
  'raw_request, created_at, updated_at'

export function createInquiry(
  db: QuoteDatabase,
  input: {
    customerId: number | null
    sourceChannel: string
    ownerId: number | null
    rawRequest: string | null
    sourceTag: string
    now: string
  }
): number {
  db.execute(
    "INSERT INTO inquiry (customer_id, source_channel, started_at, owner_id, status, raw_request, content_version, source_tag, created_at, updated_at) VALUES (?, ?, ?, ?, 'DRAFT', ?, 1, ?, ?, ?)",
    [
      input.customerId,
      input.sourceChannel,
      input.now,
      input.ownerId,
      input.rawRequest,
      input.sourceTag,
      input.now,
      input.now
    ]
  )
  return db.lastInsertRowId
}

export function listInquiries(db: QuoteDatabase, limit: number): DbRow[] {
  return all(db, `SELECT ${inquiryColumns} FROM inquiry ORDER BY id DESC LIMIT ?`, [
    limit
  ])
}

export function getInquiry(
  db: QuoteDatabase,
  inquiryId: number
): DbRow | null {
  return one(db, `SELECT ${inquiryColumns} FROM inquiry WHERE id = ?`, [
    inquiryId
  ])
}

// ---- 商品 ----

export function getProduct(
  db: QuoteDatabase,
  productId: number
): DbRow | null {
  return one(db, 'SELECT * FROM product WHERE id = ?', [productId])
}

export function searchProductsExact(
  db: QuoteDatabase,
  keyword: string,
  limit: number
): DbRow[] {
  const pattern = `%${keyword}%`
  return all(
    db,
    "SELECT * FROM product WHERE status = 'active' AND " +
      '(name LIKE ? OR model_no LIKE ? OR erp_code LIKE ?) ORDER BY id LIMIT ?',
    [pattern, pattern, pattern, limit]
  )
}

export function searchProductsByAlias(
  db: QuoteDatabase,
  keyword: string,
  limit: number
): DbRow[] {
  const pattern = `%${keyword}%`
  return all(
    db,
    "SELECT p.*, pa.alias AS matched_alias FROM product p " +
      'JOIN product_alias pa ON pa.product_id = p.id ' +
      "WHERE p.status = 'active' AND pa.alias LIKE ? ORDER BY p.id LIMIT ?",
    [pattern, limit]
  )
}

export function searchQuoteLinesExact(
  db: QuoteDatabase,
  keyword: string,
  limit: number
): DbRow[] {
  const pattern = `%${keyword}%`
  return all(
    db,
    'SELECT ql.*, q.quote_no, q.quote_date FROM quote_line ql ' +
      'JOIN quote q ON q.id = ql.quote_id ' +
      'WHERE ql.raw_product_text LIKE ? OR ql.parameter_text LIKE ? ' +
      'OR ql.note LIKE ? ORDER BY q.quote_date DESC, ql.id DESC LIMIT ?',
    [pattern, pattern, pattern, limit]
  )
}

/** FTS 命中：source_type / source_id / bm25 排序值（越小越相关）。 */
export function searchDocuments(
  db: QuoteDatabase,
  ftsQuery: string,
  limit: number
): DbRow[] {
  return all(
    db,
    'SELECT source_type, source_id, bm25(search_document) AS rank ' +
      'FROM search_document WHERE search_document MATCH ? ' +
      'ORDER BY rank LIMIT ?',
    [ftsQuery, limit]
  )
}

// ---- 审计 ----

export function appendAudit(
  db: QuoteDatabase,
  input: {
    userId: number | null
    action: string
    objectType: string
    objectId: number | null
    beforeJson: string | null
    afterJson: string | null
    result: string
    traceId: string | null
    now: string
  }
): number {
  db.execute(
    'INSERT INTO audit_log (user_id, action, object_type, object_id, before_json, after_json, result, trace_id, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      input.userId,
      input.action,
      input.objectType,
      input.objectId,
      input.beforeJson,
      input.afterJson,
      input.result,
      input.traceId,
      input.now
    ]
  )
  return db.lastInsertRowId
}

export function listAudit(
  db: QuoteDatabase,
  filters: {
    userId?: number | null
    action?: string | null
    objectType?: string | null
    result?: string | null
    start?: string | null
    end?: string | null
    limit?: number
    offset?: number
  }
): [DbRow[], number] {
  const clauses: string[] = []
  const params: unknown[] = []
  if (filters.userId != null) {
    clauses.push('user_id = ?')
    params.push(filters.userId)
  }
  if (filters.action != null && filters.action.length > 0) {
    clauses.push('action = ?')
    params.push(filters.action)
  }
  if (filters.objectType != null && filters.objectType.length > 0) {
    clauses.push('object_type = ?')
    params.push(filters.objectType)
  }
  if (filters.result != null && filters.result.length > 0) {
    clauses.push('result = ?')
    params.push(filters.result)
  }
  if (filters.start != null && filters.start.length > 0) {
    clauses.push('created_at >= ?')
    params.push(filters.start)
  }
  if (filters.end != null && filters.end.length > 0) {
    clauses.push('created_at <= ?')
    params.push(filters.end)
  }
  const where = clauses.length === 0 ? '' : ` WHERE ${clauses.join(' AND ')}`

  const totalRow = one(db, `SELECT COUNT(*) AS total FROM audit_log${where}`, params)
  const total = (totalRow?.total as number | undefined) ?? 0
  const rows = all(
    db,
    'SELECT id, user_id, action, object_type, object_id, result, trace_id, created_at ' +
      `FROM audit_log${where} ORDER BY id DESC LIMIT ? OFFSET ?`,
    [...params, filters.limit ?? 20, filters.offset ?? 0]
  )
  return [rows, total]
}

// ---- 任务队列 ----

export function enqueueTask(
  db: QuoteDatabase,
  input: {
    traceId: string
    kind: string
    inquiryId: number | null
    queryPlanJson: string | null
    now: string
  }
): number {
  db.execute(
    "INSERT INTO task_run (inquiry_id, trace_id, kind, state, query_plan_json, attempts, created_at) VALUES (?, ?, ?, 'queued', ?, 0, ?)",
    [input.inquiryId, input.traceId, input.kind, input.queryPlanJson, input.now]
  )
  return db.lastInsertRowId
}

export function getTaskRun(db: QuoteDatabase, taskId: number): DbRow | null {
  return one(db, 'SELECT * FROM task_run WHERE id = ?', [taskId])
}

export function claimTask(
  db: QuoteDatabase,
  input: { workerId: string; now: string; maxAttempts: number }
): DbRow | null {
  const row = one(
    db,
    "SELECT * FROM task_run WHERE state = 'queued' AND attempts < ? " +
      'AND (next_retry_at IS NULL OR next_retry_at <= ?) ORDER BY id LIMIT 1',
    [input.maxAttempts, input.now]
  )
  if (row === null) return null
  db.execute(
    "UPDATE task_run SET state = 'running', attempts = attempts + 1, worker_id = ?, heartbeat_at = ?, error_code = NULL, error_message = NULL WHERE id = ?",
    [input.workerId, input.now, row.id]
  )
  const claimed: DbRow = { ...row }
  claimed.state = 'running'
  claimed.attempts = (row.attempts as number) + 1
  claimed.worker_id = input.workerId
  claimed.heartbeat_at = input.now
  return claimed
}

export function heartbeatTask(
  db: QuoteDatabase,
  taskId: number,
  now: string
): void {
  db.execute(
    "UPDATE task_run SET heartbeat_at = ? WHERE id = ? AND state = 'running'",
    [now, taskId]
  )
}

export function finishTask(
  db: QuoteDatabase,
  taskId: number,
  payload: string,
  now: string,
  elapsedMs: number
): void {
  db.execute(
    "UPDATE task_run SET state = 'succeeded', candidate_json = ?, error_code = NULL, error_message = NULL, elapsed_ms = ?, finished_at = ?, next_retry_at = NULL WHERE id = ?",
    [payload, elapsedMs, now, taskId]
  )
}

export function failTask(
  db: QuoteDatabase,
  taskId: number,
  input: {
    errorCode: string
    errorMessage: string
    retryAt: string | null
    now: string
  }
): void {
  const state = input.retryAt === null ? 'failed' : 'queued'
  db.execute(
    'UPDATE task_run SET state = ?, error_code = ?, error_message = ?, next_retry_at = ?, finished_at = ? WHERE id = ?',
    [
      state,
      input.errorCode,
      input.errorMessage,
      input.retryAt,
      input.retryAt === null ? input.now : null,
      taskId
    ]
  )
}

export function recoverStaleTasks(db: QuoteDatabase, cutoff: string): number {
  db.execute(
    "UPDATE task_run SET state = 'queued', worker_id = NULL, heartbeat_at = NULL, next_retry_at = NULL WHERE state = 'running' AND heartbeat_at IS NOT NULL AND heartbeat_at < ?",
    [cutoff]
  )
  return db.updatedRows
}

export function taskToCamel(task: DbRow): Record<string, unknown> {
  return {
    id: task.id,
    traceId: task.trace_id,
    kind: task.kind,
    state: task.state,
    inquiryId: task.inquiry_id,
    attempts: task.attempts ?? 0,
    errorCode: task.error_code,
    candidateJson: task.candidate_json,
    createdAt: task.created_at
  }
}

export function ensureSqlError(error: unknown): AppError {
  return AppError.internal('数据库操作失败').withCause(String(error))
}
