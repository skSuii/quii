import 'package:material_ui/material_ui.dart';

/// 任务与运行状态的统一文案 / 语义色。
///
/// 概览和工作台共用这一份映射，避免两个页面出现不一致的状态名称。

String taskStatusLabel(String status) => switch (status.toLowerCase()) {
  'draft' => '草稿',
  'created' || 'new' => '已创建',
  'analyzing' => '分析中',
  'completed' || 'done' => '已完成',
  'failed' => '失败',
  _ => status,
};

bool isTaskCompleted(String status) {
  final value = status.toLowerCase();
  return value.contains('complet') || value.contains('done');
}

bool isTaskFailed(String status) => status.toLowerCase().contains('fail');

Color taskStatusColor(ThemeData theme, String status) {
  final scheme = theme.colorScheme;
  if (isTaskFailed(status)) return scheme.error;
  if (isTaskCompleted(status)) return const Color(0xFF34C759);
  if (status.toLowerCase().contains('analy')) return scheme.primary;
  return scheme.onSurfaceVariant;
}

String runStateLabel(String state) => switch (state.toLowerCase()) {
  'queued' => '排队中',
  'running' => '运行中',
  'succeeded' => '成功',
  'failed' => '失败',
  _ => state,
};

bool isRunTerminal(String state) {
  final value = state.toLowerCase();
  return value == 'succeeded' || value == 'failed';
}

Color runStateColor(ThemeData theme, String state) {
  final scheme = theme.colorScheme;
  return switch (state.toLowerCase()) {
    'queued' => scheme.onSurfaceVariant,
    'running' => scheme.primary,
    'succeeded' => const Color(0xFF34C759),
    'failed' => scheme.error,
    _ => scheme.onSurfaceVariant,
  };
}
