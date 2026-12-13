/**
 * FTS5 索引维护：商品、历史报价行与消息写入 search_document。
 *
 * 这是数据库层模块，只做 SQL 与文本拼装；业务判断留在 services。
 */

import type { DbRow, QuoteDatabase } from './database'
import { expandForIndex, extractNumbers } from './searchText'

export function searchDocumentCount(db: QuoteDatabase): number {
  const row = db.selectOne('SELECT COUNT(*) AS total FROM search_document')
  return (row?.total as number | undefined) ?? 0
}

export function deleteSearchDocument(
  db: QuoteDatabase,
  sourceType: string,
  sourceId: number
): void {
  db.execute(
    'DELETE FROM search_document WHERE source_type = ? AND source_id = ?',
    [sourceType, `${sourceId}`]
  )
}

function replaceDocument(
  db: QuoteDatabase,
  input: {
    sourceType: string
    sourceId: number
    title: string
    modelNo: string
    aliases: string
    body: string
  }
): void {
  deleteSearchDocument(db, input.sourceType, input.sourceId)
  const raw = [input.title, input.modelNo, input.aliases, input.body]
    .filter((text) => text.trim().length > 0)
    .join(' ')
  db.execute(
    'INSERT INTO search_document (source_type, source_id, title, model_no, aliases, body, normalized_numbers) VALUES (?, ?, ?, ?, ?, ?, ?)',
    [
      input.sourceType,
      `${input.sourceId}`,
      input.title,
      input.modelNo,
      input.aliases,
      expandForIndex(raw),
      extractNumbers(raw)
    ]
  )
}

// ---- 商品 ----

export function upsertProductDocument(
  db: QuoteDatabase,
  productId: number
): void {
  const product = db.selectOne('SELECT * FROM product WHERE id = ?', [
    productId
  ])
  if (product === null) {
    deleteSearchDocument(db, 'product', productId)
    return
  }

  const family =
    product.family_id == null
      ? null
      : db.selectOne('SELECT name FROM product_family WHERE id = ?', [
          product.family_id
        ])
  const aliases = db
    .select('SELECT alias FROM product_alias WHERE product_id = ? ORDER BY id', [
      productId
    ])
    .map((row) => row.alias)
    .filter((alias): alias is string => typeof alias === 'string')
    .join(' ')
  const attributes = db
    .select(
      'SELECT attribute_code, text_value, enum_value, number_text, unit_code ' +
        'FROM product_attribute WHERE product_id = ? ORDER BY attribute_code',
      [productId]
    )
    .map((row) => {
      const value = row.text_value ?? row.enum_value ?? row.number_text
      return [row.attribute_code, value, row.unit_code]
        .filter((item) => item != null && String(item).length > 0)
        .join(' ')
    })
    .filter((text) => text.length > 0)
    .join(' ')

  const body = [
    family?.name,
    product.brand,
    product.origin,
    product.standard,
    attributes,
    aliases
  ]
    .filter((item) => item != null && String(item).trim().length > 0)
    .join(' ')

  replaceDocument(db, {
    sourceType: 'product',
    sourceId: productId,
    title: (product.name as string | null) ?? '',
    modelNo: (product.model_no as string | null) ?? '',
    aliases,
    body
  })
}

// ---- 历史报价行 ----

export function upsertQuoteLineDocument(
  db: QuoteDatabase,
  quoteLineId: number
): void {
  const line = db.selectOne(
    'SELECT ql.*, q.quote_no, q.quote_date, q.customer_id, ' +
      'p.name AS product_name, p.model_no AS product_model ' +
      'FROM quote_line ql ' +
      'LEFT JOIN quote q ON q.id = ql.quote_id ' +
      'LEFT JOIN product p ON p.id = ql.product_id ' +
      'WHERE ql.id = ?',
    [quoteLineId]
  )
  if (line === null) {
    deleteSearchDocument(db, 'quote_line', quoteLineId)
    return
  }

  const customer =
    line.customer_id == null
      ? null
      : db.selectOne('SELECT name FROM customer WHERE id = ?', [
          line.customer_id
        ])

  const productName = line.product_name as string | null
  const rawText = line.raw_product_text as string | null
  const title =
    productName != null && productName.trim().length > 0
      ? productName
      : rawText != null && rawText.trim().length > 0
        ? rawText
        : `历史报价 #${quoteLineId}`

  const body = [
    line.raw_product_text,
    line.parameter_text,
    line.note,
    line.quote_no,
    line.quote_date,
    customer?.name,
    line.qty_text,
    line.qty_unit_code,
    line.unit_price_minor,
    line.amount_minor,
    line.currency
  ]
    .filter((item) => item != null && String(item).trim().length > 0)
    .join(' ')

  replaceDocument(db, {
    sourceType: 'quote_line',
    sourceId: quoteLineId,
    title,
    modelNo: (line.product_model as string | null) ?? '',
    aliases: '',
    body
  })
}

// ---- 消息 ----

export function upsertMessageDocument(
  db: QuoteDatabase,
  messageId: number
): void {
  const message = db.selectOne('SELECT * FROM message WHERE id = ?', [
    messageId
  ])
  if (message === null) {
    deleteSearchDocument(db, 'message', messageId)
    return
  }
  replaceDocument(db, {
    sourceType: 'message',
    sourceId: messageId,
    title: `消息 #${messageId}`,
    modelNo: '',
    aliases: '',
    body: [
      message.body,
      message.sender,
      message.source,
      message.sent_at
    ]
      .filter((item) => item != null && String(item).trim().length > 0)
      .join(' ')
  })
}

/** 清空并重建全部检索文档，返回重建后的文档数。 */
export function rebuildSearchIndex(db: QuoteDatabase): number {
  return db.transaction(() => {
    db.execute('DELETE FROM search_document')
    const rows: DbRow[] = db.select('SELECT id FROM product ORDER BY id')
    for (const row of rows) upsertProductDocument(db, row.id as number)
    for (const row of db.select('SELECT id FROM quote_line ORDER BY id')) {
      upsertQuoteLineDocument(db, row.id as number)
    }
    for (const row of db.select('SELECT id FROM message ORDER BY id')) {
      upsertMessageDocument(db, row.id as number)
    }
    return searchDocumentCount(db)
  })
}
