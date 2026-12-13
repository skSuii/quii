import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/pages/home/home_page.dart';
import 'package:quote/pages/settings/settings_page.dart';
import 'package:quote/pages/splash/splash_page.dart';

/// 路由表 + 统一的页面跳转动画。
///
/// 应用只有一个主页面（对话），工作区是对话内的一部分；设置页等工具页
/// 用 push 压栈。
class AppRoutes {
  const AppRoutes._();

  static const String splash = '/';
  static const String chat = '/chat';
  static const String settings = '/settings';

  /// 聊天卡片上的动作标记：打开对话内工作区，而不是跳转独立页面。
  ///
  /// 它不是真正的 Navigator 路由，由 [HomePage] 的卡片按钮拦截处理。
  static const String workspaceAction = 'workspace:open';

  /// 旧版本聊天卡片保存过的工作台跳转；仅为兼容历史消息保留。
  static const String legacyWorkAction = '/work';

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case chat:
        return _pageRoute(const HomePage(), settings);
      case AppRoutes.settings:
        return _pageRoute(const SettingsPage(), settings);
      case splash:
      default:
        return _pageRoute(const SplashPage(), settings);
    }
  }

  /// 对话页面路由。
  static Route<T> chatRoute<T>() {
    return _pageRoute<T>(const HomePage(), const RouteSettings(name: chat));
  }

  /// 设置页面路由（工具页）。
  static Route<T> settingsRoute<T>() {
    return _pageRoute<T>(
      const SettingsPage(),
      const RouteSettings(name: settings),
    );
  }

  static PageRoute<T> _pageRoute<T>(Widget page, RouteSettings settings) {
    return PageRouteBuilder<T>(
      settings: settings,
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionDuration: AnimationManager.pageDuration,
      reverseTransitionDuration: AnimationManager.pageDuration,
      transitionsBuilder: AnimationManager.instance.pageTransition,
    );
  }
}
