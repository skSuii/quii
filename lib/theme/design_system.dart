import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/font_manager.dart';

/// Apple 风格设计系统：颜色、圆角、间距、字体与主题构建都在这里。
///
/// 设计原则：
/// - 大面积中性底色 + 纯白 / 纯黑卡片，靠层级与留白而非阴影；
/// - 极细分割线（hairline）与连续圆角；
/// - 只用一种强调色，其余信息用灰阶表达；
/// - 动效短促、克制，所有时长控制在 120~320ms。
class AppTheme {
  const AppTheme._();

  static ThemeData build({
    required Brightness brightness,
    required AppAccent accent,
  }) {
    final isDark = brightness == Brightness.dark;
    final accentColor = isDark ? accent.darkColor : accent.lightColor;
    final scheme = _scheme(brightness, accentColor);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: FontManager.instance.family,
      scaffoldBackgroundColor: AppPalette.background(isDark),
      canvasColor: AppPalette.background(isDark),
      splashFactory: NoSplash.splashFactory,
      visualDensity: VisualDensity.standard,
      textTheme: _textTheme(scheme),
      primaryTextTheme: _textTheme(scheme),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        titleTextStyle: TextStyle(
          fontFamily: FontManager.instance.family,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: AppPalette.surface(isDark),
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: AppPalette.hairline(isDark)),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: AppPalette.hairline(isDark),
        space: 1,
        thickness: 0.8,
      ),
      iconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 18),
      dialogTheme: DialogThemeData(
        backgroundColor: AppPalette.elevated(isDark),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sheet),
          side: BorderSide(color: AppPalette.hairline(isDark)),
        ),
        titleTextStyle: TextStyle(
          fontFamily: FontManager.instance.family,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
        contentTextStyle: TextStyle(
          fontFamily: FontManager.instance.family,
          fontSize: 13.5,
          height: 1.6,
          color: scheme.onSurfaceVariant,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppPalette.fill(isDark),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        hintStyle: TextStyle(
          color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
          fontSize: 13.5,
        ),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        floatingLabelStyle: TextStyle(
          color: scheme.primary,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
        border: _inputBorder(AppPalette.hairline(isDark)),
        enabledBorder: _inputBorder(AppPalette.hairline(isDark)),
        focusedBorder: _inputBorder(scheme.primary.withValues(alpha: 0.8)),
        errorBorder: _inputBorder(scheme.error),
        focusedErrorBorder: _inputBorder(scheme.error, width: 1.2),
        helperStyle: TextStyle(
          fontSize: 11.5,
          height: 1.5,
          color: scheme.onSurfaceVariant,
        ),
        errorStyle: TextStyle(fontSize: 11.5, color: scheme.error),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppPalette.fill(isDark),
          disabledForegroundColor: scheme.onSurfaceVariant,
          elevation: 0,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          textStyle: TextStyle(
            fontFamily: FontManager.instance.family,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.onSurface,
          elevation: 0,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          side: BorderSide(color: AppPalette.hairlineStrong(isDark)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          textStyle: TextStyle(
            fontFamily: FontManager.instance.family,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.small),
          ),
          textStyle: TextStyle(
            fontFamily: FontManager.instance.family,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: scheme.onSurfaceVariant,
          highlightColor: scheme.primary.withValues(alpha: 0.08),
          hoverColor: scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.04),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.small),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppPalette.fill(isDark),
        selectedColor: scheme.primary.withValues(alpha: isDark ? 0.24 : 0.12),
        disabledColor: AppPalette.fill(isDark),
        labelStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant,
        ),
        secondaryLabelStyle: TextStyle(fontSize: 12, color: scheme.primary),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          side: WidgetStateProperty.all(
            BorderSide(color: AppPalette.hairline(isDark)),
          ),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.control),
            ),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppPalette.elevated(isDark),
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shadowColor: Colors.black.withValues(alpha: 0.18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: AppPalette.hairline(isDark)),
        ),
        textStyle: TextStyle(
          fontFamily: FontManager.instance.family,
          fontSize: 13,
          color: scheme.onSurface,
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: FontManager.instance.family,
            fontSize: 13,
            color: states.contains(WidgetState.disabled)
                ? scheme.onSurfaceVariant.withValues(alpha: 0.4)
                : scheme.onSurface,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: isDark
            ? const Color(0xFFF2F2F4)
            : const Color(0xFF1D1D1F),
        contentTextStyle: TextStyle(
          fontFamily: FontManager.instance.family,
          fontSize: 13,
          color: isDark ? const Color(0xFF1D1D1F) : Colors.white,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFFF2F2F4) : const Color(0xFF1D1D1F),
          borderRadius: BorderRadius.circular(7),
        ),
        textStyle: TextStyle(
          fontFamily: FontManager.instance.family,
          fontSize: 11.5,
          color: isDark ? const Color(0xFF1D1D1F) : Colors.white,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        waitDuration: const Duration(milliseconds: 500),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.all(5),
        radius: const Radius.circular(3),
        thumbColor: WidgetStateProperty.all(
          scheme.onSurfaceVariant.withValues(alpha: 0.28),
        ),
        crossAxisMargin: 3,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: AppPalette.fill(isDark),
        thumbColor: Colors.white,
        overlayColor: scheme.primary.withValues(alpha: 0.12),
        trackHeight: 3.5,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: AppPalette.fill(isDark),
        circularTrackColor: Colors.transparent,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.white
              : (isDark ? const Color(0xFF8E8E93) : Colors.white),
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.primary
              : AppPalette.fill(isDark),
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.primary
              : Colors.transparent,
        ),
        side: BorderSide(color: AppPalette.hairlineStrong(isDark), width: 1.2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      hoverColor: scheme.onSurface.withValues(alpha: isDark ? 0.05 : 0.035),
      highlightColor: scheme.onSurface.withValues(alpha: 0.04),
      focusColor: scheme.primary.withValues(alpha: 0.08),
    ).copyWith(
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: scheme.primary,
        selectionColor: scheme.primary.withValues(alpha: 0.24),
        selectionHandleColor: scheme.primary,
      ),
    );
  }

  static ColorScheme _scheme(Brightness brightness, Color accentColor) {
    final isDark = brightness == Brightness.dark;
    final base = ColorScheme.fromSeed(
      seedColor: accentColor,
      brightness: brightness,
    );
    final onSurface = isDark
        ? const Color(0xFFF5F5F7)
        : const Color(0xFF1D1D1F);
    final onSurfaceVariant = isDark
        ? const Color(0xFFA1A1A6)
        : const Color(0xFF6E6E73);
    final containerText = isDark
        ? Color.lerp(accentColor, Colors.white, 0.32)!
        : Color.lerp(accentColor, Colors.black, 0.2)!;

    return base.copyWith(
      primary: accentColor,
      onPrimary: Colors.white,
      primaryContainer: accentColor.withValues(alpha: isDark ? 0.22 : 0.12),
      onPrimaryContainer: containerText,
      secondary: isDark ? const Color(0xFFC7C7CC) : const Color(0xFF5E5E63),
      onSecondary: isDark ? const Color(0xFF1D1D1F) : Colors.white,
      secondaryContainer: AppPalette.fill(isDark),
      onSecondaryContainer: onSurface,
      tertiary: isDark ? const Color(0xFFA1A1A6) : const Color(0xFF6E6E73),
      onTertiary: Colors.white,
      tertiaryContainer: AppPalette.fill(isDark),
      onTertiaryContainer: onSurface,
      error: isDark ? const Color(0xFFFF453A) : const Color(0xFFFF3B30),
      onError: Colors.white,
      errorContainer: isDark
          ? const Color(0xFF3B0A08)
          : const Color(0xFFFFE5E3),
      onErrorContainer: isDark
          ? const Color(0xFFFFB4AE)
          : const Color(0xFFB3261E),
      surface: AppPalette.surface(isDark),
      onSurface: onSurface,
      onSurfaceVariant: onSurfaceVariant,
      surfaceDim: AppPalette.background(isDark),
      surfaceBright: AppPalette.elevated(isDark),
      surfaceContainerLowest: isDark
          ? const Color(0xFF070708)
          : const Color(0xFFFFFFFF),
      surfaceContainerLow: AppPalette.surfaceLow(isDark),
      surfaceContainer: AppPalette.surface(isDark),
      surfaceContainerHigh: AppPalette.fill(isDark),
      surfaceContainerHighest: isDark
          ? const Color(0xFF343437)
          : const Color(0xFFE8E8EA),
      outline: AppPalette.hairlineStrong(isDark),
      outlineVariant: AppPalette.hairline(isDark),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: isDark
          ? const Color(0xFFF2F2F4)
          : const Color(0xFF1D1D1F),
      onInverseSurface: isDark
          ? const Color(0xFF1D1D1F)
          : const Color(0xFFF5F5F7),
      inversePrimary: accentColor,
      surfaceTint: Colors.transparent,
    );
  }

  static OutlineInputBorder _inputBorder(Color color, {double width = 0.8}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.control),
        borderSide: BorderSide(color: color, width: width),
      );

  static TextTheme _textTheme(ColorScheme scheme) {
    final text = scheme.onSurface;
    final secondary = scheme.onSurfaceVariant;
    TextStyle style(
      double size,
      FontWeight weight, {
      double height = 1.4,
      double letterSpacing = 0,
      Color? color,
    }) => TextStyle(
      fontFamily: FontManager.instance.family,
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: letterSpacing,
      color: color ?? text,
    );

    return TextTheme(
      displayLarge: style(
        30,
        FontWeight.w600,
        height: 1.2,
        letterSpacing: -0.3,
      ),
      displayMedium: style(
        26,
        FontWeight.w600,
        height: 1.22,
        letterSpacing: -0.2,
      ),
      displaySmall: style(
        22,
        FontWeight.w600,
        height: 1.26,
        letterSpacing: -0.2,
      ),
      headlineLarge: style(
        20,
        FontWeight.w600,
        height: 1.3,
        letterSpacing: -0.1,
      ),
      headlineMedium: style(
        18,
        FontWeight.w600,
        height: 1.3,
        letterSpacing: -0.1,
      ),
      headlineSmall: style(
        16,
        FontWeight.w600,
        height: 1.34,
      ),
      titleLarge: style(15, FontWeight.w600, height: 1.35),
      titleMedium: style(
        14,
        FontWeight.w600,
        height: 1.38,
      ),
      titleSmall: style(13, FontWeight.w600, height: 1.38),
      bodyLarge: style(15, FontWeight.w400, height: 1.6),
      bodyMedium: style(13.8, FontWeight.w400, height: 1.6),
      bodySmall: style(12.3, FontWeight.w400, height: 1.55, color: secondary),
      labelLarge: style(13, FontWeight.w600, height: 1.2),
      labelMedium: style(12, FontWeight.w500, height: 1.2, color: secondary),
      labelSmall: style(
        11,
        FontWeight.w500,
        height: 1.2,
        letterSpacing: 0.1,
        color: secondary,
      ),
    );
  }
}

/// 强调色：所有强调色都提供浅色 / 深色两档，保证两种外观下对比度一致。
enum AppAccent {
  blue('蓝色', Color(0xFF0071E3), Color(0xFF0A84FF)),
  purple('紫色', Color(0xFF7D4CDB), Color(0xFFBF8BFF)),
  pink('粉色', Color(0xFFE0386D), Color(0xFFFF5C8A)),
  orange('橙色', Color(0xFFD96A00), Color(0xFFFF9F0A)),
  green('绿色', Color(0xFF1E9E57), Color(0xFF30D158)),
  graphite('石墨', Color(0xFF5C5C64), Color(0xFF98989D));

  const AppAccent(this.label, this.lightColor, this.darkColor);

  final String label;
  final Color lightColor;
  final Color darkColor;

  Color color(Brightness brightness) =>
      brightness == Brightness.dark ? darkColor : lightColor;
}

/// 颜色令牌：只暴露语义色，页面不直接写十六进制值。
class AppPalette {
  const AppPalette._();

  static Color background(bool dark) =>
      dark ? const Color(0xFF08080A) : const Color(0xFFF5F5F7);

  static Color surface(bool dark) =>
      dark ? const Color(0xFF141416) : Colors.white;

  static Color surfaceLow(bool dark) =>
      dark ? const Color(0xFF101012) : const Color(0xFFFAFAFC);

  static Color elevated(bool dark) =>
      dark ? const Color(0xFF1C1C1E) : Colors.white;

  static Color fill(bool dark) =>
      dark ? const Color(0xFF26262A) : const Color(0xFFEDEDF0);

  static Color fillStrong(bool dark) =>
      dark ? const Color(0xFF303035) : const Color(0xFFE3E3E7);

  static Color hairline(bool dark) =>
      dark ? const Color(0xFF2A2A2E) : const Color(0xFFE6E6EA);

  static Color hairlineStrong(bool dark) =>
      dark ? const Color(0xFF3A3A3F) : const Color(0xFFD6D6DB);

  static Color text(bool dark) =>
      dark ? const Color(0xFFF5F5F7) : const Color(0xFF1D1D1F);

  static Color textSecondary(bool dark) =>
      dark ? const Color(0xFFA1A1A6) : const Color(0xFF6E6E73);

  static Color textTertiary(bool dark) =>
      dark ? const Color(0xFF7C7C82) : const Color(0xFF8E8E93);

  static Color sidebar(bool dark) =>
      dark ? const Color(0xFF0E0E10) : const Color(0xFFF0F0F3);

  static Color scrim(bool dark) => dark
      ? Colors.black.withValues(alpha: 0.58)
      : Colors.black.withValues(alpha: 0.26);
}

/// 圆角令牌：连续圆角的近似值（Flutter 只提供普通圆角）。
class AppRadius {
  const AppRadius._();

  static const double small = 6;
  static const double control = 8;
  static const double card = 10;
  static const double panel = 12;
  static const double sheet = 14;
  static const double pill = 999;
}

/// 间距令牌。
class AppSpacing {
  const AppSpacing._();

  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 44;
}

/// 动效令牌。
class AppMotion {
  const AppMotion._();

  static const Duration fast = Duration(milliseconds: 140);
  static const Duration normal = Duration(milliseconds: 220);
  static const Duration slow = Duration(milliseconds: 320);

  static const Curve standard = Cubic(0.2, 0, 0, 1);
  static const Curve decelerate = Cubic(0.16, 1, 0.3, 1);
  static const Curve spring = Cubic(0.34, 1.2, 0.64, 1);
}
