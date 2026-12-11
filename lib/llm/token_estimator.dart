/// 本地 token 估算：服务商只在流末尾给出真实 usage 时，用它在流式期间
/// 实时展示输入 / 输出 token 的增长；真实用量到达后再由 [ChatAgent] 校正。
library;

import 'dart:convert';

import 'package:quote/llm/llm_types.dart';

/// 粗略估算一段文本的 token 数。
///
/// 中文 / 全角字符按 1 字 ≈ 1 token，连续 ASCII 单词按 4 字符 ≈ 1 token。
/// 只用于实时展示，准确度以服务商返回的 usage 为准。
int estimateTokens(String text) {
  if (text.isEmpty) return 0;
  var count = 0;
  final word = StringBuffer();

  void flushWord() {
    if (word.isEmpty) return;
    count += (word.length / 4).ceil();
    word.clear();
  }

  for (final rune in text.runes) {
    if (_isCjk(rune)) {
      flushWord();
      count++;
    } else if (_isWordChar(rune)) {
      word.writeCharCode(rune);
    } else {
      flushWord();
    }
  }
  flushWord();
  return count;
}

bool _isWordChar(int rune) =>
    (rune >= 0x30 && rune <= 0x39) ||
    (rune >= 0x41 && rune <= 0x5A) ||
    (rune >= 0x61 && rune <= 0x7A) ||
    rune == 0x5F;

bool _isCjk(int rune) =>
    (rune >= 0x4E00 && rune <= 0x9FFF) ||
    (rune >= 0x3400 && rune <= 0x4DBF) ||
    (rune >= 0x3000 && rune <= 0x303F) ||
    (rune >= 0xFF00 && rune <= 0xFFEF);

/// 估算一次请求实际发出的上下文规模（含 system、工具定义与工具结果）。
int estimateMessagesTokens(
  List<LlmMessage> messages, {
  List<LlmTool> tools = const <LlmTool>[],
}) {
  var total = 3;
  for (final message in messages) {
    // role / 分隔等格式开销。
    total += 4;
    total += estimateTokens(message.content);
    total += estimateTokens(message.reasoning);
    for (final call in message.toolCalls) {
      total += 4 + estimateTokens(call.name) + estimateTokens(call.arguments);
    }
    if (message.toolCallId != null) total += 2;
  }
  for (final tool in tools) {
    total +=
        6 +
        estimateTokens(tool.name) +
        estimateTokens(tool.description) +
        estimateTokens(jsonEncode(tool.parameters));
  }
  return total;
}
