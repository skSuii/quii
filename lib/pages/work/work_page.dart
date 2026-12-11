import 'package:material_ui/material_ui.dart';
import 'package:quote/api/api_client.dart';
import 'package:quote/components/animated_enter.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/system_app_bar.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/routes/app_routes.dart';
import 'package:quote/src/rust/api/dto.dart' show InquiryDetail, InquirySummary;

/// 工作台系统：任务列表（左）+ 任务详情（中）+ 结果与报价（右）。
///
/// 与聊天系统相互独立，拥有自己的路由（AppRoutes.work）、顶栏与状态；
/// 数据来自 [ApiClient] 的既有询价任务接口。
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
        if (tasks.isEmpty || !tasks.any((t) => t.id.toInt() == _selectedId)) {
          _selectedId = tasks.isEmpty ? null : tasks.first.id.toInt();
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${AppStrings.loadFailed}: $error')),
      );
    }
  }

  List<InquirySummary> get _filteredTasks {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return _tasks;
    return _tasks.where((task) {
      return task.id.toString().contains(query) ||
          task.sourceChannel.toLowerCase().contains(query) ||
          task.status.toLowerCase().contains(query) ||
          task.sourceTag.toLowerCase().contains(query);
    }).toList();
  }

  void _triggerAnalysis() {
    final id = _selectedId;
    if (id == null) return;
    setState(() => _analysisTriggered.add(id));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(AppStrings.analysisSubmitted)),
    );
  }

  void _exportQuote() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(AppStrings.exportSoon)),
    );
  }

  /// 切回对话系统：若工作台是压栈打开的则直接返回，否则替换为对话页。
  void _openChat() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacementNamed(AppRoutes.chat);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: SystemAppBar(
        title: AppStrings.workTitle,
        extraActions: [
          IconButton(
            tooltip: AppStrings.switchToChat,
            icon: AppIcon(AppIcons.chatMode),
            onPressed: _openChat,
          ),
        ],
      ),
      body: Padding(
        padding: EdgeInsets.all(MediaQuery.sizeOf(context).width >= 1200 ? 24 : 16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final roomy = constraints.maxWidth >= 1200;
            if (constraints.maxWidth < 900) {
              // 窄屏：任务列表折叠上方（按可用高度比例取高，避免 magic number），
              // 任务详情占满剩余空间并可滚动。
              final taskListHeight =
                  (constraints.maxHeight * 0.42).clamp(240.0, 460.0).toDouble();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: taskListHeight, child: _buildTaskList()),
                  const Divider(height: 32),
                  Expanded(child: _buildDetailPanel()),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: roomy ? 300 : 280, child: _buildTaskList()),
                const VerticalDivider(width: 1),
                Expanded(child: _buildDetailPanel()),
                const VerticalDivider(width: 1),
                SizedBox(width: roomy ? 360 : 320, child: _buildResultPanel()),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTaskList() {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            AppIcon(
              AppIcons.workbenchMode,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Text(AppStrings.taskList, style: theme.textTheme.titleMedium),
            const Spacer(),
            IconButton(
              tooltip: AppStrings.refresh,
              icon: AppIcon(AppIcons.refresh, size: 18),
              onPressed: _loadTasks,
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _searchController,
          onChanged: (value) => setState(() => _query = value),
          decoration: InputDecoration(
            hintText: AppStrings.searchTask,
            prefixIcon: AppIcon(AppIcons.search, size: 18),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(child: _buildTaskListView()),
      ],
    );
  }

  Widget _buildTaskListView() {
    final theme = Theme.of(context);

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${AppStrings.loadFailed}: $_error',
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            TextButton(
              onPressed: _loadTasks,
              child: const Text(AppStrings.retry),
            ),
          ],
        ),
      );
    }

    final tasks = _filteredTasks;
    if (tasks.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              AppIcons.inbox,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 8),
            Text(
              AppStrings.noTasks,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      itemCount: tasks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final task = tasks[index];
        final selected = task.id.toInt() == _selectedId;
        return Card(
          margin: EdgeInsets.zero,
          color: selected ? theme.colorScheme.primaryContainer : null,
          child: Stack(
            children: [
              // 选中态左侧强调条：比整块变色更克制，也便于快速定位。
              if (selected)
                Positioned(
                  left: 0,
                  top: 10,
                  bottom: 10,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: const BorderRadius.horizontal(
                        right: Radius.circular(2),
                      ),
                    ),
                  ),
                ),
              ListTile(
                selected: selected,
                onTap: () => _selectTask(task.id.toInt()),
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: selected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.surfaceContainerHighest,
                  child: Text(
                    '${task.id}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: selected
                          ? theme.colorScheme.onPrimary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                title: Text(
                  '${AppStrings.taskList} #${task.id}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '${task.sourceChannel} · ${_statusLabel(task.status)}',
                  style: theme.textTheme.bodySmall,
                ),
                trailing: AppIcon(
                  AppIcons.chevronRight,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDetailPanel() {
    final theme = Theme.of(context);
    final detail = _detail;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: _selectedId == null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon(
                      AppIcons.inbox,
                      size: 44,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      AppStrings.selectTask,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              )
            : detail == null
                ? const Center(child: CircularProgressIndicator())
                : AnimatedEnter(
                    key: ValueKey<int>(detail.id.toInt()),
                    child: _buildDetailContent(detail),
                  ),
      ),
    );
  }

  Widget _buildDetailContent(InquiryDetail detail) {
    final theme = Theme.of(context);
    final triggered = _analysisTriggered.contains(detail.id.toInt());

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${AppStrings.taskList} #${detail.id}',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              _StatusChip(
                label: _statusLabel(triggered ? 'analyzing' : detail.status),
                color: _statusColor(triggered ? 'analyzing' : detail.status),
                icon: triggered ? AppIcons.pending : AppIcons.done,
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            '基础信息',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          _InfoRow(label: '任务编号', value: '#${detail.id}'),
          _InfoRow(label: '来源渠道', value: detail.sourceChannel),
          _InfoRow(label: '当前状态', value: _statusLabel(detail.status)),
          _InfoRow(label: '开始时间', value: detail.startedAt),
          _InfoRow(label: '内容版本', value: 'v${detail.contentVersion}'),
          _InfoRow(label: '来源标签', value: detail.sourceTag),
          _InfoRow(
            label: AppStrings.rawRequest,
            value: detail.rawRequest ?? '—',
          ),
          const SizedBox(height: 20),
          Text(
            AppStrings.taskTimeline,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          _Timeline(current: triggered ? 2 : _stageIndex(detail.status)),
          const SizedBox(height: 20),
          Row(
            children: [
              FilledButton.icon(
                onPressed: _triggerAnalysis,
                icon: AppIcon(AppIcons.bolt, size: 18),
                label: const Text(AppStrings.analyzeTask),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: () => _showResultSheet(context),
                icon: AppIcon(AppIcons.chevronRight, size: 18),
                label: const Text(AppStrings.taskResult),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildResultPanel() {
    final theme = Theme.of(context);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            AppStrings.taskResult,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AppIcon(
                        AppIcons.done,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        AppStrings.evidenceChain,
                        style: theme.textTheme.titleSmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const _EvidenceRow(text: '规格字段完整'),
                  const _EvidenceRow(text: '来源可追溯'),
                  const _EvidenceRow(text: '交叉校验通过'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStrings.conclusion,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '已根据需求生成初步结论，等待规格确认与报价核算。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStrings.quoteCard,
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  const _InfoRow(label: '物料', value: '待填充'),
                  const _InfoRow(label: '数量', value: '待填充'),
                  const _InfoRow(label: '预估单价', value: '待核算'),
                  const Divider(height: 16),
                  const _InfoRow(label: '合计', value: '待核算'),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _exportQuote,
                      icon: AppIcon(AppIcons.export, size: 18),
                      label: const Text(AppStrings.exportQuote),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showResultSheet(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(AppStrings.taskResult),
        content: SizedBox(
          width: 360,
          child: _buildResultPanel(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text(AppStrings.cancel),
          ),
        ],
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
      return Colors.green.shade600;
    }
    if (value.contains('analy')) return scheme.primary;
    return scheme.onSurfaceVariant;
  }
}

/// 带语义色的状态标签，替代默认 Chip 的灰色外观。
class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.color,
    required this.icon,
  });

  final String label;
  final Color color;
  final String icon;

  @override
  Widget build(BuildContext context) {
    return Chip(
      avatar: AppIcon(icon, size: 14, color: color),
      label: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      backgroundColor: color.withValues(alpha: 0.12),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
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
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(value, style: theme.textTheme.bodyMedium),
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
          AppIcon(
            AppIcons.done,
            size: 16,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 8),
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
            // 底线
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
            // 已完成进度线
            AnimatedPositioned(
              duration: AnimationManager.progressLineDuration,
              curve: AnimationManager.emphasizedCurve,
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
                      child: AppIcon(
                        i < current
                            ? AppIcons.done
                            : (i == current ? AppIcons.pending : AppIcons.inbox),
                        size: 12,
                        color: i <= current
                            ? scheme.onPrimary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 12),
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
