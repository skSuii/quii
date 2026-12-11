import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/ui/apple_controls.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/api/models.dart' show BootstrapResult;
import 'package:quote/llm/llm_config_manager.dart';
import 'package:quote/manager/accent_manager.dart';
import 'package:quote/manager/app_manager.dart';
import 'package:quote/manager/startup_manager.dart';
import 'package:quote/manager/theme_manager.dart';
import 'package:quote/pages/settings/model_settings_card.dart';
import 'package:quote/theme/design_system.dart';

/// 设置页：外观、启动、快捷键、模型服务、关于与数据。
///
/// 视觉上沿用 macOS 系统设置的组织方式：分组标题 + 圆角面板 + 细分割线，
/// 窄窗口下尾部控件自动换行，避免横向挤压。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canPop = Navigator.of(context).canPop();

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 840),
                  child: AppPageHeader(
                    title: AppStrings.settingsHeroTitle,
                    subtitle: AppStrings.settingsHeroBody,
                    leading: canPop
                        ? SoftIconButton(
                            icon: AppIcons.chevronRight,
                            tooltip: '返回',
                            quarterTurns: 2,
                            onTap: () => Navigator.of(context).maybePop(),
                            size: 32,
                            iconSize: 15,
                          )
                        : null,
                    actions: [
                      SoftIconButton(
                        icon: theme.brightness == Brightness.dark
                            ? AppIcons.lightMode
                            : AppIcons.darkMode,
                        tooltip: AppStrings.toggleTheme,
                        onTap: () => ThemeManager.instance.toggle(),
                        size: 32,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Hairline(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 840),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _SettingsSection(
                          title: AppStrings.appearanceSection,
                          child: _SettingsCard(
                            children: [_ThemeModeRow(), _AccentColorRow()],
                          ),
                        ),
                        const SizedBox(height: 22),
                        const _SettingsSection(
                          title: AppStrings.startupSection,
                          child: _SettingsCard(children: [_StartupRow()]),
                        ),
                        const SizedBox(height: 22),
                        const _SettingsSection(
                          title: AppStrings.shortcutsSection,
                          child: _ShortcutsCard(),
                        ),
                        const SizedBox(height: 22),
                        const _SettingsSection(
                          title: AppStrings.modelSection,
                          child: ModelSettingsSection(),
                        ),
                        const SizedBox(height: 22),
                        _SettingsSection(
                          title: AppStrings.aboutSection,
                          child: _SettingsCard(
                            children: [
                              _SettingsRow(
                                icon: AppIcons.brand,
                                title: AppStrings.aboutAppName,
                                subtitle: AppStrings.aboutAppBody,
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
                        const SizedBox(height: 22),
                        _SettingsSection(
                          title: AppStrings.dataSection,
                          child: _SettingsCard(
                            children: [
                              _SettingsRow(
                                icon: AppIcons.refresh,
                                title: AppStrings.resetSettings,
                                subtitle: AppStrings.settingsResetHint,
                                destructive: true,
                                onTap: () => _confirmReset(context),
                              ),
                              _SettingsRow(
                                icon: AppIcons.inbox,
                                title: AppStrings.dataLocalTitle,
                                subtitle: AppStrings.dataLocalBody,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 28),
                        Text(
                          '${AppStrings.appName} · ${AppStrings.version}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.7),
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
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
    await AccentManager.instance.reset();
    StartupManager.instance.setTarget(StartupTarget.overview);
    await LlmConfigManager.instance.reset();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(AppStrings.settingsReset)));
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
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// 圆角面板：条目之间统一用细分割线隔开。
class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppPalette.surface(isDark),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppPalette.hairline(isDark), width: 0.8),
      ),
      child: Column(
        children: <Widget>[
          for (var index = 0; index < children.length; index++) ...<Widget>[
            if (index > 0) const Hairline(indent: 14, endIndent: 14),
            children[index],
          ],
        ],
      ),
    );
  }
}

/// 通用设置条目：图标徽章 + 标题/说明 + 尾部控件。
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

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked = trailing != null && constraints.maxWidth < 540;
          final leading = AppIconTile(
            icon: icon,
            size: 30,
            color: destructive ? scheme.error : scheme.primary,
          );
          final text = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                  color: foreground,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ],
            ],
          );

          if (!stacked) {
            return Row(
              children: <Widget>[
                leading,
                const SizedBox(width: 12),
                Expanded(child: text),
                if (trailing != null) ...<Widget>[
                  const SizedBox(width: 16),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: trailing!,
                  ),
                ],
                if (onTap != null && trailing == null) ...[
                  const SizedBox(width: 8),
                  AppIcon(
                    AppIcons.chevronRight,
                    size: 13,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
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
                  const SizedBox(width: 12),
                  Expanded(child: text),
                ],
              ),
              const SizedBox(height: 10),
              trailing!,
            ],
          );
        },
      ),
    );

    if (onTap == null) return content;
    return InkWell(onTap: onTap, child: content);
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
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// 主题模式：Apple 风格分段控件。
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
          trailing: AppleSegmentedControl<ThemeMode>(
            selected: mode,
            expanded: true,
            segments: const [
              AppleSegment(
                value: ThemeMode.system,
                label: AppStrings.systemTheme,
              ),
              AppleSegment(
                value: ThemeMode.light,
                label: AppStrings.lightTheme,
              ),
              AppleSegment(value: ThemeMode.dark, label: AppStrings.darkTheme),
            ],
            onChanged: (value) => ThemeManager.instance.setMode(value),
          ),
        );
      },
    );
  }
}

/// 强调色：六个色点，选中时以同色描边标记。
class _AccentColorRow extends StatelessWidget {
  const _AccentColorRow();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppAccent>(
      valueListenable: AccentManager.instance,
      builder: (context, accent, _) {
        return _SettingsRow(
          icon: AppIcons.star,
          title: AppStrings.accentColorLabel,
          subtitle: AppStrings.accentColorHint,
          trailing: Wrap(
            spacing: 9,
            runSpacing: 8,
            children: [
              for (final option in AppAccent.values)
                _AccentDot(
                  accent: option,
                  selected: option == accent,
                  onTap: () => AccentManager.instance.setAccent(option),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _AccentDot extends StatelessWidget {
  const _AccentDot({
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final AppAccent accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = accent.color(Theme.of(context).brightness);
    return Tooltip(
      message: accent.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: AppMotion.fast,
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(
                color: selected
                    ? (isDark ? Colors.white : Colors.black)
                    : Colors.transparent,
                width: selected ? 2 : 0,
              ),
            ),
            child: selected
                ? Center(
                    child: AppIcon(
                      AppIcons.done,
                      size: 12,
                      color: Colors.white,
                    ),
                  )
                : null,
          ),
        ),
      ),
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
          trailing: AppleSegmentedControl<StartupTarget>(
            selected: target,
            expanded: true,
            segments: const [
              AppleSegment(
                value: StartupTarget.overview,
                label: AppStrings.overviewTitle,
              ),
              AppleSegment(
                value: StartupTarget.chat,
                label: AppStrings.chatMode,
              ),
              AppleSegment(
                value: StartupTarget.workbench,
                label: AppStrings.workbenchMode,
              ),
            ],
            onChanged: (value) => StartupManager.instance.setTarget(value),
          ),
        );
      },
    );
  }
}

/// 快捷键列表：只读，键位用键帽展示。
class _ShortcutsCard extends StatelessWidget {
  const _ShortcutsCard();

  @override
  Widget build(BuildContext context) {
    final shortcuts = [
      (AppStrings.shortcutPalette, 'Ctrl K', AppIcons.command),
      (AppStrings.shortcutNewChat, 'Ctrl N', AppIcons.chatMode),
      (AppStrings.newTask, 'Ctrl ⇧ N', AppIcons.add),
      (AppStrings.shortcutSettings, 'Ctrl ,', AppIcons.settings),
      (AppStrings.shortcutSections, 'Ctrl 1 / 2 / 3', AppIcons.overview),
    ];
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.surface(
          Theme.of(context).brightness == Brightness.dark,
        ),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(
          color: AppPalette.hairline(
            Theme.of(context).brightness == Brightness.dark,
          ),
          width: 0.8,
        ),
      ),
      child: Column(
        children: [
          for (var i = 0; i < shortcuts.length; i++) ...[
            if (i > 0) const Hairline(indent: 14, endIndent: 14),
            _SettingsRow(
              icon: shortcuts[i].$3,
              title: shortcuts[i].$1,
              trailing: KeyCap(label: shortcuts[i].$2),
            ),
          ],
          const Hairline(indent: 14, endIndent: 14),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Row(
              children: [
                AppIcon(
                  AppIcons.keyboard,
                  size: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    AppStrings.shortcutsHint,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
