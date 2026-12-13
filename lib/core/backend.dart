/// 应用内后端门面：配置 → 迁移 → 引导管理员 → 任务队列 → 业务接口。
///
/// 所有方法在 Flutter 进程内同步执行（登录因密码哈希为异步），
/// 返回与旧 HTTP 接口一致的 camelCase 数据；失败抛 [AppError]。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'app_paths.dart';
import 'config.dart';
import 'config_loader.dart';
import 'database.dart';
import 'environment.dart';
import 'errors.dart';
import 'fts_index.dart' as fts;
import 'migrations.dart';
import 'repositories.dart' as repo;
import 'security.dart';
import 'services.dart';
import 'task_queue.dart';
import 'timeutil.dart';

const String appVersion = '0.1.0';

class QuoteBackend {
  QuoteBackend._({
    required this.config,
    required this.database,
    required this.tokens,
    required this.auth,
    required this.queue,
    required this.migration,
  });

  final Config config;
  final QuoteDatabase database;
  final TokenService tokens;
  final AuthService auth;
  final TaskQueue queue;
  final MigrationReport migration;

  bool _closed = false;

  static Future<QuoteBackend> open({String? configPath}) async {
    final paths = AppPaths.resolve();
    final config = loadConfig(path: configPath, baseDir: paths.baseDir);
    ensureDirectory(p.dirname(config.databasePath));
    ensureDirectory(config.attachmentsDir);

    final sqlContents = <String>[];
    for (final asset in migrationAssets) {
      sqlContents.add(await rootBundle.loadString(asset));
    }

    final database = openQuoteDatabase(
      config.databasePath,
      busyTimeoutMs: config.database.busyTimeoutMs,
    );
    final migration = migrate(
      database,
      buildMigrations(sqlContents),
      backupDir: config.backupDir,
    );

    final secret = environment['PQ_TOKEN_SECRET'];
    final tokens = TokenService(config.security.tokenTtlMin, secret: secret);
    if (secret == null || secret.isEmpty) {
      tokens.usedDevelopmentSecret = true;
      debugPrint('[WARN] PQ_TOKEN_SECRET 未设置，使用开发密钥；生产环境必须覆盖');
    }

    final auth = AuthService(
      database,
      tokens,
      config,
      adminPassword: environment['PQ_ADMIN_PASSWORD'],
    );
    await auth.ensureBootstrapAdmin();

    final queue = TaskQueue(database, config.worker)..start();

    return QuoteBackend._(
      config: config,
      database: database,
      tokens: tokens,
      auth: auth,
      queue: queue,
      migration: migration,
    );
  }

  void close() {
    if (_closed) return;
    _closed = true;
    queue.stop();
    database.close();
  }

  // ---- 上下文 ----

  RequestContext _context({String? traceId}) {
    final trace = traceId ?? newTraceId('http');
    final user = database.read(() => repo.firstActiveAdmin(database));
    if (user == null) throw AppError.unauthenticated();
    final role = user['role']! as String;
    return RequestContext(
      userId: user['id']! as int,
      username: user['username']! as String,
      role: role,
      traceId: trace,
      dataScope: (role == 'owner' || role == 'admin')
          ? <String>['enterprise_authorized']
          : <String>[],
    );
  }

  // ---- 健康与启动 ----

  Map<String, Object?> bootstrap() {
    final trace = newTraceId('http');
    return <String, Object?>{
      'appVersion': appVersion,
      'schemaVersion': database.currentSchemaVersion(),
      'databasePath': config.databasePath,
      'loadedFromDefault': config.loadedFromDefault,
      'migrationsApplied': migration.applied.length,
      'traceId': trace,
    };
  }

  Map<String, Object?> health() {
    final trace = newTraceId('http');
    return <String, Object?>{
      'ok': true,
      'appVersion': appVersion,
      'schemaVersion': database.currentSchemaVersion(),
      'traceId': trace,
    };
  }

  Map<String, Object?> configInfo() => <String, Object?>{
        'host': config.server.host,
        'port': config.server.port,
        'databasePath': config.databasePath,
        'attachmentsDir': config.attachmentsDir,
        'workerThreads': config.worker.threads,
        'modelEnabled': config.model.enabled,
        'loadedFromDefault': config.loadedFromDefault,
      };

  // ---- 认证 ----

  Future<Map<String, Object?>> login(String username, String password) async {
    final trace = newTraceId('http');
    final (token, user) = await auth.login(
      username,
      password,
      AuditContext(null, trace),
    );
    return <String, Object?>{
      'token': token,
      'user': <String, Object?>{
        'id': user['id'],
        'username': user['username'],
        'displayName': user['display_name'],
        'role': user['role'],
      },
    };
  }

  void logout(String? token) {
    final context = _context();
    if (token != null && token.isNotEmpty) tokens.revoke(token);
    AuditService(database).record(
      context: AuditContext(context.userId, context.traceId),
      action: 'auth.logout',
      objectType: 'app_user',
      objectId: context.userId,
      beforeJson: null,
      afterJson: null,
      result: 'success',
    );
  }

  Map<String, Object?> me() {
    final context = _context();
    final user = database.read(
      () => repo.findUserById(database, context.userId ?? 0),
    );
    if (user == null || user['status'] != 'active') {
      throw AppError.unauthenticated('用户不存在');
    }
    return <String, Object?>{
      'id': user['id'],
      'username': user['username'],
      'displayName': user['display_name'],
      'role': user['role'],
    };
  }

  // ---- 客户与商品 ----

  List<Map<String, Object?>> customers() {
    final context = _context();
    requirePermission(context, inquiryRead);
    return CustomerService(database).list(100);
  }

  Map<String, Object?> createCustomer({
    required String name,
    String? region,
    String? sourceTag,
  }) {
    final context = _context();
    requirePermission(context, inquiryWrite);
    final tag = normalizeSourceTag(sourceTag);
    requireDataScope(context, tag);
    return CustomerService(database).create(name, region, tag);
  }

  Map<String, Object?> product(int productId) {
    final context = _context();
    requirePermission(context, quoteRead);
    final row = database.read(() => repo.getProduct(database, productId));
    if (row == null) throw AppError.notFound('商品不存在');
    requireDataScope(context, row['source_tag']! as String);
    return productDetail(row);
  }

  // ---- 询价 ----

  Map<String, Object?> listInquiries({int page = 1, int pageSize = 20, int? limit}) {
    final context = _context();
    requirePermission(context, inquiryRead);
    final safePage = page < 1 ? 1 : page;
    final safePageSize = pageSize.clamp(1, 100);
    final wanted = limit == null ? safePageSize : limit.clamp(1, 100);
    final rows = InquiryService(database).list(wanted);
    final items = rows.map(inquirySummary).toList(growable: false);
    return <String, Object?>{
      'items': items,
      'total': items.length,
      'page': safePage,
      'pageSize': safePageSize,
    };
  }

  Map<String, Object?> createInquiry({
    int? customerId,
    required String sourceChannel,
    int? ownerId,
    String? rawRequest,
    String? sourceTag,
  }) {
    final context = _context();
    requirePermission(context, inquiryWrite);
    final tag = normalizeSourceTag(sourceTag);
    normalizeSourceChannel(sourceChannel);
    requireDataScope(context, tag);
    final service = InquiryService(database);
    final inquiryId = service.create(
      customerId: customerId,
      sourceChannel: sourceChannel,
      ownerId: ownerId ?? context.userId,
      rawRequest: rawRequest,
      sourceTag: tag,
      auditContext: AuditContext(context.userId, context.traceId),
      now: nowIso8601(),
    );
    final row = service.get(inquiryId);
    if (row == null) throw AppError.internal('任务创建后不可读');
    return inquirySummary(row);
  }

  Map<String, Object?>? getInquiry(int inquiryId) {
    final context = _context();
    requirePermission(context, inquiryRead);
    final row = InquiryService(database).get(inquiryId);
    if (row == null) return null;
    requireDataScope(context, row['source_tag']! as String);
    return inquiryDetail(row);
  }

  Map<String, Object?> analyze(int inquiryId) {
    final context = _context();
    requirePermission(context, inquiryWrite);
    final row = InquiryService(database).get(inquiryId);
    if (row == null) throw AppError.notFound('询价任务不存在');
    requireDataScope(context, row['source_tag']! as String);
    final (taskRunId, taskTraceId) = queue.enqueue('analyze', inquiryId: inquiryId);
    AuditService(database).record(
      context: AuditContext(context.userId, context.traceId),
      action: 'inquiry.analyze',
      objectType: 'task_run',
      objectId: taskRunId,
      beforeJson: null,
      afterJson: null,
      result: 'success',
    );
    return <String, Object?>{'taskRunId': taskRunId, 'traceId': taskTraceId};
  }

  Map<String, Object?> taskRun(int taskRunId) {
    final context = _context();
    requirePermission(context, inquiryRead);
    final row = database.read(() => repo.getTaskRun(database, taskRunId));
    if (row == null) throw AppError.notFound('任务运行记录不存在');
    return repo.taskToCamel(row);
  }

  // ---- 检索 ----

  Map<String, Object?> search({
    required String keyword,
    bool includeInventory = false,
    bool includeMaterialPrice = false,
    int maxCandidates = 20,
  }) {
    final context = _context();
    requirePermission(context, searchRead);
    final limit = maxCandidates <= 0 ? config.search.maxCandidates : maxCandidates;
    final outcome = SearchService(database).search(keyword, limit);
    return <String, Object?>{
      'candidates': outcome.candidates,
      'warnings': outcome.warnings,
    };
  }

  /// 重建全文索引；导入数据后调用。返回重建后的文档数。
  Map<String, Object?> rebuildSearchIndex() {
    final context = _context();
    requirePermission(context, adminAudit);
    final documents = fts.rebuildSearchIndex(database);
    AuditService(database).record(
      context: AuditContext(context.userId, context.traceId),
      action: 'search.rebuild',
      objectType: 'search_document',
      objectId: null,
      beforeJson: null,
      afterJson: '{"documents":$documents}',
      result: 'success',
    );
    return <String, Object?>{'documents': documents};
  }

  // ---- 审计 ----

  Map<String, Object?> audit({
    int page = 1,
    int pageSize = 20,
    int? userId,
    String? action,
    String? objectType,
    String? result,
    String? start,
    String? end,
  }) {
    final context = _context();
    requirePermission(context, adminAudit);
    if (result != null &&
        result.isNotEmpty &&
        !const <String>{'success', 'failure', 'denied'}.contains(result)) {
      throw AppError.validation(
        <String>['result'],
        'result 必须是 success/failure/denied',
      );
    }
    final safePage = page < 1 ? 1 : page;
    final safePageSize = pageSize.clamp(1, 100);
    final (items, total) = AuditService(database).list(
      userId: userId,
      action: action,
      objectType: objectType,
      result: result,
      start: start,
      end: end,
      limit: safePageSize,
      offset: (safePage - 1) * safePageSize,
    );
    return <String, Object?>{
      'items': items,
      'total': total,
      'page': safePage,
      'pageSize': safePageSize,
    };
  }
}
