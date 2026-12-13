/// FTS5 索引维护：商品、历史报价行与消息写入 `search_document`。
///
/// 这是数据库层模块，只做 SQL 与文本拼装；业务判断留在 services。
library;

import 'database.dart';
import 'search_text.dart';

int searchDocumentCount(QuoteDatabase db) {
  final row = db.selectOne(
    'SELECT COUNT(*) AS total FROM search_document',
  );
  return (row?['total'] as int?) ?? 0;
}

void deleteSearchDocument(
  QuoteDatabase db,
  String sourceType,
  int sourceId,
) {
  db.execute(
    'DELETE FROM search_document WHERE source_type = ? AND source_id = ?',
    <Object?>[sourceType, '$sourceId'],
  );
}

void _replaceDocument(
  QuoteDatabase db, {
  required String sourceType,
  required int sourceId,
  required String title,
  required String modelNo,
  required String aliases,
  required String body,
}) {
  deleteSearchDocument(db, sourceType, sourceId);
  final raw = <String>[title, modelNo, aliases, body]
      .where((text) => text.trim().isNotEmpty)
      .join(' ');
  db.execute(
    'INSERT INTO search_document '
    '(source_type, source_id, title, model_no, aliases, body, normalized_numbers) '
    'VALUES (?, ?, ?, ?, ?, ?, ?)',
    <Object?>[
      sourceType,
      '$sourceId',
      title,
      modelNo,
      aliases,
      expandForIndex(raw),
      extractNumbers(raw),
    ],
  );
}

// ---- 商品 ----

void upsertProductDocument(QuoteDatabase db, int productId) {
  final product = db.selectOne(
    'SELECT * FROM product WHERE id = ?',
    <Object?>[productId],
  );
  if (product == null) {
    deleteSearchDocument(db, 'product', productId);
    return;
  }

  final family = product['family_id'] == null
      ? null
      : db.selectOne(
          'SELECT name FROM product_family WHERE id = ?',
          <Object?>[product['family_id']],
        );
  final aliases = db
      .select(
        'SELECT alias FROM product_alias WHERE product_id = ? ORDER BY id',
        <Object?>[productId],
      )
      .map((row) => row['alias'])
      .whereType<String>()
      .join(' ');
  final attributes = db
      .select(
        'SELECT attribute_code, text_value, enum_value, number_text, unit_code '
        'FROM product_attribute WHERE product_id = ? ORDER BY attribute_code',
        <Object?>[productId],
      )
      .map((row) {
        final value = row['text_value'] ?? row['enum_value'] ?? row['number_text'];
        return <Object?>[
          row['attribute_code'],
          value,
          row['unit_code'],
        ].where((item) => item != null && '$item'.isNotEmpty).join(' ');
      })
      .where((text) => text.isNotEmpty)
      .join(' ');

  final body = <Object?>[
    family?['name'],
    product['brand'],
    product['origin'],
    product['standard'],
    attributes,
    aliases,
  ].where((item) => item != null && '$item'.trim().isNotEmpty).join(' ');

  _replaceDocument(
    db,
    sourceType: 'product',
    sourceId: productId,
    title: product['name'] as String? ?? '',
    modelNo: product['model_no'] as String? ?? '',
    aliases: aliases,
    body: body,
  );
}

// ---- 历史报价行 ----

void upsertQuoteLineDocument(QuoteDatabase db, int quoteLineId) {
  final line = db.selectOne(
    'SELECT ql.*, q.quote_no, q.quote_date, q.customer_id, '
    'p.name AS product_name, p.model_no AS product_model '
    'FROM quote_line ql '
    'LEFT JOIN quote q ON q.id = ql.quote_id '
    'LEFT JOIN product p ON p.id = ql.product_id '
    'WHERE ql.id = ?',
    <Object?>[quoteLineId],
  );
  if (line == null) {
    deleteSearchDocument(db, 'quote_line', quoteLineId);
    return;
  }

  final customer = line['customer_id'] == null
      ? null
      : db.selectOne(
          'SELECT name FROM customer WHERE id = ?',
          <Object?>[line['customer_id']],
        );

  final title =
      (line['product_name'] as String?)?.trim().isNotEmpty == true
      ? line['product_name']! as String
      : (line['raw_product_text'] as String?)?.trim().isNotEmpty == true
      ? line['raw_product_text']! as String
      : '历史报价 #$quoteLineId';

  final body = <Object?>[
    line['raw_product_text'],
    line['parameter_text'],
    line['note'],
    line['quote_no'],
    line['quote_date'],
    customer?['name'],
    line['qty_text'],
    line['qty_unit_code'],
    line['unit_price_minor'],
    line['amount_minor'],
    line['currency'],
  ].where((item) => item != null && '$item'.trim().isNotEmpty).join(' ');

  _replaceDocument(
    db,
    sourceType: 'quote_line',
    sourceId: quoteLineId,
    title: title,
    modelNo: line['product_model'] as String? ?? '',
    aliases: '',
    body: body,
  );
}

// ---- 消息 ----

void upsertMessageDocument(QuoteDatabase db, int messageId) {
  final message = db.selectOne(
    'SELECT * FROM message WHERE id = ?',
    <Object?>[messageId],
  );
  if (message == null) {
    deleteSearchDocument(db, 'message', messageId);
    return;
  }
  _replaceDocument(
    db,
    sourceType: 'message',
    sourceId: messageId,
    title: '消息 #$messageId',
    modelNo: '',
    aliases: '',
    body: <Object?>[
      message['body'],
      message['sender'],
      message['source'],
      message['sent_at'],
    ].where((item) => item != null && '$item'.trim().isNotEmpty).join(' '),
  );
}

/// 清空并重建全部检索文档，返回重建后的文档数。
int rebuildSearchIndex(QuoteDatabase db) {
  return db.transaction(() {
    db.execute('DELETE FROM search_document');
    for (final row in db.select('SELECT id FROM product ORDER BY id')) {
      upsertProductDocument(db, row['id']! as int);
    }
    for (final row in db.select('SELECT id FROM quote_line ORDER BY id')) {
      upsertQuoteLineDocument(db, row['id']! as int);
    }
    for (final row in db.select('SELECT id FROM message ORDER BY id')) {
      upsertMessageDocument(db, row['id']! as int);
    }
    return searchDocumentCount(db);
  });
}
