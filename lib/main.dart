import 'package:material_ui/material_ui.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/accent_manager.dart';
import 'package:quote/manager/chat_history_manager.dart';
import 'package:quote/manager/file_storage_backend.dart';
import 'package:quote/manager/font_manager.dart';
import 'package:quote/manager/persistence_manager.dart';
import 'package:quote/manager/startup_manager.dart';
import 'package:quote/manager/theme_manager.dart';
import 'package:quote/manager/window_chrome_manager.dart';
import 'package:quote/llm/llm_config_manager.dart';
import 'package:quote/routes/app_routes.dart';
import 'package:quote/theme/design_system.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 优先接入文件持久化，让主题、强调色、启动偏好与对话历史跨启动保留；
  // 目录不可写时回退到内存后端，不阻断启动。
  try {
    PersistenceManager.instance.setBackend(await FileStorageBackend.open());
  } catch (_) {
    // 保持默认内存后端。
  }

  await ThemeManager.instance.init();
  await AccentManager.instance.init();
  await StartupManager.instance.init();
  await LlmConfigManager.instance.init();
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
        return ValueListenableBuilder<AppAccent>(
          valueListenable: AccentManager.instance,
          builder: (context, accent, _) {
            final light = FontManager.instance.applyToTheme(
              AppTheme.build(brightness: Brightness.light, accent: accent),
            );
            final dark = FontManager.instance.applyToTheme(
              AppTheme.build(brightness: Brightness.dark, accent: accent),
            );

            return MaterialApp(
              title: AppStrings.appName,
              debugShowCheckedModeBanner: false,
              theme: light,
              darkTheme: dark,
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
      },
    );
  }
}
