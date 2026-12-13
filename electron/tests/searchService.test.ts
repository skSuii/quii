import { afterEach, beforeEach, describe, expect, test } from 'vitest'
import type { QuoteDatabase } from '@main/backend/database'
import { rebuildSearchIndex } from '@main/backend/ftsIndex'
import {
  buildFtsQuery,
  expandForIndex,
  normalizeSearchText
} from '@main/backend/searchText'
import { SearchService } from '@main/backend/services'
import { openMigratedDatabase } from './helpers/fixtures'

/** 最小测试夹具：一个商品、一个别名、一个客户、一张历史报价。 */
function insertFixture(db: QuoteDatabase): void {
  const now = '2026-01-01T09:00:00'
  db.execute(
    'INSERT INTO product_family (code, name, attr_template, status, created_at) ' +
      "VALUES ('F-AL', '铝板', '[]', 'active', ?)",
    [now]
  )
  const familyId = db.lastInsertRowId
  db.execute(
    'INSERT INTO product (family_id, erp_code, model_no, name, unit_code, ' +
      "status, source_system, source_id, source_tag, created_at, updated_at) " +
      "VALUES (?, 'ERP-AL-1', '6061-T6-2.0', '6061 铝板 2.0mm', 'kg', 'active', " +
      "'test', 'P-1', 'synthetic', ?, ?)",
    [familyId, now, now]
  )
  const productId = db.lastInsertRowId
  db.execute(
    'INSERT INTO product_alias (product_id, alias, alias_type, reviewed, source) ' +
      "VALUES (?, '黄铜板', 'colloquial', 1, 'test')",
    [productId]
  )
  db.execute(
    'INSERT INTO customer (customer_code, name, status, source_system, ' +
      "source_id, source_tag, created_at, updated_at) VALUES ('C-1', " +
      "'华南机电有限公司', 'active', 'test', 'C-1', 'synthetic', ?, ?)",
    [now, now]
  )
  const customerId = db.lastInsertRowId
  db.execute(
    'INSERT INTO quote (quote_no, customer_id, quote_date, status, ' +
      "source_system, source_id, source_tag, created_at) VALUES ('Q-1', ?, " +
      "'2025-11-10', 'historical', 'test', 'Q-1', 'synthetic', ?)",
    [customerId, now]
  )
  const quoteId = db.lastInsertRowId
  db.execute(
    'INSERT INTO quote_line (quote_id, line_no, product_id, raw_product_text, ' +
      'qty_text, qty_scaled, qty_scale, qty_unit_code, parameter_text, ' +
      'unit_price_minor, amount_minor, currency, cost_detail_available) ' +
      "VALUES (?, 1, ?, '6061铝板 2.0mm', '100 kg', 10000, 2, 'kg', " +
      "'2.0mm × 1220', 2350, 235000, 'CNY', 1)",
    [quoteId, productId]
  )
  rebuildSearchIndex(db)
}

describe('检索文本处理', () => {
  test('全角转半角并统一小写', () => {
    expect(normalizeSearchText('ＡＢＣ　１２３')).toBe('abc 123')
  })

  test('中文索引文本包含 bigram', () => {
    const expanded = expandForIndex('不锈钢法兰')
    expect(expanded).toContain('不锈')
    expect(expanded).toContain('锈钢')
    expect(expanded).toContain('法兰')
  })

  test('查询表达式按 bigram 组合并用 AND 连接', () => {
    const query = buildFtsQuery('铝板 2.0mm')
    expect(query).toContain('"铝板"')
    expect(query).toContain(' AND ')
    expect(buildFtsQuery('  ')).toBe('')
  })
})

describe('索引与检索', () => {
  let database: QuoteDatabase

  beforeEach(() => {
    database = openMigratedDatabase()
  })

  afterEach(() => {
    database.close()
  })

  test('重复重建索引不产生重复文档', () => {
    insertFixture(database)
    const first = database.selectOne(
      'SELECT COUNT(*) AS total FROM search_document'
    )!.total as number
    rebuildSearchIndex(database)
    const second = database.selectOne(
      'SELECT COUNT(*) AS total FROM search_document'
    )!.total as number
    expect(second).toBe(first)
    expect(first).toBeGreaterThan(0)
  })

  test('中文关键词命中商品并给出理由', () => {
    insertFixture(database)
    const outcome = new SearchService(database).search('铝板', 10)
    expect(outcome.warnings).toHaveLength(0)
    const product = outcome.candidates.find(
      (candidate) => candidate.sourceType === 'product'
    )!
    expect(String(product.reason).length).toBeGreaterThan(0)
    expect((product.warnings as string[]).length).toBeGreaterThan(0)
  })

  test('型号精确匹配排在候选首位', () => {
    insertFixture(database)
    const expectedId = database.selectOne(
      "SELECT id FROM product WHERE model_no = '6061-T6-2.0'"
    )!.id
    const outcome = new SearchService(database).search('6061-T6-2.0', 10)
    expect(outcome.candidates[0]!.sourceType).toBe('product')
    expect(outcome.candidates[0]!.sourceId).toBe(expectedId)
    expect((outcome.candidates[0]!.matched as string[]).includes('modelNo')).toBe(
      true
    )
  })

  test('商品别名可以命中', () => {
    insertFixture(database)
    const outcome = new SearchService(database).search('黄铜板', 10)
    expect(
      outcome.candidates.some(
        (candidate) =>
          candidate.sourceType === 'product' &&
          String(candidate.reason).includes('别名')
      )
    ).toBe(true)
  })

  test('历史报价行可以按客户名检索到', () => {
    insertFixture(database)
    const outcome = new SearchService(database).search('华南机电', 20)
    expect(
      outcome.candidates.some(
        (candidate) => candidate.sourceType === 'quote_line'
      )
    ).toBe(true)
  })

  test('索引为空时明确提示，而不是假装没有结果', () => {
    const outcome = new SearchService(database).search('铝板', 10)
    expect(outcome.candidates).toHaveLength(0)
    expect(outcome.warnings.join('')).toContain('索引尚未建立')
  })

  test('无命中时返回明确的空状态', () => {
    insertFixture(database)
    const outcome = new SearchService(database).search('完全不存在的物料xyz', 10)
    expect(outcome.candidates).toHaveLength(0)
    expect(outcome.warnings.join('')).toContain('未找到')
  })
})
