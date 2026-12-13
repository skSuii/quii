import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quote/api/api_client.dart';
import 'package:quote/api/models.dart'
    show InquiryDetail, InquirySummary, TaskRunInfo;
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/ui/apple_controls.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/pages/work/create_task_dialog.dart';
import 'package:quote/pages/work/task_status.dart';
import 'package:quote/theme/design_system.dart';

/// 对话内工作区的选择状态。
///
/// 对话里创建任务后调用 [open]，工作区面板会切到该任务；面板本身不自动
/// 选中任何任务，也不会替用户触发分析。
class ChatWorkspaceController extends ChangeNotifier {
  int? _inquiryId;

  int? get inquiryId => _inquiryId;

  void open(int id) {
    if (_inquiryId == id) return;
    _inquiryId = id;
    notifyListeners();
  }

  void clear() {
    if (_inquiryId == null) return;
    _inquiryId = null;
    notifyListeners();
  }
}

/// 对话右侧的工作区：一单一世界，只处理当前选中的任务。
///
/// 与工作台队列不同，这里没有统计、筛选和自动选中；所有操作都由用户
/// 触发：选任务、刷新、分析、复制、查看运行结果。
class ChatWorkspacePanel extends StatefulWidget {
  const ChatWorkspacePanel({
    super.key,
    required this.controller,
    this.onClose,
    this.inDialog = false,
  });

  final ChatWorkspaceController controller;
  final VoidCallback? onClose;
  final bool inDialog;

  @override
  State<ChatWorkspacePanel> createState() => _ChatWorkspacePanelState();
}

class _ChatWorkspacePanelState extends State<ChatWorkspacePanel> {
  List<InquirySummary> _tasks = <InquirySummary>[];
  int? _selectedId;
  InquiryDetail? _detail;
  TaskRunInfo? _run;
  bool _loadingTasks = true;
  bool _detailLoading = false;
  bool _runBusy = false;
  Object? _tasksError;
  String? _runError;
  int _requestSeq = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadTasks();
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    final id = widget.controller.inquiryId;
    if (id == null) {
      setState(() {
        _selectedId = null;
        _detail = null;
        _run = null;
        _runError = null;
      });
      return;
    }
    _selectTask(id);
  }

  Future<void> _loadTasks() async {
    setState(() {
      _loadingTasks = true;
      _tasksError = null;
    });
    try {
      final tasks = await ApiClient.instance.listInquiries(limit: 100);
      if (!mounted) return;
      setState(() {
        _tasks = tasks;
        _loadingTasks = false;
      });
      final pending = widget.controller.inquiryId;
      if (pending != null && pending != _selectedId) {
        await _selectTask(pending);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _tasksError = error;
        _loadingTasks = false;
      });
    }
  }

  Future<void> _selectTask(int id) async {
    if (_selectedId == id && _detail != null) return;
    setState(() {
      _selectedId = id;
      _detail = null;
      _run = null;
      _runError = null;
      _detailLoading = true;
    });
    await _loadDetail(id);
  }

  Future<void> _loadDetail(int id) async {
    final seq = ++_requestSeq;
    if (!_detailLoading) setState(() => _detailLoading = true);
    try {
      final detail = await ApiClient.instance.getInquiry(id);
      if (!mounted || seq != _requestSeq || _selectedId != id) return;
      setState(() {
        _detail = detail;
        _detailLoading = false;
      });
    } catch (error) {
      if (!mounted || seq != _requestSeq || _selectedId != id) return;
      setState(() => _detailLoading = false);
      _toast('${AppStrings.loadFailed}: ${_message(error)}');
    }
  }

  Future<void> _createTask() async {
    final id = await showCreateTaskDialog(context);
    if (!mounted || id == null) return;
    await _loadTasks();
    if (!mounted) return;
    widget.controller.open(id);
  }

  Future<void> _analyze() async {
    final id = _selectedId;
    if (id == null || _runBusy) return;
    setState(() {
      _runBusy = true;
      _runError = null;
    });
    try {
      final run = await ApiClient.instance.analyzeInquiry(id);
      if (!mounted || _selectedId != id) return;
      setState(() => _run = run);
      _toast(AppStrings.analysisSubmitted);
      await _pollRun(id, run.id);
    } catch (error) {
      if (!mounted || _selectedId != id) return;
      setState(() => _runError = _message(error));
    } finally {
      if (mounted) setState(() => _runBusy = false);
    }
  }

  Future<void> _pollRun(int inquiryId, int runId) async {
    for (var attempt = 0; attempt < 90; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted || _selectedId != inquiryId) return;
      try {
        final run = await ApiClient.instance.getTaskRun(runId);
        if (!mounted || _selectedId != inquiryId) return;
        setState(() => _run = run);
        if (isRunTerminal(run.state)) {
          _toast(
            run.state.toLowerCase() == 'succeeded'
                ? AppStrings.analysisDone
                : AppStrings.analysisFailed,
          );
          await _loadDetail(inquiryId);
          return;
        }
      } catch (error) {
        if (!mounted || _selectedId != inquiryId) return;
        setState(() => _runError = _message(error));
        return;
      }
    }
    if (mounted && _selectedId == inquiryId) {
      setState(() => _runError = AppStrings.runPollTimeout);
    }
  }

  Future<void> _refreshRun() async {
    final run = _run;
    if (run == null) return;
    try {
      final updated = await ApiClient.instance.getTaskRun(run.id);
      if (!mounted) return;
      setState(() => _run = updated);
      if (isRunTerminal(updated.state) && _selectedId != null) {
        await _loadDetail(_selectedId!);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _runError = _message(error));
    }
  }

  Future<void> _copyRequest() async {
    final text = _detail?.rawRequest;
    if (text == null || text.isEmpty) {
      _toast(AppStrings.taskNoRequest);
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _toast(AppStrings.copySuccess);
  }

  String _message(Object error) =>
      error is ApiException ? error.message : '$error';

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String? _prettyJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(raw));
    } catch (_) {
      return raw;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildHeader(theme),
        Hairline(),
        _buildSelector(theme),
        Hairline(),
        Expanded(child: _buildBody(theme)),
      ],
    );

    if (widget.inDialog) {
      return AppSurface(padding: EdgeInsets.zero, child: content);
    }
    return ColoredBox(color: AppPalette.surface(isDark), child: content);
  }

  Widget _buildHeader(ThemeData theme) {
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 9, widget.onClose == null ? 10 : 6, 9),
      child: Row(
        children: [
          AppIcon(
            AppIcons.workbenchMode,
            size: 15,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              AppStrings.workspaceTitle,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          SoftIconButton(
            icon: AppIcons.refresh,
            tooltip: AppStrings.taskRefresh,
            onTap: _loadTasks,
            size: 28,
            iconSize: 14,
          ),
          SoftIconButton(
            icon: AppIcons.add,
            tooltip: AppStrings.newTask,
            onTap: _createTask,
            size: 28,
            iconSize: 14,
          ),
          if (widget.onClose != null)
            SoftIconButton(
              icon: AppIcons.close,
              tooltip: AppStrings.workspaceClose,
              onTap: widget.onClose,
              size: 28,
              iconSize: 14,
            ),
        ],
      ),
    );
  }

  Widget _buildSelector(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    if (_loadingTasks) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(child: AppSpinner(size: 14)),
      );
    }
    if (_tasksError != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${AppStrings.loadFailed}: ${_message(_tasksError!)}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
            TextButton(
              onPressed: _loadTasks,
              child: const Text(AppStrings.retry),
            ),
          ],
        ),
      );
    }

    final value = _tasks.any((task) => task.id == _selectedId)
        ? _selectedId
        : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: AppPalette.fill(isDark),
          borderRadius: BorderRadius.circular(AppRadius.small),
          border: Border.all(color: AppPalette.hairline(isDark)),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<int>(
            value: value,
            isExpanded: true,
            isDense: true,
            hint: Text(
              AppStrings.workspaceSelectHint,
              style: theme.textTheme.bodySmall,
            ),
            icon: RotatedBox(
              quarterTurns: 1,
              child: AppIcon(
                AppIcons.chevronRight,
                size: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            items: [
              for (final task in _tasks)
                DropdownMenuItem<int>(
                  value: task.id,
                  child: Text(
                    '#${task.id} · ${task.sourceChannel} · '
                    '${taskStatusLabel(task.status)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
            ],
            onChanged: (id) {
              if (id != null) widget.controller.open(id);
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    final detail = _detail;
    if (_detailLoading && detail == null) {
      return const Center(child: AppSpinner());
    }
    if (detail == null) {
      return AppEmptyState(
        icon: AppIcons.workbenchMode,
        title: _selectedId == null
            ? AppStrings.workspaceEmptyTitle
            : AppStrings.taskEmptyTitle,
        description: _selectedId == null
            ? AppStrings.workspaceEmptyBody
            : AppStrings.taskEmptyBody,
        action: _selectedId == null
            ? FilledButton.icon(
                onPressed: _createTask,
                icon: AppIcon(AppIcons.add, size: 14),
                label: const Text(AppStrings.newTask),
              )
            : TextButton(
                onPressed: () => _loadDetail(_selectedId!),
                child: const Text(AppStrings.retry),
              ),
      );
    }

    final isDark = theme.brightness == Brightness.dark;
    final color = taskStatusColor(theme, detail.status);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '#${detail.id} · ${detail.sourceChannel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 8),
              AppBadge(
                label: taskStatusLabel(detail.status),
                color: color,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '${detail.startedAt} · v${detail.contentVersion}'
            '${detail.sourceTag.isEmpty ? '' : ' · ${detail.sourceTag}'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall,
          ),
          const SizedBox(height: 14),
          _SectionLabel(icon: AppIcons.edit, text: AppStrings.rawRequest),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppPalette.fill(isDark),
              borderRadius: BorderRadius.circular(AppRadius.small),
              border: Border.all(color: AppPalette.hairline(isDark)),
            ),
            child: Text(
              detail.rawRequest ?? AppStrings.taskNoRequest,
              style: theme.textTheme.bodySmall?.copyWith(height: 1.55),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilledButton.icon(
                onPressed: _runBusy ? null : _analyze,
                icon: _runBusy
                    ? const AppSpinner(size: 12, color: Colors.white)
                    : AppIcon(AppIcons.bolt, size: 14),
                label: Text(
                  _runBusy ? AppStrings.analyzeRunning : AppStrings.analyzeTask,
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _loadDetail(detail.id),
                icon: AppIcon(AppIcons.refresh, size: 14),
                label: const Text(AppStrings.refreshDetail),
              ),
              TextButton.icon(
                onPressed: _copyRequest,
                icon: AppIcon(AppIcons.copy, size: 13),
                label: const Text(AppStrings.copyRequest),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            AppStrings.workbenchManualHint,
            style: theme.textTheme.labelSmall,
          ),
          const SizedBox(height: 14),
          Hairline(),
          const SizedBox(height: 12),
          _buildRunSection(theme),
          const SizedBox(height: 14),
          Hairline(),
          const SizedBox(height: 12),
          _SectionLabel(icon: AppIcons.chart, text: AppStrings.evidenceChain),
          const SizedBox(height: 4),
          AppEmptyState(
            icon: AppIcons.inbox,
            title: AppStrings.evidenceEmptyTitle,
            description: AppStrings.evidenceEmptyBody,
            compact: true,
          ),
        ],
      ),
    );
  }

  Widget _buildRunSection(ThemeData theme) {
    final run = _run;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _SectionLabel(icon: AppIcons.bolt, text: AppStrings.runPanelTitle),
            const Spacer(),
            if (_runBusy) const AppSpinner(size: 12),
          ],
        ),
        const SizedBox(height: 8),
        if (run == null)
          Text(AppStrings.runEmptyBody, style: theme.textTheme.bodySmall)
        else ...[
          Row(
            children: [
              AppBadge(
                label: runStateLabel(run.state),
                color: runStateColor(theme, run.state),
                dense: true,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '#${run.id} · ${run.traceId}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall,
                ),
              ),
              TextButton(
                onPressed: _refreshRun,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 28),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                child: const Text(AppStrings.runRefresh),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _MetaLine(
            label: AppStrings.runStateLabel,
            value: runStateLabel(run.state),
          ),
          _MetaLine(
            label: AppStrings.runAttemptsLabel,
            value: '${run.attempts}',
          ),
          if (run.createdAt.isNotEmpty)
            _MetaLine(
              label: AppStrings.runCreatedAtLabel,
              value: run.createdAt,
            ),
          if (run.errorCode != null)
            _MetaLine(label: AppStrings.runErrorLabel, value: run.errorCode!),
          if (run.candidateJson != null &&
              run.candidateJson!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              AppStrings.runCandidateTitle,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 5),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: AppPalette.fill(theme.brightness == Brightness.dark),
                borderRadius: BorderRadius.circular(AppRadius.small),
              ),
              child: SelectableText(
                _prettyJson(run.candidateJson) ?? run.candidateJson!,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ],
        if (_runError != null) ...[
          const SizedBox(height: 8),
          Text(
            _runError!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.icon, required this.text});

  final String icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(icon, size: 13, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 5),
        Text(
          text,
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(label, style: theme.textTheme.labelSmall),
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
