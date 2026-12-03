import 'package:material_ui/material_ui.dart';

/// 字体提供接口。后续换字体只需实现该接口并替换 [FontManager.provider]。
abstract interface class FontProvider {
  String get family;
}

/// 默认字体：resources/sans 下的 GlowSansSC。
class GlowSansFontProvider implements FontProvider {
  const GlowSansFontProvider();

  @override
  String get family => 'GlowSans';
}

/// 字体管理器：负责全局字体族与主题 TextTheme 的统一应用。
class FontManager {
  FontManager._(this._provider);

  static final FontManager instance =
      FontManager._(const GlowSansFontProvider());

  FontProvider _provider;

  FontProvider get provider => _provider;

  void setProvider(FontProvider provider) => _provider = provider;

  String get family => _provider.family;

  /// 把当前字体族应用到整套 TextTheme。
  TextTheme applyToTextTheme(TextTheme base) => base.apply(fontFamily: family);

  /// 把当前字体族应用到整个 ThemeData（正文与 primary 两套 TextTheme）。
  ThemeData applyToTheme(ThemeData theme) => theme.copyWith(
        textTheme: applyToTextTheme(theme.textTheme),
        primaryTextTheme: applyToTextTheme(theme.primaryTextTheme),
      );

  /// 需要单独指定样式时使用，自动带上全局字体。
  TextStyle style({
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? letterSpacing,
    double? height,
  }) =>
      TextStyle(
        fontFamily: family,
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
        letterSpacing: letterSpacing,
        height: height,
      );
}
