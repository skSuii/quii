/// 业务服务层：事务编排、审计、权限与输入校验。
library;

import 'dart:convert';

import 'config.dart';
import 'database.dart';
import 'errors.dart';
import 'fts_index.dart';
import 'repositories.dart' as repo;
import 'search_text.dart';
import 'security.dart';
import 'timeutil.dart';

const Set<String> sourceChannels = <String>{
  'manual',
  'chat_export',
  'image',
  'email',
  'android',
};
const Set<String> sourceTags = <String>{
  'open',
  'synthetic',
  'enterprise_authorized',
};
const int maxRawRequestChars = 10000;

const String inquiryRead = 'inquiry.read';
const String inquiryWrite = 'inquiry.write';
const String quoteRead = 'quote.read';
const String quoteDraft = 'quote.draft';
const String quoteConfirm = 'quote.confirm';
const String quoteExport = 'quote.export';
const String searchRead = 'search.read';
const String feedbackWrite = 'feedback.write';
const String adminImport = 'admin.import';
const String adminAudit = 'admin.audit';

class RequestContext {
  RequestContext({
    required this.userId,
    required this.username,
    required this.role,
    required this.traceId,
    this.dataScope = const <String>[],
  });

  final int? userId;
  final String username;
  final String role;
  final String traceId;
  final List<String> dataScope;

  bool can(String permission) {
    if (role == 'owner') return true;
    if (role == 'admin') {
      return permission != 'audit.export' && permission != 'backup.delete';
    }
    if (role == 'reviewer') {
      return const <String>{
        inquiryRead,
        quoteRead,
        quoteConfirm,
        quoteExport,
        searchRead,
      }.contains(permission);
    }
    if (role == 'quoter') {
      return const <String>{
        inquiryRead,
        inquiryWrite,
        quoteRead,
        quoteDraft,
        searchRead,
        feedbackWrite,
      }.contains(permission);
    }
    if (role == 'purchaser' || role == 'warehouse') {
      return const <String>{inquiryRead, quoteRead, searchRead}
          .contains(permission);
    }
    return false;
  }

  bool seesSourceTag(String tag) {
    if (tag == 'open' || tag == 'synthetic') return true;
    if (tag == 'enterprise_authorized') {
      return dataScope.contains('enterprise_authorized');
    }
    return false;
  }
}

void requirePermission(RequestContext context, String permission) {
  if (!context.can(permission)) {
    throw AppError.permissionDenied(
      '当前角色 ${context.role} 无权限执行 $permission',
    );
  }
}

void requireDataScope(RequestContext context, String sourceTag) {
  if (!context.seesSourceTag(sourceTag)) {
    throw AppError.permissionDenied('数据分级超出当前用户的数据范围');
  }
}

String normalizeSourceTag(String? raw) {
  final tag = (raw ?? 'open').trim().toLowerCase();
  if (!sourceTags.contains(tag)) {
    throw AppError.validation(
      <String>['sourceTag'],
      '数据分级必须是 open/synthetic/enterprise_authorized',
    );
  }
  return tag;
}

String normalizeSourceChannel(String raw) {
  var channel = raw.trim().toLowerCase();
  if (channel == 'api') channel = 'manual'; // 桌面端「API」选项复用 manual 渠道
  if (!sourceChannels.contains(channel)) {
    throw AppError.validation(
      <String>['sourceChannel'],
      '来源渠道必须是 manual/chat_export/image/email/android',
    );
  }
  return channel;
}

// ---- 审计 ----

class AuditContext {
  AuditContext(this.userId, this.traceId);

  final int? userId;
  final String traceId;
}

class AuditService {
  AuditService(this.database);

  final QuoteDatabase database;

  int append({
    required AuditContext context,
    required String action,
    required String objectType,
    required int? objectId,
    required String? beforeJson,
    required String? afterJson,
    required String result,
    required String now,
  }) {
    return repo.appendAudit(
      database,
      userId: context.userId,
      action: action,
      objectType: objectType,
      objectId: objectId,
      beforeJson: beforeJson,
      afterJson: afterJson,
      result: result,
      traceId: context.traceId,
      now: now,
    );
  }

  void record({
    required AuditContext context,
    required String action,
    required String objectType,
    required int? objectId,
    required String? beforeJson,
    required String? afterJson,
    required String result,
  }) {
    database.transaction(() {
      append(
        context: context,
        action: action,
        objectType: objectType,
        objectId: objectId,
        beforeJson: beforeJson,
        afterJson: afterJson,
        result: result,
        now: nowIso8601(),
      );
    });
  }

  (List<DbRow>, int) list({
    int? userId,
    String? action,
    String? objectType,
    String? result,
    String? start,
    String? end,
    int limit = 20,
    int offset = 0,
  }) {
    return database.read(
      () => repo.listAudit(
        database,
        userId: userId,
        action: action,
        objectType: objectType,
        result: result,
        start: start,
        end: end,
        limit: limit,
        offset: offset,
      ),
    );
  }
}

// ---- 认证 ----

class AuthService {
  AuthService(this.database, this.tokens, this.config, {this.adminPassword});

  final QuoteDatabase database;
  final TokenService tokens;
  final Config config;
  final String? adminPassword;
  late final AuditService audit = AuditService(database);

  Future<void> ensureBootstrapAdmin() async {
    if (database.read(() => repo.countUsers(database)) > 0) return;
    final password = (adminPassword == null || adminPassword!.isEmpty)
        ? 'admin123'
        : adminPassword!;
    final passwordHash = await hashPassword(
      password,
      memoryKib: config.security.argon2MemKib,
      timeCost: config.security.argon2Ops,
    );
    final now = nowIso8601();
    database.transaction(() {
      if (repo.countUsers(database) > 0) return;
      repo.insertUser(
        database,
        username: 'admin',
        displayName: '系统管理员',
        passwordHash: passwordHash,
        role: 'admin',
        now: now,
      );
    });
  }

  Future<(String, DbRow)> login(
    String username,
    String password,
    AuditContext auditContext,
  ) async {
    final user = database.read(
      () => repo.findUserByUsername(database, username),
    );
    final state = user == null
        ? (0, null)
        : database.read(() => repo.loginState(database, user['id']! as int));

    if (user == null) {
      audit.record(
        context: auditContext,
        action: 'auth.login',
        objectType: 'app_user',
        objectId: null,
        beforeJson: null,
        afterJson: null,
        result: 'denied',
      );
      throw AppError.unauthenticated('用户名或密码错误');
    }

    final userId = user['id']! as int;
    final actor = AuditContext(userId, auditContext.traceId);
    final (failed, lockedUntil) = state;
    final now = nowIso8601();
    if (lockedUntil != null && lockedUntil.compareTo(now) > 0) {
      audit.record(
        context: actor,
        action: 'auth.login',
        objectType: 'app_user',
        objectId: userId,
        beforeJson: null,
        afterJson: null,
        result: 'denied',
      );
      throw AppError(ErrorCode.rateLimited, '登录失败次数过多，账号已临时锁定');
    }

    if (user['status'] != 'active') {
      audit.record(
        context: actor,
        action: 'auth.login',
        objectType: 'app_user',
        objectId: userId,
        beforeJson: null,
        afterJson: null,
        result: 'denied',
      );
      throw AppError.unauthenticated('用户名或密码错误');
    }

    if (!await verifyPassword(password, user['password_hash']! as String)) {
      final attempts = failed + 1;
      final locked = attempts >= config.security.maxLoginAttempts
          ? iso8601AfterSeconds(config.security.lockMinutes * 60)
          : null;
      database.transaction(() {
        repo.recordFailedLogin(database, userId, locked == null ? attempts : 0, locked);
        audit.append(
          context: actor,
          action: 'auth.login',
          objectType: 'app_user',
          objectId: userId,
          beforeJson: null,
          afterJson: null,
          result: 'failure',
          now: now,
        );
      });
      throw AppError.unauthenticated('用户名或密码错误');
    }

    database.transaction(() {
      repo.resetFailedLogin(database, userId);
      audit.append(
        context: actor,
        action: 'auth.login',
        objectType: 'app_user',
        objectId: userId,
        beforeJson: null,
        afterJson: null,
        result: 'success',
        now: now,
      );
    });
    final token = tokens.issue(userId, user['username']! as String, user['role']! as String);
    return (token, user);
  }

  DbRow? userFromClaims(Claims claims) {
    final user = database.read(() => repo.findUserById(database, claims.sub));
    if (user != null && user['status'] == 'active') return user;
    return null;
  }
}

// ---- 询价 ----

Map<String, Object?> inquirySummary(DbRow row) => <String, Object?>{
      'id': row['id'],
      'customerId': row['customer_id'],
      'sourceChannel': row['source_channel'],
      'status': row['status'],
      'startedAt': row['started_at'],
      'contentVersion': row['content_version'],
      'sourceTag': row['source_tag'],
    };

Map<String, Object?> inquiryDetail(DbRow row) => <String, Object?>{
      ...inquirySummary(row),
      'rawRequest': row['raw_request'],
      'createdAt': row['created_at'],
      'updatedAt': row['updated_at'],
    };

class InquiryService {
  InquiryService(this.database);

  final QuoteDatabase database;
  late final AuditService audit = AuditService(database);

  int create({
    required int? customerId,
    required String sourceChannel,
    required int? ownerId,
    required String? rawRequest,
    required String sourceTag,
    required AuditContext auditContext,
    required String now,
  }) {
    final channel = normalizeSourceChannel(sourceChannel);
    final tag = normalizeSourceTag(sourceTag);

    final text = (rawRequest ?? '').trim();
    final requestText = text.isEmpty ? null : text;
    if (requestText != null && requestText.length > maxRawRequestChars) {
      throw AppError.validation(<String>['rawRequest'], '原始需求文本过长');
    }

    return database.transaction(() {
      if (customerId != null && !repo.customerExists(database, customerId)) {
        throw AppError.validation(<String>['customerId'], '客户不存在');
      }
      final inquiryId = repo.createInquiry(
        database,
        customerId: customerId,
        sourceChannel: channel,
        ownerId: ownerId,
        rawRequest: requestText,
        sourceTag: tag,
        now: now,
      );
      audit.append(
        context: auditContext,
        action: 'inquiry.create',
        objectType: 'inquiry',
        objectId: inquiryId,
        beforeJson: null,
        afterJson: requestText ?? '',
        result: 'success',
        now: now,
      );
      return inquiryId;
    });
  }

  List<DbRow> list(int limit) =>
      database.read(() => repo.listInquiries(database, limit));

  DbRow? get(int inquiryId) =>
      database.read(() => repo.getInquiry(database, inquiryId));
}

class CustomerService {
  CustomerService(this.database);

  final QuoteDatabase database;

  List<Map<String, Object?>> list(int limit) {
    final rows = database.read(() => repo.listCustomers(database, limit));
    return rows
        .map(
          (row) => <String, Object?>{
            'id': row['id'],
            'customerCode': row['customer_code'],
            'name': row['name'],
            'region': row['region'],
            'sourceTag': row['source_tag'],
            'status': row['status'],
          },
        )
        .toList(growable: false);
  }

  Map<String, Object?> create(String name, String? region, String? sourceTag) {
    final tag = normalizeSourceTag(sourceTag);
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw AppError.validation(<String>['name'], '客户名称不能为空');
    }
    final now = nowIso8601();
    final customerId = database.transaction(
      () => repo.createCustomer(
        database,
        name: trimmed,
        region: region,
        sourceTag: tag,
        now: now,
      ),
    );
    return <String, Object?>{
      'id': customerId,
      'customerCode': null,
      'name': trimmed,
      'region': region,
      'sourceTag': tag,
      'status': 'active',
    };
  }
}

// ---- 检索 ----

/// 检索结果：候选列表 + 页面级提示（索引未建立、无命中）。
class SearchOutcome {
  const SearchOutcome({required this.candidates, required this.warnings});

  final List<Map<String, Object?>> candidates;
  final List<String> warnings;
}

/// 两路召回：精确匹配（商品名 / 型号 / ERP / 别名 / 历史报价行）+ FTS。
///
/// 同一商品被多路命中时合并为一个候选，分数取最高值，理由累加。
class SearchService {
  SearchService(this.database);

  final QuoteDatabase database;

  SearchOutcome search(String keyword, int limit) {
    final trimmed = keyword.trim();
    _validateKeyword(trimmed);

    final safeLimit = limit.clamp(1, 100);
    final documentCount = database.read(() => searchDocumentCount(database));
    if (documentCount == 0) {
      return const SearchOutcome(
        candidates: <Map<String, Object?>>[],
        warnings: <String>['检索索引尚未建立：先导入商品与历史报价，或重建检索索引'],
      );
    }

    final ftsQuery = buildFtsQuery(trimmed);
    final candidates = <String, _Candidate>{};

    _Candidate candidate(String type, int id) => candidates.putIfAbsent(
          '$type:$id',
          () => _Candidate(type, id),
        );

    database.read(() {
      final needle = trimmed.toLowerCase();

      for (final row in repo.searchProductsExact(database, trimmed, safeLimit)) {
        final id = row['id']! as int;
        final entry = candidate('product', id);
        final model = (row['model_no'] as String? ?? '').toLowerCase();
        final erp = (row['erp_code'] as String? ?? '').toLowerCase();
        final name = (row['name'] as String? ?? '').toLowerCase();
        if (model.isNotEmpty && model.contains(needle)) {
          entry.bump(1.0, 'modelNo', '型号匹配');
        }
        if (erp.isNotEmpty && erp.contains(needle)) {
          entry.bump(0.98, 'erpCode', 'ERP 编码匹配');
        }
        if (name.contains(needle)) {
          entry.bump(0.8, 'name', '商品名称包含关键词');
        }
        if (entry.matched.isEmpty) {
          entry.bump(0.7, 'product', '商品字段命中');
        }
      }

      for (final row
          in repo.searchProductsByAlias(database, trimmed, safeLimit)) {
        final id = row['id']! as int;
        candidate('product', id).bump(
          0.92,
          'alias',
          '商品别名匹配：${row['matched_alias']}',
        );
      }

      for (final row in repo.searchQuoteLinesExact(database, trimmed, safeLimit)) {
        final id = row['id']! as int;
        candidate('quote_line', id).bump(
          0.72,
          'rawProductText',
          '历史报价明细命中',
        );
      }

      if (ftsQuery.isNotEmpty) {
        final hits = repo.searchDocuments(database, ftsQuery, safeLimit * 3);
        for (var index = 0; index < hits.length; index++) {
          final hit = hits[index];
          final type = hit['source_type'] as String? ?? '';
          final id = int.tryParse('${hit['source_id']}');
          if (id == null) continue;
          final bonus = (0.02 * (hits.length - index)).clamp(0.0, 0.12);
          switch (type) {
            case 'product':
              candidate('product', id).bump(
                (0.62 + bonus).clamp(0.0, 0.8),
                'fullText',
                '商品全文索引命中',
              );
            case 'quote_line':
              candidate('quote_line', id).bump(
                (0.55 + bonus).clamp(0.0, 0.7),
                'fullText',
                '历史报价全文索引命中',
              );
            case 'message':
              candidate('message', id).bump(
                (0.45 + bonus).clamp(0.0, 0.6),
                'fullText',
                '消息全文索引命中',
              );
          }
        }
      }
      return null;
    });

    final sorted = candidates.values.toList()
      ..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        final byType = a.sourceType.compareTo(b.sourceType);
        return byType != 0 ? byType : a.sourceId.compareTo(b.sourceId);
      });

    final results = sorted
        .take(safeLimit)
        .map((entry) => entry.toJson())
        .toList(growable: false);
    return SearchOutcome(
      candidates: results,
      warnings: results.isEmpty
          ? const <String>['未找到匹配的商品或历史报价']
          : const <String>[],
    );
  }

  void _validateKeyword(String keyword) {
    if (keyword.isEmpty || keyword.length > 64) {
      throw AppError.validation(<String>['keyword'], '检索关键词长度必须在 1~64');
    }
    for (final rune in keyword.runes) {
      final illegal = rune < 0x20 || rune == 0x25 /* % */ || rune == 0x27 /* ' */;
      if (illegal) {
        throw AppError.validation(<String>['keyword'], '检索关键词包含非法字符');
      }
    }
  }
}

class _Candidate {
  _Candidate(this.sourceType, this.sourceId);

  final String sourceType;
  final int sourceId;
  double score = 0;
  final Set<String> matched = <String>{};
  final Set<String> reasons = <String>{};

  void bump(double value, String field, String reason) {
    if (value > score) score = value;
    if (field.isNotEmpty) matched.add(field);
    reasons.add(reason);
  }

  Map<String, Object?> toJson() {
    final warnings = <String>{};
    if (sourceType == 'product' && matched.contains('fullText')) {
      warnings.add('未校验库存与价格');
    }
    if (sourceType == 'quote_line') warnings.add('历史报价，仅供价格参考');
    if (sourceType == 'message') warnings.add('消息文本命中，尚未关联需求卡');
    warnings.add('尚未生成证据链，结果仅供文字参考');

    return <String, Object?>{
      'sourceType': sourceType,
      'sourceId': sourceId,
      'score': double.parse(score.toStringAsFixed(3)),
      'matched': matched.toList(growable: false),
      'different': <String>[],
      'unknown': <String>[],
      'reason': reasons.join('；'),
      'evidenceIds': <int>[],
      'warnings': warnings.toList(growable: false),
    };
  }
}

Map<String, Object?> productDetail(DbRow row) => <String, Object?>{
      'id': row['id'],
      'familyId': row['family_id'],
      'erpCode': row['erp_code'],
      'modelNo': row['model_no'],
      'name': row['name'],
      'unitCode': row['unit_code'],
      'sourceTag': row['source_tag'],
    };

Object? parseJsonOrNull(String? value) {
  if (value == null || value.isEmpty) return null;
  try {
    return jsonDecode(value);
  } on FormatException {
    return null;
  }
}

AuditContext systemAuditContext() => AuditContext(null, newTraceId('audit'));
