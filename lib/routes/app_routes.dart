import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/pages/settings/settings_page.dart';
import 'package:quote/pages/shell/shell_page.dart';
import 'package:quote/pages/splash/splash_page.dart';

/// 路由表 + 统一的页面跳转动画。
class AppRoutes {
  const AppRoutes._();

  static const String splash = '/';
  static const String shell = '/shell';

  /// 兼容旧路由名：现在都指向同一主壳层，不再各自压栈。
  static const String home = '/home';
  static const String work = '/work';
  static const String settings = '/settings';

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case shell:
      case home:
      case work:
        return _pageRoute(const AppShell(), settings);
      case AppRoutes.settings:
        return _pageRoute(const SettingsPage(), settings);
      case splash:
      default:
        return _pageRoute(const SplashPage(), settings);
    }
  }

  /// Splash -> 主壳层：淡入 + 上滑 + 回弹动画。
  static Route<T> shellRoute<T>() {
    return _pageRoute<T>(const AppShell(), const RouteSettings(name: shell));
  }

  /// 设置页面路由。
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
