import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:quote/api/api_client.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/routes/app_routes.dart';

/// 原生窗口标题栏管理器（Windows）。
///
/// 标题与配色经 FRB 桥接交给 Rust 底层框架（`rust/src/platform.rs`），
/// 由 Rust 直接调用 Win32 / DWM 更新原生窗口。
///
/// 启动早期桥接尚未初始化时调用会失败，此时保留请求，等 [resync]
/// （Splash 初始化完成后）重新下发。
class WindowChromeManager {
  WindowChromeManager._();

  static final WindowChromeManager instance = WindowChromeManager._();

  /// 窗口控制在其他平台上没有意义，避免无谓的桥接调用。
  bool get _supported => Platform.isWindows;

  ThemeData? _requestedTheme;
  String? _requestedTitle;

  bool? _appliedDarkMode;
  int? _appliedCaptionColor;
  int? _appliedTextColor;
  int? _appliedBorderColor;
  String? _appliedTitle;

  int _themeRequest = 0;
  int _titleRequest = 0;

  /// 把原生标题栏配色同步为当前主题；重复调用会被去重。
  void syncWithTheme(ThemeData theme) {
    _requestedTheme = theme;
    _flushTheme();
  }

  /// 更新原生窗口标题；重复调用会被去重。
  void setTitle(String title) {
    _requestedTitle = title;
    _flushTitle();
  }

  /// 重新下发启动期间（桥接不可用时）未生效的请求。
  void resync() {
    _clearAppliedTheme();
    _appliedTitle = null;
    _flushTheme();
    _flushTitle();
  }

  Future<void> _flushTheme() async {
    if (!_supported) return;
    final theme = _requestedTheme;
    if (theme == null) return;
    final scheme = theme.colorScheme;
    final darkMode = theme.brightness == Brightness.dark;
    final captionColor = scheme.surface.toARGB32();
    final textColor = scheme.onSurface.toARGB32();
    final borderColor = scheme.outlineVariant.toARGB32();
    if (darkMode == _appliedDarkMode &&
        captionColor == _appliedCaptionColor &&
        textColor == _appliedTextColor &&
        borderColor == _appliedBorderColor) {
      return;
    }
    _appliedDarkMode = darkMode;
    _appliedCaptionColor = captionColor;
    _appliedTextColor = textColor;
    _appliedBorderColor = borderColor;

    final request = ++_themeRequest;
    try {
      final applied = await ApiClient.instance.setWindowCaptionStyle(
        darkMode: darkMode,
        captionArgb: captionColor,
        textArgb: textColor,
        borderArgb: borderColor,
      );
      if (request == _themeRequest && !applied) _clearAppliedTheme();
    } catch (_) {
      // 桥接尚未初始化或原生窗口不可用：清空缓存，等待下次重试。
      if (request == _themeRequest) _clearAppliedTheme();
    }
  }

  Future<void> _flushTitle() async {
    if (!_supported) return;
    final title = _requestedTitle;
    if (title == null || title == _appliedTitle) return;
    _appliedTitle = title;

    final request = ++_titleRequest;
    try {
      final applied = await ApiClient.instance.setWindowTitle(title);
      if (request == _titleRequest && !applied) _appliedTitle = null;
    } catch (_) {
      if (request == _titleRequest) _appliedTitle = null;
    }
  }

  void _clearAppliedTheme() {
    _appliedDarkMode = null;
    _appliedCaptionColor = null;
    _appliedTextColor = null;
    _appliedBorderColor = null;
  }
}

/// 路由观察者：窗口标题跟随当前页面。
class WindowChromeRouteObserver extends NavigatorObserver {
  static const Map<String, String> _titles = <String, String>{
    AppRoutes.chat: '${AppStrings.appName} - ${AppStrings.chatTitle}',
    AppRoutes.work: '${AppStrings.appName} - ${AppStrings.workTitle}',
    AppRoutes.settings: '${AppStrings.appName} - ${AppStrings.settingsTitle}',
  };

  void _syncTitle(Route<dynamic>? route) {
    final name = route?.settings.name;
    WindowChromeManager.instance.setTitle(_titles[name] ?? AppStrings.appName);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _syncTitle(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _syncTitle(previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    _syncTitle(newRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _syncTitle(previousRoute);
  }
}
