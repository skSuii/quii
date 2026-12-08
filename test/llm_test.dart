import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quote/llm/chat_agent.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/llm/openai_client.dart';
import 'package:quote/llm/quote_tools.dart';

/// 构造一行 SSE data 事件。
String _sse(Map<String, Object?> payload) => 'data: ${jsonEncode(payload)}\n';

/// 按预设脚本依次返回事件的假客户端，用于验证工具调用循环。
class _ScriptedClient extends OpenAiCompatibleClient {
  _ScriptedClient(this.responses);

  final List<List<LlmStreamEvent>> responses;
  final List<List<LlmMessage>> requests = <List<LlmMessage>>[];

  @override
  Stream<LlmStreamEvent> streamChat({
    required LlmConfig config,
    required List<LlmMessage> messages,
    List<LlmTool> tools = const <LlmTool>[],
    int? maxTokens,
  }) async* {
    requests.add(List<LlmMessage>.from(messages));
    final index = requests.length - 1;
    yield* Stream<LlmStreamEvent>.fromIterable(responses[index]);
  }
}

void main() {
  group('LlmConfig', () {
    test('JSON 往返保留配置', () {
      const config = LlmConfig(
        providerId: 'deepseek',
        baseUrl: 'https://api.deepseek.com/v1',
        apiKey: 'sk-test',
        model: 'deepseek-chat',
        temperature: 0.3,
        fileRoot: r'D:\报价资料',
      );

      final restored = LlmConfig.fromJson(config.toJson());

      expect(restored.providerId, 'deepseek');
      expect(restored.baseUrl, 'https://api.deepseek.com/v1');
      expect(restored.apiKey, 'sk-test');
      expect(restored.model, 'deepseek-chat');
      expect(restored.temperature, 0.3);
      expect(restored.fileRoot, r'D:\报价资料');
    });

    test('endpointUrl 去掉末尾斜杠并补全路径', () {
      expect(
        const LlmConfig(baseUrl: 'https://api.deepseek.com/v1/').endpointUrl,
        'https://api.deepseek.com/v1/chat/completions',
      );
      expect(
        const LlmConfig(
          baseUrl: 'https://example.com/v1/chat/completions',
        ).endpointUrl,
        'https://example.com/v1/chat/completions',
      );
      expect(const LlmConfig().endpointUrl, isEmpty);
    });

    test('isConfigured 只要求地址与模型（本机模型可不填 Key）', () {
      expect(const LlmConfig().isConfigured, isFalse);
      expect(
        const LlmConfig(baseUrl: 'http://127.0.0.1:11434/v1', model: 'qwen')
            .isConfigured,
        isTrue,
      );
    });
  });

  group('OpenAiSseParser', () {
    test('跨分片解析文本增量并在 DONE 时收尾', () {
      final parser = OpenAiSseParser();
      final events = <LlmStreamEvent>[];

      events.addAll(parser.addChunk(_sse({
        'choices': [
          {
            'delta': {'content': '你'},
          },
        ],
      })));
      events.addAll(parser.addChunk(_sse({
        'choices': [
          {
            'delta': {'content': '好'},
            'finish_reason': 'stop',
          },
        ],
      })));
      events.addAll(parser.addChunk('data: [DONE]\n'));

      expect(
        events.whereType<LlmTextDelta>().map((event) => event.text).join(),
        '你好',
      );
      expect(events.whereType<LlmStreamDone>().single.finishReason, 'stop');
      expect(events.whereType<LlmToolCalls>(), isEmpty);
    });

    test('一行被拆成多个分片时先缓存再解析', () {
      final parser = OpenAiSseParser();
      final line = _sse({
        'choices': [
          {
            'delta': {'content': '片段'},
          },
        ],
      });
      final events = <LlmStreamEvent>[];

      events.addAll(parser.addChunk(line.substring(0, 18)));
      expect(events, isEmpty);

      events.addAll(parser.addChunk(line.substring(18)));
      expect(events.whereType<LlmTextDelta>().single.text, '片段');
    });

    test('拼接分片的工具调用参数', () {
      final parser = OpenAiSseParser();
      final events = <LlmStreamEvent>[];

      events.addAll(parser.addChunk(_sse({
        'choices': [
          {
            'delta': {
              'tool_calls': [
                {
                  'index': 0,
                  'id': 'call_1',
                  'function': {
                    'name': 'create_inquiry',
                    'arguments': '{"raw_',
                  },
                },
              ],
            },
          },
        ],
      })));
      events.addAll(parser.addChunk(_sse({
        'choices': [
          {
            'delta': {
              'tool_calls': [
                {
                  'index': 0,
                  'function': {
                    'arguments': 'request": "2.0mm 铝板"}',
                  },
                },
              ],
            },
          },
        ],
      })));
      events.addAll(parser.finish());

      final call = events.whereType<LlmToolCalls>().single.calls.single;
      expect(call.id, 'call_1');
      expect(call.name, 'create_inquiry');
      expect(call.argumentsMap['raw_request'], '2.0mm 铝板');
    });

    test('忽略注释行与非法 JSON', () {
      final parser = OpenAiSseParser();
      final events = <LlmStreamEvent>[];
      events.addAll(parser.addChunk(': keep-alive\n'));
      events.addAll(parser.addChunk('data: {oops\n'));
      events.addAll(parser.finish());

      expect(events.whereType<LlmTextDelta>(), isEmpty);
      expect(events.whereType<LlmToolCalls>(), isEmpty);
      expect(events.whereType<LlmStreamDone>(), hasLength(1));
    });
  });

  group('OpenAiCompatibleClient', () {
    test('流式请求携带鉴权头并解析 SSE 响应', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final received = <String>[];
      server.listen((request) async {
        received.add(
          request.headers.value(HttpHeaders.authorizationHeader) ?? '',
        );
        received.add(await utf8.decoder.bind(request).join());
        final response = request.response
          ..headers.contentType = ContentType('text', 'event-stream');
        response.add(utf8.encode(_sse({
          'choices': [
            {
              'delta': {'content': '你好'},
            },
          ],
        })));
        response.add(utf8.encode(_sse({
          'choices': [
            {
              'delta': <String, Object?>{},
              'finish_reason': 'stop',
            },
          ],
        })));
        response.add(utf8.encode('data: [DONE]\n'));
        await response.close();
      });

      final events = await const OpenAiCompatibleClient()
          .streamChat(
            config: LlmConfig(
              baseUrl: 'http://127.0.0.1:${server.port}/v1',
              apiKey: 'sk-test',
              model: 'demo-model',
            ),
            messages: const <LlmMessage>[
              LlmMessage(role: LlmRole.user, content: 'hi'),
            ],
          )
          .toList();

      expect(events.whereType<LlmTextDelta>().single.text, '你好');
      expect(events.whereType<LlmStreamDone>().single.finishReason, 'stop');
      expect(received.first, 'Bearer sk-test');
      expect(received[1], contains('"model":"demo-model"'));
      expect(received[1], contains('"stream":true'));
      await server.close(force: true);
    });

    test('HTTP 错误映射为可读的 LlmException', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.statusCode = HttpStatus.unauthorized;
        request.response.write(
          jsonEncode({
            'error': {'message': 'Invalid API key'},
          }),
        );
        await request.response.close();
      });

      await expectLater(
        const OpenAiCompatibleClient().streamChat(
          config: LlmConfig(
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            apiKey: 'bad-key',
            model: 'demo-model',
          ),
          messages: const <LlmMessage>[
            LlmMessage(role: LlmRole.user, content: 'hi'),
          ],
        ),
        emitsError(
          isA<LlmException>()
              .having((error) => error.message, 'message', 'Invalid API key')
              .having((error) => error.statusCode, 'statusCode', 401),
        ),
      );
      await server.close(force: true);
    });
  });

  group('ChatAgent', () {
    test('工具调用后把结果回填并继续生成', () async {
      final client = _ScriptedClient(<List<LlmStreamEvent>>[
        <LlmStreamEvent>[
          const LlmTextDelta('我来帮你创建任务。'),
          const LlmToolCalls(<LlmToolCall>[
            LlmToolCall(
              id: 'call_1',
              name: 'create_inquiry',
              arguments: '{"raw_request":"304 不锈钢法兰 DN50 100 件"}',
            ),
          ]),
          const LlmStreamDone(finishReason: 'tool_calls'),
        ],
        <LlmStreamEvent>[
          const LlmTextDelta('任务已创建，编号 #7。'),
          const LlmStreamDone(finishReason: 'stop'),
        ],
      ]);
      final executed = <LlmToolCall>[];

      final events = await ChatAgent(client: client, maxToolRounds: 2)
          .run(
            config: const LlmConfig(
              baseUrl: 'http://localhost/v1',
              model: 'demo',
            ),
            conversation: const <LlmMessage>[
              LlmMessage(
                role: LlmRole.user,
                content: '询价 304 不锈钢法兰 DN50 100 件',
              ),
            ],
            tools: quoteAgentTools,
            executeTool: (call) async {
              executed.add(call);
              return const ToolOutcome(
                content: '已创建询价任务 #7',
                cardTitle: '询价任务已创建',
              );
            },
          )
          .toList();

      expect(executed.single.name, 'create_inquiry');
      expect(
        events
            .whereType<AgentTextDelta>()
            .map((event) => event.text)
            .join(),
        '我来帮你创建任务。任务已创建，编号 #7。',
      );
      expect(
        events.whereType<AgentToolFinished>().single.outcome.cardTitle,
        '询价任务已创建',
      );
      expect(events.last, isA<AgentFinished>());

      // 第二次请求应包含助手工具调用与工具结果，模型才能接着回答。
      final second = client.requests[1];
      expect(
        second.any(
          (message) =>
              message.role == LlmRole.assistant &&
              message.toolCalls.isNotEmpty,
        ),
        isTrue,
      );
      expect(
        second.any(
          (message) =>
              message.role == LlmRole.tool && message.toolCallId == 'call_1',
        ),
        isTrue,
      );
    });
  });

  group('工具参数解析', () {
    test('兼容 Markdown 代码块包裹的 JSON', () {
      const call = LlmToolCall(
        id: 'c1',
        name: 'get_inquiry',
        arguments: '```json\n{"id": 3}\n```',
      );
      expect(call.argumentsMap['id'], 3);
    });

    test('非法 JSON 返回空表', () {
      const call = LlmToolCall(id: 'c1', name: 'get_inquiry', arguments: '{oops');
      expect(call.argumentsMap, isEmpty);
    });
  });
}
