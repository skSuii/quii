/// 数据库抽象：仓储层只依赖这个接口，不接触具体 SQLite 实现。
library;

typedef DbRow = Map<String, Object?>;

abstract interface class QuoteDatabase {
  String get path;

  bool get isMemory;

  /// 执行查询并返回所有行。
  List<DbRow> select(String sql, [List<Object?> params = const <Object?>[]]);

  /// 执行查询并返回第一行。
  DbRow? selectOne(String sql, [List<Object?> params = const <Object?>[]]);

  /// 执行写入/DDL 语句。
  void execute(String sql, [List<Object?> params = const <Object?>[]]);

  /// 最近一次 INSERT 的 rowid。
  int get lastInsertRowId;

  /// 最近一次语句影响的行数。
  int get updatedRows;

  /// 写事务（BEGIN IMMEDIATE / COMMIT / ROLLBACK）。
  T transaction<T>(T Function() action);

  /// 只读执行。
  T read<T>(T Function() action);

  /// 生成一致性备份。
  void backupTo(String destinationPath);

  /// 创建目录（递归）并返回其路径；用于迁移前备份。
  String ensureDirectory(String directoryPath);

  /// 判断文件是否存在。
  bool fileExists(String filePath);

  List<String> integrityCheck();

  int foreignKeyViolations();

  int currentSchemaVersion();

  void close();
}
