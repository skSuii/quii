import 'package:material_ui/material_ui.dart';

/// 应用内通用文案。
class AppStrings {
  const AppStrings._();

  static const String appName = 'Quote';
  static const String version = 'v1.0.0';
  static const String splashSubtitle = '让每一句都值得被记录';
  static const String loadingMessage = '正在准备，请稍候...';
  static const String homeTitle = '首页';
  static const String homeSubtitle = '一切就绪，开始记录今天的灵感吧。';
  static const String loadFailed = '加载失败';
  static const String retry = '重试';
}

/// 动画 / 加载相关时长，集中配置便于统一调整节奏。
class AppDurations {
  const AppDurations._();

  static const Duration splashIntro = Duration(milliseconds: 700);
  static const Duration pageTransition = Duration(milliseconds: 450);
  static const Duration toggleAnimation = Duration(milliseconds: 250);

  /// 模拟启动阶段的数据加载，真实项目中替换为资源初始化耗时。
  static const Duration simulatedLoad = Duration(milliseconds: 600);
}

/// 品牌色。
class AppColors {
  const AppColors._();

  static const Color primary = Color(0xFF5B6BF5);
  static const Color primaryAlt = Color(0xFF8A5BF5);
}

