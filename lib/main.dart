import 'package:material_ui/material_ui.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/font_manager.dart';
import 'package:quote/manager/mode_manager.dart';
import 'package:quote/manager/theme_manager.dart';
import 'package:quote/routes/app_routes.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 读取持久化的主题设置（默认内存后端，即时完成）
  await ThemeManager.instance.init();

  // 读取持久化的对话 / 工作台模式（默认聊天模式）
  await ModeManager.instance.init();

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
        );
      },
    );
  }
}

ThemeData _buildTheme(Brightness brightness) {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: brightness,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: colorScheme.surface,
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      surfaceTintColor: colorScheme.surface,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      elevation: 2,
    ),
  );
}
