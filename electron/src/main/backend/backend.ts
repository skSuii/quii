/**
 * 应用内后端门面：配置 → 迁移 → 引导管理员 → 任务队列 → 业务接口。
 *
 * 所有方法在 main 进程内执行（登录因密码哈希为异步），
 * 返回与旧 HTTP 接口一致的 camelCase 数据；失败抛 AppError。
 */

import path from 'node:path'
import type { Config } from './config'
import { loadConfig } from './configLoader'
import type { QuoteDatabase } from './database'
import { openQuoteDatabase } from './database'
import { AppError } from './errors'
import { rebuildSearchIndex as rebuildFtsIndex } from './ftsIndex'
import type { MigrationReport } from './migrations'
import { buildMigrations, migrate } from './migrations'
import * as repo from './repositories'
import {
  adminAudit,
  AuditContext,
  AuditService,
  AuthService,
  CustomerService,
  inquiryDetail,
  inquiryRead,
  inquirySummary,
  inquiryWrite,
  InquiryService,
  normalizeSourceChannel,
  normalizeSourceTag,
  productDetail,
  quoteRead,
  RequestContext,
  requireDataScope,
  requirePermission,
  searchRead,
  SearchService,
  type SearchOutcome
} from './services'
import type { TokenService } from './security'
import { TokenService as TokenServiceImpl } from './security'
import { TaskQueue } from './taskQueue'
import { newTraceId, nowIso8601 } from './timeUtil'
import { ensureDirectory } from './appPaths'
import { environment } from './environment'

export const appVersion = '0.1.0'

export interface BackendOptions {
  configPath?: string | null
  baseDir: string
  /** 迁移 SQL 内容，顺序与 migrationAssets 一致。 */
  migrationSql: string[]
}

export class QuoteBackend {
  readonly config: Config
  readonly database: QuoteDatabase
  readonly tokens: TokenService
  readonly auth: AuthService
  readonly queue: TaskQueue
  readonly migration: MigrationReport
  private closed = false

  private constructor(init: {
    config: Config
    database: QuoteDatabase
    tokens: TokenService
    auth: AuthService
    queue: TaskQueue
    migration: MigrationReport
  }) {
    this.config = init.config
    this.database = init.database
    this.tokens = init.tokens
    this.auth = init.auth
    this.queue = init.queue
    this.migration = init.migration
  }

  static async open(options: BackendOptions): Promise<QuoteBackend> {
    const baseDir = options.baseDir
    const config = loadConfig({ path: options.configPath ?? null, baseDir })
    ensureDirectory(path.dirname(config.databasePath))
    ensureDirectory(config.attachmentsDir)

    const database = openQuoteDatabase(config.databasePath, {
      busyTimeoutMs: config.database.busyTimeoutMs
    })
    const migration = migrate(database, buildMigrations(options.migrationSql), {
      backupDir: config.backupDir
    })

    const secret = environment().PQ_TOKEN_SECRET
    const tokens = new TokenServiceImpl(config.security.tokenTtlMin, {
      secret: secret ?? null
    })
    if (secret == null || secret.length === 0) {
      tokens.usedDevelopmentSecret = true
      console.warn(
        '[WARN] PQ_TOKEN_SECRET 未设置，使用开发密钥；生产环境必须覆盖'
      )
    }

    const auth = new AuthService(database, tokens, config, {
      adminPassword: environment().PQ_ADMIN_PASSWORD
    })
    await auth.ensureBootstrapAdmin()

    const queue = new TaskQueue(database, config.worker)
    queue.start()

    return new QuoteBackend({
      config,
      database,
      tokens,
      auth,
      queue,
      migration
    })
  }

  close(): void {
    if (this.closed) return
    this.closed = true
    this.queue.stop()
    this.database.close()
  }

  // ---- 上下文 ----

  private context(options: { traceId?: string } = {}): RequestContext {
    const trace = options.traceId ?? newTraceId('http')
    const user = this.database.read(() => repo.firstActiveAdmin(this.database))
    if (user === null) throw AppError.unauthenticated()
    const role = user.role as string
    return new RequestContext({
      userId: user.id as number,
      username: user.username as string,
      role,
      traceId: trace,
      dataScope:
        role === 'owner' || role === 'admin' ? ['enterprise_authorized'] : []
    })
  }

  // ---- 健康与启动 ----

  bootstrap(): Record<string, unknown> {
    const trace = newTraceId('http')
    return {
      appVersion,
      schemaVersion: this.database.currentSchemaVersion(),
      databasePath: this.config.databasePath,
      loadedFromDefault: this.config.loadedFromDefault,
      migrationsApplied: this.migration.applied.length,
      traceId: trace
    }
  }

  health(): Record<string, unknown> {
    const trace = newTraceId('http')
    return {
      ok: true,
      appVersion,
      schemaVersion: this.database.currentSchemaVersion(),
      traceId: trace
    }
  }

  configInfo(): Record<string, unknown> {
    return {
      host: this.config.server.host,
      port: this.config.server.port,
      databasePath: this.config.databasePath,
      attachmentsDir: this.config.attachmentsDir,
      workerThreads: this.config.worker.threads,
      modelEnabled: this.config.model.enabled,
      loadedFromDefault: this.config.loadedFromDefault
    }
  }

  // ---- 认证 ----

  async login(
    username: string,
    password: string
  ): Promise<Record<string, unknown>> {
    const trace = newTraceId('http')
    const [token, user] = await this.auth.login(
      username,
      password,
      new AuditContext(null, trace)
    )
    return {
      token,
      user: {
        id: user.id,
        username: user.username,
        displayName: user.display_name,
        role: user.role
      }
    }
  }

  logout(token?: string | null): void {
    const context = this.context()
    if (token != null && token.length > 0) this.tokens.revoke(token)
    new AuditService(this.database).record({
      context: new AuditContext(context.userId, context.traceId),
      action: 'auth.logout',
      objectType: 'app_user',
      objectId: context.userId,
      beforeJson: null,
      afterJson: null,
      result: 'success'
    })
  }

  me(): Record<string, unknown> {
    const context = this.context()
    const user = this.database.read(() =>
      repo.findUserById(this.database, context.userId ?? 0)
    )
    if (user === null || user.status !== 'active') {
      throw AppError.unauthenticated('用户不存在')
    }
    return {
      id: user.id,
      username: user.username,
      displayName: user.display_name,
      role: user.role
    }
  }

  // ---- 客户与商品 ----

  customers(): Record<string, unknown>[] {
    const context = this.context()
    requirePermission(context, inquiryRead)
    return new CustomerService(this.database).list(100)
  }

  createCustomer(input: {
    name: string
    region?: string | null
    sourceTag?: string | null
  }): Record<string, unknown> {
    const context = this.context()
    requirePermission(context, inquiryWrite)
    const tag = normalizeSourceTag(input.sourceTag)
    requireDataScope(context, tag)
    return new CustomerService(this.database).create(
      input.name,
      input.region ?? null,
      tag
    )
  }

  product(productId: number): Record<string, unknown> {
    const context = this.context()
    requirePermission(context, quoteRead)
    const row = this.database.read(() => repo.getProduct(this.database, productId))
    if (row === null) throw AppError.notFound('商品不存在')
    requireDataScope(context, row.source_tag as string)
    return productDetail(row)
  }

  // ---- 询价 ----

  listInquiries(
    options: { page?: number; pageSize?: number; limit?: number } = {}
  ): Record<string, unknown> {
    const context = this.context()
    requirePermission(context, inquiryRead)
    const page = options.page ?? 1
    const pageSize = options.pageSize ?? 20
    const safePage = page < 1 ? 1 : page
    const safePageSize = Math.min(100, Math.max(1, pageSize))
    const wanted =
      options.limit == null
        ? safePageSize
        : Math.min(100, Math.max(1, options.limit))
    const rows = new InquiryService(this.database).list(wanted)
    const items = rows.map(inquirySummary)
    return {
      items,
      total: items.length,
      page: safePage,
      pageSize: safePageSize
    }
  }

  createInquiry(input: {
    customerId?: number | null
    sourceChannel: string
    ownerId?: number | null
    rawRequest?: string | null
    sourceTag?: string | null
  }): Record<string, unknown> {
    const context = this.context()
    requirePermission(context, inquiryWrite)
    const tag = normalizeSourceTag(input.sourceTag)
    normalizeSourceChannel(input.sourceChannel)
    requireDataScope(context, tag)
    const service = new InquiryService(this.database)
    const inquiryId = service.create({
      customerId: input.customerId ?? null,
      sourceChannel: input.sourceChannel,
      ownerId: input.ownerId ?? context.userId,
      rawRequest: input.rawRequest ?? null,
      sourceTag: tag,
      auditContext: new AuditContext(context.userId, context.traceId),
      now: nowIso8601()
    })
    const row = service.get(inquiryId)
    if (row === null) throw AppError.internal('任务创建后不可读')
    return inquirySummary(row)
  }

  getInquiry(inquiryId: number): Record<string, unknown> | null {
    const context = this.context()
    requirePermission(context, inquiryRead)
    const row = new InquiryService(this.database).get(inquiryId)
    if (row === null) return null
    requireDataScope(context, row.source_tag as string)
    return inquiryDetail(row)
  }

  analyze(inquiryId: number): Record<string, unknown> {
    const context = this.context()
    requirePermission(context, inquiryWrite)
    const row = new InquiryService(this.database).get(inquiryId)
    if (row === null) throw AppError.notFound('询价任务不存在')
    requireDataScope(context, row.source_tag as string)
    const [taskRunId, taskTraceId] = this.queue.enqueue('analyze', {
      inquiryId
    })
    new AuditService(this.database).record({
      context: new AuditContext(context.userId, context.traceId),
      action: 'inquiry.analyze',
      objectType: 'task_run',
      objectId: taskRunId,
      beforeJson: null,
      afterJson: null,
      result: 'success'
    })
    return { taskRunId, traceId: taskTraceId }
  }

  taskRun(taskRunId: number): Record<string, unknown> {
    const context = this.context()
    requirePermission(context, inquiryRead)
    const row = this.database.read(() =>
      repo.getTaskRun(this.database, taskRunId)
    )
    if (row === null) throw AppError.notFound('任务运行记录不存在')
    return repo.taskToCamel(row)
  }

  // ---- 检索 ----

  search(input: {
    keyword: string
    includeInventory?: boolean
    includeMaterialPrice?: boolean
    maxCandidates?: number
  }): Record<string, unknown> {
    const context = this.context()
    requirePermission(context, searchRead)
    const maxCandidates = input.maxCandidates ?? 20
    const limit =
      maxCandidates <= 0 ? this.config.search.maxCandidates : maxCandidates
    const outcome: SearchOutcome = new SearchService(this.database).search(
      input.keyword,
      limit
    )
    return { candidates: outcome.candidates, warnings: outcome.warnings }
  }

  /** 重建全文索引；导入数据后调用。返回重建后的文档数。 */
  rebuildSearchIndex(): Record<string, unknown> {
    const context = this.context()
    requirePermission(context, adminAudit)
    const documents = rebuildFtsIndex(this.database)
    new AuditService(this.database).record({
      context: new AuditContext(context.userId, context.traceId),
      action: 'search.rebuild',
      objectType: 'search_document',
      objectId: null,
      beforeJson: null,
      afterJson: `{"documents":${documents}}`,
      result: 'success'
    })
    return { documents }
  }

  // ---- 审计 ----

  audit(
    filters: {
      page?: number
      pageSize?: number
      userId?: number
      action?: string
      objectType?: string
      result?: string
      start?: string
      end?: string
    } = {}
  ): Record<string, unknown> {
    const context = this.context()
    requirePermission(context, adminAudit)
    const result = filters.result
    if (
      result != null &&
      result.length > 0 &&
      !['success', 'failure', 'denied'].includes(result)
    ) {
      throw AppError.validation(
        ['result'],
        'result 必须是 success/failure/denied'
      )
    }
    const page = filters.page ?? 1
    const pageSize = filters.pageSize ?? 20
    const safePage = page < 1 ? 1 : page
    const safePageSize = Math.min(100, Math.max(1, pageSize))
    const [items, total] = new AuditService(this.database).list({
      userId: filters.userId ?? null,
      action: filters.action ?? null,
      objectType: filters.objectType ?? null,
      result: result ?? null,
      start: filters.start ?? null,
      end: filters.end ?? null,
      limit: safePageSize,
      offset: (safePage - 1) * safePageSize
    })
    return { items, total, page: safePage, pageSize: safePageSize }
  }
}
