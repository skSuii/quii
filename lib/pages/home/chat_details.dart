import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/manager/font_manager.dart';
import 'package:quote/pages/home/chat_message.dart';

/// 可折叠的思考过程块。
class ReasoningBlock extends StatefulWidget {
  const ReasoningBlock({super.key, required this.text, this.streaming = false});

  final String text;
  final bool streaming;

  @override
  State<ReasoningBlock> createState() => _ReasoningBlockState();
}

class _ReasoningBlockState extends State<ReasoningBlock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: <Widget>[
                  AppIcon(AppIcons.bolt, size: 14, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.streaming
                          ? AppStrings.thinkingNow
                          : AppStrings.thinkingDone,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (widget.streaming)
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.primary,
                      ),
                    ),
                  const SizedBox(width: 6),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: AppDurations.toggleAnimation,
            alignment: Alignment.topCenter,
            child: _expanded || widget.streaming
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: SelectableText(
                      widget.text,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.7,
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// 单条工具调用：显示具体工具名、参数与返回结果，可展开看详情。
class ToolCallTile extends StatefulWidget {
  const ToolCallTile({super.key, required this.record});

  final ChatToolRecord record;

  @override
  State<ToolCallTile> createState() => _ToolCallTileState();
}

class _ToolCallTileState extends State<ToolCallTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = toolLabel(widget.record.name);
    final done = widget.record.finished;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        children: <Widget>[
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: done
                          ? scheme.primaryContainer
                          : scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Center(
                      child: AppIcon(
                        done ? AppIcons.done : AppIcons.pending,
                        size: 13,
                        color: done
                            ? scheme.onPrimaryContainer
                            : scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    done ? AppStrings.toolDone : AppStrings.toolRunning,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: done ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: AppDurations.toggleAnimation,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        _DetailLine(
                          label: AppStrings.toolArguments,
                          value: prettyJson(widget.record.arguments),
                        ),
                        if (done)
                          _DetailLine(
                            label: AppStrings.toolResult,
                            value: widget.record.result,
                          ),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          SelectableText(
            value.isEmpty ? '—' : value,
            maxLines: 6,
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// 把工具名翻译成用户能看懂的标签，并保留具体名称。
String toolLabel(String name) {
  final labels = <String, String>{
    'create_inquiry': '创建询价任务',
    'list_inquiries': '查询任务列表',
    'get_inquiry': '查看任务详情',
    'open_workbench': '打开工作台',
    'search_files': '搜索本地文件',
    'read_file': '读取本地文件',
    'search_file_content': '检索文件内容',
    'web_search': '联网搜索',
  };
  final label = labels[name];
  return label == null ? name : '$label · $name';
}

/// 格式化工具参数 JSON，失败时原样显示。
String prettyJson(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return '—';
  try {
    final decoded = jsonDecode(text);
    return const JsonEncoder.withIndent('  ').convert(decoded);
  } on FormatException {
    return text;
  }
}

/// 输出速度（token/s）：按输出 token ÷ 耗时计算，流式期间实时增长。
double tokensPerSecond(ChatStats stats) {
  if (stats.durationMs <= 0) return 0;
  return stats.completionTokens * 1000 / stats.durationMs;
}

/// 速度文案：常规保留一位小数，极快时取整避免按钮过宽。
String formatTokenRate(ChatStats stats) {
  final rate = tokensPerSecond(stats);
  if (rate <= 0) return '0.0';
  return rate >= 100 ? rate.toStringAsFixed(0) : rate.toStringAsFixed(1);
}

/// 输入框右侧的速度按钮：显示 token/s，点击后在弹窗中查看对话详情。
///
/// 不再在输入框内展开面板，避免像抽屉一样挤占对话空间。
class RunDetailsPanel extends StatelessWidget {
  const RunDetailsPanel({
    super.key,
    required this.stats,
    this.statsProvider,
    this.reasoningEffort,
    this.onReasoningEffortChanged,
    this.reasoningEnabled = true,
  });

  final ChatStats stats;

  /// 弹窗打开期间读取最新统计；流式生成时明细会随之刷新。
  final ChatStats Function()? statsProvider;

  /// 当前思考强度；与 [onReasoningEffortChanged] 一起提供时在弹窗中展示设置。
  final LlmReasoningEffort? reasoningEffort;
  final ValueChanged<LlmReasoningEffort>? onReasoningEffortChanged;

  /// 生成过程中禁用调整，避免影响正在进行的请求。
  final bool reasoningEnabled;

  Future<void> _showDetails(BuildContext context) {
    final provider = statsProvider;
    return showDialog<void>(
      context: context,
      builder: (context) => _RunDetailsDialog(
        stats: stats,
        statsProvider: provider,
        reasoningEffort: reasoningEffort,
        onReasoningEffortChanged: onReasoningEffortChanged,
        reasoningEnabled: reasoningEnabled,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Tooltip(
      message: AppStrings.runDetailsTitle,
      child: TextButton.icon(
        onPressed: () => _showDetails(context),
        icon: AppIcon(AppIcons.bolt, size: 13),
        label: Text('${formatTokenRate(stats)} t/s'),
        style: TextButton.styleFrom(
          foregroundColor: scheme.onSurfaceVariant,
          backgroundColor: scheme.surfaceContainerHigh,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(0, 32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: theme.textTheme.labelSmall,
        ),
      ),
    );
  }
}

/// 对话详情弹窗：耗时、输出速度、输入 / 输出 / 缓存命中 / 总量，
/// 以及思考强度设置（从输入框工具栏移到这里）。
class _RunDetailsDialog extends StatefulWidget {
  const _RunDetailsDialog({
    required this.stats,
    this.statsProvider,
    this.reasoningEffort,
    this.onReasoningEffortChanged,
    this.reasoningEnabled = true,
  });

  final ChatStats stats;
  final ChatStats Function()? statsProvider;
  final LlmReasoningEffort? reasoningEffort;
  final ValueChanged<LlmReasoningEffort>? onReasoningEffortChanged;
  final bool reasoningEnabled;

  @override
  State<_RunDetailsDialog> createState() => _RunDetailsDialogState();
}

class _RunDetailsDialogState extends State<_RunDetailsDialog> {
  Timer? _ticker;
  late LlmReasoningEffort _effort =
      widget.reasoningEffort ?? LlmReasoningEffort.medium;

  @override
  void initState() {
    super.initState();
    if (widget.statsProvider != null) {
      _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.statsProvider?.call() ?? widget.stats;
    final hasStats =
        stats.durationMs > 0 ||
        stats.promptTokens > 0 ||
        stats.completionTokens > 0;
    return AlertDialog(
      title: const Text(AppStrings.runDetailsTitle),
      content: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (hasStats) ...[
              _StatRow(
                label: AppStrings.statDuration,
                value: _duration(stats.durationMs),
              ),
              _StatRow(
                label: AppStrings.statOutputSpeed,
                value: '${formatTokenRate(stats)} t/s',
              ),
              _StatRow(
                label: AppStrings.statInputTokens,
                value: _compactTokens(stats.promptTokens),
              ),
              _StatRow(
                label: AppStrings.statOutputTokens,
                value: _compactTokens(stats.completionTokens),
              ),
              _StatRow(
                label: AppStrings.statCacheHit,
                value: _compactTokens(stats.cachedTokens),
              ),
              _StatRow(
                label: AppStrings.statCacheRate,
                value: '${cacheHitRate(stats)}%',
              ),
              _StatRow(
                label: AppStrings.statTotalTokens,
                value: _compactTokens(stats.totalTokens),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  AppStrings.runDetailsEmpty,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (widget.onReasoningEffortChanged != null) ...[
              const Divider(height: 22),
              Row(
                children: <Widget>[
                  Text(
                    AppStrings.reasoningEffortLabel,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _effort.label,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              Slider(
                value: LlmReasoningEffort.values.indexOf(_effort).toDouble(),
                max: (LlmReasoningEffort.values.length - 1).toDouble(),
                divisions: LlmReasoningEffort.values.length - 1,
                label: _effort.label,
                onChanged: widget.reasoningEnabled
                    ? (value) {
                        final next = LlmReasoningEffort.values[value.round()];
                        setState(() => _effort = next);
                        widget.onReasoningEffortChanged?.call(next);
                      }
                    : null,
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(AppStrings.confirmAction),
        ),
      ],
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const Spacer(),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

String _compactTokens(int value) {
  if (value < 1000) return '$value';
  return '${(value / 1000).toStringAsFixed(1)}k';
}

/// 缓存命中率：命中 token 占输入 token 的百分比。
int cacheHitRate(ChatStats stats) {
  if (stats.promptTokens <= 0 || stats.cachedTokens <= 0) return 0;
  final rate = (stats.cachedTokens * 100 / stats.promptTokens).round();
  return rate.clamp(0, 100);
}

/// 对话中的上下文占用量徽标。
class ContextBadge extends StatelessWidget {
  const ContextBadge({super.key, required this.tokens});

  final int tokens;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '${AppStrings.statContext} ${tokens >= 1000 ? '${(tokens / 1000).toStringAsFixed(1)}k' : tokens}',
        style: theme.textTheme.labelSmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

String _duration(int ms) {
  if (ms < 1000) return '$ms ms';
  final seconds = ms / 1000;
  if (seconds < 60) return '${seconds.toStringAsFixed(1)} 秒';
  return '${seconds ~/ 60} 分 ${(seconds % 60).round()} 秒';
}

/// 轻量 Markdown 文本：处理模型常见的加粗 / 斜体 / 行内代码 /
/// 列表 / 引用 / 分隔线，避免把 `**` 和 `---` 原样显示出来。
///
/// 不引入第三方包，只覆盖对话里实际出现的语法；字体沿用全局 FontManager。
class MarkdownText extends StatelessWidget {
  const MarkdownText({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final base =
        theme.textTheme.bodyMedium?.copyWith(
          fontFamily: FontManager.instance.family,
          fontSize: 13.5,
          height: 1.65,
          letterSpacing: 0.1,
        ) ??
        TextStyle(
          fontFamily: FontManager.instance.family,
          fontSize: 13.5,
          height: 1.65,
        );

    final lines = text.split('\n');
    final children = <Widget>[];
    for (final raw in lines) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        children.add(const SizedBox(height: 6));
        continue;
      }
      final trimmed = line.trimLeft();
      if (trimmed == '---' || trimmed == '***' || trimmed == '___') {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Divider(height: 1, color: scheme.outlineVariant),
          ),
        );
        continue;
      }
      final quote = trimmed.startsWith('> ');
      final bullet = trimmed.startsWith('- ') || trimmed.startsWith('* ');
      final content = quote
          ? trimmed.substring(2)
          : bullet
          ? trimmed.substring(2)
          : trimmed;
      final style = base.copyWith(
        color: quote ? scheme.onSurfaceVariant : base.color,
        fontStyle: quote ? FontStyle.italic : FontStyle.normal,
      );

      children.add(
        Container(
          margin: quote
              ? const EdgeInsets.only(left: 10, bottom: 2)
              : const EdgeInsets.only(bottom: 2),
          padding: quote
              ? const EdgeInsets.only(left: 10)
              : bullet
              ? const EdgeInsets.only(left: 4)
              : EdgeInsets.zero,
          decoration: quote
              ? BoxDecoration(
                  border: Border(
                    left: BorderSide(color: scheme.outlineVariant, width: 2),
                  ),
                )
              : null,
          child: SelectableText.rich(
            TextSpan(
              children: <InlineSpan>[
                if (bullet)
                  TextSpan(
                    text: '•  ',
                    style: TextStyle(color: scheme.primary),
                  ),
                ..._inlineSpans(content, style, scheme),
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

List<InlineSpan> _inlineSpans(String text, TextStyle base, ColorScheme scheme) {
  final spans = <InlineSpan>[];
  final pattern = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`|\*[^*]+\*)');
  var cursor = 0;
  for (final match in pattern.allMatches(text)) {
    if (match.start > cursor) {
      spans.add(
        TextSpan(text: text.substring(cursor, match.start), style: base),
      );
    }
    final token = match.group(0)!;
    if (token.startsWith('**') && token.endsWith('**')) {
      spans.add(
        TextSpan(
          text: token.substring(2, token.length - 2),
          style: base.copyWith(fontWeight: FontWeight.w700),
        ),
      );
    } else if (token.startsWith('`') && token.endsWith('`')) {
      spans.add(
        TextSpan(
          text: token.substring(1, token.length - 1),
          style: base.copyWith(
            fontFamily: 'monospace',
            color: scheme.primary,
            backgroundColor: scheme.surfaceContainerHigh,
          ),
        ),
      );
    } else {
      spans.add(
        TextSpan(
          text: token.substring(1, token.length - 1),
          style: base.copyWith(fontStyle: FontStyle.italic),
        ),
      );
    }
    cursor = match.end;
  }
  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor), style: base));
  }
  if (spans.isEmpty) spans.add(TextSpan(text: text, style: base));
  return spans;
}
