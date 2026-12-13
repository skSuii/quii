/// 版本化迁移：SQL 按版本顺序在单事务中执行，并记录 SHA-256 校验和。
///
/// 与旧 Rust/Python 后端兼容：
/// - `schema_migrations.version/name/applied_at/checksum` 结构不变；
/// - 校验和是 SQL 原始 UTF-8 字节的 SHA-256；
/// - 已应用版本被修改、版本不连续、库版本高于程序版本时拒绝启动。
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'database.dart';
import 'errors.dart';
import 'timeutil.dart';

/// 当前程序包含的迁移文件（资产路径相对项目根）。
const List<String> migrationAssets = <String>[
  'assets/migrations/001_init.sql',
  'assets/migrations/002_scan_file.sql',
  'assets/migrations/003_scan_file_company.sql',
  'assets/migrations/004_remove_scan_file.sql',
];

const List<(String, String)> coreQueries = <(String, String)>[
  ('app_user', 'SELECT COUNT(*) FROM app_user'),
  ('customer', 'SELECT COUNT(*) FROM customer'),
  ('product', 'SELECT COUNT(*) FROM product'),
  ('inquiry', 'SELECT COUNT(*) FROM inquiry'),
  ('quote', 'SELECT COUNT(*) FROM quote'),
  ('draft', 'SELECT COUNT(*) FROM draft'),
  ('task_run', 'SELECT COUNT(*) FROM task_run'),
  ('audit_log', 'SELECT COUNT(*) FROM audit_log'),
  ('search_document', 'SELECT COUNT(*) FROM search_document'),
];

class MigrationFile {
  MigrationFile({
    required this.version,
    required this.name,
    required this.sql,
  });

  final int version;
  final String name;
  final String sql;

  late final String checksum = sha256.convert(utf8.encode(sql)).toString();
}

class MigrationReport {
  MigrationReport({required this.applied, this.backupPath});

  final List<MigrationFile> applied;
  final String? backupPath;
}

/// 从资产内容构建迁移列表；内容顺序必须与 [migrationAssets] 一致。
List<MigrationFile> buildMigrations(List<String> sqlContents) {
  if (sqlContents.length != migrationAssets.length) {
    throw AppError.internal('迁移文件数量不一致');
  }
  final migrations = <MigrationFile>[];
  for (var index = 0; index < migrationAssets.length; index++) {
    final asset = migrationAssets[index];
    final fileName = asset.split('/').last;
    final stem = fileName.substring(0, fileName.length - '.sql'.length);
    final version = int.tryParse(stem.split('_').first);
    if (version == null) {
      throw AppError.internal('迁移文件名非法: $fileName');
    }
    migrations.add(
      MigrationFile(version: version, name: stem, sql: sqlContents[index]),
    );
  }
  migrations.sort((a, b) => a.version.compareTo(b.version));
  for (var index = 0; index < migrations.length; index++) {
    if (migrations[index].version != index + 1) {
      throw AppError(
        ErrorCode.conflictVersion,
        '迁移版本不连续：期望 ${index + 1}，实际 ${migrations[index].version}',
      );
    }
  }
  return migrations;
}

int currentSchemaVersion(QuoteDatabase database) =>
    database.currentSchemaVersion();

MigrationReport migrate(
  QuoteDatabase database,
  List<MigrationFile> migrations, {
  String? backupDir,
}) {
  final latestKnown = migrations.isEmpty ? 0 : migrations.last.version;

  database.execute('''
    CREATE TABLE IF NOT EXISTS schema_migrations (
      version     INTEGER PRIMARY KEY,
      name        TEXT NOT NULL,
      applied_at  TEXT NOT NULL,
      checksum    TEXT NOT NULL
    )
  ''');

  final current = database.currentSchemaVersion();
  if (current > latestKnown) {
    throw AppError(
      ErrorCode.conflictVersion,
      '数据库结构版本 $current 高于程序支持的 $latestKnown，拒绝打开（旧程序不得打开新库）',
    );
  }
  _verifyApplied(database, migrations, current);

  final pending =
      migrations.where((migration) => migration.version > current).toList();
  if (pending.isEmpty) return MigrationReport(applied: const []);

  String? backupPath;
  if (backupDir != null && !database.isMemory) {
    backupPath = _onlineBackup(database, backupDir);
  }

  database.transaction(() {
    for (final migration in pending) {
      database.execute(migration.sql);
      database.execute(
        'INSERT INTO schema_migrations (version, name, applied_at, checksum) '
        'VALUES (?, ?, ?, ?)',
        <Object?>[
          migration.version,
          migration.name,
          nowIso8601(),
          migration.checksum,
        ],
      );
    }
    _runPostMigrationChecks(database, backupPath);
  });

  return MigrationReport(applied: pending, backupPath: backupPath);
}

void _verifyApplied(
  QuoteDatabase database,
  List<MigrationFile> migrations,
  int current,
) {
  final rows = database.select(
    'SELECT version, name, checksum FROM schema_migrations ORDER BY version',
  );
  var expectedVersion = 1;
  for (final row in rows) {
    final version = row['version']! as int;
    final name = row['name']! as String;
    final checksum = row['checksum']! as String;
    if (version != expectedVersion) {
      throw AppError(
        ErrorCode.conflictVersion,
        '迁移版本不连续：期望 $expectedVersion，实际 $version，请人工处理',
      );
    }
    MigrationFile? known;
    for (final item in migrations) {
      if (item.version == version) {
        known = item;
        break;
      }
    }
    if (known == null) {
      throw AppError(
        ErrorCode.conflictVersion,
        '数据库包含未知迁移版本 $version，请人工处理',
      );
    }
    if (name != known.name || checksum != known.checksum) {
      throw AppError(
        ErrorCode.conflictVersion,
        '迁移 $name 的校验和与已应用版本不一致，请人工处理',
      );
    }
    expectedVersion++;
  }

  if (expectedVersion - 1 != current) {
    throw AppError(
      ErrorCode.conflictVersion,
      'schema_migrations 记录与最大版本不一致，请人工处理',
    );
  }
}

void _runPostMigrationChecks(QuoteDatabase database, String? backupPath) {
  final hint = backupPath == null ? '无迁移前备份' : '迁移前备份: $backupPath';

  final messages = database.integrityCheck();
  if (!(messages.length == 1 && messages.first == 'ok')) {
    throw AppError.internal('迁移后 integrity_check 未通过，已回滚')
        .withCause('${messages.join('; ')}；$hint');
  }

  final violations = database.foreignKeyViolations();
  if (violations != 0) {
    throw AppError.internal('迁移后外键检查发现 $violations 条孤儿记录，已回滚')
        .withCause(hint);
  }

  for (final (table, sql) in coreQueries) {
    try {
      database.select(sql);
    } catch (error) {
      throw AppError.internal('迁移后核心查询失败: $table').withCause('$error；$hint');
    }
  }
}

String _onlineBackup(QuoteDatabase database, String backupDir) {
  final directory = database.ensureDirectory(backupDir);
  final now = DateTime.now().toUtc();
  final stamp = '${now.year.toString().padLeft(4, '0')}'
      '${now.month.toString().padLeft(2, '0')}'
      '${now.day.toString().padLeft(2, '0')}';
  for (var sequence = 1; sequence < 1000; sequence++) {
    final seq = sequence.toString().padLeft(3, '0');
    final candidate = '$directory/backup_${stamp}_$seq.db';
    if (!database.fileExists(candidate)) {
      database.backupTo(candidate);
      return candidate;
    }
  }
  throw AppError.internal('迁移前备份文件过多，请清理 backup 目录');
}
