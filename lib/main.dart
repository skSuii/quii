import 'package:material_ui/material_ui.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/chat_history_manager.dart';
import 'package:quote/manager/file_storage_backend.dart';
import 'package:quote/manager/font_manager.dart';
import 'package:quote/manager/persistence_manager.dart';
import 'package:quote/manager/startup_manager.dart';
import 'package:quote/manager/theme_manager.dart';
import 'package:quote/manager/window_chrome_manager.dart';
import 'package:quote/llm/llm_config_manager.dart';
import 'package:quote/routes/app_routes.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 优先接入文件持久化，让主题、启动偏好与对话历史跨启动保留；
  // 目录不可写时回退到内存后端，不阻断启动。
  try {
    PersistenceManager.instance.setBackend(await FileStorageBackend.open());
  } catch (_) {
    // 保持默认内存后端。
  }

  // 读取持久化的主题设置
  await ThemeManager.instance.init();

  // 读取启动偏好（冷启动默认进入聊天系统还是工作台系统）
  await StartupManager.instance.init();

  // 读取模型服务配置（用户自己的 API Key / Base URL / 模型名）
  await LlmConfigManager.instance.init();

  // 读取对话历史
  await ChatHistoryManager.instance.init();

  // 注意：Rust 初始化与资源加载已移到 Splash 页异步执行，
  // 这样应用一打开就能看到启动页，而不是空白屏。
  runApp(const QuoteApp());
}

class QuoteApp extends StatelessWidget {
  const QuoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeManager.instance,
      builder: (context, mode, _) {
        return MaterialApp(
          title: AppStrings.appName,
          debugShowCheckedModeBanner: false,
          theme: FontManager.instance.applyToTheme(_buildTheme(Brightness.light)),
          darkTheme:
              FontManager.instance.applyToTheme(_buildTheme(Brightness.dark)),
          themeMode: mode,
          initialRoute: AppRoutes.splash,
          onGenerateRoute: AppRoutes.onGenerateRoute,
          navigatorObservers: <NavigatorObserver>[
            WindowChromeRouteObserver(),
          ],
          builder: (context, child) {
            // 原生标题栏配色跟随应用主题（深色模式下不再出现亮色分隔）。
            WindowChromeManager.instance.syncWithTheme(Theme.of(context));
            return child ?? const SizedBox.shrink();
          },
        );
      },
    );
  }
}

/// 统一的 Material 3 视觉基线：圆角卡片、柔和描边、填充式输入框。
/// 页面只关心内容，不再各自重复设置圆角 / 边框 / 阴影。
ThemeData _buildTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    secondary: AppColors.primaryAlt,
    brightness: brightness,
  );
  final outline = scheme.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.4);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surfaceContainerLowest,
    visualDensity: VisualDensity.adaptivePlatformDensity,
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      backgroundColor: scheme.surface,
      titleTextStyle: TextStyle(
        fontFamily: FontManager.instance.family,
        fontSize: 19,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: outline),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      hintStyle:
          TextStyle(color: scheme.onSurfaceVariant.withValues(alpha: 0.75)),
      border: _inputBorder(scheme.outlineVariant.withValues(alpha: 0)),
      enabledBorder: _inputBorder(outline),
      focusedBorder: _inputBorder(scheme.primary, width: 1.5),
      errorBorder: _inputBorder(scheme.error),
      focusedErrorBorder: _inputBorder(scheme.error, width: 1.5),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        side: WidgetStateProperty.all(BorderSide(color: outline)),
        shape: WidgetStateProperty.all(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.secondaryContainer,
      selectedColor: scheme.primaryContainer,
      labelStyle: TextStyle(fontSize: 13, color: scheme.onSecondaryContainer),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: scheme.inverseSurface,
      contentTextStyle:
          TextStyle(color: scheme.onInverseSurface, fontSize: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dividerTheme: DividerThemeData(color: outline, space: 1, thickness: 1),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(elevation: 2),
  );
}

OutlineInputBorder _inputBorder(Color color, {double width = 1}) =>
    OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: color, width: width),
    );
