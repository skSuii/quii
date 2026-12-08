import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/system_app_bar.dart';
import 'package:quote/components/theme_toggle_button.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/app_manager.dart';
import 'package:quote/manager/startup_manager.dart';
import 'package:quote/manager/theme_manager.dart';
import 'package:quote/llm/llm_config_manager.dart';
import 'package:quote/pages/settings/model_settings_card.dart';
import 'package:quote/src/rust/api/dto.dart' show BootstrapResult;

/// 设置页：外观、默认打开的系统、关于与数据。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      // 设置页复用共享顶栏组件，但只保留主题切换（自身无需「打开设置」入口）。
      appBar: const SystemAppBar(
        title: AppStrings.settingsTitle,
        actions: [ThemeToggleButton(), SizedBox(width: 8)],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SettingsSection(
                title: AppStrings.appearanceSection,
                children: [
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: ThemeManager.instance,
                    builder: (context, mode, _) {
                      return _SettingsRow(
                        icon: AppIcons.themeToggle,
                        label: AppStrings.themeModeLabel,
                        child: SegmentedButton<ThemeMode>(
                          segments: [
                            ButtonSegment(
                              value: ThemeMode.system,
                              label: Text(AppStrings.systemTheme),
                              icon: AppIcon(AppIcons.themeToggle, size: 16),
                            ),
                            ButtonSegment(
                              value: ThemeMode.light,
                              label: Text(AppStrings.lightTheme),
                              icon: AppIcon(AppIcons.lightMode, size: 16),
                            ),
                            ButtonSegment(
                              value: ThemeMode.dark,
                              label: Text(AppStrings.darkTheme),
                              icon: AppIcon(AppIcons.darkMode, size: 16),
                            ),
                          ],
                          selected: <ThemeMode>{mode},
                          onSelectionChanged: (selection) {
                            ThemeManager.instance.setMode(selection.first);
                          },
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _SettingsSection(
                title: AppStrings.startupSection,
                children: [
                  ValueListenableBuilder<StartupTarget>(
                    valueListenable: StartupManager.instance,
                    builder: (context, target, _) {
                      return _SettingsRow(
                        icon: AppIcons.mode,
                        label: AppStrings.startupModeLabel,
                        child: SegmentedButton<StartupTarget>(
                          segments: [
                            ButtonSegment(
                              value: StartupTarget.chat,
                              label: Text(AppStrings.chatMode),
                              icon: AppIcon(AppIcons.chatMode, size: 16),
                            ),
                            ButtonSegment(
                              value: StartupTarget.workbench,
                              label: Text(AppStrings.workbenchMode),
                              icon: AppIcon(AppIcons.workbenchMode, size: 16),
                            ),
                          ],
                          selected: <StartupTarget>{target},
                          onSelectionChanged: (selection) {
                            StartupManager.instance.setTarget(selection.first);
                          },
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const ModelSettingsSection(),
              const SizedBox(height: 16),
              _SettingsSection(
                title: AppStrings.aboutSection,
                children: [
                  _SettingsTile(
                    icon: AppIcons.add,
                    label: AppStrings.versionLabel,
                    value: AppStrings.version,
                  ),
                  _SettingsTile(
                    icon: AppIcons.bolt,
                    label: AppStrings.frameworkLabel,
                    value: _frameworkStatus(AppManager.instance.bootstrapResult),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _SettingsSection(
                title: AppStrings.dataSection,
                children: [
                  ListTile(
                    leading: AppIcon(
                      AppIcons.refresh,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    title: Text(AppStrings.resetSettings),
                    onTap: () => _resetSettings(context),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Text(
                '${AppStrings.appName} · ${AppStrings.version}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _frameworkStatus(BootstrapResult? result) {
    if (result == null) return AppStrings.notInitialized;
    return '已就绪 · Schema v${result.schemaVersion}';
  }

  Future<void> _resetSettings(BuildContext context) async {
    await ThemeManager.instance.setMode(ThemeMode.system);
    StartupManager.instance.setTarget(StartupTarget.chat);
    await LlmConfigManager.instance.reset();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(AppStrings.settingsReset)),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Card(
          margin: EdgeInsets.zero,
          child: Column(children: children),
        ),
      ],
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.label,
    required this.child,
  });

  final String icon;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          AppIcon(icon, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 16),
          SizedBox(width: 72, child: Text(label, style: theme.textTheme.bodyMedium)),
          const SizedBox(width: 12),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final String icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListTile(
      leading: AppIcon(icon, color: theme.colorScheme.onSurfaceVariant),
      title: Text(label),
      subtitle: Text(
        value,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
