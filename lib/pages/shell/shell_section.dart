import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/chat_history_manager.dart';
import 'package:quote/routes/app_routes.dart';

/// 主窗口的三个一级页面。
enum ShellSection {
  overview,
  chat,
  workbench;

  String get label => switch (this) {
    ShellSection.overview => AppStrings.overviewTitle,
    ShellSection.chat => AppStrings.chatMode,
    ShellSection.workbench => AppStrings.workTitle,
  };

  String get icon => switch (this) {
    ShellSection.overview => AppIcons.overview,
    ShellSection.chat => AppIcons.chatMode,
    ShellSection.workbench => AppIcons.workbenchMode,
  };

  String get route => switch (this) {
    ShellSection.overview => AppRoutes.overview,
    ShellSection.chat => AppRoutes.chat,
    ShellSection.workbench => AppRoutes.work,
  };
}

/// 打开一级页面：平级替换当前页，避免来回切换时路由栈不断变高。
void openShellSection(BuildContext context, ShellSection section) {
  // 已经在目标页面时不做替换，防止重复加载与状态丢失。
  final current = ModalRoute.of(context)?.settings.name;
  if (current == section.route) return;
  Navigator.of(context).pushReplacementNamed(section.route);
}

/// 选中一段会话并进入对话页；首页与工作台的会话入口共用。
void openConversationInChat(
  BuildContext context,
  ChatConversation conversation,
) {
  final selected = ChatHistoryManager.instance.byId(conversation.id);
  if (selected != null) {
    ChatHistoryManager.instance.select(selected.id);
  }
  // 已在对话页时只切换选中会话，交给 HomePage 自己刷新，不再重建页面。
  if (ModalRoute.of(context)?.settings.name == AppRoutes.chat) return;
  Navigator.of(context).pushReplacementNamed(AppRoutes.chat);
}
