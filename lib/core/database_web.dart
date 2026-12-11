/// Web 端数据库占位：浏览器内需要 SQLite WASM + OPFS 适配器。
///
/// 在接入 wasm 存储之前，Web 端启动会给出明确错误，而不是悄悄丢数据。
library;

import 'database_api.dart';

QuoteDatabase openQuoteDatabase(String path, {int busyTimeoutMs = 5000}) {
  throw UnsupportedError(
    'Web 端尚未配置本地数据库（需要 SQLite WASM + OPFS）。'
    '在完成前请使用 Windows/Android 客户端，或连接局域网服务。',
  );
}

/// 仅用于让 Web 编译通过；任何实际调用都会抛出不支持。
class WebQuoteDatabase implements QuoteDatabase {
  WebQuoteDatabase() : _unsupported = UnsupportedError('Web 端本地数据库未配置');

  final UnsupportedError _unsupported;

  Never _fail() => throw _unsupported;

  @override
  String get path => ':web:';

  @override
  bool get isMemory => true;

  @override
  List<DbRow> select(String sql, [List<Object?> params = const <Object?>[]]) => _fail();

  @override
  DbRow? selectOne(String sql, [List<Object?> params = const <Object?>[]]) => _fail();

  @override
  void execute(String sql, [List<Object?> params = const <Object?>[]]) => _fail();

  @override
  int get lastInsertRowId => _fail();

  @override
  int get updatedRows => _fail();

  @override
  T transaction<T>(T Function() action) => _fail();

  @override
  T read<T>(T Function() action) => _fail();

  @override
  void backupTo(String destinationPath) => _fail();

  @override
  String ensureDirectory(String directoryPath) => _fail();

  @override
  bool fileExists(String filePath) => _fail();

  @override
  List<String> integrityCheck() => _fail();

  @override
  int foreignKeyViolations() => _fail();

  @override
  int currentSchemaVersion() => _fail();

  @override
  void close() {}
}
