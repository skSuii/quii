/// 时间与 trace_id 工具：统一 ISO 8601 UTC（毫秒精度）。
library;

import 'dart:math';

int _sequence = 0;

String _formatInstant(DateTime instant) {
  final utc = instant.toUtc();
  final millis = utc.millisecond.toString().padLeft(3, '0');
  return '${utc.year.toString().padLeft(4, '0')}-'
      '${utc.month.toString().padLeft(2, '0')}-'
      '${utc.day.toString().padLeft(2, '0')}T'
      '${utc.hour.toString().padLeft(2, '0')}:'
      '${utc.minute.toString().padLeft(2, '0')}:'
      '${utc.second.toString().padLeft(2, '0')}.$millis'
      'Z';
}

String nowIso8601() => _formatInstant(DateTime.now());

String iso8601AfterSeconds(int seconds) =>
    _formatInstant(DateTime.now().add(Duration(seconds: seconds)));

String iso8601MillisAgo(int milliseconds) =>
    _formatInstant(DateTime.now().subtract(Duration(milliseconds: milliseconds)));

/// 生成 `run_20261211_0001` 形式的 trace_id。
String newTraceId(String prefix) {
  final sequence = _sequence % 10000;
  _sequence = (_sequence + 1) % 10000;
  final now = DateTime.now().toUtc();
  final day = '${now.year.toString().padLeft(4, '0')}'
      '${now.month.toString().padLeft(2, '0')}'
      '${now.day.toString().padLeft(2, '0')}';
  return '${prefix}_${day}_${sequence.toString().padLeft(4, '0')}';
}

int randomInt(int max) => Random.secure().nextInt(max);
