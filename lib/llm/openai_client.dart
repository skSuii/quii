import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:quote/llm/llm_types.dart';

/// 流式对话事件。
sealed class LlmStreamEvent {
  const LlmStreamEvent();
}

/// 一段增量文本。
class LlmTextDelta extends LlmStreamEvent {
  const LlmTextDelta(this.text);

  final String text;
}

/// 本轮生成结束时，模型请求的工具调用（可能一次多个）。
class LlmToolCalls extends LlmStreamEvent {
  const LlmToolCalls(this.calls);

  final List<LlmToolCall> calls;
}

/// 流结束标记。
class LlmStreamDone extends LlmStreamEvent {
  const LlmStreamDone({this.finishReason});

  final String? finishReason;
}

/// 模型服务调用失败（网络、鉴权、限流、服务端错误等）。
class LlmException implements Exception {
  const LlmException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// OpenAI 兼容的 SSE 解析器：把字节流增量解析成文本增量与工具调用。
///
/// 独立于 HTTP 传输，便于单元测试（工具调用参数会被拆成多个分片返回）。
class OpenAiSseParser {
  final StringBuffer _pending = StringBuffer();
  final Map<int, _ToolCallAccumulator> _toolCalls =
      <int, _ToolCallAccumulator>{};
  String? _finishReason;
  bool _finalEmitted = false;

  /// 喂入一段解码后的文本，返回已经完整的增量事件。
  List<LlmStreamEvent> addChunk(String chunk) {
    final events = <LlmStreamEvent>[];
    _pending.write(chunk);
    var text = _pending.toString();
    while (true) {
      final newline = text.indexOf('\n');
      if (newline < 0) break;
      final line = text.substring(0, newline).replaceAll('\r', '');
      text = text.substring(newline + 1);
      _consumeLine(line, events);
    }
    _pending
      ..clear()
      ..write(text);
    return events;
  }

  /// 流结束时调用：处理残留行并产出最终的工具调用与结束事件。
  List<LlmStreamEvent> finish() {
    final events = <LlmStreamEvent>[];
    final rest = _pending.toString().trim();
    if (rest.isNotEmpty) _consumeLine(rest, events);
    _emitFinal(events);
    return events;
  }

  void _consumeLine(String line, List<LlmStreamEvent> events) {
    if (!line.startsWith('data:')) return;
    final data = line.substring(5).trim();
    if (data.isEmpty) return;
    if (data == '[DONE]') {
      _emitFinal(events);
      return;
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(data);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) return;
    final choice = choices.first;
    if (choice is! Map) return;

    final delta = choice['delta'];
    if (delta is Map) {
      final content = delta['content'];
      if (content is String && content.isNotEmpty) {
        events.add(LlmTextDelta(content));
      }
      final toolCalls = delta['tool_calls'];
      if (toolCalls is List) {
        for (final raw in toolCalls) {
          if (raw is! Map) continue;
          final index = (raw['index'] as num?)?.toInt() ?? 0;
          final accumulator =
              _toolCalls.putIfAbsent(index, _ToolCallAccumulator.new);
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

  void _emitFinal(List<LlmStreamEvent> events) {
    if (_finalEmitted) return;
    _finalEmitted = true;
    if (_toolCalls.isNotEmpty) {
      final indexes = _toolCalls.keys.toList()..sort();
      events.add(
        LlmToolCalls(<LlmToolCall>[
          for (final index in indexes) _toolCalls[index]!.build(index),
        ]),
      );
      _toolCalls.clear();
    }
    events.add(LlmStreamDone(finishReason: _finishReason));
  }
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

/// OpenAI 兼容的流式对话客户端。
///
/// 只依赖 `dart:io`，不引入额外插件；请求发往用户配置的 Base URL。
class OpenAiCompatibleClient {
  const OpenAiCompatibleClient();

  Stream<LlmStreamEvent> streamChat({
    required LlmConfig config,
    required List<LlmMessage> messages,
    List<LlmTool> tools = const <LlmTool>[],
    int? maxTokens,
  }) {
    final controller = StreamController<LlmStreamEvent>();
    HttpClient? httpClient;
    StreamSubscription<String>? subscription;
    var closed = false;
    final parser = OpenAiSseParser();

    void addEvents(List<LlmStreamEvent> events) {
      if (closed) return;
      for (final event in events) {
        controller.add(event);
      }
    }

    Future<void> close() async {
      if (closed) return;
      closed = true;
      await controller.close();
    }

    Future<void> start() async {
      try {
        final endpoint = Uri.parse(config.endpointUrl);
        httpClient = HttpClient()
          ..connectionTimeout = const Duration(seconds: 30);
        final request = await httpClient!.postUrl(endpoint);
        request.headers.contentType = ContentType.json;
        request.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
        final apiKey = config.apiKey.trim();
        if (apiKey.isNotEmpty) {
          request.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer $apiKey',
          );
        }
        final body = <String, Object?>{
          'model': config.model.trim(),
          'messages': <Object?>[
            for (final message in messages) message.toJson(),
          ],
          'stream': true,
          'temperature': config.temperature,
          'max_tokens': ?maxTokens,
          if (tools.isNotEmpty)
            'tools': <Object?>[for (final tool in tools) tool.toJson()],
          if (tools.isNotEmpty) 'tool_choice': 'auto',
        };
        request.add(utf8.encode(jsonEncode(body)));
        final response = await request.close();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          final errorText = await response.transform(utf8.decoder).join();
          throw LlmException(
            _errorMessage(errorText, response.statusCode),
            statusCode: response.statusCode,
          );
        }
        subscription = response.transform(utf8.decoder).listen(
          (chunk) => addEvents(parser.addChunk(chunk)),
          onError: (Object error, StackTrace stackTrace) {
            if (!closed) controller.addError(error, stackTrace);
            close();
          },
          onDone: () {
            addEvents(parser.finish());
            close();
          },
          cancelOnError: true,
        );
      } catch (error, stackTrace) {
        if (!closed) {
          if (error is LlmException) {
            controller.addError(error, stackTrace);
          } else {
            controller.addError(
              LlmException('请求模型服务失败：$error'),
              stackTrace,
            );
          }
        }
        await close();
      }
    }

    controller.onListen = () {
      start();
    };
    controller.onCancel = () async {
      closed = true;
      await subscription?.cancel();
      httpClient?.close(force: true);
    };
    return controller.stream;
  }
}

/// 从服务商的错误响应里提取可读信息，避免把整段 HTML 抛给用户。
String _errorMessage(String body, int statusCode) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final error = decoded['error'];
      if (error is Map && error['message'] is String) {
        return error['message'] as String;
      }
      if (error is String && error.isNotEmpty) return error;
      if (decoded['message'] is String) return decoded['message'] as String;
    }
  } on FormatException {
    // 非 JSON 错误体：走下面的截断展示。
  }
  final trimmed = body.trim();
  if (trimmed.isEmpty) return '模型服务返回 HTTP $statusCode';
  final preview =
      trimmed.length > 300 ? '${trimmed.substring(0, 300)}…' : trimmed;
  return '模型服务返回 HTTP $statusCode：$preview';
}
