/** 业务服务层：事务编排、审计、权限与输入校验。 */

import type { DbRow, QuoteDatabase } from './database'
import type { Config } from './config'
import { AppError } from './errors'
import * as repo from './repositories'
import { buildFtsQuery } from './searchText'
import type { Claims, TokenService } from './security'
import { hashPassword, verifyPassword } from './security'
import { searchDocumentCount } from './ftsIndex'
import { iso8601AfterSeconds, newTraceId, nowIso8601 } from './timeUtil'

export const sourceChannels = new Set([
  'manual',
  'chat_export',
  'image',
  'email',
  'android'
])
export const sourceTags = new Set([
  'open',
  'synthetic',
  'enterprise_authorized'
])
export const maxRawRequestChars = 10000

export const inquiryRead = 'inquiry.read'
export const inquiryWrite = 'inquiry.write'
export const quoteRead = 'quote.read'
export const quoteDraft = 'quote.draft'
export const quoteConfirm = 'quote.confirm'
export const quoteExport = 'quote.export'
export const searchRead = 'search.read'
export const feedbackWrite = 'feedback.write'
export const adminImport = 'admin.import'
export const adminAudit = 'admin.audit'

export class RequestContext {
  readonly userId: number | null
  readonly username: string
  readonly role: string
  readonly traceId: string
  readonly dataScope: string[]

  constructor(init: {
    userId: number | null
    username: string
    role: string
    traceId: string
    dataScope?: string[]
  }) {
    this.userId = init.userId
    this.username = init.username
    this.role = init.role
    this.traceId = init.traceId
    this.dataScope = init.dataScope ?? []
  }

  can(permission: string): boolean {
    if (this.role === 'owner') return true
    if (this.role === 'admin') {
      return permission !== 'audit.export' && permission !== 'backup.delete'
    }
    if (this.role === 'reviewer') {
      return [
        inquiryRead,
        quoteRead,
        quoteConfirm,
        quoteExport,
        searchRead
      ].includes(permission)
    }
    if (this.role === 'quoter') {
      return [
        inquiryRead,
        inquiryWrite,
        quoteRead,
        quoteDraft,
        searchRead,
        feedbackWrite
      ].includes(permission)
    }
    if (this.role === 'purchaser' || this.role === 'warehouse') {
      return [inquiryRead, quoteRead, searchRead].includes(permission)
    }
    return false
  }

  seesSourceTag(tag: string): boolean {
    if (tag === 'open' || tag === 'synthetic') return true
    if (tag === 'enterprise_authorized') {
      return this.dataScope.includes('enterprise_authorized')
    }
    return false
  }
}

export function requirePermission(
  context: RequestContext,
  permission: string
): void {
  if (!context.can(permission)) {
    throw AppError.permissionDenied(
      `当前角色 ${context.role} 无权限执行 ${permission}`
    )
  }
}

export function requireDataScope(
  context: RequestContext,
  sourceTag: string
): void {
  if (!context.seesSourceTag(sourceTag)) {
    throw AppError.permissionDenied('数据分级超出当前用户的数据范围')
  }
}

export function normalizeSourceTag(raw?: string | null): string {
  const tag = (raw ?? 'open').trim().toLowerCase()
  if (!sourceTags.has(tag)) {
    throw AppError.validation(
      ['sourceTag'],
      '数据分级必须是 open/synthetic/enterprise_authorized'
    )
  }
  return tag
}

export function normalizeSourceChannel(raw: string): string {
  let channel = raw.trim().toLowerCase()
  if (channel === 'api') channel = 'manual' // 桌面端「API」选项复用 manual 渠道
  if (!sourceChannels.has(channel)) {
    throw AppError.validation(
      ['sourceChannel'],
      '来源渠道必须是 manual/chat_export/image/email/android'
    )
  }
  return channel
}

// ---- 审计 ----

export class AuditContext {
  readonly userId: number | null
  readonly traceId: string

  constructor(userId: number | null, traceId: string) {
    this.userId = userId
    this.traceId = traceId
  }
}

export class AuditService {
  readonly database: QuoteDatabase

  constructor(database: QuoteDatabase) {
    this.database = database
  }

  append(input: {
    context: AuditContext
    action: string
    objectType: string
    objectId: number | null
    beforeJson: string | null
    afterJson: string | null
    result: string
    now: string
  }): number {
    return repo.appendAudit(this.database, {
      userId: input.context.userId,
      action: input.action,
      objectType: input.objectType,
      objectId: input.objectId,
      beforeJson: input.beforeJson,
      afterJson: input.afterJson,
      result: input.result,
      traceId: input.context.traceId,
      now: input.now
    })
  }

  record(input: {
    context: AuditContext
    action: string
    objectType: string
    objectId: number | null
    beforeJson: string | null
    afterJson: string | null
    result: string
  }): void {
    this.database.transaction(() => {
      this.append({ ...input, now: nowIso8601() })
    })
  }

  list(filters: {
    userId?: number | null
    action?: string | null
    objectType?: string | null
    result?: string | null
    start?: string | null
    end?: string | null
    limit?: number
    offset?: number
  }): [DbRow[], number] {
    return this.database.read(() => repo.listAudit(this.database, filters))
  }
}

// ---- 认证 ----

export class AuthService {
  readonly database: QuoteDatabase
  readonly tokens: TokenService
  readonly config: Config
  readonly adminPassword?: string

  constructor(
    database: QuoteDatabase,
    tokens: TokenService,
    config: Config,
    options: { adminPassword?: string } = {}
  ) {
    this.database = database
    this.tokens = tokens
    this.config = config
    this.adminPassword = options.adminPassword
  }

  async ensureBootstrapAdmin(): Promise<void> {
    if (this.database.read(() => repo.countUsers(this.database)) > 0) return
    const password =
      this.adminPassword == null || this.adminPassword.length === 0
        ? 'admin123'
        : this.adminPassword
    const passwordHash = await hashPassword(password, {
      memoryKib: this.config.security.argon2MemKib,
      timeCost: this.config.security.argon2Ops
    })
    const now = nowIso8601()
    this.database.transaction(() => {
      if (repo.countUsers(this.database) > 0) return
      repo.insertUser(this.database, {
        username: 'admin',
        displayName: '系统管理员',
        passwordHash,
        role: 'admin',
        now
      })
    })
  }

  async login(
    username: string,
    password: string,
    auditContext: AuditContext
  ): Promise<[string, DbRow]> {
    const user = this.database.read(() =>
      repo.findUserByUsername(this.database, username)
    )
    const state: [number, string | null] =
      user === null
        ? [0, null]
        : this.database.read(() =>
            repo.loginState(this.database, user.id as number)
          )

    if (user === null) {
      new AuditService(this.database).record({
        context: auditContext,
        action: 'auth.login',
        objectType: 'app_user',
        objectId: null,
        beforeJson: null,
        afterJson: null,
        result: 'denied'
      })
      throw AppError.unauthenticated('用户名或密码错误')
    }

    const userId = user.id as number
    const actor = new AuditContext(userId, auditContext.traceId)
    const [failed, lockedUntil] = state
    const now = nowIso8601()
    if (lockedUntil !== null && lockedUntil > now) {
      new AuditService(this.database).record({
        context: actor,
        action: 'auth.login',
        objectType: 'app_user',
        objectId: userId,
        beforeJson: null,
        afterJson: null,
        result: 'denied'
      })
      throw new AppError('RATE_LIMITED', '登录失败次数过多，账号已临时锁定')
    }

    if (user.status !== 'active') {
      new AuditService(this.database).record({
        context: actor,
        action: 'auth.login',
        objectType: 'app_user',
        objectId: userId,
        beforeJson: null,
        afterJson: null,
        result: 'denied'
      })
      throw AppError.unauthenticated('用户名或密码错误')
    }

    if (!(await verifyPassword(password, user.password_hash as string))) {
      const attempts = failed + 1
      const locked =
        attempts >= this.config.security.maxLoginAttempts
          ? iso8601AfterSeconds(this.config.security.lockMinutes * 60)
          : null
      this.database.transaction(() => {
        repo.recordFailedLogin(
          this.database,
          userId,
          locked === null ? attempts : 0,
          locked
        )
        new AuditService(this.database).append({
          context: actor,
          action: 'auth.login',
          objectType: 'app_user',
          objectId: userId,
          beforeJson: null,
          afterJson: null,
          result: 'failure',
          now
        })
      })
      throw AppError.unauthenticated('用户名或密码错误')
    }

    this.database.transaction(() => {
      repo.resetFailedLogin(this.database, userId)
      new AuditService(this.database).append({
        context: actor,
        action: 'auth.login',
        objectType: 'app_user',
        objectId: userId,
        beforeJson: null,
        afterJson: null,
        result: 'success',
        now
      })
    })
    const token = this.tokens.issue(
      userId,
      user.username as string,
      user.role as string
    )
    return [token, user]
  }

  userFromClaims(claims: Claims): DbRow | null {
    const user = this.database.read(() =>
      repo.findUserById(this.database, claims.sub)
    )
    if (user !== null && user.status === 'active') return user
    return null
  }
}

// ---- 询价 ----

export function inquirySummary(row: DbRow): Record<string, unknown> {
  return {
    id: row.id,
    customerId: row.customer_id,
    sourceChannel: row.source_channel,
    status: row.status,
    startedAt: row.started_at,
    contentVersion: row.content_version,
    sourceTag: row.source_tag
  }
}

export function inquiryDetail(row: DbRow): Record<string, unknown> {
  return {
    ...inquirySummary(row),
    rawRequest: row.raw_request,
    createdAt: row.created_at,
    updatedAt: row.updated_at
  }
}

export class InquiryService {
  readonly database: QuoteDatabase

  constructor(database: QuoteDatabase) {
    this.database = database
  }

  create(input: {
    customerId: number | null
    sourceChannel: string
    ownerId: number | null
    rawRequest: string | null
    sourceTag: string
    auditContext: AuditContext
    now: string
  }): number {
    const channel = normalizeSourceChannel(input.sourceChannel)
    const tag = normalizeSourceTag(input.sourceTag)

    const text = (input.rawRequest ?? '').trim()
    const requestText = text.length === 0 ? null : text
    if (requestText !== null && requestText.length > maxRawRequestChars) {
      throw AppError.validation(['rawRequest'], '原始需求文本过长')
    }

    return this.database.transaction(() => {
      if (
        input.customerId != null &&
        !repo.customerExists(this.database, input.customerId)
      ) {
        throw AppError.validation(['customerId'], '客户不存在')
      }
      const inquiryId = repo.createInquiry(this.database, {
        customerId: input.customerId,
        sourceChannel: channel,
        ownerId: input.ownerId,
        rawRequest: requestText,
        sourceTag: tag,
        now: input.now
      })
      new AuditService(this.database).append({
        context: input.auditContext,
        action: 'inquiry.create',
        objectType: 'inquiry',
        objectId: inquiryId,
        beforeJson: null,
        afterJson: requestText ?? '',
        result: 'success',
        now: input.now
      })
      return inquiryId
    })
  }

  list(limit: number): DbRow[] {
    return this.database.read(() => repo.listInquiries(this.database, limit))
  }

  get(inquiryId: number): DbRow | null {
    return this.database.read(() => repo.getInquiry(this.database, inquiryId))
  }
}

export class CustomerService {
  readonly database: QuoteDatabase

  constructor(database: QuoteDatabase) {
    this.database = database
  }

  list(limit: number): Record<string, unknown>[] {
    const rows = this.database.read(() =>
      repo.listCustomers(this.database, limit)
    )
    return rows.map((row) => ({
      id: row.id,
      customerCode: row.customer_code,
      name: row.name,
      region: row.region,
      sourceTag: row.source_tag,
      status: row.status
    }))
  }

  create(
    name: string,
    region: string | null,
    sourceTag: string | null
  ): Record<string, unknown> {
    const tag = normalizeSourceTag(sourceTag)
    const trimmed = name.trim()
    if (trimmed.length === 0) {
      throw AppError.validation(['name'], '客户名称不能为空')
    }
    const now = nowIso8601()
    const customerId = this.database.transaction(() =>
      repo.createCustomer(this.database, {
        name: trimmed,
        region,
        sourceTag: tag,
        now
      })
    )
    return {
      id: customerId,
      customerCode: null,
      name: trimmed,
      region,
      sourceTag: tag,
      status: 'active'
    }
  }
}

// ---- 检索 ----

/** 检索结果：候选列表 + 页面级提示（索引未建立、无命中）。 */
export class SearchOutcome {
  readonly candidates: Record<string, unknown>[]
  readonly warnings: string[]

  constructor(init: {
    candidates: Record<string, unknown>[]
    warnings: string[]
  }) {
    this.candidates = init.candidates
    this.warnings = init.warnings
  }
}

class Candidate {
  readonly sourceType: string
  readonly sourceId: number
  score = 0
  readonly matched = new Set<string>()
  readonly reasons = new Set<string>()

  constructor(sourceType: string, sourceId: number) {
    this.sourceType = sourceType
    this.sourceId = sourceId
  }

  bump(value: number, field: string, reason: string): void {
    if (value > this.score) this.score = value
    if (field.length > 0) this.matched.add(field)
    this.reasons.add(reason)
  }

  toJson(): Record<string, unknown> {
    const warnings = new Set<string>()
    if (this.sourceType === 'product' && this.matched.has('fullText')) {
      warnings.add('未校验库存与价格')
    }
    if (this.sourceType === 'quote_line') warnings.add('历史报价，仅供价格参考')
    if (this.sourceType === 'message') warnings.add('消息文本命中，尚未关联需求卡')
    warnings.add('尚未生成证据链，结果仅供文字参考')

    return {
      sourceType: this.sourceType,
      sourceId: this.sourceId,
      score: Number.parseFloat(this.score.toFixed(3)),
      matched: [...this.matched],
      different: [],
      unknown: [],
      reason: [...this.reasons].join('；'),
      evidenceIds: [],
      warnings: [...warnings]
    }
  }
}

/**
 * 两路召回：精确匹配（商品名 / 型号 / ERP / 别名 / 历史报价行）+ FTS。
 *
 * 同一商品被多路命中时合并为一个候选，分数取最高值，理由累加。
 */
export class SearchService {
  readonly database: QuoteDatabase

  constructor(database: QuoteDatabase) {
    this.database = database
  }

  search(keyword: string, limit: number): SearchOutcome {
    const trimmed = keyword.trim()
    this.validateKeyword(trimmed)

    const safeLimit = Math.min(100, Math.max(1, limit))
    const documentCount = this.database.read(() =>
      searchDocumentCount(this.database)
    )
    if (documentCount === 0) {
      return new SearchOutcome({
        candidates: [],
        warnings: ['检索索引尚未建立：先导入商品与历史报价，或重建检索索引']
      })
    }

    const ftsQuery = buildFtsQuery(trimmed)
    const candidates = new Map<string, Candidate>()
    const candidate = (type: string, id: number): Candidate => {
      const key = `${type}:${id}`
      let entry = candidates.get(key)
      if (entry === undefined) {
        entry = new Candidate(type, id)
        candidates.set(key, entry)
      }
      return entry
    }

    this.database.read(() => {
      const needle = trimmed.toLowerCase()

      for (const row of repo.searchProductsExact(
        this.database,
        trimmed,
        safeLimit
      )) {
        const id = row.id as number
        const entry = candidate('product', id)
        const model = ((row.model_no as string | null) ?? '').toLowerCase()
        const erp = ((row.erp_code as string | null) ?? '').toLowerCase()
        const name = ((row.name as string | null) ?? '').toLowerCase()
        if (model.length > 0 && model.includes(needle)) {
          entry.bump(1.0, 'modelNo', '型号匹配')
        }
        if (erp.length > 0 && erp.includes(needle)) {
          entry.bump(0.98, 'erpCode', 'ERP 编码匹配')
        }
        if (name.includes(needle)) {
          entry.bump(0.8, 'name', '商品名称包含关键词')
        }
        if (entry.matched.size === 0) {
          entry.bump(0.7, 'product', '商品字段命中')
        }
      }

      for (const row of repo.searchProductsByAlias(
        this.database,
        trimmed,
        safeLimit
      )) {
        const id = row.id as number
        candidate('product', id).bump(
          0.92,
          'alias',
          `商品别名匹配：${String(row.matched_alias)}`
        )
      }

      for (const row of repo.searchQuoteLinesExact(
        this.database,
        trimmed,
        safeLimit
      )) {
        const id = row.id as number
        candidate('quote_line', id).bump(0.72, 'rawProductText', '历史报价明细命中')
      }

      if (ftsQuery.length > 0) {
        const hits = repo.searchDocuments(
          this.database,
          ftsQuery,
          safeLimit * 3
        )
        for (let index = 0; index < hits.length; index++) {
          const hit = hits[index]!
          const type = (hit.source_type as string | null) ?? ''
          const id = Number.parseInt(`${String(hit.source_id)}`, 10)
          if (Number.isNaN(id)) continue
          const bonus = Math.min(0.12, Math.max(0, 0.02 * (hits.length - index)))
          switch (type) {
            case 'product':
              candidate('product', id).bump(
                Math.min(0.8, Math.max(0, 0.62 + bonus)),
                'fullText',
                '商品全文索引命中'
              )
              break
            case 'quote_line':
              candidate('quote_line', id).bump(
                Math.min(0.7, Math.max(0, 0.55 + bonus)),
                'fullText',
                '历史报价全文索引命中'
              )
              break
            case 'message':
              candidate('message', id).bump(
                Math.min(0.6, Math.max(0, 0.45 + bonus)),
                'fullText',
                '消息全文索引命中'
              )
              break
            default:
              break
          }
        }
      }
    })

    const sorted = [...candidates.values()].sort((a, b) => {
      const byScore = b.score - a.score
      if (byScore !== 0) return byScore
      const byType = a.sourceType.localeCompare(b.sourceType)
      return byType !== 0 ? byType : a.sourceId - b.sourceId
    })

    const results = sorted.slice(0, safeLimit).map((entry) => entry.toJson())
    return new SearchOutcome({
      candidates: results,
      warnings:
        results.length === 0 ? ['未找到匹配的商品或历史报价'] : []
    })
  }

  private validateKeyword(keyword: string): void {
    const chars = [...keyword]
    if (chars.length === 0 || chars.length > 64) {
      throw AppError.validation(['keyword'], '检索关键词长度必须在 1~64')
    }
    for (const char of chars) {
      const rune = char.codePointAt(0)!
      const illegal = rune < 0x20 || rune === 0x25 /* % */ || rune === 0x27 /* ' */
      if (illegal) {
        throw AppError.validation(['keyword'], '检索关键词包含非法字符')
      }
    }
  }
}

export function productDetail(row: DbRow): Record<string, unknown> {
  return {
    id: row.id,
    familyId: row.family_id,
    erpCode: row.erp_code,
    modelNo: row.model_no,
    name: row.name,
    unitCode: row.unit_code,
    sourceTag: row.source_tag
  }
}

export function parseJsonOrNull(value: string | null): unknown {
  if (value == null || value.length === 0) return null
  try {
    return JSON.parse(value)
  } catch {
    return null
  }
}

export function systemAuditContext(): AuditContext {
  return new AuditContext(null, newTraceId('audit'))
}
