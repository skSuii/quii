import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/persistence_manager.dart';

/// 启动入口：冷启动时默认展示的系统页面。
enum StartupTarget { overview, chat, workbench }

/// 启动偏好管理器。
///
/// 注意：它不再负责运行时「切换模式」——聊天 / 工作台各有自己的路由与页面，
/// 互相跳转走 [Navigator]，此处的 value 仅用于：
/// 1. 启动页决定进入哪个系统；
/// 2. 设置页的「默认打开」选项。
///
/// 仍继承 [ValueNotifier]，便于设置页用 `ValueListenableBuilder` 监听。
class StartupManager extends ValueNotifier<StartupTarget> {
  StartupManager._() : super(StartupTarget.overview);

  static final StartupManager instance = StartupManager._();

  /// 启动时读取默认打开的系统（默认概览）。
  Future<void> init() async {
    final stored = await PersistenceManager.instance.getString(
      PersistenceKeys.startupTarget,
    );
    value = switch (stored) {
      'chat' => StartupTarget.chat,
      'workbench' => StartupTarget.workbench,
      _ => StartupTarget.overview,
    };
  }

  StartupTarget get target => value;

  bool get isWorkbench => value == StartupTarget.workbench;

  void setTarget(StartupTarget target) {
    if (value == target) return;
    value = target;
    _save(target);
  }

  Future<void> _save(StartupTarget target) async {
    await PersistenceManager.instance.setString(
      PersistenceKeys.startupTarget,
      target.name,
    );
  }
}
