import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quote/api/api_client.dart';
import 'package:quote/api/models.dart' show InquirySummary;
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/ui/apple_controls.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/llm/llm_config_manager.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/manager/chat_history_manager.dart';
import 'package:quote/manager/theme_manager.dart';
import 'package:quote/pages/home/chat_sidebar.dart';
import 'package:quote/pages/shell/command_palette.dart';
import 'package:quote/pages/shell/shell_section.dart';
import 'package:quote/pages/work/create_task_dialog.dart';
import 'package:quote/routes/app_routes.dart';
import 'package:quote/theme/design_system.dart';

/// 概览：进入应用后的第一屏，汇总会话、任务与模型状态。
///
/// 不引入新的数据源：会话来自 [ChatHistoryManager]，任务来自
/// [ApiClient.listInquiries]，因此概览始终与其他页面保持一致。
class OverviewPage extends StatefulWidget {
  const OverviewPage({super.key});

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  List<InquirySummary> _tasks = <InquirySummary>[];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadTasks();
    });
  }

  Future<void> _loadTasks() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tasks = await ApiClient.instance.listInquiries(limit: 12);
      if (!mounted) return;
      setState(() {
        _tasks = tasks;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _newChat() {
    ChatHistoryManager.instance.newConversation();
    openShellSection(context, ShellSection.chat);
  }

  Future<void> _newTask() async {
    final id = await showCreateTaskDialog(context);
    if (!mounted || id == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('${AppStrings.createTaskSuccess} · #$id')),
      );
    openShellSection(context, ShellSection.workbench);
  }

  void _openSettings() {
    Navigator.of(context).pushNamed(AppRoutes.settings);
  }

  Future<void> _openPalette() async {
    await showCommandPalette(
      context,
      entries: [
        CommandPaletteEntry(
          icon: AppIcons.chatMode,
          title: AppStrings.newChat,
          subtitle: AppStrings.openChat,
          hint: 'Ctrl N',
          group: AppStrings.quickActions,
          onSelected: _newChat,
        ),
        CommandPaletteEntry(
          icon: AppIcons.add,
          title: AppStrings.newTask,
          subtitle: AppStrings.createTaskBody,
          group: AppStrings.quickActions,
          onSelected: _newTask,
        ),
        CommandPaletteEntry(
          icon: AppIcons.workbenchMode,
          title: AppStrings.openWorkbench,
          group: AppStrings.workspaceSection,
          onSelected: () => openShellSection(context, ShellSection.workbench),
        ),
        CommandPaletteEntry(
          icon: AppIcons.chatMode,
          title: AppStrings.openChat,
          group: AppStrings.workspaceSection,
          onSelected: () => openShellSection(context, ShellSection.chat),
        ),
        CommandPaletteEntry(
          icon: AppIcons.settings,
          title: AppStrings.settings,
          hint: 'Ctrl ,',
          group: AppStrings.quickActions,
          onSelected: _openSettings,
        ),
        CommandPaletteEntry(
          icon: AppIcons.themeToggle,
          title: AppStrings.toggleTheme,
          group: AppStrings.quickActions,
          onSelected: () => ThemeManager.instance.toggle(),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Focus(
          autofocus: true,
          child: CallbackShortcuts(
            bindings: <ShortcutActivator, VoidCallback>{
              const SingleActivator(LogicalKeyboardKey.keyK, control: true):
                  _openPalette,
              const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
                  _openPalette,
              const SingleActivator(LogicalKeyboardKey.keyN, control: true):
                  _newChat,
              const SingleActivator(
                LogicalKeyboardKey.keyN,
                control: true,
                shift: true,
              ): _newTask,
              const SingleActivator(LogicalKeyboardKey.comma, control: true):
                  _openSettings,
              const SingleActivator(LogicalKeyboardKey.comma, meta: true):
                  _openSettings,
              const SingleActivator(
                LogicalKeyboardKey.digit1,
                control: true,
              ): () =>
                  openShellSection(context, ShellSection.overview),
              const SingleActivator(
                LogicalKeyboardKey.digit2,
                control: true,
              ): () =>
                  openShellSection(context, ShellSection.chat),
              const SingleActivator(
                LogicalKeyboardKey.digit3,
                control: true,
              ): () =>
                  openShellSection(context, ShellSection.workbench),
            },
            child: Row(
              children: [
                ChatSidebar(
                  section: ShellSection.overview,
                  activeId: ChatHistoryManager.instance.activeId,
                  onSelect: (conversation) =>
                      openConversationInChat(context, conversation),
                  onNew: _newChat,
                  onDelete: (conversation) =>
                      ChatHistoryManager.instance.delete(conversation.id),
                  onWorkbench: () =>
                      openShellSection(context, ShellSection.workbench),
                  onSettings: _openSettings,
                  onSectionSelected: (section) =>
                      openShellSection(context, section),
                  onOpenCommandPalette: _openPalette,
                ),
                Expanded(
                  child: Column(
                    children: [
                      _buildHeader(theme),
                      Hairline(),
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: _loadTasks,
                          color: theme.colorScheme.primary,
                          child: SingleChildScrollView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(28, 24, 28, 40),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 1120,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _HeroCard(
                                      onStartChat: _newChat,
                                      onCreateTask: _newTask,
                                    ),
                                    const SizedBox(height: 18),
                                    ValueListenableBuilder<
                                      List<ChatConversation>
                                    >(
                                      valueListenable:
                                          ChatHistoryManager.instance,
                                      builder: (context, conversations, _) =>
                                          _buildStats(conversations),
                                    ),
                                    const SizedBox(height: 24),
                                    LayoutBuilder(
                                      builder: (context, constraints) {
                                        final wide =
                                            constraints.maxWidth >= 860;
                                        final chats = _RecentChatsCard(
                                          onOpenAll: () => openShellSection(
                                            context,
                                            ShellSection.chat,
                                          ),
                                          onSelect: (conversation) =>
                                              openConversationInChat(
                                                context,
                                                conversation,
                                              ),
                                        );
                                        final tasks = _RecentTasksCard(
                                          tasks: _tasks,
                                          loading: _loading,
                                          error: _error,
                                          onRetry: _loadTasks,
                                          onOpenAll: () => openShellSection(
                                            context,
                                            ShellSection.workbench,
                                          ),
                                          onCreate: _newTask,
                                        );
                                        if (!wide) {
                                          return Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              chats,
                                              const SizedBox(height: 18),
                                              tasks,
                                            ],
                                          );
                                        }
                                        return Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Expanded(flex: 5, child: chats),
                                            const SizedBox(width: 18),
                                            Expanded(flex: 6, child: tasks),
                                          ],
                                        );
                                      },
                                    ),
                                    const SizedBox(height: 18),
                                    _buildModelBanner(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 18, 24, 16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _greeting(),
                  style: theme.textTheme.headlineMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  _dateLabel(),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          SoftIconButton(
            icon: AppIcons.refresh,
            tooltip: AppStrings.overviewRefresh,
            onTap: _loadTasks,
            size: 34,
          ),
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: _newTask,
            icon: AppIcon(AppIcons.add, size: 15),
            label: const Text(AppStrings.newTask),
          ),
        ],
      ),
    );
  }

  Widget _buildStats(List<ChatConversation> conversations) {
    final messageCount = conversations.fold<int>(
      0,
      (sum, conversation) => sum + conversation.messageCount,
    );
    final tokens = conversations.fold<int>(
      0,
      (sum, conversation) =>
          sum +
          conversation.messages.fold<int>(
            0,
            (inner, message) => inner + (message.stats?.contextTokens ?? 0),
          ),
    );
    final stats = [
      (
        icon: AppIcons.chatMode,
        label: AppStrings.overviewStatsChats,
        value: '${conversations.length}',
      ),
      (
        icon: AppIcons.chatMode,
        label: AppStrings.overviewStatsMessages,
        value: '$messageCount',
      ),
      (
        icon: AppIcons.workbenchMode,
        label: AppStrings.overviewStatsTasks,
        value: '${_tasks.length}',
      ),
      (
        icon: AppIcons.chart,
        label: AppStrings.overviewStatsTokens,
        value: _compact(tokens),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 720 ? 4 : 2;
        final spacing = 12.0;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final stat in stats)
              SizedBox(
                width: width,
                child: AppSurface(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      AppIconTile(icon: stat.icon, size: 34),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              stat.value,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            Text(
                              stat.label,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildModelBanner() {
    return ValueListenableBuilder<LlmConfig>(
      valueListenable: LlmConfigManager.instance,
      builder: (context, config, _) {
        if (config.isConfigured) return const SizedBox.shrink();
        return AppSurface(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
          child: Row(
            children: [
              AppIconTile(icon: AppIcons.assistant, size: 34),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppStrings.overviewModelMissing,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      AppStrings.overviewModelMissingBody,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: _openSettings,
                child: const Text(AppStrings.openSettings),
              ),
            ],
          ),
        );
      },
    );
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 11) return AppStrings.greetingMorning;
    if (hour < 13) return AppStrings.greetingNoon;
    if (hour < 18) return AppStrings.greetingAfternoon;
    return AppStrings.greetingEvening;
  }

  String _dateLabel() {
    final now = DateTime.now();
    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
    return '${now.year} 年 ${now.month} 月 ${now.day} 日 · '
        '星期${weekdays[now.weekday - 1]}';
  }

  String _compact(int value) {
    if (value < 1000) return '$value';
    final k = value / 1000;
    return k >= 100 ? '${k.toStringAsFixed(0)}k' : '${k.toStringAsFixed(1)}k';
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.onStartChat, required this.onCreateTask});

  final VoidCallback onStartChat;
  final VoidCallback onCreateTask;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final scheme = theme.colorScheme;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppPalette.surface(isDark),
        borderRadius: BorderRadius.circular(AppRadius.panel),
        border: Border.all(color: AppPalette.hairline(isDark), width: 0.8),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 28, 28, 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Text(
                AppStrings.overviewHeroTitle,
                style: theme.textTheme.displaySmall,
              ),
            ),
            const SizedBox(height: 9),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Text(
                AppStrings.overviewHeroBody,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.6,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton.icon(
                  onPressed: onStartChat,
                  icon: AppIcon(AppIcons.chatMode, size: 15),
                  label: const Text(AppStrings.overviewStartChat),
                ),
                OutlinedButton.icon(
                  onPressed: onCreateTask,
                  icon: AppIcon(AppIcons.add, size: 15),
                  label: const Text(AppStrings.overviewCreateTask),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentChatsCard extends StatelessWidget {
  const _RecentChatsCard({required this.onOpenAll, required this.onSelect});

  final VoidCallback onOpenAll;
  final ValueChanged<ChatConversation> onSelect;

  @override
  Widget build(BuildContext context) {
    return AppSurface(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeader(
            icon: AppIcons.chatMode,
            title: AppStrings.overviewRecentChats,
            action: AppStrings.overviewViewAll,
            onAction: onOpenAll,
          ),
          Hairline(),
          ValueListenableBuilder<List<ChatConversation>>(
            valueListenable: ChatHistoryManager.instance,
            builder: (context, _, _) {
              final conversations = ChatHistoryManager.instance.sorted
                  .where((conversation) => conversation.messageCount > 0)
                  .take(5)
                  .toList();
              if (conversations.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: AppEmptyState(
                    icon: AppIcons.chatMode,
                    title: AppStrings.overviewNoChats,
                    description: AppStrings.welcomeMessage,
                    compact: true,
                  ),
                );
              }
              return Column(
                children: [
                  for (var i = 0; i < conversations.length; i++) ...[
                    if (i > 0) const Hairline(indent: 16, endIndent: 16),
                    _ChatRow(
                      conversation: conversations[i],
                      onTap: () => onSelect(conversations[i]),
                    ),
                  ],
                  const SizedBox(height: 6),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ChatRow extends StatefulWidget {
  const _ChatRow({required this.conversation, required this.onTap});

  final ChatConversation conversation;
  final VoidCallback onTap;

  @override
  State<_ChatRow> createState() => _ChatRowState();
}

class _ChatRowState extends State<_ChatRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          color: _hovered
              ? (isDark
                    ? Colors.white.withValues(alpha: 0.035)
                    : Colors.black.withValues(alpha: 0.025))
              : Colors.transparent,
          child: Row(
            children: [
              AppIconTile(
                icon: widget.conversation.pinned
                    ? AppIcons.pin
                    : AppIcons.chatMode,
                size: 30,
                color: widget.conversation.pinned
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.conversation.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${widget.conversation.updatedLabel} · '
                      '${widget.conversation.messageCount} 条消息',
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              AppIcon(
                AppIcons.chevronRight,
                size: 13,
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentTasksCard extends StatelessWidget {
  const _RecentTasksCard({
    required this.tasks,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.onOpenAll,
    required this.onCreate,
  });

  final List<InquirySummary> tasks;
  final bool loading;
  final Object? error;
  final VoidCallback onRetry;
  final VoidCallback onOpenAll;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppSurface(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeader(
            icon: AppIcons.workbenchMode,
            title: AppStrings.overviewRecentTasks,
            action: AppStrings.overviewViewAll,
            onAction: onOpenAll,
          ),
          Hairline(),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 44),
              child: Center(child: AppSpinner()),
            )
          else if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 18),
              child: Column(
                children: [
                  Text(
                    '${AppStrings.loadFailed}：$error',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: onRetry,
                    child: const Text(AppStrings.retry),
                  ),
                ],
              ),
            )
          else if (tasks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  AppEmptyState(
                    icon: AppIcons.inbox,
                    title: AppStrings.overviewNoTasks,
                    description: AppStrings.createTaskBody,
                    compact: true,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: FilledButton.icon(
                      onPressed: onCreate,
                      icon: AppIcon(AppIcons.add, size: 15),
                      label: const Text(AppStrings.newTask),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            for (var i = 0; i < tasks.length && i < 5; i++) ...[
              if (i > 0) const Hairline(indent: 16, endIndent: 16),
              _TaskRow(task: tasks[i], onTap: onOpenAll),
            ],
            const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }
}

class _TaskRow extends StatefulWidget {
  const _TaskRow({required this.task, required this.onTap});

  final InquirySummary task;
  final VoidCallback onTap;

  @override
  State<_TaskRow> createState() => _TaskRowState();
}

class _TaskRowState extends State<_TaskRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final color = _statusColor(widget.task.status);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          color: _hovered
              ? (isDark
                    ? Colors.white.withValues(alpha: 0.035)
                    : Colors.black.withValues(alpha: 0.025))
              : Colors.transparent,
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Center(
                  child: AppIcon(
                    AppIcons.workbenchMode,
                    size: 15,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${AppStrings.taskList} #${widget.task.id}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${widget.task.sourceChannel} · '
                      '${widget.task.startedAt}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              AppBadge(label: _statusLabel(widget.task.status), color: color),
            ],
          ),
        ),
      ),
    );
  }

  String _statusLabel(String status) => switch (status.toLowerCase()) {
    'draft' => '草稿',
    'created' || 'new' => '已创建',
    'analyzing' => '分析中',
    'completed' || 'done' => '已完成',
    'failed' => '失败',
    _ => status,
  };

  Color _statusColor(String status) {
    final value = status.toLowerCase();
    final scheme = Theme.of(context).colorScheme;
    if (value.contains('fail')) return scheme.error;
    if (value.contains('complet') || value.contains('done')) {
      return const Color(0xFF34C759);
    }
    if (value.contains('analy')) return scheme.primary;
    return scheme.onSurfaceVariant;
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.action,
    required this.onAction,
  });

  final String icon;
  final String title;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          AppIcon(icon, size: 15, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: onAction,
            child: Text(
              action,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
