import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quote/core/config.dart';
import 'package:quote/core/database.dart';
import 'package:quote/core/errors.dart';
import 'package:quote/core/migrations.dart';
import 'package:quote/core/repositories.dart' as repo;
import 'package:quote/core/security.dart';
import 'package:quote/core/services.dart';
import 'package:quote/core/task_queue.dart';
import 'package:quote/core/timeutil.dart';

const String _expectedChecksum =
    '8d8e506ca7bbd675be731af5a3f8c570b37d6985d8519f57eb37e9ac64f91fe4';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuoteDatabase database;
  late List<MigrationFile> migrations;

  setUp(() async {
    final sqlContents = <String>[];
    for (final asset in migrationAssets) {
      sqlContents.add(await rootBundle.loadString(asset));
    }
    migrations = buildMigrations(sqlContents);
    database = openQuoteDatabase(':memory:');
    migrate(database, migrations);
  });

  tearDown(() => database.close());

  test('迁移应用后可重复执行，校验和与旧库一致', () {
    expect(database.currentSchemaVersion(), migrations.length);
    expect(migrations.first.checksum, _expectedChecksum);

    final report = migrate(database, migrations);
    expect(report.applied, isEmpty);
    expect(database.integrityCheck(), <String>['ok']);
    expect(database.foreignKeyViolations(), 0);
  });

  test('询价创建、列表与详情', () {
    final service = InquiryService(database);
    final id = service.create(
      customerId: null,
      sourceChannel: 'manual',
      ownerId: null,
      rawRequest: '需要 2.0mm 铝板',
      sourceTag: 'open',
      auditContext: AuditContext(null, 'trace-test'),
      now: nowIso8601(),
    );

    expect(service.list(10).single['id'], id);
    final detail = inquiryDetail(service.get(id)!);
    expect(detail['rawRequest'], '需要 2.0mm 铝板');
    expect(detail['contentVersion'], 1);
    expect(detail['status'], 'DRAFT');

    expect(
      () => service.create(
        customerId: null,
        sourceChannel: 'manual',
        ownerId: null,
        rawRequest: null,
        sourceTag: 'secret',
        auditContext: AuditContext(null, 'trace-test'),
        now: nowIso8601(),
      ),
      throwsA(isA<AppError>()),
    );
  });

  test('管理员引导、登录与令牌撤销', () async {
    final tokens = TokenService(60, secret: 'test-secret');
    final config = Config.defaults()
      ..security.argon2MemKib = 8192
      ..security.argon2Ops = 1;
    final auth = AuthService(
      database,
      tokens,
      config,
      adminPassword: 'pass-123',
    );

    await auth.ensureBootstrapAdmin();
    final (token, user) = await auth.login(
      'admin',
      'pass-123',
      AuditContext(null, 'trace-login'),
    );
    expect(user['role'], 'admin');

    final claims = tokens.verify(token);
    expect(claims.username, 'admin');
    expect(auth.userFromClaims(claims)?['username'], 'admin');

    await expectLater(
      auth.login('admin', 'wrong', AuditContext(null, 'trace-login')),
      throwsA(isA<AppError>()),
    );

    tokens.revoke(token);
    expect(() => tokens.verify(token), throwsA(isA<AppError>()));
  });

  test('任务队列领取并执行 analyze', () async {
    final queue = TaskQueue(
      database,
      WorkerConfig(threads: 1, maxAttempts: 3, heartbeatMs: 1000),
    );
    final (id, traceId) = queue.enqueue(
      'analyze',
      queryPlanJson: '{"keyword":"铝板"}',
    );
    expect(traceId, startsWith('run_'));

    final queued = repo.getTaskRun(database, id)!;
    expect(queued['state'], 'queued');

    await queue.drainOnce();

    final done = repo.getTaskRun(database, id)!;
    expect(done['state'], 'succeeded');
    expect(done['candidate_json'], '{"keyword":"铝板"}');
    expect(done['attempts'], 1);
  });

  test('审计日志只返回元数据', () {
    final audit = AuditService(database);
    audit.record(
      context: AuditContext(null, 'trace-audit'),
      action: 'test.action',
      objectType: 'inquiry',
      objectId: 1,
      beforeJson: '{"a":1}',
      afterJson: '{"a":2}',
      result: 'success',
    );
    final (rows, total) = audit.list(limit: 10);
    expect(total, 1);
    expect(rows.single['action'], 'test.action');
    expect(rows.single.containsKey('before_json'), isFalse);
  });
}
