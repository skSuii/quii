import 'package:flutter_test/flutter_test.dart';
import 'package:quote/pages/work/task_status.dart';

void main() {
  test('任务状态文案与完成 / 失败判定', () {
    expect(taskStatusLabel('DRAFT'), '草稿');
    expect(taskStatusLabel('analyzing'), '分析中');
    expect(taskStatusLabel('completed'), '已完成');
    expect(taskStatusLabel('failed'), '失败');
    expect(taskStatusLabel('custom'), 'custom');

    expect(isTaskCompleted('COMPLETED'), isTrue);
    expect(isTaskCompleted('done'), isTrue);
    expect(isTaskCompleted('draft'), isFalse);
    expect(isTaskFailed('FAILED'), isTrue);
    expect(isTaskFailed('analyzing'), isFalse);
  });

  test('运行状态文案与终态判定', () {
    expect(runStateLabel('queued'), '排队中');
    expect(runStateLabel('running'), '运行中');
    expect(runStateLabel('succeeded'), '成功');
    expect(runStateLabel('failed'), '失败');

    expect(isRunTerminal('succeeded'), isTrue);
    expect(isRunTerminal('failed'), isTrue);
    expect(isRunTerminal('running'), isFalse);
    expect(isRunTerminal('queued'), isFalse);
  });
}
