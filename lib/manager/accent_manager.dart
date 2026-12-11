import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/persistence_manager.dart';
import 'package:quote/theme/design_system.dart';

/// 强调色管理器：设置页选择后立即生效，并跨启动保存。
///
/// 与 [ThemeManager] 分离：主题明暗与强调色是两条独立的偏好，
/// `main.dart` 同时监听两者重建 [MaterialApp]。
class AccentManager extends ValueNotifier<AppAccent> {
  AccentManager._() : super(AppAccent.blue);

  static final AccentManager instance = AccentManager._();

  Future<void> init() async {
    final stored = await PersistenceManager.instance.getString(
      PersistenceKeys.accentColor,
    );
    value = AppAccent.values.firstWhere(
      (accent) => accent.name == stored,
      orElse: () => AppAccent.blue,
    );
  }

  Future<void> setAccent(AppAccent accent) async {
    if (value == accent) return;
    value = accent;
    await PersistenceManager.instance.setString(
      PersistenceKeys.accentColor,
      accent.name,
    );
  }

  Future<void> reset() async {
    value = AppAccent.blue;
    await PersistenceManager.instance.remove(PersistenceKeys.accentColor);
  }
}
