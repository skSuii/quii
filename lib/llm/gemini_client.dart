/// Google Gemini generateContent 协议客户端。
///
/// 与 OpenAI 兼容协议的主要差异：
/// - 鉴权用 `x-goog-api-key` 请求头；
/// - 对话是 `contents`（角色只有 user / model），system 提示走
///   `systemInstruction`；
/// - 工具声明是 `functionDeclarations`，工具结果以 `functionResponse`
///   part 回填（按函数名匹配）；
/// - 流式接口是 `models/{model}:streamGenerateContent?alt=sse`。
library;

import 'dart:convert';

import 'package:quote/llm/llm_client.dart';
import 'package:quote/llm/llm_types.dart';

/// Gemini 函数声明只接受 JSON Schema 的子集，这里只保留确定支持的字段。
Map<String, Object?> _sanitizeSchema(Object? schema) {
  if (schema is! Map) return <String, Object?>{'type': 'object'};
  const supported = <String>{
    'type',
    'format',
    'title',
    'description',
    'nullable',
    'enum',
    'items',
    'properties',
    'required',
    'minItems',
    'maxItems',
    'anyOf',
    'default',
    'example',
    'propertyOrdering',
    'pattern',
    'minLength',
    'maxLength',
  };
  final result = <String, Object?>{};
  for (final entry in schema.entries) {
    final key = entry.key.toString();
    if (!supported.contains(key)) continue;
    if (key == 'properties' && entry.value is Map) {
      result[key] = <String, Object?>{
        for (final property in (entry.value as Map).entries)
          property.key.toString(): _sanitizeSchema(property.value),
      };
    } else if (key == 'items') {
      result[key] = _sanitizeSchema(entry.value);
    } else {
      result[key] = entry.value;
    }
  }
  return result;
}

/// 组装 Gemini generateContent 请求体。
Map<String, Object?> buildGeminiRequestBody({
  required LlmConfig config,
  required List<LlmMessage> messages,
  List<LlmTool> tools = const <LlmTool>[],
  int? maxTokens,
}) {
  final systemParts = <String>[];
  final contents = <Map<String, Object?>>[];

  // functionResponse 只认函数名，先把工具调用 id → 名称的映射建好。
  final toolNames = <String, String>{};
  for (final message in messages) {
    for (final call in message.toolCalls) {
      toolNames[call.id] = call.name;
    }
  }

  void appendContent(String role, List<Map<String, Object?>> parts) {
    if (parts.isEmpty) return;
    if (contents.isNotEmpty && contents.last['role'] == role) {
      final existing = contents.last['parts'];
      if (existing is List<Map<String, Object?>>) {
        existing.addAll(parts);
        return;
      }
    }
    contents.add(<String, Object?>{'role': role, 'parts': parts});
  }

  for (final message in messages) {
    switch (message.role) {
      case LlmRole.system:
        if (message.content.trim().isNotEmpty) {
          systemParts.add(message.content);
        }
      case LlmRole.user:
        appendContent('user', <Map<String, Object?>>[
          <String, Object?>{'text': message.content},
        ]);
      case LlmRole.assistant:
        final parts = <Map<String, Object?>>[];
        if (config.sendsReasoningEffort && message.reasoning.isNotEmpty) {
          parts.add(<String, Object?>{
            'text': message.reasoning,
            'thought': true,
          });
        }
        if (message.content.isNotEmpty) {
          parts.add(<String, Object?>{'text': message.content});
        }
        for (final call in message.toolCalls) {
          parts.add(<String, Object?>{
            'functionCall': <String, Object?>{
              'name': call.name,
              'args': call.argumentsMap,
            },
            // 思考模型要求把签名原样回传，否则会拒绝后续请求。
            'thoughtSignature': ?call.thoughtSignature,
          });
        }
        appendContent('model', parts);
      case LlmRole.tool:
        appendContent('user', <Map<String, Object?>>[
          <String, Object?>{
            'functionResponse': <String, Object?>{
              'name': toolNames[message.toolCallId] ?? 'tool',
              'response': <String, Object?>{'content': message.content},
            },
          },
        ]);
    }
  }

  final generationConfig = <String, Object?>{
    if (config.sendsSamplingParams) 'temperature': config.temperature,
    'maxOutputTokens': ?maxTokens,
    if (config.sendsReasoningEffort)
      'thinkingConfig': <String, Object?>{
        'thinkingBudget': config.reasoningEffort.budget,
        'includeThoughts': true,
      },
  };

  return <String, Object?>{
    'contents': contents,
    if (systemParts.isNotEmpty)
      'systemInstruction': <String, Object?>{
        'parts': <Object?>[
          <String, Object?>{'text': systemParts.join('\n\n')},
        ],
      },
    if (generationConfig.isNotEmpty) 'generationConfig': generationConfig,
    if (tools.isNotEmpty)
      'tools': <Object?>[
        <String, Object?>{
          'functionDeclarations': <Object?>[
            for (final tool in tools)
              <String, Object?>{
                'name': tool.name,
                'description': tool.description,
                // 无参数工具省略 parameters，避免空 properties 被拒绝。
                if (tool.parameters['properties'] is Map &&
                    (tool.parameters['properties'] as Map).isNotEmpty)
                  'parameters': _sanitizeSchema(tool.parameters),
              },
          ],
        },
      ],
  };
}

/// Gemini 流式响应的 SSE 解析器。
class GeminiSseParser extends SseStreamParser {
  final List<LlmToolCall> _toolCalls = <LlmToolCall>[];
  String? _finishReason;
  int _callIndex = 0;
  LlmUsage? _usage;

  @override
  void onData(String data, List<LlmStreamEvent> events) {
    final Object? decoded;
    try {
      decoded = jsonDecode(data);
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
    // 每个分片都可能带累计用量，取最后一次。
    final usageMetadata = decoded['usageMetadata'];
    if (usageMetadata is Map) {
      _usage = LlmUsage(
        promptTokens: (usageMetadata['promptTokenCount'] as num?)?.toInt() ?? 0,
        completionTokens:
            (usageMetadata['candidatesTokenCount'] as num?)?.toInt() ?? 0,
        cachedTokens:
            (usageMetadata['cachedContentTokenCount'] as num?)?.toInt() ?? 0,
      );
    }
    final feedback = decoded['promptFeedback'];
    if (feedback is Map && feedback['blockReason'] != null) {
      throw LlmException('请求被模型安全策略拦截：${feedback['blockReason']}');
    }

    final candidates = decoded['candidates'];
    if (candidates is! List || candidates.isEmpty) return;
    final candidate = candidates.first;
    if (candidate is! Map) return;

    final content = candidate['content'];
    if (content is Map) {
      final parts = content['parts'];
      if (parts is List) {
        for (final part in parts) {
          if (part is! Map) continue;
          final text = part['text'];
          if (part['thought'] == true) {
            // 思考内容单独作为事件，正文只保留最终回答。
            if (text is String && text.isNotEmpty) {
              events.add(LlmReasoningDelta(text));
            }
            continue;
          }
          if (text is String && text.isNotEmpty) {
            events.add(LlmTextDelta(text));
          }
          final call = part['functionCall'];
          if (call is Map) {
            final name = call['name'] as String? ?? '';
            final args = call['args'];
            final signature = part['thoughtSignature'];
            _toolCalls.add(
              LlmToolCall(
                id: 'call_${_callIndex++}',
                name: name,
                arguments: jsonEncode(args ?? <String, Object?>{}),
                thoughtSignature: signature is String ? signature : null,
              ),
            );
          }
        }
      }
    }
    final reason = candidate['finishReason'];
    if (reason is String) _finishReason = reason;
  }

  @override
  void emitFinal(List<LlmStreamEvent> events) {
    if (_toolCalls.isNotEmpty) {
      events.add(LlmToolCalls(List<LlmToolCall>.from(_toolCalls)));
    }
    events.add(
      LlmStreamDone(
        finishReason: _mapFinishReason(_finishReason),
        usage: _usage,
      ),
    );
  }
}

String? _mapFinishReason(String? reason) {
  return switch (reason) {
    null => null,
    'STOP' => 'stop',
    'MAX_TOKENS' => 'length',
    'SAFETY' ||
    'RECITATION' ||
    'BLOCKLIST' ||
    'PROHIBITED_CONTENT' => 'content_filter',
    _ => reason.toLowerCase(),
  };
}

/// Google Gemini 的流式客户端。
class GeminiClient implements LlmClient {
  const GeminiClient();

  @override
  Stream<LlmStreamEvent> streamChat({
    required LlmConfig config,
    required List<LlmMessage> messages,
    List<LlmTool> tools = const <LlmTool>[],
    int? maxTokens,
  }) {
    final headers = <String, String>{};
    final apiKey = config.apiKey.trim();
    if (apiKey.isNotEmpty) headers['x-goog-api-key'] = apiKey;
    return parseSseStream(
      postJsonSse(
        endpoint: Uri.parse(config.geminiStreamUrl),
        headers: headers,
        body: buildGeminiRequestBody(
          config: config,
          messages: messages,
          tools: tools,
          maxTokens: maxTokens,
        ),
      ),
      GeminiSseParser(),
    );
  }
}
