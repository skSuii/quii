/// 持久化任务队列 + 单进程异步执行器。
///
/// 状态机：queued → running → succeeded / failed；失败按
/// `min(2^attempts, 8) × 30s` 退避重试，超过上限终止。
library;

import 'dart:async';

import 'config.dart';
import 'database.dart';
import 'errors.dart';
import 'repositories.dart' as repo;
import 'services.dart';
import 'timeutil.dart';

int retryDelaySeconds(int attempts) {
  final exponent = attempts.clamp(1, 3);
  return (1 << exponent).clamp(0, 8) * 30;
}

class TaskQueue {
  TaskQueue(this.database, this.config);

  final QuoteDatabase database;
  final WorkerConfig config;

  bool _running = false;
  bool _draining = false;

  void start() {
    if (_running) return;
    recoverStale();
    _running = true;
    _schedule();
  }

  void stop() {
    _running = false;
  }

  (int, String) enqueue(
    String kind, {
    int? inquiryId,
    String? queryPlanJson,
  }) {
    final traceId = newTraceId('run');
    final taskId = database.transaction(
      () => repo.enqueueTask(
        database,
        traceId: traceId,
        kind: kind,
        inquiryId: inquiryId,
        queryPlanJson: queryPlanJson,
        now: nowIso8601(),
      ),
    );
    _schedule();
    return (taskId, traceId);
  }

  int recoverStale() {
    final cutoff = iso8601MillisAgo(
      config.heartbeatMs * 2 < 100 ? 100 : config.heartbeatMs * 2,
    );
    return database.transaction(() => repo.recoverStaleTasks(database, cutoff));
  }

  void _schedule() {
    if (!_running || _draining) return;
    _draining = true;
    Future<void>(() => _drain());
  }

  Future<void> _drain() async {
    try {
      while (_running) {
        final task = database.transaction(
          () => repo.claimTask(
            database,
            workerId: 'worker-inprocess',
            now: nowIso8601(),
            maxAttempts: config.maxAttempts < 1 ? 1 : config.maxAttempts,
          ),
        );
        if (task == null) break;
        await _runTask(task);
        // 让出事件循环，避免大量任务时饿死 UI。
        await Future<void>.delayed(Duration.zero);
      }
    } finally {
      _draining = false;
    }
  }

  /// 测试用：同步处理当前可领取的任务直到队列为空。
  Future<void> drainOnce() async {
    final wasRunning = _running;
    _running = true;
    await _drain();
    _running = wasRunning;
  }

  Future<void> _runTask(DbRow task) async {
    final started = DateTime.now();
    String payload;
    AppError? error;
    try {
      payload = executeTask(task);
    } on AppError catch (caught) {
      payload = '';
      error = caught;
    } catch (caught) {
      payload = '';
      error = AppError.internal('任务执行失败').withCause('$caught');
    }

    final elapsedMs = DateTime.now().difference(started).inMilliseconds;
    final now = nowIso8601();
    final audit = AuditService(database);
    final auditContext = AuditContext(null, task['trace_id']! as String);
    final taskId = task['id']! as int;

    database.transaction(() {
      if (error == null) {
        repo.finishTask(database, taskId, payload, now, elapsedMs);
        audit.append(
          context: auditContext,
          action: 'task.run',
          objectType: 'task_run',
          objectId: taskId,
          beforeJson: null,
          afterJson: payload,
          result: 'success',
          now: now,
        );
        return;
      }

      final attempts = task['attempts']! as int;
      final retryAt = attempts < config.maxAttempts
          ? iso8601AfterSeconds(retryDelaySeconds(attempts))
          : null;
      repo.failTask(
        database,
        taskId,
        errorCode: error.code.wireName,
        errorMessage: error.message,
        retryAt: retryAt,
        now: now,
      );
      audit.append(
        context: auditContext,
        action: 'task.run',
        objectType: 'task_run',
        objectId: taskId,
        beforeJson: null,
        afterJson: error.message,
        result: 'failure',
        now: now,
      );
    });
  }
}

/// 当前执行器：analyze 返回查询计划；其余任务为占位实现。
String executeTask(DbRow task) {
  final kind = task['kind']! as String;
  final queryPlan = task['query_plan_json'];
  if (kind == 'analyze') {
    return (queryPlan as String?) ?? '{}';
  }
  if (kind == 'ocr' || kind == 'import' || kind == 'export') {
    return '{}';
  }
  throw AppError.validation(<String>['kind'], '未知任务类型');
}
