import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/system_app_bar.dart';
import 'package:quote/components/theme_toggle_button.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/llm/llm_config_manager.dart';
import 'package:quote/manager/app_manager.dart';
import 'package:quote/manager/startup_manager.dart';
import 'package:quote/manager/theme_manager.dart';
import 'package:quote/pages/settings/model_settings_card.dart';
import 'package:quote/src/rust/api/dto.dart' show BootstrapResult;

/// 设置页：外观、默认打开的系统、模型服务、关于与数据。
///
/// 布局约定：
/// - 内容居中并限制最大宽度，桌面窗口不会把表单拉成超长一行；
/// - 每个分组是「小标题 + 圆角卡片」，卡片内的条目用分隔线隔开；
/// - 条目在窄窗口下自动把控件换到第二行，避免横向挤压。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      // 设置页复用共享顶栏组件，但只保留主题切换（自身无需「打开设置」入口）。
      appBar: const SystemAppBar(
        title: AppStrings.settingsTitle,
        actions: <Widget>[ThemeToggleButton(), SizedBox(width: 8)],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth >= 720 ? 32.0 : 16.0;
            // 宽窗口下放宽内容区，避免设置页两侧留白过多。
            final maxContentWidth = constraints.maxWidth >= 1400
                ? 960.0
                : constraints.maxWidth >= 1000
                    ? 880.0
                    : 760.0;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(horizontal, 20, horizontal, 32),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxContentWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const _SettingsSection(
                        title: AppStrings.appearanceSection,
                        child: _SettingsCard(
                          children: <Widget>[_ThemeModeRow()],
                        ),
                      ),
                      const SizedBox(height: 24),
                      const _SettingsSection(
                        title: AppStrings.startupSection,
                        child: _SettingsCard(children: <Widget>[_StartupRow()]),
                      ),
                      const SizedBox(height: 24),
                      const _SettingsSection(
                        title: AppStrings.modelSection,
                        child: ModelSettingsSection(),
                      ),
                      const SizedBox(height: 24),
                      _SettingsSection(
                        title: AppStrings.aboutSection,
                        child: _SettingsCard(
                          children: <Widget>[
                            _SettingsRow(
                              icon: AppIcons.brand,
                              title: AppStrings.versionLabel,
                              trailing: _ValueText(AppStrings.version),
                            ),
                            _SettingsRow(
                              icon: AppIcons.bolt,
                              title: AppStrings.frameworkLabel,
                              trailing: _ValueText(
                                _frameworkStatus(
                                  AppManager.instance.bootstrapResult,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      _SettingsSection(
                        title: AppStrings.dataSection,
                        child: _SettingsCard(
                          children: <Widget>[
                            _SettingsRow(
                              icon: AppIcons.refresh,
                              title: AppStrings.resetSettings,
                              subtitle: AppStrings.settingsResetHint,
                              destructive: true,
                              onTap: () => _confirmReset(context),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 28),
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
          },
        ),
      ),
    );
  }

  static String _frameworkStatus(BootstrapResult? result) {
    if (result == null) return AppStrings.notInitialized;
    return '已就绪 · Schema v${result.schemaVersion}';
  }

  Future<void> _confirmReset(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.settingsResetConfirmTitle),
        content: const Text(AppStrings.settingsResetConfirmBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(AppStrings.settingsResetConfirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await ThemeManager.instance.setMode(ThemeMode.system);
    StartupManager.instance.setTarget(StartupTarget.chat);
    await LlmConfigManager.instance.reset();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text(AppStrings.settingsReset)));
  }
}

/// 分组：小标题 + 内容卡片。
class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// 圆角卡片：条目之间统一用分隔线隔开。
class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: <Widget>[
          for (var index = 0; index < children.length; index++) ...<Widget>[
            if (index > 0) const Divider(height: 1),
            children[index],
          ],
        ],
      ),
    );
  }
}

/// 通用设置条目：图标徽章 + 标题/说明 + 尾部控件。
///
/// 窄窗口下尾部控件自动换到下一行，避免和标题互相挤压。
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.destructive = false,
  });

  final String icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = destructive ? scheme.error : scheme.onSurface;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked = trailing != null && constraints.maxWidth < 520;
            final leading = _IconBadge(icon: icon, destructive: destructive);
            final text = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: foreground,
                  ),
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            );

            if (!stacked) {
              return Row(
                children: <Widget>[
                  leading,
                  const SizedBox(width: 14),
                  Expanded(child: text),
                  if (trailing != null) ...<Widget>[
                    const SizedBox(width: 16),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 340),
                      child: trailing!,
                    ),
                  ],
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    leading,
                    const SizedBox(width: 14),
                    Expanded(child: text),
                  ],
                ),
                const SizedBox(height: 12),
                trailing!,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 36×36 的圆角图标徽章，统一设置条目的视觉节奏。
class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, this.destructive = false});

  final String icon;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: destructive
            ? scheme.errorContainer.withValues(alpha: 0.6)
            : scheme.secondaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Center(
        child: AppIcon(
          icon,
          size: 18,
          color: destructive
              ? scheme.onErrorContainer
              : scheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

/// 只读信息条目的尾部值。
class _ValueText extends StatelessWidget {
  const _ValueText(this.value);

  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      value,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// 主题模式：用可换行的 ChoiceChip，窄窗口也不会溢出。
class _ThemeModeRow extends StatelessWidget {
  const _ThemeModeRow();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeManager.instance,
      builder: (context, mode, _) {
        return _SettingsRow(
          icon: AppIcons.themeToggle,
          title: AppStrings.themeModeLabel,
          trailing: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _Choice(
                label: AppStrings.systemTheme,
                selected: mode == ThemeMode.system,
                onTap: () => ThemeManager.instance.setMode(ThemeMode.system),
              ),
              _Choice(
                label: AppStrings.lightTheme,
                selected: mode == ThemeMode.light,
                onTap: () => ThemeManager.instance.setMode(ThemeMode.light),
              ),
              _Choice(
                label: AppStrings.darkTheme,
                selected: mode == ThemeMode.dark,
                onTap: () => ThemeManager.instance.setMode(ThemeMode.dark),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 默认打开的系统。
class _StartupRow extends StatelessWidget {
  const _StartupRow();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<StartupTarget>(
      valueListenable: StartupManager.instance,
      builder: (context, target, _) {
        return _SettingsRow(
          icon: AppIcons.mode,
          title: AppStrings.startupModeLabel,
          trailing: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _Choice(
                label: AppStrings.chatMode,
                selected: target == StartupTarget.chat,
                onTap: () =>
                    StartupManager.instance.setTarget(StartupTarget.chat),
              ),
              _Choice(
                label: AppStrings.workbenchMode,
                selected: target == StartupTarget.workbench,
                onTap: () =>
                    StartupManager.instance.setTarget(StartupTarget.workbench),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 轻量选择芯片：去掉对勾，只靠底色表达选中，视觉更安静。
class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      // 主题的 chipTheme 固定了未选中文字色，这里按选中态覆盖。
      labelStyle: TextStyle(
        fontSize: 13,
        color: selected ? scheme.onPrimaryContainer : scheme.onSecondaryContainer,
      ),
      onSelected: (_) => onTap(),
    );
  }
}
