import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { afterEach, beforeEach, describe, expect, test } from 'vitest'
import { QuoteBackend } from '@main/backend/backend'
import { migrationSql } from './helpers/fixtures'

describe('QuoteBackend 门面', () => {
  let baseDir: string
  let backend: QuoteBackend

  beforeEach(async () => {
    baseDir = fs.mkdtempSync(path.join(os.tmpdir(), 'quote_backend_'))
    backend = await QuoteBackend.open({
      baseDir,
      migrationSql: migrationSql()
    })
  })

  afterEach(() => {
    backend.close()
    fs.rmSync(baseDir, { recursive: true, force: true })
  })

  test('启动摘要、健康检查与配置信息', () => {
    const bootstrap = backend.bootstrap()
    expect(bootstrap.appVersion).toBe('0.1.0')
    expect(bootstrap.schemaVersion).toBe(4)
    expect(bootstrap.loadedFromDefault).toBe(true)
    expect(String(bootstrap.traceId).startsWith('http_')).toBe(true)

    const health = backend.health()
    expect(health.ok).toBe(true)

    const info = backend.configInfo()
    expect(info.host).toBe('127.0.0.1')
    expect(info.port).toBe(8443)
    expect(info.workerThreads).toBe(4)
    expect(String(info.databasePath)).toContain('pricepair.db')
  })

  test('管理员登录、当前用户与审计', async () => {
    const login = await backend.login('admin', 'admin123')
    expect(typeof login.token).toBe('string')
    const user = login.user as Record<string, unknown>
    expect(user.username).toBe('admin')
    expect(user.role).toBe('admin')

    const me = backend.me()
    expect(me.username).toBe('admin')

    const audit = backend.audit({ page: 1, pageSize: 10 })
    expect(Number(audit.total)).toBeGreaterThanOrEqual(1)
  })

  test('询价创建、列表、详情、分析任务与检索', async () => {
    const created = backend.createInquiry({
      sourceChannel: 'manual',
      rawRequest: '需要 2.0mm 铝板'
    })
    const id = Number(created.id)
    expect(id).toBeGreaterThan(0)

    const list = backend.listInquiries({ limit: 10 })
    const items = list.items as Array<Record<string, unknown>>
    expect(items[0]!.id).toBe(id)

    const detail = backend.getInquiry(id)!
    expect(detail.rawRequest).toBe('需要 2.0mm 铝板')
    expect(detail.status).toBe('DRAFT')
    expect(backend.getInquiry(9999)).toBeNull()

    const run = backend.analyze(id)
    const runId = Number(run.taskRunId)
    expect(runId).toBeGreaterThan(0)

    let task = backend.taskRun(runId)
    for (let attempt = 0; attempt < 50 && task.state !== 'succeeded'; attempt++) {
      await new Promise((resolve) => setTimeout(resolve, 20))
      task = backend.taskRun(runId)
    }
    expect(task.state).toBe('succeeded')
    expect(task.kind).toBe('analyze')

    const search = backend.search({ keyword: '铝板' })
    expect(Array.isArray(search.candidates)).toBe(true)
    expect((search.warnings as string[]).join('')).toContain('索引尚未建立')

    const rebuilt = backend.rebuildSearchIndex()
    expect(rebuilt.documents).toBe(0)
  })
})
