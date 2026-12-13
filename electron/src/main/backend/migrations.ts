/**
 * 版本化迁移：SQL 按版本顺序在单事务中执行，并记录 SHA-256 校验和。
 *
 * 与旧后端兼容：
 * - schema_migrations.version/name/applied_at/checksum 结构不变；
 * - 校验和是 SQL 原始 UTF-8 字节的 SHA-256；
 * - 已应用版本被修改、版本不连续、库版本高于程序版本时拒绝启动。
 */

import { createHash } from 'node:crypto'
import path from 'node:path'
import type { QuoteDatabase } from './database'
import { AppError } from './errors'
import { nowIso8601 } from './timeUtil'

/** 当前程序包含的迁移文件（路径相对资源根）。 */
export const migrationAssets: string[] = [
  'assets/migrations/001_init.sql',
  'assets/migrations/002_scan_file.sql',
  'assets/migrations/003_scan_file_company.sql',
  'assets/migrations/004_remove_scan_file.sql'
]

export const coreQueries: Array<[string, string]> = [
  ['app_user', 'SELECT COUNT(*) FROM app_user'],
  ['customer', 'SELECT COUNT(*) FROM customer'],
  ['product', 'SELECT COUNT(*) FROM product'],
  ['inquiry', 'SELECT COUNT(*) FROM inquiry'],
  ['quote', 'SELECT COUNT(*) FROM quote'],
  ['draft', 'SELECT COUNT(*) FROM draft'],
  ['task_run', 'SELECT COUNT(*) FROM task_run'],
  ['audit_log', 'SELECT COUNT(*) FROM audit_log'],
  ['search_document', 'SELECT COUNT(*) FROM search_document']
]

export class MigrationFile {
  readonly version: number
  readonly name: string
  readonly sql: string
  readonly checksum: string

  constructor(init: { version: number; name: string; sql: string }) {
    this.version = init.version
    this.name = init.name
    this.sql = init.sql
    this.checksum = createHash('sha256').update(this.sql, 'utf8').digest('hex')
  }
}

export class MigrationReport {
  readonly applied: MigrationFile[]
  readonly backupPath: string | null

  constructor(init: { applied: MigrationFile[]; backupPath?: string | null }) {
    this.applied = init.applied
    this.backupPath = init.backupPath ?? null
  }
}

/** 从资产内容构建迁移列表；内容顺序必须与 migrationAssets 一致。 */
export function buildMigrations(sqlContents: string[]): MigrationFile[] {
  if (sqlContents.length !== migrationAssets.length) {
    throw AppError.internal('迁移文件数量不一致')
  }
  const migrations: MigrationFile[] = []
  for (let index = 0; index < migrationAssets.length; index++) {
    const asset = migrationAssets[index]!
    const fileName = asset.split('/').pop()!
    const stem = fileName.substring(0, fileName.length - '.sql'.length)
    const version = Number.parseInt(stem.split('_')[0]!, 10)
    if (Number.isNaN(version)) {
      throw AppError.internal(`迁移文件名非法: ${fileName}`)
    }
    migrations.push(
      new MigrationFile({ version, name: stem, sql: sqlContents[index]! })
    )
  }
  migrations.sort((a, b) => a.version - b.version)
  for (let index = 0; index < migrations.length; index++) {
    if (migrations[index]!.version !== index + 1) {
      throw new AppError(
        'CONFLICT_VERSION',
        `迁移版本不连续：期望 ${index + 1}，实际 ${migrations[index]!.version}`
      )
    }
  }
  return migrations
}

export function currentSchemaVersion(database: QuoteDatabase): number {
  return database.currentSchemaVersion()
}

export function migrate(
  database: QuoteDatabase,
  migrations: MigrationFile[],
  options: { backupDir?: string | null } = {}
): MigrationReport {
  const latestKnown =
    migrations.length === 0 ? 0 : migrations[migrations.length - 1]!.version

  database.execute(`
    CREATE TABLE IF NOT EXISTS schema_migrations (
      version     INTEGER PRIMARY KEY,
      name        TEXT NOT NULL,
      applied_at  TEXT NOT NULL,
      checksum    TEXT NOT NULL
    )
  `)

  const current = database.currentSchemaVersion()
  if (current > latestKnown) {
    throw new AppError(
      'CONFLICT_VERSION',
      `数据库结构版本 ${current} 高于程序支持的 ${latestKnown}，拒绝打开（旧程序不得打开新库）`
    )
  }
  verifyApplied(database, migrations, current)

  const pending = migrations.filter((migration) => migration.version > current)
  if (pending.length === 0) return new MigrationReport({ applied: [] })

  let backupPath: string | null = null
  const backupDir = options.backupDir
  if (backupDir != null && !database.isMemory) {
    backupPath = onlineBackup(database, backupDir)
  }

  database.transaction(() => {
    for (const migration of pending) {
      database.execute(migration.sql)
      database.execute(
        'INSERT INTO schema_migrations (version, name, applied_at, checksum) VALUES (?, ?, ?, ?)',
        [migration.version, migration.name, nowIso8601(), migration.checksum]
      )
    }
    runPostMigrationChecks(database, backupPath)
  })

  return new MigrationReport({ applied: pending, backupPath })
}

function verifyApplied(
  database: QuoteDatabase,
  migrations: MigrationFile[],
  current: number
): void {
  const rows = database.select(
    'SELECT version, name, checksum FROM schema_migrations ORDER BY version'
  )
  let expectedVersion = 1
  for (const row of rows) {
    const version = row.version as number
    const name = row.name as string
    const checksum = row.checksum as string
    if (version !== expectedVersion) {
      throw new AppError(
        'CONFLICT_VERSION',
        `迁移版本不连续：期望 ${expectedVersion}，实际 ${version}，请人工处理`
      )
    }
    const known = migrations.find((item) => item.version === version)
    if (known === undefined) {
      throw new AppError(
        'CONFLICT_VERSION',
        `数据库包含未知迁移版本 ${version}，请人工处理`
      )
    }
    if (name !== known.name || checksum !== known.checksum) {
      throw new AppError(
        'CONFLICT_VERSION',
        `迁移 ${name} 的校验和与已应用版本不一致，请人工处理`
      )
    }
    expectedVersion++
  }

  if (expectedVersion - 1 !== current) {
    throw new AppError(
      'CONFLICT_VERSION',
      'schema_migrations 记录与最大版本不一致，请人工处理'
    )
  }
}

function runPostMigrationChecks(
  database: QuoteDatabase,
  backupPath: string | null
): void {
  const hint = backupPath === null ? '无迁移前备份' : `迁移前备份: ${backupPath}`

  const messages = database.integrityCheck()
  if (!(messages.length === 1 && messages[0] === 'ok')) {
    throw AppError.internal('迁移后 integrity_check 未通过，已回滚').withCause(
      `${messages.join('; ')}；${hint}`
    )
  }

  const violations = database.foreignKeyViolations()
  if (violations !== 0) {
    throw AppError.internal(
      `迁移后外键检查发现 ${violations} 条孤儿记录，已回滚`
    ).withCause(hint)
  }

  for (const [table, sql] of coreQueries) {
    try {
      database.select(sql)
    } catch (error) {
      throw AppError.internal(`迁移后核心查询失败: ${table}`).withCause(
        `${String(error)}；${hint}`
      )
    }
  }
}

function onlineBackup(database: QuoteDatabase, backupDir: string): string {
  const directory = database.ensureDirectory(backupDir)
  const now = new Date()
  const stamp =
    `${now.getUTCFullYear()}`.padStart(4, '0') +
    `${now.getUTCMonth() + 1}`.padStart(2, '0') +
    `${now.getUTCDate()}`.padStart(2, '0')
  for (let sequence = 1; sequence < 1000; sequence++) {
    const seq = `${sequence}`.padStart(3, '0')
    const candidate = path.join(directory, `backup_${stamp}_${seq}.db`)
    if (!database.fileExists(candidate)) {
      database.backupTo(candidate)
      return candidate
    }
  }
  throw AppError.internal('迁移前备份文件过多，请清理 backup 目录')
}
