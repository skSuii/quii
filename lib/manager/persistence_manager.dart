/// 持久化存储后端接口。
///
/// 默认使用内存实现；接入 SharedPreferences、Hive 或 Rust 侧存储时，
/// 实现该接口并通过 [PersistenceManager.setBackend] 注入即可。
abstract interface class StorageBackend {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> remove(String key);

  Future<void> clear();
}

/// 默认后端：仅保存在内存中，应用重启后失效。
class InMemoryStorageBackend implements StorageBackend {
  final Map<String, String> _data = <String, String>{};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _data.remove(key);
  }

  @override
  Future<void> clear() async {
    _data.clear();
  }
}

/// 常用键名，集中管理避免拼写错误。
class PersistenceKeys {
  const PersistenceKeys._();

  static const String themeMode = 'theme_mode';
  static const String accentColor = 'accent_color';
  static const String startupTarget = 'startup_target';
  static const String llmConfig = 'llm_config';
}

/// 应用持久化管理器：所有需要跨页面 / 跨启动保存的数据都走这里。
class PersistenceManager {
  PersistenceManager._(this._backend);

  static final PersistenceManager instance =
      PersistenceManager._(InMemoryStorageBackend());

  StorageBackend _backend;

  /// 替换存储后端（如接入 SharedPreferences）。
  void setBackend(StorageBackend backend) => _backend = backend;

  Future<String?> getString(String key, {String? defaultValue}) async {
    final value = await _backend.read(key);
    return value ?? defaultValue;
  }

  Future<void> setString(String key, String value) =>
      _backend.write(key, value);

  Future<bool> getBool(String key, {bool defaultValue = false}) async {
    final value = await _backend.read(key);
    if (value == null) return defaultValue;
    return value == 'true' || value == '1';
  }

  Future<void> setBool(String key, bool value) =>
      _backend.write(key, value.toString());

  Future<int> getInt(String key, {int defaultValue = 0}) async {
    final value = await _backend.read(key);
    return int.tryParse(value ?? '') ?? defaultValue;
  }

  Future<void> setInt(String key, int value) =>
      _backend.write(key, value.toString());

  Future<void> remove(String key) => _backend.remove(key);

  Future<void> clear() => _backend.clear();
}
