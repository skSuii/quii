import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/pages/home/home_page.dart';
import 'package:quote/pages/overview/overview_page.dart';
import 'package:quote/pages/settings/settings_page.dart';
import 'package:quote/pages/splash/splash_page.dart';
import 'package:quote/pages/work/work_page.dart';

/// 路由表 + 统一的页面跳转动画。
///
/// 概览、聊天与工作台共享同一套侧边栏导航，但各自保留独立路由；
/// 一级页面之间用 replace 切换，设置页等工具页用 push 压栈。
class AppRoutes {
  const AppRoutes._();

  static const String splash = '/';
  static const String overview = '/overview';
  static const String chat = '/chat';
  static const String work = '/work';
  static const String settings = '/settings';

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case overview:
        return _pageRoute(const OverviewPage(), settings);
      case chat:
        return _pageRoute(const HomePage(), settings);
      case work:
        return _pageRoute(const WorkPage(), settings);
      case AppRoutes.settings:
        return _pageRoute(const SettingsPage(), settings);
      case splash:
      default:
        return _pageRoute(const SplashPage(), settings);
    }
  }

  /// 聊天系统页面路由。
  static Route<T> chatRoute<T>() {
    return _pageRoute<T>(const HomePage(), const RouteSettings(name: chat));
  }

  /// 工作台系统页面路由。
  static Route<T> workRoute<T>() {
    return _pageRoute<T>(const WorkPage(), const RouteSettings(name: work));
  }

  /// 设置页面路由（两个系统共用的工具页）。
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
