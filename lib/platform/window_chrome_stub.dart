/// 非原生平台（Web）的窗口标题占位：浏览器标签标题由 Flutter 管理。
library;

class WindowChrome {
  WindowChrome._();

  static bool setTitle(String title) => false;

  static bool setCaptionStyle({
    required bool darkMode,
    required int captionArgb,
    required int textArgb,
    required int borderArgb,
  }) =>
      false;
}
