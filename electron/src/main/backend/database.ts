/**
 * 数据库接口与 better-sqlite3 实现。
 *
 * 仓储层只依赖 QuoteDatabase 接口，不接触具体的 SQLite 驱动；
 * 原生连接开启 WAL、外键与 busy_timeout，与旧后端保持一致。
 */

import fs from 'node:fs'
import path from 'node:path'
import Database from 'better-sqlite3'
import type { Database as SqliteDatabase, Statement } from 'better-sqlite3'

export type DbRow = Record<string, unknown>

export interface QuoteDatabase {
  readonly path: string
  readonly isMemory: boolean

  /** 执行查询并返回所有行。 */
  select(sql: string, params?: unknown[]): DbRow[]
  /** 执行查询并返回第一行。 */
  selectOne(sql: string, params?: unknown[]): DbRow | null
  /** 执行写入 / DDL 语句。 */
  execute(sql: string, params?: unknown[]): void
  /** 最近一次 INSERT 的 rowid。 */
  readonly lastInsertRowId: number
  /** 最近一次语句影响的行数。 */
  readonly updatedRows: number

  /** 写事务（BEGIN IMMEDIATE / COMMIT / ROLLBACK）。 */
  transaction<T>(action: () => T): T
  /** 只读执行。 */
  read<T>(action: () => T): T

  /** 生成一致性备份。 */
  backupTo(destinationPath: string): void
  /** 创建目录（递归）并返回其路径；用于迁移前备份。 */
  ensureDirectory(directoryPath: string): string
  /** 判断文件是否存在。 */
  fileExists(filePath: string): boolean

  integrityCheck(): string[]
  foreignKeyViolations(): number
  currentSchemaVersion(): number

  close(): void
}

export function openQuoteDatabase(
  databasePath: string,
  options: { busyTimeoutMs?: number } = {}
): QuoteDatabase {
  return new NativeQuoteDatabase(databasePath, options.busyTimeoutMs ?? 5000)
}

class NativeQuoteDatabase implements QuoteDatabase {
  private readonly db: SqliteDatabase
  readonly path: string
  private readonly statements = new Map<string, Statement>()

  constructor(databasePath: string, busyTimeoutMs: number) {
    this.db = new Database(databasePath)
    this.path = databasePath
    this.db.exec('PRAGMA foreign_keys = ON')
    this.db.exec(`PRAGMA busy_timeout = ${busyTimeoutMs < 1 ? 1 : busyTimeoutMs}`)
    if (databasePath !== ':memory:') {
      this.db.exec('PRAGMA journal_mode = WAL')
      this.db.exec('PRAGMA synchronous = NORMAL')
    }
  }

  get isMemory(): boolean {
    return this.path === ':memory:'
  }

  private prepare(sql: string): Statement {
    let statement = this.statements.get(sql)
    if (statement === undefined) {
      statement = this.db.prepare(sql)
      this.statements.set(sql, statement)
    }
    return statement
  }

  select(sql: string, params: unknown[] = []): DbRow[] {
    const rows = this.prepare(sql).all(...(params as never[])) as DbRow[]
    return rows.map((row) => ({ ...row }))
  }

  selectOne(sql: string, params: unknown[] = []): DbRow | null {
    const rows = this.select(sql, params)
    return rows.length === 0 ? null : rows[0]!
  }

  execute(sql: string, params: unknown[] = []): void {
    if (params.length === 0) {
      // 迁移脚本包含多条语句，只能用 exec。
      this.db.exec(sql)
    } else {
      this.prepare(sql).run(...(params as never[]))
    }
  }

  get lastInsertRowId(): number {
    const row = this.db.prepare('SELECT last_insert_rowid() AS id').get() as DbRow
    return Number(row.id)
  }

  get updatedRows(): number {
    const row = this.db.prepare('SELECT changes() AS total').get() as DbRow
    return Number(row.total)
  }

  transaction<T>(action: () => T): T {
    if (this.db.inTransaction) return action()
    this.db.exec('BEGIN IMMEDIATE')
    try {
      const result = action()
      this.db.exec('COMMIT')
      return result
    } catch (error) {
      try {
        this.db.exec('ROLLBACK')
      } catch {
        // 回滚失败时保留原始异常。
      }
      throw error
    }
  }

  read<T>(action: () => T): T {
    return action()
  }

  backupTo(destinationPath: string): void {
    this.db.prepare('VACUUM INTO ?').run(destinationPath)
  }

  ensureDirectory(directoryPath: string): string {
    fs.mkdirSync(directoryPath, { recursive: true })
    return directoryPath
  }

  fileExists(filePath: string): boolean {
    return fs.existsSync(filePath)
  }

  integrityCheck(): string[] {
    const rows = this.db.prepare('PRAGMA integrity_check').all() as DbRow[]
    return rows.map((row) => String(Object.values(row)[0]))
  }

  foreignKeyViolations(): number {
    const rows = this.db.prepare('PRAGMA foreign_key_check').all() as DbRow[]
    return rows.length
  }

  currentSchemaVersion(): number {
    try {
      const row = this.db
        .prepare('SELECT COALESCE(MAX(version), 0) AS version FROM schema_migrations')
        .get() as DbRow | undefined
      return row == null ? 0 : Number(row.version ?? 0)
    } catch {
      return 0
    }
  }

  close(): void {
    this.statements.clear()
    this.db.close()
  }
}

/** 保留 path 依赖以便未来扩展（如附件目录解析）。 */
export function joinPath(...parts: string[]): string {
  return path.join(...parts)
}
