import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quote/core/database.dart';
import 'package:quote/core/fts_index.dart';
import 'package:quote/core/migrations.dart';
import 'package:quote/core/search_text.dart';
import 'package:quote/core/services.dart';

/// 最小测试夹具：一个商品、一个别名、一个客户、一张历史报价。
void _insertFixture(QuoteDatabase db) {
  const now = '2026-01-01T09:00:00';
  db.execute(
    'INSERT INTO product_family (code, name, attr_template, status, created_at) '
    "VALUES ('F-AL', '铝板', '[]', 'active', ?)",
    <Object?>[now],
  );
  final familyId = db.lastInsertRowId;
  db.execute(
    'INSERT INTO product (family_id, erp_code, model_no, name, unit_code, '
    "status, source_system, source_id, source_tag, created_at, updated_at) "
    "VALUES (?, 'ERP-AL-1', '6061-T6-2.0', '6061 铝板 2.0mm', 'kg', 'active', "
    "'test', 'P-1', 'synthetic', ?, ?)",
    <Object?>[familyId, now, now],
  );
  final productId = db.lastInsertRowId;
  db.execute(
    'INSERT INTO product_alias (product_id, alias, alias_type, reviewed, source) '
    "VALUES (?, '黄铜板', 'colloquial', 1, 'test')",
    <Object?>[productId],
  );
  db.execute(
    'INSERT INTO customer (customer_code, name, status, source_system, '
    "source_id, source_tag, created_at, updated_at) VALUES ('C-1', "
    "'华南机电有限公司', 'active', 'test', 'C-1', 'synthetic', ?, ?)",
    <Object?>[now, now],
  );
  final customerId = db.lastInsertRowId;
  db.execute(
    'INSERT INTO quote (quote_no, customer_id, quote_date, status, '
    "source_system, source_id, source_tag, created_at) VALUES ('Q-1', ?, "
    "'2025-11-10', 'historical', 'test', 'Q-1', 'synthetic', ?)",
    <Object?>[customerId, now],
  );
  final quoteId = db.lastInsertRowId;
  db.execute(
    'INSERT INTO quote_line (quote_id, line_no, product_id, raw_product_text, '
    'qty_text, qty_scaled, qty_scale, qty_unit_code, parameter_text, '
    'unit_price_minor, amount_minor, currency, cost_detail_available) '
    "VALUES (?, 1, ?, '6061铝板 2.0mm', '100 kg', 10000, 2, 'kg', "
    "'2.0mm × 1220', 2350, 235000, 'CNY', 1)",
    <Object?>[quoteId, productId],
  );
  rebuildSearchIndex(db);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuoteDatabase database;

  setUp(() async {
    final sqlContents = <String>[];
    for (final asset in migrationAssets) {
      sqlContents.add(await rootBundle.loadString(asset));
    }
    database = openQuoteDatabase(':memory:');
    migrate(database, buildMigrations(sqlContents));
  });

  tearDown(() => database.close());

  group('检索文本处理', () {
    test('全角转半角并统一小写', () {
      expect(normalizeSearchText('ＡＢＣ　１２３'), 'abc 123');
    });

    test('中文索引文本包含 bigram', () {
      final expanded = expandForIndex('不锈钢法兰');
      expect(expanded, contains('不锈'));
      expect(expanded, contains('锈钢'));
      expect(expanded, contains('法兰'));
    });

    test('查询表达式按 bigram 组合并用 AND 连接', () {
      final query = buildFtsQuery('铝板 2.0mm');
      expect(query, contains('"铝板"'));
      expect(query, contains(' AND '));
      expect(buildFtsQuery('  '), isEmpty);
    });
  });

  group('索引与检索', () {
    test('重复重建索引不产生重复文档', () {
      _insertFixture(database);
      final first =
          database.selectOne('SELECT COUNT(*) AS total FROM search_document')![
              'total'] as int;
      rebuildSearchIndex(database);
      final second =
          database.selectOne('SELECT COUNT(*) AS total FROM search_document')![
              'total'] as int;
      expect(second, first);
      expect(first, greaterThan(0));
    });

    test('中文关键词命中商品并给出理由', () {
      _insertFixture(database);
      final outcome = SearchService(database).search('铝板', 10);
      expect(outcome.warnings, isEmpty);
      final product = outcome.candidates.firstWhere(
        (candidate) => candidate['sourceType'] == 'product',
      );
      expect(product['reason'], isNotEmpty);
      expect(product['warnings'], isNotEmpty);
    });

    test('型号精确匹配排在候选首位', () {
      _insertFixture(database);
      final expectedId = database.selectOne(
        "SELECT id FROM product WHERE model_no = '6061-T6-2.0'",
      )!['id'];
      final outcome = SearchService(database).search('6061-T6-2.0', 10);
      expect(outcome.candidates.first['sourceType'], 'product');
      expect(outcome.candidates.first['sourceId'], expectedId);
      expect(
        (outcome.candidates.first['matched'] as List).contains('modelNo'),
        isTrue,
      );
    });

    test('商品别名可以命中', () {
      _insertFixture(database);
      final outcome = SearchService(database).search('黄铜板', 10);
      expect(
        outcome.candidates.any(
          (candidate) =>
              candidate['sourceType'] == 'product' &&
              (candidate['reason'] as String).contains('别名'),
        ),
        isTrue,
      );
    });

    test('历史报价行可以按客户名检索到', () {
      _insertFixture(database);
      final outcome = SearchService(database).search('华南机电', 20);
      expect(
        outcome.candidates.any(
          (candidate) => candidate['sourceType'] == 'quote_line',
        ),
        isTrue,
      );
    });

    test('索引为空时明确提示，而不是假装没有结果', () {
      final outcome = SearchService(database).search('铝板', 10);
      expect(outcome.candidates, isEmpty);
      expect(outcome.warnings.join(), contains('索引尚未建立'));
    });

    test('无命中时返回明确的空状态', () {
      _insertFixture(database);
      final outcome = SearchService(database).search('完全不存在的物料xyz', 10);
      expect(outcome.candidates, isEmpty);
      expect(outcome.warnings.join(), contains('未找到'));
    });
  });
}
