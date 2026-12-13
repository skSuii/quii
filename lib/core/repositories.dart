/// SQLite 仓储层：只放 SQL，不放业务判断。
library;

import 'database.dart';
import 'errors.dart';

DbRow? _one(QuoteDatabase db, String sql, [List<Object?> params = const []]) =>
    db.selectOne(sql, params);

List<DbRow> _all(QuoteDatabase db, String sql, [List<Object?> params = const []]) =>
    db.select(sql, params);

// ---- 用户 ----

int countUsers(QuoteDatabase db) {
  final row = _one(db, 'SELECT COUNT(*) AS total FROM app_user');
  return (row?['total'] as int?) ?? 0;
}

DbRow? findUserByUsername(QuoteDatabase db, String username) =>
    _one(db, 'SELECT * FROM app_user WHERE username = ?', <Object?>[username]);

DbRow? findUserById(QuoteDatabase db, int userId) =>
    _one(db, 'SELECT * FROM app_user WHERE id = ?', <Object?>[userId]);

DbRow? firstActiveAdmin(QuoteDatabase db) => _one(
      db,
      "SELECT * FROM app_user WHERE status = 'active' AND role IN ('admin','owner') "
      "ORDER BY CASE role WHEN 'owner' THEN 0 ELSE 1 END, id LIMIT 1",
    );

int insertUser(
  QuoteDatabase db, {
  required String username,
  required String displayName,
  required String passwordHash,
  required String role,
  required String now,
}) {
  db.execute(
    "INSERT INTO app_user (username, display_name, password_hash, role, status, "
    "failed_login, created_at, updated_at) VALUES (?, ?, ?, ?, 'active', 0, ?, ?)",
    <Object?>[username, displayName, passwordHash, role, now, now],
  );
  return db.lastInsertRowId;
}

(int, String?) loginState(QuoteDatabase db, int userId) {
  final row = _one(
    db,
    'SELECT failed_login, locked_until FROM app_user WHERE id = ?',
    <Object?>[userId],
  );
  if (row == null) return (0, null);
  return (row['failed_login']! as int, row['locked_until'] as String?);
}

void recordFailedLogin(
  QuoteDatabase db,
  int userId,
  int failed,
  String? lockedUntil,
) {
  db.execute(
    'UPDATE app_user SET failed_login = ?, locked_until = ? WHERE id = ?',
    <Object?>[failed, lockedUntil, userId],
  );
}

void resetFailedLogin(QuoteDatabase db, int userId) {
  db.execute(
    'UPDATE app_user SET failed_login = 0, locked_until = NULL WHERE id = ?',
    <Object?>[userId],
  );
}

// ---- 客户 ----

bool customerExists(QuoteDatabase db, int customerId) {
  final row = _one(
    db,
    'SELECT EXISTS(SELECT 1 FROM customer WHERE id = ?) AS found',
    <Object?>[customerId],
  );
  return (row?['found'] as int? ?? 0) != 0;
}

List<DbRow> listCustomers(QuoteDatabase db, int limit) =>
    _all(db, 'SELECT * FROM customer ORDER BY id DESC LIMIT ?', <Object?>[limit]);

int createCustomer(
  QuoteDatabase db, {
  required String name,
  required String? region,
  required String sourceTag,
  required String now,
}) {
  db.execute(
    "INSERT INTO customer (name, region, status, source_tag, created_at, updated_at) "
    "VALUES (?, ?, 'active', ?, ?, ?)",
    <Object?>[name, region, sourceTag, now, now],
  );
  return db.lastInsertRowId;
}

// ---- 询价 ----

const String _inquiryColumns =
    'id, customer_id, source_channel, started_at, status, content_version, source_tag, '
    'raw_request, created_at, updated_at';

int createInquiry(
  QuoteDatabase db, {
  required int? customerId,
  required String sourceChannel,
  required int? ownerId,
  required String? rawRequest,
  required String sourceTag,
  required String now,
}) {
  db.execute(
    "INSERT INTO inquiry (customer_id, source_channel, started_at, owner_id, status, "
    "raw_request, content_version, source_tag, created_at, updated_at) "
    "VALUES (?, ?, ?, ?, 'DRAFT', ?, 1, ?, ?, ?)",
    <Object?>[
      customerId,
      sourceChannel,
      now,
      ownerId,
      rawRequest,
      sourceTag,
      now,
      now,
    ],
  );
  return db.lastInsertRowId;
}

List<DbRow> listInquiries(QuoteDatabase db, int limit) => _all(
      db,
      'SELECT $_inquiryColumns FROM inquiry ORDER BY id DESC LIMIT ?',
      <Object?>[limit],
    );

DbRow? getInquiry(QuoteDatabase db, int inquiryId) => _one(
      db,
      'SELECT $_inquiryColumns FROM inquiry WHERE id = ?',
      <Object?>[inquiryId],
    );

// ---- 商品 ----

DbRow? getProduct(QuoteDatabase db, int productId) =>
    _one(db, 'SELECT * FROM product WHERE id = ?', <Object?>[productId]);

List<DbRow> searchProductsExact(QuoteDatabase db, String keyword, int limit) {
  final pattern = '%$keyword%';
  return _all(
    db,
    "SELECT * FROM product WHERE status = 'active' AND "
    '(name LIKE ? OR model_no LIKE ? OR erp_code LIKE ?) ORDER BY id LIMIT ?',
    <Object?>[pattern, pattern, pattern, limit],
  );
}

List<DbRow> searchProductsByAlias(
  QuoteDatabase db,
  String keyword,
  int limit,
) {
  final pattern = '%$keyword%';
  return _all(
    db,
    "SELECT p.*, pa.alias AS matched_alias FROM product p "
    'JOIN product_alias pa ON pa.product_id = p.id '
    "WHERE p.status = 'active' AND pa.alias LIKE ? ORDER BY p.id LIMIT ?",
    <Object?>[pattern, limit],
  );
}

List<DbRow> searchQuoteLinesExact(
  QuoteDatabase db,
  String keyword,
  int limit,
) {
  final pattern = '%$keyword%';
  return _all(
    db,
    'SELECT ql.*, q.quote_no, q.quote_date FROM quote_line ql '
    'JOIN quote q ON q.id = ql.quote_id '
    'WHERE ql.raw_product_text LIKE ? OR ql.parameter_text LIKE ? '
    'OR ql.note LIKE ? ORDER BY q.quote_date DESC, ql.id DESC LIMIT ?',
    <Object?>[pattern, pattern, pattern, limit],
  );
}

/// FTS 命中：source_type / source_id / bm25 排序值（越小越相关）。
List<DbRow> searchDocuments(
  QuoteDatabase db,
  String ftsQuery,
  int limit,
) =>
    _all(
      db,
      'SELECT source_type, source_id, bm25(search_document) AS rank '
      'FROM search_document WHERE search_document MATCH ? '
      'ORDER BY rank LIMIT ?',
      <Object?>[ftsQuery, limit],
    );

// ---- 审计 ----

int appendAudit(
  QuoteDatabase db, {
  required int? userId,
  required String action,
  required String objectType,
  required int? objectId,
  required String? beforeJson,
  required String? afterJson,
  required String result,
  required String? traceId,
  required String now,
}) {
  db.execute(
    'INSERT INTO audit_log (user_id, action, object_type, object_id, before_json, '
    'after_json, result, trace_id, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
    <Object?>[
      userId,
      action,
      objectType,
      objectId,
      beforeJson,
      afterJson,
      result,
      traceId,
      now,
    ],
  );
  return db.lastInsertRowId;
}

(List<DbRow>, int) listAudit(
  QuoteDatabase db, {
  int? userId,
  String? action,
  String? objectType,
  String? result,
  String? start,
  String? end,
  int limit = 20,
  int offset = 0,
}) {
  final clauses = <String>[];
  final params = <Object?>[];
  if (userId != null) {
    clauses.add('user_id = ?');
    params.add(userId);
  }
  if (action != null && action.isNotEmpty) {
    clauses.add('action = ?');
    params.add(action);
  }
  if (objectType != null && objectType.isNotEmpty) {
    clauses.add('object_type = ?');
    params.add(objectType);
  }
  if (result != null && result.isNotEmpty) {
    clauses.add('result = ?');
    params.add(result);
  }
  if (start != null && start.isNotEmpty) {
    clauses.add('created_at >= ?');
    params.add(start);
  }
  if (end != null && end.isNotEmpty) {
    clauses.add('created_at <= ?');
    params.add(end);
  }
  final where = clauses.isEmpty ? '' : ' WHERE ${clauses.join(' AND ')}';

  final totalRow = _one(db, 'SELECT COUNT(*) AS total FROM audit_log$where', params);
  final total = (totalRow?['total'] as int?) ?? 0;
  final rows = _all(
    db,
    'SELECT id, user_id, action, object_type, object_id, result, trace_id, created_at '
    'FROM audit_log$where ORDER BY id DESC LIMIT ? OFFSET ?',
    <Object?>[...params, limit, offset],
  );
  return (rows, total);
}

// ---- 任务队列 ----

int enqueueTask(
  QuoteDatabase db, {
  required String traceId,
  required String kind,
  required int? inquiryId,
  required String? queryPlanJson,
  required String now,
}) {
  db.execute(
    "INSERT INTO task_run (inquiry_id, trace_id, kind, state, query_plan_json, attempts, "
    "created_at) VALUES (?, ?, ?, 'queued', ?, 0, ?)",
    <Object?>[inquiryId, traceId, kind, queryPlanJson, now],
  );
  return db.lastInsertRowId;
}

DbRow? getTaskRun(QuoteDatabase db, int taskId) =>
    _one(db, 'SELECT * FROM task_run WHERE id = ?', <Object?>[taskId]);

DbRow? claimTask(
  QuoteDatabase db, {
  required String workerId,
  required String now,
  required int maxAttempts,
}) {
  final row = _one(
    db,
    "SELECT * FROM task_run WHERE state = 'queued' AND attempts < ? "
    'AND (next_retry_at IS NULL OR next_retry_at <= ?) ORDER BY id LIMIT 1',
    <Object?>[maxAttempts, now],
  );
  if (row == null) return null;
  db.execute(
    "UPDATE task_run SET state = 'running', attempts = attempts + 1, worker_id = ?, "
    'heartbeat_at = ?, error_code = NULL, error_message = NULL WHERE id = ?',
    <Object?>[workerId, now, row['id']],
  );
  final claimed = Map<String, Object?>.from(row);
  claimed['state'] = 'running';
  claimed['attempts'] = (row['attempts']! as int) + 1;
  claimed['worker_id'] = workerId;
  claimed['heartbeat_at'] = now;
  return claimed;
}

void heartbeatTask(QuoteDatabase db, int taskId, String now) {
  db.execute(
    "UPDATE task_run SET heartbeat_at = ? WHERE id = ? AND state = 'running'",
    <Object?>[now, taskId],
  );
}

void finishTask(
  QuoteDatabase db,
  int taskId,
  String payload,
  String now,
  int elapsedMs,
) {
  db.execute(
    "UPDATE task_run SET state = 'succeeded', candidate_json = ?, error_code = NULL, "
    'error_message = NULL, elapsed_ms = ?, finished_at = ?, next_retry_at = NULL '
    'WHERE id = ?',
    <Object?>[payload, elapsedMs, now, taskId],
  );
}

void failTask(
  QuoteDatabase db,
  int taskId, {
  required String errorCode,
  required String errorMessage,
  required String? retryAt,
  required String now,
}) {
  final state = retryAt == null ? 'failed' : 'queued';
  db.execute(
    'UPDATE task_run SET state = ?, error_code = ?, error_message = ?, '
    'next_retry_at = ?, finished_at = ? WHERE id = ?',
    <Object?>[
      state,
      errorCode,
      errorMessage,
      retryAt,
      retryAt == null ? now : null,
      taskId,
    ],
  );
}

int recoverStaleTasks(QuoteDatabase db, String cutoff) {
  db.execute(
    "UPDATE task_run SET state = 'queued', worker_id = NULL, heartbeat_at = NULL, "
    "next_retry_at = NULL WHERE state = 'running' AND heartbeat_at IS NOT NULL "
    'AND heartbeat_at < ?',
    <Object?>[cutoff],
  );
  return db.updatedRows;
}

Map<String, Object?> taskToCamel(DbRow task) => <String, Object?>{
      'id': task['id'],
      'traceId': task['trace_id'],
      'kind': task['kind'],
      'state': task['state'],
      'inquiryId': task['inquiry_id'],
      'attempts': task['attempts'] ?? 0,
      'errorCode': task['error_code'],
      'candidateJson': task['candidate_json'],
      'createdAt': task['created_at'],
    };

AppError ensureSqlError(Object error) =>
    AppError.internal('数据库操作失败').withCause('$error');
