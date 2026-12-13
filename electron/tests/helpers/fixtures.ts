import fs from 'node:fs'
import path from 'node:path'
import { openQuoteDatabase, type QuoteDatabase } from '@main/backend/database'
import {
  buildMigrations,
  migrate,
  migrationAssets
} from '@main/backend/migrations'

/** 按 migrationAssets 顺序读取真实的迁移 SQL。 */
export function migrationSql(): string[] {
  return migrationAssets.map((asset) =>
    fs.readFileSync(path.join(process.cwd(), asset), 'utf8')
  )
}

/** 打开内存库并完成全部迁移。 */
export function openMigratedDatabase(): QuoteDatabase {
  const database = openQuoteDatabase(':memory:')
  migrate(database, buildMigrations(migrationSql()))
  return database
}
