import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/pages/home/home_page.dart';
import 'package:quote/pages/settings/settings_page.dart';
import 'package:quote/pages/splash/splash_page.dart';
import 'package:quote/pages/work/work_page.dart';

/// 路由表 + 统一的页面跳转动画。
///
/// 「聊天」与「工作台」是两个独立系统：各自拥有顶层路由、页面与导航栈，
/// 不再经由共享壳层或模式开关就地切换；跨系统跳转通过 [Navigator] 压栈，
/// 系统返回键自然回到来源系统。
class AppRoutes {
  const AppRoutes._();

  static const String splash = '/';
  static const String chat = '/chat';
  static const String work = '/work';
  static const String settings = '/settings';

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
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
