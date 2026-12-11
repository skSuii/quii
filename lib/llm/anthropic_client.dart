/// Anthropic Messages 协议（Claude）客户端。
///
/// 与 OpenAI 兼容协议的主要差异：
/// - 鉴权用 `x-api-key` + `anthropic-version` 请求头，而不是 Bearer；
/// - system 提示是顶层 `system` 字段，不在 messages 里；
/// - 工具调用是 assistant 的 `tool_use` 块，工具结果是 user 的
///   `tool_result` 块；
/// - `max_tokens` 必填；
/// - 流式事件是带类型的 `message_start` / `content_block_delta` /
///   `message_stop` 等。
library;

import 'dart:convert';

import 'package:quote/llm/llm_client.dart';
import 'package:quote/llm/llm_types.dart';

/// API 要求 `max_tokens` 必填；未指定时的默认输出上限。
const int anthropicDefaultMaxTokens = 4096;

/// 组装 Anthropic Messages 请求体。
///
/// 连续的同类消息会合并成一个 turn；assistant 的工具调用转成
/// `tool_use` 内容块，工具结果转成 user 的 `tool_result` 内容块。
Map<String, Object?> buildAnthropicRequestBody({
  required LlmConfig config,
  required List<LlmMessage> messages,
  List<LlmTool> tools = const <LlmTool>[],
  int? maxTokens,
}) {
  final systemParts = <String>[];
  final turns = <Map<String, Object?>>[];

  void appendTurn(String role, List<Map<String, Object?>> blocks) {
    if (blocks.isEmpty) return;
    if (turns.isNotEmpty && turns.last['role'] == role) {
      final existing = turns.last['content'];
      if (existing is List<Map<String, Object?>>) {
        existing.addAll(blocks);
        return;
      }
    }
    turns.add(<String, Object?>{'role': role, 'content': blocks});
  }

  for (final message in messages) {
    switch (message.role) {
      case LlmRole.system:
        if (message.content.trim().isNotEmpty) {
          systemParts.add(message.content);
        }
      case LlmRole.user:
        appendTurn('user', <Map<String, Object?>>[
          <String, Object?>{'type': 'text', 'text': message.content},
        ]);
      case LlmRole.assistant:
        final blocks = <Map<String, Object?>>[];
        // 思考模型要求把上一轮思考块原样带回，否则多轮工具调用会报错。
        if (config.sendsReasoningEffort && message.reasoning.isNotEmpty) {
          blocks.add(<String, Object?>{
            'type': 'thinking',
            'thinking': message.reasoning,
          });
        }
        if (message.content.isNotEmpty) {
          blocks.add(<String, Object?>{
            'type': 'text',
            'text': message.content,
          });
        }
        for (final call in message.toolCalls) {
          blocks.add(<String, Object?>{
            'type': 'tool_use',
            'id': call.id,
            'name': call.name,
            'input': call.argumentsMap,
          });
        }
        appendTurn('assistant', blocks);
      case LlmRole.tool:
        appendTurn('user', <Map<String, Object?>>[
          <String, Object?>{
            'type': 'tool_result',
            'tool_use_id': message.toolCallId ?? '',
            'content': message.content,
          },
        ]);
    }
  }

  // Claude 要求 max_tokens 大于思考预算，否则会拒绝请求。
  final thinkingBudget = config.sendsReasoningEffort
      ? config.reasoningEffort.budget
      : 0;
  final outputLimit = maxTokens ?? anthropicDefaultMaxTokens;
  final effectiveMaxTokens = thinkingBudget > 0
      ? outputLimit + thinkingBudget
      : outputLimit;

  return <String, Object?>{
    'model': config.model.trim(),
    'max_tokens': effectiveMaxTokens,
    'messages': turns,
    if (systemParts.isNotEmpty) 'system': systemParts.join('\n\n'),
    'stream': true,
    if (config.sendsReasoningEffort)
      'thinking': <String, Object?>{
        'type': 'enabled',
        'budget_tokens': config.reasoningEffort.budget,
      },
    if (config.sendsSamplingParams)
      'temperature': config.temperature.clamp(0.0, 1.0),
    if (tools.isNotEmpty)
      'tools': <Object?>[
        for (final tool in tools)
          <String, Object?>{
            'name': tool.name,
            'description': tool.description,
            'input_schema': tool.parameters,
          },
      ],
    if (tools.isNotEmpty) 'tool_choice': <String, Object?>{'type': 'auto'},
  };
}

/// Anthropic Messages 的 SSE 解析器。
class AnthropicSseParser extends SseStreamParser {
  final Map<int, _AnthropicBlock> _blocks = <int, _AnthropicBlock>{};
  String? _stopReason;
  int _promptTokens = 0;
  int _cachedTokens = 0;
  int _completionTokens = 0;

  @override
  void onData(String data, List<LlmStreamEvent> events) {
    final Object? decoded;
    try {
      decoded = jsonDecode(data);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    switch (decoded['type']) {
      case 'message_start':
        // 输入用量在 message_start 里：普通输入 + 缓存写入 + 缓存命中。
        final message = decoded['message'];
        final usage = message is Map ? message['usage'] : null;
        if (usage is Map) {
          final input = (usage['input_tokens'] as num?)?.toInt() ?? 0;
          final cacheRead =
              (usage['cache_read_input_tokens'] as num?)?.toInt() ?? 0;
          final cacheCreation =
              (usage['cache_creation_input_tokens'] as num?)?.toInt() ?? 0;
          _promptTokens = input + cacheRead + cacheCreation;
          _cachedTokens = cacheRead;
          _completionTokens = (usage['output_tokens'] as num?)?.toInt() ?? 0;
        }
      case 'content_block_start':
        final index = (decoded['index'] as num?)?.toInt() ?? 0;
        final raw = decoded['content_block'];
        if (raw is Map) {
          final block = _AnthropicBlock.fromStart(
            Map<String, Object?>.from(raw),
          );
          _blocks[index] = block;
          if (block.type == 'text' && block.text.isNotEmpty) {
            events.add(LlmTextDelta(block.text.toString()));
          }
        }
      case 'content_block_delta':
        final index = (decoded['index'] as num?)?.toInt() ?? 0;
        final block = _blocks[index];
        final delta = decoded['delta'];
        if (block == null || delta is! Map) return;
        switch (delta['type']) {
          case 'text_delta':
            final text = delta['text'];
            if (text is String && text.isNotEmpty) {
              block.text.write(text);
              events.add(LlmTextDelta(text));
            }
          case 'input_json_delta':
            final partial = delta['partial_json'];
            if (partial is String) block.arguments.write(partial);
          case 'thinking_delta':
            final thinking = delta['thinking'];
            if (thinking is String && thinking.isNotEmpty) {
              block.thinking.write(thinking);
              events.add(LlmReasoningDelta(thinking));
            }
          case 'signature_delta':
            final signature = delta['signature'];
            if (signature is String) block.signature.write(signature);
        }
      case 'message_delta':
        final delta = decoded['delta'];
        if (delta is Map && delta['stop_reason'] is String) {
          _stopReason = delta['stop_reason'] as String;
        }
        // 输出用量是累计值，直接覆盖。
        final usage = decoded['usage'];
        if (usage is Map && usage['output_tokens'] is num) {
          _completionTokens = (usage['output_tokens'] as num).toInt();
        }
      case 'message_stop':
        emitFinalOnce(events);
      case 'error':
        final error = decoded['error'];
        final message = error is Map ? error['message'] : null;
        throw LlmException(
          message is String && message.isNotEmpty ? message : '模型服务返回错误',
        );
    }
  }

  @override
  void emitFinal(List<LlmStreamEvent> events) {
    final toolIndexes = <int>[
      for (final entry in _blocks.entries)
        if (entry.value.isToolUse) entry.key,
    ]..sort();
    if (toolIndexes.isNotEmpty) {
      events.add(
        LlmToolCalls(<LlmToolCall>[
          for (final index in toolIndexes) _blocks[index]!.toToolCall(index),
        ]),
      );
    }
    final usage = LlmUsage(
      promptTokens: _promptTokens,
      completionTokens: _completionTokens,
      cachedTokens: _cachedTokens,
    );
    events.add(
      LlmStreamDone(
        finishReason: _mapStopReason(_stopReason),
        usage: usage.isEmpty ? null : usage,
      ),
    );
  }
}

/// 一个流式内容块（文本 / 思考 / 工具调用）的累积状态。
class _AnthropicBlock {
  _AnthropicBlock({required this.type, this.toolId, this.toolName});

  factory _AnthropicBlock.fromStart(Map<String, Object?> raw) {
    final block = _AnthropicBlock(
      type: raw['type'] as String? ?? 'text',
      toolId: raw['id'] as String?,
      toolName: raw['name'] as String?,
    );
    final text = raw['text'];
    if (text is String) block.text.write(text);
    final thinking = raw['thinking'];
    if (thinking is String) block.thinking.write(thinking);
    final signature = raw['signature'];
    if (signature is String) block.signature.write(signature);
    final input = raw['input'];
    // tool_use 起始时 input 通常是空对象，真正参数由 input_json_delta 拼接。
    if (input is Map && input.isNotEmpty) {
      block.arguments.write(jsonEncode(input));
    }
    return block;
  }

  final String type;
  final String? toolId;
  final String? toolName;
  final StringBuffer text = StringBuffer();
  final StringBuffer thinking = StringBuffer();
  final StringBuffer signature = StringBuffer();
  final StringBuffer arguments = StringBuffer();

  bool get isToolUse => type == 'tool_use';

  LlmToolCall toToolCall(int index) => LlmToolCall(
    id: (toolId == null || toolId!.isEmpty) ? 'tool_$index' : toolId!,
    name: toolName ?? '',
    arguments: arguments.toString(),
  );
}

String? _mapStopReason(String? reason) {
  return switch (reason) {
    null => null,
    'end_turn' || 'stop_sequence' => 'stop',
    'tool_use' => 'tool_calls',
    'max_tokens' => 'length',
    'refusal' => 'content_filter',
    _ => reason,
  };
}

/// Anthropic Messages 协议的流式客户端。
class AnthropicClient implements LlmClient {
  const AnthropicClient();

  @override
  Stream<LlmStreamEvent> streamChat({
    required LlmConfig config,
    required List<LlmMessage> messages,
    List<LlmTool> tools = const <LlmTool>[],
    int? maxTokens,
  }) {
    final headers = <String, String>{
      // 版本头是 Anthropic 协议必填项。
      'anthropic-version': '2023-06-01',
    };
    final apiKey = config.apiKey.trim();
    if (apiKey.isNotEmpty) headers['x-api-key'] = apiKey;
    return parseSseStream(
      postJsonSse(
        endpoint: Uri.parse(config.anthropicMessagesUrl),
        headers: headers,
        body: buildAnthropicRequestBody(
          config: config,
          messages: messages,
          tools: tools,
          maxTokens: maxTokens,
        ),
      ),
      AnthropicSseParser(),
    );
  }
}
