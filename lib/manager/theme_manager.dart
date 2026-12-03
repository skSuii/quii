import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/persistence_manager.dart';

/// 主题模式存储接口。
/// 自定义存储方式时实现该接口并注入 [ThemeManager] 即可。
abstract interface class ThemeModeStorage {
  Future<ThemeMode> load();

  Future<void> save(ThemeMode mode);
}

/// 基于 [PersistenceManager] 的实现：主题设置可跨启动保留。
class PersistenceThemeModeStorage implements ThemeModeStorage {
  const PersistenceThemeModeStorage();

  @override
  Future<ThemeMode> load() async {
    final value = await PersistenceManager.instance.getString(
      PersistenceKeys.themeMode,
    );
    return switch (value) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
  }

  @override
  Future<void> save(ThemeMode mode) =>
      PersistenceManager.instance.setString(PersistenceKeys.themeMode, mode.name);
}

/// 纯内存实现，用于不需要持久化的场景。
class InMemoryThemeModeStorage implements ThemeModeStorage {
  ThemeMode _mode = ThemeMode.system;

  @override
  Future<ThemeMode> load() async => _mode;

  @override
  Future<void> save(ThemeMode mode) async {
    _mode = mode;
  }
}

/// 主题管理器 —— 对外提供黑暗模式切换接口。
///
/// 继承 [ValueNotifier]，UI 通过 `ValueListenableBuilder<ThemeMode>` 监听变化：
///
/// ```dart
/// ValueListenableBuilder<ThemeMode>(
///   valueListenable: ThemeManager.instance,
///   builder: (context, mode, _) => MaterialApp(themeMode: mode, ...),
/// )
/// ```
class ThemeManager extends ValueNotifier<ThemeMode> {
  ThemeManager._(this._storage) : super(ThemeMode.system);

  static final ThemeManager instance =
      ThemeManager._(const PersistenceThemeModeStorage());

  final ThemeModeStorage _storage;

  /// 启动时读取已保存的主题设置。
  Future<void> init() async => value = await _storage.load();

  ThemeMode get mode => value;

  /// 是否处于深色模式（跟随系统时返回 false）。
  bool get isDarkMode => value == ThemeMode.dark;

  /// 当前实际生效的亮度，会把「跟随系统」也计算在内。
  bool isDarkModeOf(BuildContext context) {
    if (value == ThemeMode.dark) return true;
    if (value == ThemeMode.light) return false;
    return MediaQuery.platformBrightnessOf(context) == Brightness.dark;
  }

  /// 在深色 / 浅色之间切换。
  Future<void> toggle() =>
      setMode(isDarkMode ? ThemeMode.light : ThemeMode.dark);

  /// 设置主题模式，先通知 UI 刷新，再异步持久化。
  Future<void> setMode(ThemeMode mode) async {
    if (value == mode) return;
    value = mode;
    await _storage.save(mode);
  }
}
