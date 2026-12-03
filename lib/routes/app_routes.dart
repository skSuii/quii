import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/pages/home/home_page.dart';
import 'package:quote/pages/splash/splash_page.dart';

/// 路由表 + 统一的页面跳转动画。
class AppRoutes {
  const AppRoutes._();

  static const String splash = '/';
  static const String home = '/home';

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case home:
        return _pageRoute(const HomePage(), settings);
      case splash:
      default:
        return _pageRoute(const SplashPage(), settings);
    }
  }

  /// Splash -> Home 使用 pushReplacement，带淡入 + 上滑 + 回弹动画。
  static Route<T> homeRoute<T>() {
    return _pageRoute<T>(const HomePage(), const RouteSettings(name: home));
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
