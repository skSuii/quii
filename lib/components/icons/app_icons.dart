import 'package:material_ui/material_ui.dart';

/// 图标提供接口。
///
/// 所有页面只通过 [AppIcons] 获取图标；后续要换成自定义图标
/// （SVG / 图片 / 图标字体）时，实现该接口并替换 [AppIcons.provider] 即可，
/// 不需要改动任何页面代码。
abstract interface class AppIconProvider {
  /// 品牌图标（启动页使用）
  IconData get brand;

  /// 引用 / 语录
  IconData get quote;

  /// 深色模式
  IconData get darkMode;

  /// 浅色模式
  IconData get lightMode;

  /// 启动异步加载
  IconData get bolt;

  /// 页面跳转动画
  IconData get animation;

  /// 主题切换悬浮按钮
  IconData get themeToggle;
}

/// 默认实现：使用 Material 内置图标。
class MaterialIconProvider implements AppIconProvider {
  const MaterialIconProvider();

  @override
  IconData get brand => Icons.format_quote_rounded;

  @override
  IconData get quote => Icons.format_quote_rounded;

  @override
  IconData get darkMode => Icons.dark_mode_rounded;

  @override
  IconData get lightMode => Icons.light_mode_rounded;

  @override
  IconData get bolt => Icons.bolt_rounded;

  @override
  IconData get animation => Icons.animation_rounded;

  @override
  IconData get themeToggle => Icons.brightness_6_rounded;
}

/// 图标统一入口。
///
/// ```dart
/// // 后续替换为自定义图标：
/// AppIcons.provider = const MyCustomIconProvider();
/// ```
class AppIcons {
  const AppIcons._();

  static AppIconProvider provider = const MaterialIconProvider();

  static IconData get brand => provider.brand;
  static IconData get quote => provider.quote;
  static IconData get darkMode => provider.darkMode;
  static IconData get lightMode => provider.lightMode;
  static IconData get bolt => provider.bolt;
  static IconData get animation => provider.animation;
  static IconData get themeToggle => provider.themeToggle;
}
