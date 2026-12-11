import 'package:quote/llm/llm_client.dart';
import 'package:quote/llm/llm_types.dart';

/// OpenAI 兼容的 SSE 解析器：把字节流增量解析成文本增量与工具调用。
///
/// 独立于 HTTP 传输，便于单元测试（工具调用参数会被拆成多个分片返回）。
class OpenAiSseParser extends SseStreamParser {
  final Map<int, _ToolCallAccumulator> _toolCalls =
      <int, _ToolCallAccumulator>{};
  String? _finishReason;
  LlmUsage? _usage;

  @override
  void onData(String data, List<LlmStreamEvent> events) {
    if (data == '[DONE]') {
      emitFinalOnce(events);
      return;
    }
    final Object? decoded;
    try {
      decoded = jsonDecodeLoose(data);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    final error = decoded['error'];
    if (error is Map) {
      final message = error['message'];
      throw LlmException(
        message is String && message.isNotEmpty ? message : '模型服务返回错误',
      );
    }
    // 开启 stream_options.include_usage 后，用量在最后一个空 choices 分片里。
    final usage = decoded['usage'];
    if (usage is Map) _usage = _parseOpenAiUsage(usage);
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) return;
    final choice = choices.first;
    if (choice is! Map) return;

    final delta = choice['delta'];
    if (delta is Map) {
      final content = delta['content'];
      if (content is String && content.isNotEmpty) {
        events.add(LlmTextDelta(content));
      } else if (content is List) {
        // 部分服务商把 content 拆成内容块数组返回。
        for (final part in content) {
          if (part is Map && part['text'] is String) {
            final text = part['text'] as String;
            if (text.isNotEmpty) events.add(LlmTextDelta(text));
          }
        }
      }
      // DeepSeek / MiMo / 混元等把推理过程放在 reasoning_content 里。
      final reasoning = delta['reasoning_content'] ?? delta['reasoning'];
      if (reasoning is String && reasoning.isNotEmpty) {
        events.add(LlmReasoningDelta(reasoning));
      }
      final toolCalls = delta['tool_calls'];
      if (toolCalls is List) {
        for (final raw in toolCalls) {
          if (raw is! Map) continue;
          final index = (raw['index'] as num?)?.toInt() ?? 0;
          final accumulator = _toolCalls.putIfAbsent(
            index,
            _ToolCallAccumulator.new,
          );
          final id = raw['id'];
          if (id is String && id.isNotEmpty) accumulator.id = id;
          final function = raw['function'];
          if (function is Map) {
            final name = function['name'];
            if (name is String && name.isNotEmpty) accumulator.name = name;
            final arguments = function['arguments'];
            if (arguments is String) accumulator.arguments.write(arguments);
          }
        }
      }
    }
    final reason = choice['finish_reason'];
    if (reason is String) _finishReason = reason;
  }

  @override
  void emitFinal(List<LlmStreamEvent> events) {
    if (_toolCalls.isNotEmpty) {
      final indexes = _toolCalls.keys.toList()..sort();
      events.add(
        LlmToolCalls(<LlmToolCall>[
          for (final index in indexes) _toolCalls[index]!.build(index),
        ]),
      );
      _toolCalls.clear();
    }
    events.add(LlmStreamDone(finishReason: _finishReason, usage: _usage));
  }
}

/// 解析 OpenAI 兼容的 usage；兼容 DeepSeek 等把缓存命中放在顶层的写法。
LlmUsage _parseOpenAiUsage(Map usage) {
  final details = usage['prompt_tokens_details'];
  final cachedFromDetails = details is Map
      ? (details['cached_tokens'] as num?)?.toInt() ?? 0
      : 0;
  final cached = cachedFromDetails > 0
      ? cachedFromDetails
      : ((usage['prompt_cache_hit_tokens'] as num?)?.toInt() ??
            (usage['cached_tokens'] as num?)?.toInt() ??
            0);
  return LlmUsage(
    promptTokens: (usage['prompt_tokens'] as num?)?.toInt() ?? 0,
    completionTokens: (usage['completion_tokens'] as num?)?.toInt() ?? 0,
    cachedTokens: cached,
  );
}

class _ToolCallAccumulator {
  String? id;
  String name = '';
  final StringBuffer arguments = StringBuffer();

  LlmToolCall build(int index) => LlmToolCall(
    id: (id == null || id!.isEmpty) ? 'call_$index' : id!,
    name: name,
    arguments: arguments.toString(),
  );
}

/// 组装 OpenAI 兼容的 Chat Completions 请求体。
///
/// 独立出来便于测试各服务商的字段差异（temperature、max_tokens 等）。
Map<String, Object?> buildOpenAiRequestBody({
  required LlmConfig config,
  required List<LlmMessage> messages,
  List<LlmTool> tools = const <LlmTool>[],
  int? maxTokens,
}) {
  return <String, Object?>{
    'model': config.model.trim(),
    'messages': <Object?>[for (final message in messages) message.toJson()],
    'stream': true,
    // 让服务商在流末尾返回 token 用量（不支持该字段的实现会忽略它）。
    'stream_options': <String, Object?>{'include_usage': true},
    if (config.sendsReasoningEffort)
      'reasoning_effort': config.reasoningEffort.openAiValue,
    // 讯飞星辰、OpenAI 推理模型等固定采样参数，显式传入会被拒绝。
    if (config.sendsSamplingParams) 'temperature': config.temperature,
    config.maxTokensField: ?maxTokens,
    if (tools.isNotEmpty)
      'tools': <Object?>[for (final tool in tools) tool.toJson()],
    if (tools.isNotEmpty) 'tool_choice': 'auto',
  };
}

/// OpenAI 兼容的流式对话客户端。
///
/// 只依赖 `dart:io`，不引入额外插件；请求发往用户配置的 Base URL。
class OpenAiCompatibleClient implements LlmClient {
  const OpenAiCompatibleClient();

  @override
  Stream<LlmStreamEvent> streamChat({
    required LlmConfig config,
    required List<LlmMessage> messages,
    List<LlmTool> tools = const <LlmTool>[],
    int? maxTokens,
  }) {
    final headers = <String, String>{};
    final apiKey = config.apiKey.trim();
    if (apiKey.isNotEmpty) {
      // 多数服务商是 Authorization: Bearer；MiMo 用 api-key。
      final header = config.authHeaderName;
      headers[header] = header.toLowerCase() == 'authorization'
          ? 'Bearer $apiKey'
          : apiKey;
    }
    return parseSseStream(
      postJsonSse(
        endpoint: Uri.parse(config.endpointUrl),
        headers: headers,
        body: buildOpenAiRequestBody(
          config: config,
          messages: messages,
          tools: tools,
          maxTokens: maxTokens,
        ),
      ),
      OpenAiSseParser(),
    );
  }
}
