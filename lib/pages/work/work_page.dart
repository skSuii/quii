import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quote/api/api_client.dart';
import 'package:quote/api/models.dart' show InquiryDetail, InquirySummary;
import 'package:quote/components/animated_enter.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/ui/apple_controls.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/chat_history_manager.dart';
import 'package:quote/manager/theme_manager.dart';
import 'package:quote/pages/home/chat_sidebar.dart';
import 'package:quote/pages/shell/command_palette.dart';
import 'package:quote/pages/shell/shell_section.dart';
import 'package:quote/pages/work/create_task_dialog.dart';
import 'package:quote/routes/app_routes.dart';
import 'package:quote/theme/design_system.dart';

enum _TaskFilter {
  all(AppStrings.filterAll),
  active(AppStrings.filterActive),
  completed(AppStrings.filterCompleted),
  failed(AppStrings.filterFailed);

  const _TaskFilter(this.label);

  final String label;
}

/// 工作台：任务概览 + 列表 + 详情 + 结果与报价。
///
/// 数据来自 [ApiClient] 的既有询价任务接口；筛选、排序、新建任务都在
/// 前端完成，不新增底层依赖。
class WorkPage extends StatefulWidget {
  const WorkPage({super.key});

  @override
  State<WorkPage> createState() => _WorkPageState();
}

class _WorkPageState extends State<WorkPage> {
  final TextEditingController _searchController = TextEditingController();

  List<InquirySummary> _tasks = <InquirySummary>[];
  InquiryDetail? _detail;
  int? _selectedId;
  String _query = '';
  _TaskFilter _filter = _TaskFilter.all;
  bool _newestFirst = true;
  bool _loading = true;
  Object? _error;

  /// 演示用：本地记录已触发分析的任务，用于推进时间线展示。
  final Set<int> _analysisTriggered = <int>{};

  @override
  void initState() {
    super.initState();
    // 首帧先让壳层 / 路由动画跑完，避免异步回调与转场争抢同一帧。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadTasks();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadTasks() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final tasks = await ApiClient.instance.listInquiries(limit: 50);
      if (!mounted) return;
      setState(() {
        _tasks = tasks;
        _loading = false;
        if (tasks.isEmpty || !tasks.any((t) => t.id == _selectedId)) {
          _selectedId = tasks.isEmpty ? null : tasks.first.id;
          _detail = null;
        }
      });
      final selected = _selectedId;
      if (selected != null) await _selectTask(selected);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _selectTask(int id) async {
    if (_selectedId != id) {
      setState(() {
        _selectedId = id;
        _detail = null;
      });
    }

    try {
      final detail = await ApiClient.instance.getInquiry(id);
      if (!mounted || _selectedId != id) return;
      setState(() => _detail = detail);
    } catch (error) {
      if (!mounted || _selectedId != id) return;
      _toast('${AppStrings.loadFailed}: $error');
    }
  }

  Future<void> _createTask() async {
    final id = await showCreateTaskDialog(context);
    if (!mounted || id == null) return;
    await _loadTasks();
    if (!mounted) return;
    await _selectTask(id);
    _toast('${AppStrings.createTaskSuccess} · #$id');
  }

  List<InquirySummary> get _visibleTasks {
    final query = _query.trim().toLowerCase();
    final filtered = _tasks.where((task) {
      if (!_matchesFilter(task, _filter)) return false;
      if (query.isEmpty) return true;
      return task.id.toString().contains(query) ||
          task.sourceChannel.toLowerCase().contains(query) ||
          task.status.toLowerCase().contains(query) ||
          task.sourceTag.toLowerCase().contains(query);
    }).toList();
    filtered.sort(
      (a, b) => _newestFirst ? b.id.compareTo(a.id) : a.id.compareTo(b.id),
    );
    return filtered;
  }

  bool _matchesFilter(InquirySummary task, _TaskFilter filter) {
    final value = task.status.toLowerCase();
    final completed = value.contains('complet') || value.contains('done');
    final failed = value.contains('fail');
    return switch (filter) {
      _TaskFilter.all => true,
      _TaskFilter.active => !completed && !failed,
      _TaskFilter.completed => completed,
      _TaskFilter.failed => failed,
    };
  }

  int _count(_TaskFilter filter) =>
      _tasks.where((task) => _matchesFilter(task, filter)).length;

  void _triggerAnalysis() {
    final id = _selectedId;
    if (id == null) return;
    setState(() => _analysisTriggered.add(id));
    _toast(AppStrings.analysisSubmitted);
  }

  void _exportQuote() {
    _toast(AppStrings.exportSoon);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _navigateSection(ShellSection section) {
    openShellSection(context, section);
  }

  Future<void> _openPalette() async {
    await showCommandPalette(
      context,
      entries: [
        CommandPaletteEntry(
          icon: AppIcons.add,
          title: AppStrings.createTaskTitle,
          subtitle: AppStrings.createTaskBody,
          hint: 'Ctrl N',
          group: AppStrings.quickActions,
          onSelected: _createTask,
        ),
        CommandPaletteEntry(
          icon: AppIcons.refresh,
          title: AppStrings.taskRefresh,
          hint: 'Ctrl R',
          group: AppStrings.quickActions,
          onSelected: _loadTasks,
        ),
        for (final filter in _TaskFilter.values)
          CommandPaletteEntry(
            icon: AppIcons.filter,
            title: '筛选：${filter.label}',
            subtitle: '${_count(filter)} 个任务',
            group: AppStrings.taskOverview,
            onSelected: () => setState(() => _filter = filter),
          ),
        CommandPaletteEntry(
          icon: AppIcons.sort,
          title: _newestFirst ? AppStrings.sortOldest : AppStrings.sortNewest,
          group: AppStrings.taskOverview,
          onSelected: () => setState(() => _newestFirst = !_newestFirst),
        ),
        CommandPaletteEntry(
          icon: AppIcons.overview,
          title: AppStrings.openOverview,
          group: AppStrings.workspaceSection,
          onSelected: () => _navigateSection(ShellSection.overview),
        ),
        CommandPaletteEntry(
          icon: AppIcons.chatMode,
          title: AppStrings.openChat,
          group: AppStrings.workspaceSection,
          onSelected: () => _navigateSection(ShellSection.chat),
        ),
        CommandPaletteEntry(
          icon: AppIcons.settings,
          title: AppStrings.settings,
          group: AppStrings.quickActions,
          onSelected: () => Navigator.of(context).pushNamed(AppRoutes.settings),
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
                  _createTask,
              const SingleActivator(LogicalKeyboardKey.keyR, control: true):
                  _loadTasks,
              const SingleActivator(
                LogicalKeyboardKey.comma,
                control: true,
              ): () => Navigator.of(context)
                  .pushNamed(AppRoutes.settings),
              const SingleActivator(LogicalKeyboardKey.comma, meta: true): () =>
                  Navigator.of(context).pushNamed(AppRoutes.settings),
              const SingleActivator(
                LogicalKeyboardKey.digit1,
                control: true,
              ): () =>
                  _navigateSection(ShellSection.overview),
              const SingleActivator(
                LogicalKeyboardKey.digit2,
                control: true,
              ): () =>
                  _navigateSection(ShellSection.chat),
              const SingleActivator(
                LogicalKeyboardKey.digit3,
                control: true,
              ): () =>
                  _navigateSection(ShellSection.workbench),
            },
            child: Row(
              children: [
                ChatSidebar(
                  section: ShellSection.workbench,
                  activeId: ChatHistoryManager.instance.activeId,
                  onSelect: (conversation) =>
                      openConversationInChat(context, conversation),
                  onNew: () {
                    ChatHistoryManager.instance.newConversation();
                    _navigateSection(ShellSection.chat);
                  },
                  onDelete: (conversation) =>
                      ChatHistoryManager.instance.delete(conversation.id),
                  onWorkbench: () {},
                  onSettings: () =>
                      Navigator.of(context).pushNamed(AppRoutes.settings),
                  onSectionSelected: _navigateSection,
                  onOpenCommandPalette: _openPalette,
                ),
                Expanded(
                  child: Column(
                    children: [
                      _buildHeader(theme),
                      Hairline(),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                          child: Column(
                            children: [
                              _buildStatsBar(theme),
                              const SizedBox(height: 14),
                              Expanded(child: _buildWorkspace()),
                            ],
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 20, 14),
      child: AppPageHeader(
        title: AppStrings.workTitle,
        subtitle:
            '${_tasks.length} ${AppStrings.taskCount} · '
            '${AppStrings.filterActive} ${_count(_TaskFilter.active)} · '
            '${AppStrings.filterCompleted} ${_count(_TaskFilter.completed)}',
        actions: [
          SoftIconButton(
            icon: AppIcons.refresh,
            tooltip: AppStrings.taskRefresh,
            onTap: _loadTasks,
            size: 34,
          ),
          FilledButton.icon(
            onPressed: _createTask,
            icon: AppIcon(AppIcons.add, size: 15),
            label: const Text(AppStrings.newTask),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsBar(ThemeData theme) {
    final scheme = theme.colorScheme;
    final stats = [
      (
        filter: _TaskFilter.all,
        label: AppStrings.filterAll,
        icon: AppIcons.workbenchMode,
        color: scheme.onSurface,
      ),
      (
        filter: _TaskFilter.active,
        label: AppStrings.filterActive,
        icon: AppIcons.pending,
        color: scheme.primary,
      ),
      (
        filter: _TaskFilter.completed,
        label: AppStrings.filterCompleted,
        icon: AppIcons.done,
        color: const Color(0xFF34C759),
      ),
      (
        filter: _TaskFilter.failed,
        label: AppStrings.filterFailed,
        icon: AppIcons.close,
        color: scheme.error,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 700;
        return Row(
          children: [
            for (var i = 0; i < stats.length; i++) ...[
              if (i > 0) SizedBox(width: compact ? 8 : 10),
              Expanded(
                child: _StatTile(
                  label: stats[i].label,
                  value: '${_count(stats[i].filter)}',
                  icon: stats[i].icon,
                  color: stats[i].color,
                  selected: _filter == stats[i].filter,
                  onTap: () => setState(() => _filter = stats[i].filter),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildWorkspace() {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 900) {
          final taskListHeight = (constraints.maxHeight * 0.42)
              .clamp(220.0, 420.0)
              .toDouble();
          return Column(
            children: [
              SizedBox(height: taskListHeight, child: _buildTaskList()),
              const SizedBox(height: 12),
              Expanded(child: _buildDetailPanel(showResultAction: true)),
            ],
          );
        }
        final showResult = constraints.maxWidth >= 1120;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: constraints.maxWidth >= 1400 ? 320 : 290,
              child: _buildTaskList(),
            ),
            const SizedBox(width: 12),
            Expanded(child: _buildDetailPanel(showResultAction: !showResult)),
            if (showResult) ...[
              const SizedBox(width: 12),
              SizedBox(width: 350, child: _buildResultPanel()),
            ],
          ],
        );
      },
    );
  }

  Widget _buildTaskList() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return AppSurface(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 8, 8),
            child: Row(
              children: [
                AppIcon(
                  AppIcons.workbenchMode,
                  size: 15,
                  color: scheme.primary,
                ),
                const SizedBox(width: 7),
                Text(
                  AppStrings.taskList,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 7),
                AppBadge(label: _filter.label, dense: true),
                const Spacer(),
                PopupMenuButton<_TaskFilter>(
                  tooltip: '筛选任务',
                  position: PopupMenuPosition.under,
                  icon: AppIcon(
                    AppIcons.filter,
                    size: 15,
                    color: scheme.onSurfaceVariant,
                  ),
                  onSelected: (filter) => setState(() => _filter = filter),
                  itemBuilder: (context) => [
                    for (final filter in _TaskFilter.values)
                      PopupMenuItem(
                        value: filter,
                        height: 36,
                        child: Row(
                          children: [
                            if (filter == _filter)
                              AppIcon(
                                AppIcons.done,
                                size: 13,
                                color: scheme.primary,
                              )
                            else
                              const SizedBox(width: 13),
                            const SizedBox(width: 8),
                            Text(filter.label),
                            const Spacer(),
                            Text(
                              '${_count(filter)}',
                              style: theme.textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                PopupMenuButton<bool>(
                  tooltip: '排序任务',
                  position: PopupMenuPosition.under,
                  icon: AppIcon(
                    AppIcons.sort,
                    size: 15,
                    color: scheme.onSurfaceVariant,
                  ),
                  onSelected: (newest) => setState(() => _newestFirst = newest),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: true,
                      height: 36,
                      child: Row(
                        children: [
                          if (_newestFirst)
                            AppIcon(
                              AppIcons.done,
                              size: 13,
                              color: scheme.primary,
                            )
                          else
                            const SizedBox(width: 13),
                          const SizedBox(width: 8),
                          const Text(AppStrings.sortNewest),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: false,
                      height: 36,
                      child: Row(
                        children: [
                          if (!_newestFirst)
                            AppIcon(
                              AppIcons.done,
                              size: 13,
                              color: scheme.primary,
                            )
                          else
                            const SizedBox(width: 13),
                          const SizedBox(width: 8),
                          const Text(AppStrings.sortOldest),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value),
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
              decoration: InputDecoration(
                hintText: AppStrings.searchTask,
                prefixIcon: Padding(
                  padding: const EdgeInsets.only(left: 3, right: 2),
                  child: AppIcon(
                    AppIcons.search,
                    size: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 24,
                  minHeight: 24,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 9,
                ),
              ),
            ),
          ),
          Hairline(),
          Expanded(child: _buildTaskListView()),
        ],
      ),
    );
  }

  Widget _buildTaskListView() {
    final theme = Theme.of(context);

    if (_loading) {
      return const Center(child: AppSpinner());
    }
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${AppStrings.loadFailed}: $_error',
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: _loadTasks,
              child: const Text(AppStrings.retry),
            ),
          ],
        ),
      );
    }

    final tasks = _visibleTasks;
    if (tasks.isEmpty) {
      return AppEmptyState(
        icon: AppIcons.inbox,
        title: AppStrings.taskEmptyTitle,
        description: AppStrings.taskEmptyBody,
        compact: true,
        action: TextButton.icon(
          onPressed: _createTask,
          icon: AppIcon(AppIcons.add, size: 14),
          label: const Text(AppStrings.newTask),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(7, 5, 7, 7),
      itemCount: tasks.length,
      itemBuilder: (context, index) {
        final task = tasks[index];
        final selected = task.id == _selectedId;
        final color = _statusColor(task.status);
        return Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.small),
              onTap: () => _selectTask(task.id),
              child: AnimatedContainer(
                duration: AppMotion.fast,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? theme.colorScheme.primary.withValues(alpha: 0.08)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.small),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Center(
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '#${task.id} · ${task.sourceChannel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 12.5,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${task.startedAt} · ${task.sourceTag}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _statusLabel(task.status),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDetailPanel({required bool showResultAction}) {
    final detail = _detail;

    return AppSurface(
      padding: EdgeInsets.zero,
      child: detail == null
          ? AppEmptyState(
              icon: AppIcons.inbox,
              title: _selectedId == null
                  ? AppStrings.taskNoSelection
                  : AppStrings.loadingMessage,
              description: _selectedId == null
                  ? AppStrings.taskNoSelectionBody
                  : null,
              action: _selectedId == null
                  ? FilledButton.icon(
                      onPressed: _createTask,
                      icon: AppIcon(AppIcons.add, size: 15),
                      label: const Text(AppStrings.newTask),
                    )
                  : const AppSpinner(),
            )
          : AnimatedEnter(
              key: ValueKey<int>(detail.id),
              child: _buildDetailContent(detail, showResultAction),
            ),
    );
  }

  Widget _buildDetailContent(InquiryDetail detail, bool showResultAction) {
    final theme = Theme.of(context);
    final triggered = _analysisTriggered.contains(detail.id);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${AppStrings.taskList} #${detail.id}',
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${detail.sourceChannel} · ${detail.startedAt}',
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              AppBadge(
                label: _statusLabel(triggered ? 'analyzing' : detail.status),
                color: _statusColor(triggered ? 'analyzing' : detail.status),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            AppStrings.taskBasicInfo,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: theme.brightness == Brightness.dark
                  ? const Color(0xFF101012)
                  : const Color(0xFFFAFAFC),
              borderRadius: BorderRadius.circular(AppRadius.small),
              border: Border.all(
                color: AppPalette.hairline(theme.brightness == Brightness.dark),
              ),
            ),
            child: Column(
              children: [
                _InfoRow(label: AppStrings.taskIdLabel, value: '#${detail.id}'),
                _InfoRow(
                  label: AppStrings.taskSourceLabel,
                  value: detail.sourceChannel,
                ),
                _InfoRow(
                  label: AppStrings.taskStatusLabel,
                  value: _statusLabel(detail.status),
                ),
                _InfoRow(
                  label: AppStrings.taskStartedAt,
                  value: detail.startedAt,
                ),
                _InfoRow(
                  label: AppStrings.taskVersionLabel,
                  value: 'v${detail.contentVersion}',
                ),
                _InfoRow(
                  label: AppStrings.taskTagLabel,
                  value: detail.sourceTag,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            AppStrings.rawRequest,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 7),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppPalette.fill(theme.brightness == Brightness.dark),
              borderRadius: BorderRadius.circular(AppRadius.small),
              border: Border.all(
                color: AppPalette.hairline(theme.brightness == Brightness.dark),
              ),
            ),
            child: Text(
              detail.rawRequest ?? '—',
              style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            AppStrings.taskTimeline,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          _Timeline(current: triggered ? 2 : _stageIndex(detail.status)),
          const SizedBox(height: 18),
          Wrap(
            spacing: 9,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _triggerAnalysis,
                icon: AppIcon(AppIcons.bolt, size: 15),
                label: const Text(AppStrings.analyzeTask),
              ),
              OutlinedButton.icon(
                onPressed: () => _showResultSheet(context),
                icon: AppIcon(AppIcons.chevronRight, size: 15),
                label: Text(
                  showResultAction
                      ? AppStrings.taskResultOpen
                      : AppStrings.taskResult,
                ),
              ),
              if (!showResultAction)
                TextButton.icon(
                  onPressed: _exportQuote,
                  icon: AppIcon(AppIcons.download, size: 14),
                  label: const Text(AppStrings.exportQuote),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildResultPanel() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return AppSurface(
      padding: EdgeInsets.zero,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AppIcon(AppIcons.chart, size: 15, color: scheme.primary),
                const SizedBox(width: 7),
                Text(
                  AppStrings.taskResult,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                AppBadge(
                  label: AppStrings.modelReady,
                  color: const Color(0xFF34C759),
                  dense: true,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              AppStrings.evidenceChain,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 7),
            const _EvidenceRow(text: '规格字段完整'),
            const _EvidenceRow(text: '来源可追溯'),
            const _EvidenceRow(text: '交叉校验通过'),
            const SizedBox(height: 16),
            Hairline(),
            const SizedBox(height: 14),
            Text(
              AppStrings.conclusion,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '已根据需求生成初步结论，等待规格确认与报价核算。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.65,
              ),
            ),
            const SizedBox(height: 16),
            Hairline(),
            const SizedBox(height: 14),
            Text(
              AppStrings.quoteCard,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            const _InfoRow(label: '物料', value: '待填充'),
            const _InfoRow(label: '数量', value: '待填充'),
            const _InfoRow(label: '预估单价', value: '待核算'),
            const Hairline(),
            const _InfoRow(label: '合计', value: '待核算'),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _exportQuote,
              icon: AppIcon(AppIcons.download, size: 15),
              label: const Text(AppStrings.exportQuote),
            ),
          ],
        ),
      ),
    );
  }

  void _showResultSheet(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, maxHeight: 640),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        AppStrings.taskResult,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    SoftIconButton(
                      icon: AppIcons.close,
                      tooltip: AppStrings.cancel,
                      onTap: () => Navigator.of(dialogContext).pop(),
                      size: 28,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(child: _buildResultPanel()),
                ),
              ],
            ),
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

  int _stageIndex(String status) {
    final value = status.toLowerCase();
    if (value.contains('draft')) return 0;
    if (value.contains('analy')) return 2;
    if (value.contains('complet') || value.contains('done')) return 4;
    return 1;
  }

  /// 状态语义色：完成=绿、进行中=主色、失败=红，其余用次要色。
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

class _StatTile extends StatefulWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String value;
  final String icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_StatTile> createState() => _StatTileState();
}

class _StatTileState extends State<_StatTile> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: widget.selected
                ? widget.color.withValues(alpha: isDark ? 0.16 : 0.08)
                : AppPalette.surface(isDark),
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(
              color: widget.selected
                  ? widget.color.withValues(alpha: 0.35)
                  : AppPalette.hairline(isDark),
              width: 0.8,
            ),
          ),
          child: Row(
            children: [
              AppIcon(widget.icon, size: 14, color: widget.color),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.value,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                        height: 1.1,
                      ),
                    ),
                    Text(
                      widget.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 78,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EvidenceRow extends StatelessWidget {
  const _EvidenceRow({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          AppIcon(AppIcons.done, size: 14, color: const Color(0xFF34C759)),
          const SizedBox(width: 7),
          Text(text, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// 带连接线的状态时间线：进度线用 AnimatedPositioned 平滑推进，
/// 只在状态变化时触发一次动画，不会每帧重排。
class _Timeline extends StatelessWidget {
  const _Timeline({required this.current});

  final int current;

  static const List<String> stages = <String>[
    '创建',
    '字段确认',
    '检索召回',
    '分析生成',
    '完成',
  ];
  static const double rowHeight = 36;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final lineHeight = (stages.length - 1) * rowHeight;
    final progress =
        (current / (stages.length - 1)).clamp(0.0, 1.0) * lineHeight;

    return RepaintBoundary(
      child: SizedBox(
        height: stages.length * rowHeight,
        child: Stack(
          children: [
            Positioned(
              left: 9,
              top: (rowHeight - 2) / 2,
              width: 2,
              height: lineHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.outlineVariant.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
            AnimatedPositioned(
              duration: AppMotion.normal,
              curve: AppMotion.standard,
              left: 9,
              top: (rowHeight - 2) / 2,
              width: 2,
              height: progress,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
            for (var i = 0; i < stages.length; i++)
              Positioned(
                top: i * rowHeight,
                left: 0,
                right: 0,
                height: rowHeight,
                child: Row(
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i <= current
                            ? scheme.primary
                            : scheme.surfaceContainerHigh,
                        border: Border.all(
                          color: i <= current
                              ? scheme.primary
                              : scheme.outlineVariant,
                        ),
                      ),
                      child: i < current
                          ? Center(
                              child: AppIcon(
                                AppIcons.done,
                                size: 11,
                                color: Colors.white,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 11),
                    Text(
                      stages[i],
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: i <= current
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                        fontWeight: i == current
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
