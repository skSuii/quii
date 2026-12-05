import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/persistence_manager.dart';

/// 应用对话模式 / 工作台模式。
enum QuoteMode {
  chat,
  workbench,
}

/// 模式管理器 —— 对外提供对话模式 / 工作台模式切换接口。
///
/// 继承 [ValueNotifier]，UI 通过 `ValueListenableBuilder<QuoteMode>` 监听：
///
/// ```dart
/// ValueListenableBuilder<QuoteMode>(
///   valueListenable: ModeManager.instance,
///   builder: (context, mode, _) {
///     // mode == QuoteMode.workbench ? Workbench : Chat
///   },
/// )
/// ```
class ModeManager extends ValueNotifier<QuoteMode> {
  ModeManager._() : super(QuoteMode.chat);

  static final ModeManager instance = ModeManager._();

  /// 启动时读取上次保存的模式（默认聊天模式）。
  Future<void> init() async {
    final stored = await PersistenceManager.instance.getString(
      PersistenceKeys.mode,
    );
    value = switch (stored) {
      'workbench' => QuoteMode.workbench,
      _ => QuoteMode.chat,
    };
  }

  QuoteMode get mode => value;

  /// 当前是否处于工作台模式。
  bool get isWorkbench => value == QuoteMode.workbench;

  void setMode(QuoteMode mode) {
    if (value == mode) return;
    value = mode;
    _save(mode);
  }

  Future<void> _save(QuoteMode mode) async {
    await PersistenceManager.instance.setString(PersistenceKeys.mode, mode.name);
  }
}
