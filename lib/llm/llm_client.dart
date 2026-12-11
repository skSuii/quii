/// 大模型客户端的公共协议：流式事件、异常、统一接口与 SSE 基础设施。
///
/// 各服务商的差异封装在各自的客户端里：
/// - [OpenAiCompatibleClient]：OpenAI Chat Completions 兼容协议（大多数服务商）；
/// - [AnthropicClient]：Anthropic Messages 协议；
/// - [GeminiClient]：Google Gemini generateContent 协议。
library;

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

/// 模型的思考过程增量（推理模型的 reasoning_content / thinking / thought）。
class LlmReasoningDelta extends LlmStreamEvent {
  const LlmReasoningDelta(this.text);

  final String text;
}

/// 本轮生成结束时，模型请求的工具调用（可能一次多个）。
class LlmToolCalls extends LlmStreamEvent {
  const LlmToolCalls(this.calls);

  final List<LlmToolCall> calls;
}

/// 流结束标记。
class LlmStreamDone extends LlmStreamEvent {
  const LlmStreamDone({this.finishReason, this.usage});

  final String? finishReason;

  /// 服务商返回的 token 用量；未返回时为 null。
  final LlmUsage? usage;
}

/// 一次请求的 token 用量（服务商返回的统计）。
class LlmUsage {
  const LlmUsage({
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.cachedTokens = 0,
  });

  /// 输入 token（上下文 + 工具结果）。
  final int promptTokens;

  /// 输出 token。
  final int completionTokens;

  /// 输入中命中缓存的部分（已包含在 [promptTokens] 内）。
  final int cachedTokens;

  int get totalTokens => promptTokens + completionTokens;

  bool get isEmpty =>
      promptTokens == 0 && completionTokens == 0 && cachedTokens == 0;

  LlmUsage operator +(LlmUsage other) => LlmUsage(
    promptTokens: promptTokens + other.promptTokens,
    completionTokens: completionTokens + other.completionTokens,
    cachedTokens: cachedTokens + other.cachedTokens,
  );
}

/// 模型服务调用失败（网络、鉴权、限流、服务端错误等）。
class LlmException implements Exception {
  const LlmException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// 所有模型客户端实现的统一接口。
abstract interface class LlmClient {
  /// 发送一轮对话并返回流式事件。
  ///
  /// [messages] 里可以带工具调用与工具结果；[tools] 为空表示不启用工具。
  Stream<LlmStreamEvent> streamChat({
    required LlmConfig config,
    required List<LlmMessage> messages,
    List<LlmTool> tools = const <LlmTool>[],
    int? maxTokens,
  });
}

/// SSE 行缓冲：把任意分片的文本还原成完整行。
///
/// 各协议的解析器都建立在它之上，便于单元测试（一行可能被拆成多个分片）。
class SseLineSplitter {
  final StringBuffer _pending = StringBuffer();

  /// 喂入一段文本，返回已经完整的行（不含换行符）。
  List<String> add(String chunk) {
    _pending.write(chunk);
    var text = _pending.toString();
    final lines = <String>[];
    while (true) {
      final newline = text.indexOf('\n');
      if (newline < 0) break;
      lines.add(text.substring(0, newline).replaceAll('\r', ''));
      text = text.substring(newline + 1);
    }
    _pending
      ..clear()
      ..write(text);
    return lines;
  }

  /// 尚未消费的残留内容。
  String get rest => _pending.toString().trim();
}

/// SSE 解析器基类：只管 `data:` 行，具体协议由子类实现 [onData]。
abstract class SseStreamParser {
  final SseLineSplitter _splitter = SseLineSplitter();
  bool _finalEmitted = false;

  /// 喂入一段解码后的文本，返回已经完整的增量事件。
  ///
  /// 服务端在流内返回错误时抛出 [LlmException]。
  List<LlmStreamEvent> addChunk(String chunk) {
    final events = <LlmStreamEvent>[];
    for (final line in _splitter.add(chunk)) {
      _consumeLine(line, events);
    }
    return events;
  }

  /// 流结束时调用：处理残留行并确保最终事件只发一次。
  List<LlmStreamEvent> finish() {
    final events = <LlmStreamEvent>[];
    final rest = _splitter.rest;
    if (rest.isNotEmpty) _consumeLine(rest, events);
    emitFinalOnce(events);
    return events;
  }

  /// 只发一次最终事件（[DONE]、`message_stop` 与流结束都可能触发）。
  void emitFinalOnce(List<LlmStreamEvent> events) {
    if (_finalEmitted) return;
    _finalEmitted = true;
    emitFinal(events);
  }

  void _consumeLine(String line, List<LlmStreamEvent> events) {
    if (!line.startsWith('data:')) return;
    final data = line.substring(5).trim();
    if (data.isEmpty) return;
    onData(data, events);
  }

  /// 解析一条 `data:` 内容。
  void onData(String data, List<LlmStreamEvent> events);

  /// 产出本轮最后的工具调用与结束事件；默认只有结束事件。
  void emitFinal(List<LlmStreamEvent> events) {
    events.add(const LlmStreamDone());
  }
}

/// 把 SSE 文本分片流变成模型事件流。
Stream<LlmStreamEvent> parseSseStream(
  Stream<String> chunks,
  SseStreamParser parser,
) async* {
  await for (final chunk in chunks) {
    for (final event in parser.addChunk(chunk)) {
      yield event;
    }
  }
  for (final event in parser.finish()) {
    yield event;
  }
}

/// 以 JSON POST 发起 SSE 请求，返回解码后的响应文本分片。
///
/// HTTP 非 2xx 时抛出携带服务商错误信息的 [LlmException]；
/// 取消订阅会关闭底层连接。
Stream<String> postJsonSse({
  required Uri endpoint,
  required Map<String, String> headers,
  required Object body,
}) {
  final controller = StreamController<String>();
  HttpClient? httpClient;
  StreamSubscription<String>? subscription;
  var closed = false;

  Future<void> close() async {
    if (closed) return;
    closed = true;
    await controller.close();
  }

  Future<void> start() async {
    try {
      httpClient = HttpClient()
        ..connectionTimeout = const Duration(seconds: 30);
      final request = await httpClient!.postUrl(endpoint);
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      headers.forEach(request.headers.set);
      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final errorText = await response.transform(utf8.decoder).join();
        throw LlmException(
          errorMessageFromBody(errorText, response.statusCode),
          statusCode: response.statusCode,
        );
      }
      subscription = response
          .transform(utf8.decoder)
          .listen(
            controller.add,
            onError: (Object error, StackTrace stackTrace) {
              if (!closed) controller.addError(error, stackTrace);
              close();
            },
            onDone: close,
            cancelOnError: true,
          );
    } catch (error, stackTrace) {
      if (!closed) {
        controller.addError(
          error is LlmException ? error : LlmException('请求模型服务失败：$error'),
          stackTrace,
        );
      }
      await close();
    }
  }

  controller.onListen = start;
  controller.onCancel = () async {
    closed = true;
    await subscription?.cancel();
    httpClient?.close(force: true);
  };
  return controller.stream;
}

/// 从服务商的错误响应里提取可读信息，避免把整段 HTML 抛给用户。
String errorMessageFromBody(String body, int statusCode) {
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
  final preview = trimmed.length > 300
      ? '${trimmed.substring(0, 300)}…'
      : trimmed;
  return '模型服务返回 HTTP $statusCode：$preview';
}
