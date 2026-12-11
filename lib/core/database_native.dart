/// 原生平台（Windows/Android/iOS/Linux/macOS）的 SQLite 实现。
library;

import 'dart:ffi';
import 'dart:io';

import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'database_api.dart';

bool _sqliteConfigured = false;

/// 选择 SQLite 动态库：
/// 1. 可执行文件旁的 `sqlite3.dll`（发布包携带）；
/// 2. 当前目录的 `sqlite3.dll`（开发环境）；
/// 3. Windows 自带的 `winsqlite3.dll`。
void _configureSqlite() {
  if (_sqliteConfigured || !Platform.isWindows) return;
  _sqliteConfigured = true;
  open.overrideFor(OperatingSystem.windows, () {
    final executableDir = File(Platform.resolvedExecutable).parent.path;
    final separator = Platform.pathSeparator;
    final candidates = <String>[
      '$executableDir${separator}sqlite3.dll',
      '${Directory.current.path}${separator}sqlite3.dll',
      '${Directory.current.path}${separator}third_party${separator}sqlite3${separator}sqlite3.dll',
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) {
        try {
          return DynamicLibrary.open(candidate);
        } on ArgumentError {
          // 继续尝试下一个候选。
        }
      }
    }
    return DynamicLibrary.open('winsqlite3.dll');
  });
}

QuoteDatabase openQuoteDatabase(String path, {int busyTimeoutMs = 5000}) {
  _configureSqlite();
  return NativeQuoteDatabase._open(path, busyTimeoutMs);
}

class NativeQuoteDatabase implements QuoteDatabase {
  NativeQuoteDatabase._(this._db, this.path);

  final sqlite.Database _db;

  @override
  final String path;

  static NativeQuoteDatabase _open(String path, int busyTimeoutMs) {
    final db = path == ':memory:'
        ? sqlite.sqlite3.openInMemory()
        : sqlite.sqlite3.open(path);
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('PRAGMA busy_timeout = ${busyTimeoutMs < 1 ? 1 : busyTimeoutMs}');
    if (path != ':memory:') {
      db.execute('PRAGMA journal_mode = WAL');
      db.execute('PRAGMA synchronous = NORMAL');
    }
    return NativeQuoteDatabase._(db, path);
  }

  @override
  bool get isMemory => path == ':memory:';

  @override
  List<DbRow> select(String sql, [List<Object?> params = const <Object?>[]]) {
    final result = _db.select(sql, params);
    return result.map((row) => DbRow.fromEntries(row.entries)).toList(growable: false);
  }

  @override
  DbRow? selectOne(String sql, [List<Object?> params = const <Object?>[]]) {
    final rows = select(sql, params);
    return rows.isEmpty ? null : rows.first;
  }

  @override
  void execute(String sql, [List<Object?> params = const <Object?>[]]) {
    if (params.isEmpty) {
      _db.execute(sql);
    } else {
      _db.execute(sql, params);
    }
  }

  @override
  int get lastInsertRowId => _db.lastInsertRowId;

  @override
  int get updatedRows => _db.updatedRows;

  @override
  T transaction<T>(T Function() action) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      final result = action();
      _db.execute('COMMIT');
      return result;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  @override
  T read<T>(T Function() action) => action();

  @override
  void backupTo(String destinationPath) {
    final escaped = destinationPath.replaceAll("'", "''");
    _db.execute("VACUUM INTO '$escaped'");
  }

  @override
  String ensureDirectory(String directoryPath) {
    Directory(directoryPath).createSync(recursive: true);
    return directoryPath;
  }

  @override
  bool fileExists(String filePath) => File(filePath).existsSync();

  @override
  List<String> integrityCheck() => _db
      .select('PRAGMA integrity_check')
      .map((row) => row.values.first.toString())
      .toList(growable: false);

  @override
  int foreignKeyViolations() => _db.select('PRAGMA foreign_key_check').length;

  @override
  int currentSchemaVersion() {
    try {
      final rows = _db.select('SELECT COALESCE(MAX(version), 0) AS version FROM schema_migrations');
      return rows.isEmpty ? 0 : (rows.first['version'] as int? ?? 0);
    } on sqlite.SqliteException {
      return 0;
    }
  }

  @override
  void close() => _db.dispose();
}
