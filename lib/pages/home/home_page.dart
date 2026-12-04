import 'package:material_ui/material_ui.dart';
import 'package:quote/components/app_card.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/theme_toggle_button.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/app_manager.dart';
import 'package:quote/manager/theme_manager.dart';
import 'package:quote/src/rust/api/dto.dart' show BootstrapResult;

String _frameworkStatus(BootstrapResult? result) {
  if (result == null) return '未初始化';
  return '已就绪 · Schema v${result.schemaVersion}';
}

/// 首页：Splash 异步加载完成后进入。
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text(AppStrings.homeTitle),
        actions: const [ThemeToggleButton(), SizedBox(width: 8)],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '欢迎回来 👋',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                AppStrings.homeSubtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              Card(
                color: theme.colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Rust 底层框架',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _frameworkStatus(AppManager.instance.bootstrapResult),
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        AppManager.instance.greetUser(AppStrings.appName),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text('已集成的功能', style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              AppCard(
                icon: AppIcons.bolt,
                title: 'Splash 启动页',
                description: '异步加载完成后，通过过场动画进入首页',
              ),
              const SizedBox(height: 12),
              AppCard(
                icon: AppIcons.darkMode,
                title: '黑暗模式',
                description: '点击右上角按钮或下方悬浮按钮切换主题',
              ),
              const SizedBox(height: 12),
              AppCard(
                icon: AppIcons.animation,
                title: '页面跳转动画',
                description: '淡入 + 轻微上滑，统一在路由层配置',
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => ThemeManager.instance.toggle(),
        icon: Icon(AppIcons.themeToggle),
        label: const Text('切换主题'),
      ),
    );
  }
}
