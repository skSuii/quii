import { afterEach, beforeEach, describe, expect, test } from 'vitest'
import type { QuoteDatabase } from '@main/backend/database'
import type { MigrationFile } from '@main/backend/migrations'
import { buildMigrations, migrate } from '@main/backend/migrations'
import * as repo from '@main/backend/repositories'
import { AppError } from '@main/backend/errors'
import {
  AuditContext,
  AuditService,
  AuthService,
  InquiryService,
  inquiryDetail
} from '@main/backend/services'
import { TokenService } from '@main/backend/security'
import { TaskQueue } from '@main/backend/taskQueue'
import { nowIso8601 } from '@main/backend/timeUtil'
import { Config, WorkerConfig } from '@main/backend/config'
import { migrationSql, openMigratedDatabase } from './helpers/fixtures'

const expectedChecksum =
  '8d8e506ca7bbd675be731af5a3f8c570b37d6985d8519f57eb37e9ac64f91fe4'

describe('应用内后端', () => {
  let database: QuoteDatabase
  let migrations: MigrationFile[]

  beforeEach(() => {
    migrations = buildMigrations(migrationSql())
    database = openMigratedDatabase()
  })

  afterEach(() => {
    database.close()
  })

  test('迁移应用后可重复执行，校验和与旧库一致', () => {
    expect(database.currentSchemaVersion()).toBe(migrations.length)
    expect(migrations[0]!.checksum).toBe(expectedChecksum)

    const report = migrate(database, migrations)
    expect(report.applied).toHaveLength(0)
    expect(database.integrityCheck()).toEqual(['ok'])
    expect(database.foreignKeyViolations()).toBe(0)
  })

  test('询价创建、列表与详情', () => {
    const service = new InquiryService(database)
    const id = service.create({
      customerId: null,
      sourceChannel: 'manual',
      ownerId: null,
      rawRequest: '需要 2.0mm 铝板',
      sourceTag: 'open',
      auditContext: new AuditContext(null, 'trace-test'),
      now: nowIso8601()
    })

    expect(service.list(10)[0]!.id).toBe(id)
    const detail = inquiryDetail(service.get(id)!)
    expect(detail.rawRequest).toBe('需要 2.0mm 铝板')
    expect(detail.contentVersion).toBe(1)
    expect(detail.status).toBe('DRAFT')

    expect(() =>
      service.create({
        customerId: null,
        sourceChannel: 'manual',
        ownerId: null,
        rawRequest: null,
        sourceTag: 'secret',
        auditContext: new AuditContext(null, 'trace-test'),
        now: nowIso8601()
      })
    ).toThrow(AppError)
  })

  test('管理员引导、登录与令牌撤销', async () => {
    const tokens = new TokenService(60, { secret: 'test-secret' })
    const config = Config.defaults()
    config.security.argon2MemKib = 8192
    config.security.argon2Ops = 1
    const auth = new AuthService(database, tokens, config, {
      adminPassword: 'pass-123'
    })

    await auth.ensureBootstrapAdmin()
    const [token, user] = await auth.login(
      'admin',
      'pass-123',
      new AuditContext(null, 'trace-login')
    )
    expect(user.role).toBe('admin')

    const claims = tokens.verify(token)
    expect(claims.username).toBe('admin')
    expect(auth.userFromClaims(claims)?.username).toBe('admin')

    await expect(
      auth.login('admin', 'wrong', new AuditContext(null, 'trace-login'))
    ).rejects.toBeInstanceOf(AppError)

    tokens.revoke(token)
    expect(() => tokens.verify(token)).toThrow(AppError)
  })

  test('任务队列领取并执行 analyze', async () => {
    const queue = new TaskQueue(
      database,
      new WorkerConfig({ threads: 1, maxAttempts: 3, heartbeatMs: 1000 })
    )
    const [id, traceId] = queue.enqueue('analyze', {
      queryPlanJson: '{"keyword":"铝板"}'
    })
    expect(traceId.startsWith('run_')).toBe(true)

    const queued = repo.getTaskRun(database, id)!
    expect(queued.state).toBe('queued')

    await queue.drainOnce()

    const done = repo.getTaskRun(database, id)!
    expect(done.state).toBe('succeeded')
    expect(done.candidate_json).toBe('{"keyword":"铝板"}')
    expect(done.attempts).toBe(1)
  })

  test('审计日志只返回元数据', () => {
    const audit = new AuditService(database)
    audit.record({
      context: new AuditContext(null, 'trace-audit'),
      action: 'test.action',
      objectType: 'inquiry',
      objectId: 1,
      beforeJson: '{"a":1}',
      afterJson: '{"a":2}',
      result: 'success'
    })
    const [rows, total] = audit.list({ limit: 10 })
    expect(total).toBe(1)
    expect(rows[0]!.action).toBe('test.action')
    expect('before_json' in rows[0]!).toBe(false)
  })
})
