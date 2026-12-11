import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quote/llm/anthropic_client.dart';
import 'package:quote/llm/chat_agent.dart';
import 'package:quote/llm/chat_title_generator.dart';
import 'package:quote/llm/gemini_client.dart';
import 'package:quote/llm/llm_client.dart';
import 'package:quote/llm/llm_client_factory.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/llm/openai_client.dart';
import 'package:quote/llm/quote_tools.dart';
import 'package:quote/llm/token_estimator.dart';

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
        protocol: LlmApiProtocol.openAiCompatible,
        reasoningEffort: LlmReasoningEffort.high,
      );

      final restored = LlmConfig.fromJson(config.toJson());

      expect(restored.providerId, 'deepseek');
      expect(restored.baseUrl, 'https://api.deepseek.com/v1');
      expect(restored.apiKey, 'sk-test');
      expect(restored.model, 'deepseek-chat');
      expect(restored.temperature, 0.3);
      expect(restored.fileRoot, r'D:\报价资料');
      expect(restored.protocol, LlmApiProtocol.openAiCompatible);
      expect(restored.reasoningEffort, LlmReasoningEffort.high);
    });

    test('思考强度按模型能力决定，旧配置默认中', () {
      final legacy = LlmConfig.fromJson(<String, Object?>{
        'model': 'deepseek-chat',
      });
      expect(legacy.reasoningEffort, LlmReasoningEffort.medium);

      const mimo = LlmConfig(model: 'mimo-v2.6-pro');
      expect(mimo.sendsReasoningEffort, isTrue);

      const plain = LlmConfig(model: 'deepseek-chat');
      expect(plain.sendsReasoningEffort, isFalse);

      const off = LlmConfig(
        model: 'mimo-v2.6-pro',
        reasoningEffort: LlmReasoningEffort.off,
      );
      expect(off.sendsReasoningEffort, isFalse);
    });

    test('旧配置缺协议字段时按服务商预设推断', () {
      final anthropic = LlmConfig.fromJson(<String, Object?>{
        'providerId': 'anthropic',
        'baseUrl': 'https://api.anthropic.com',
        'model': 'claude-sonnet-5-5',
      });
      expect(anthropic.protocol, LlmApiProtocol.anthropic);

      final custom = LlmConfig.fromJson(<String, Object?>{
        'baseUrl': 'https://generativelanguage.googleapis.com/v1beta',
        'model': 'gemini-3.8-flash',
      });
      expect(custom.protocol, LlmApiProtocol.gemini);

      final plain = LlmConfig.fromJson(<String, Object?>{
        'baseUrl': 'https://api.deepseek.com/v1',
      });
      expect(plain.protocol, LlmApiProtocol.openAiCompatible);
    });

    test('endpointUrl 去掉末尾斜杠并补全路径', () {
      expect(
        const LlmConfig(baseUrl: 'https://api.deepseek.com/v1/').endpointUrl,
        'https://api.deepseek.com/v1/chat/completions',
      );
      expect(
        const LlmConfig(baseUrl: 'https://example.com/v1/chat/completions')
            .endpointUrl,
        'https://example.com/v1/chat/completions',
      );
      expect(const LlmConfig().endpointUrl, isEmpty);
    });

    test('Anthropic 与 Gemini 的请求地址', () {
      expect(
        const LlmConfig(baseUrl: 'https://api.anthropic.com')
            .anthropicMessagesUrl,
        'https://api.anthropic.com/v1/messages',
      );
      expect(
        const LlmConfig(baseUrl: 'https://api.anthropic.com/v1/')
            .anthropicMessagesUrl,
        'https://api.anthropic.com/v1/messages',
      );
      expect(
        const LlmConfig(
          baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
          model: 'gemini-3.8-flash',
        ).geminiStreamUrl,
        'https://generativelanguage.googleapis.com/v1beta/models/'
        'gemini-3.8-flash:streamGenerateContent?alt=sse',
      );
      // 允许带 models/ 前缀，也允许直接粘贴完整地址。
      expect(
        const LlmConfig(
          baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
          model: 'models/gemini-3.8-flash',
        ).geminiStreamUrl,
        contains('/models/gemini-3.8-flash:streamGenerateContent'),
      );
      expect(
        const LlmConfig(
          baseUrl:
              'https://proxy.example.com/v1beta/models/x:streamGenerateContent',
        ).geminiStreamUrl,
        'https://proxy.example.com/v1beta/models/x:streamGenerateContent?alt=sse',
      );
      expect(
        const LlmConfig(baseUrl: 'https://x/v1beta', model: '').geminiStreamUrl,
        isEmpty,
      );
    });

    test('isConfigured 只要求地址与模型（本机模型可不填 Key）', () {
      expect(const LlmConfig().isConfigured, isFalse);
      expect(
        const LlmConfig(
          baseUrl: 'http://127.0.0.1:11434/v1',
          model: 'qwen',
        ).isConfigured,
        isTrue,
      );
    });

    test('讯飞星辰预设指向 MaaS 地址并默认 spark-x2.6-4b', () {
      final preset = llmProviderPresets.firstWhere(
        (preset) => preset.id == 'xfyun',
      );

      expect(preset.baseUrl, 'https://maas-api.cn-huabei-1.xf-yun.com/v2');
      expect(preset.defaultModel, 'spark-x2.6-4b');
      expect(preset.suggestedModels, contains('spark-x2.6'));
      expect(
        LlmConfig(providerId: preset.id, baseUrl: preset.baseUrl).endpointUrl,
        'https://maas-api.cn-huabei-1.xf-yun.com/v2/chat/completions',
      );
    });

    test('讯飞星辰省略采样参数并改用 max_completion_tokens', () {
      const presetConfig = LlmConfig(
        providerId: 'xfyun',
        baseUrl: 'https://maas-api.cn-huabei-1.xf-yun.com/v2',
        model: 'spark-x2.6-4b',
        temperature: 0.7,
      );
      expect(presetConfig.isXfyunMaas, isTrue);
      expect(presetConfig.sendsSamplingParams, isFalse);
      expect(presetConfig.maxTokensField, 'max_completion_tokens');

      // 自定义服务商手动填了 MaaS 域名时同样生效。
      const custom = LlmConfig(
        baseUrl: 'https://maas-api.cn-huabei-1.xf-yun.com/v2',
      );
      expect(custom.isXfyunMaas, isTrue);

      // 其他服务商保持原样。
      const deepseek = LlmConfig(baseUrl: 'https://api.deepseek.com/v1');
      expect(deepseek.isXfyunMaas, isFalse);
      expect(deepseek.sendsSamplingParams, isTrue);
      expect(deepseek.maxTokensField, 'max_tokens');
    });

    test('推理模型省略采样参数并改用 max_completion_tokens', () {
      const reasoning = LlmConfig(
        baseUrl: 'https://api.openai.com/v1',
        model: 'gpt-6.2-sol',
      );
      expect(reasoning.isReasoningModel, isTrue);
      expect(reasoning.sendsSamplingParams, isFalse);
      expect(reasoning.maxTokensField, 'max_completion_tokens');

      const oSeries = LlmConfig(model: 'o4-mini');
      expect(oSeries.isReasoningModel, isTrue);

      const regular = LlmConfig(model: 'deepseek-chat');
      expect(regular.isReasoningModel, isFalse);
      expect(regular.sendsSamplingParams, isTrue);
      expect(regular.maxTokensField, 'max_tokens');
    });

    test('小米 MiMo 预设使用 api-key 鉴权头', () {
      final preset = llmProviderPresets.firstWhere(
        (preset) => preset.id == 'mimo',
      );
      expect(preset.baseUrl, 'https://api.xiaomimimo.com/v1');
      expect(preset.authHeaderName, 'api-key');
      expect(
        LlmConfig(providerId: 'mimo', baseUrl: preset.baseUrl).authHeaderName,
        'api-key',
      );
      // 自定义服务商手动填了 MiMo 域名时同样生效。
      expect(
        const LlmConfig(baseUrl: 'https://api.xiaomimimo.com/v1')
            .authHeaderName,
        'api-key',
      );
      expect(
        const LlmConfig(baseUrl: 'https://api.deepseek.com/v1').authHeaderName,
        'Authorization',
      );
    });

    test('Anthropic 协议不发送 temperature', () {
      const config = LlmConfig(
        protocol: LlmApiProtocol.anthropic,
        model: 'claude-sonnet-5-5',
      );
      expect(config.sendsSamplingParams, isFalse);
    });

    test('服务商预设 id 唯一，并覆盖三类协议', () {
      final ids = llmProviderPresets.map((preset) => preset.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(
        llmProviderPresets.any(
          (preset) => preset.protocol == LlmApiProtocol.anthropic,
        ),
        isTrue,
      );
      expect(
        llmProviderPresets.any(
          (preset) => preset.protocol == LlmApiProtocol.gemini,
        ),
        isTrue,
      );
      expect(
        llmProviderPresets.any(
          (preset) => preset.protocol == LlmApiProtocol.openAiCompatible,
        ),
        isTrue,
      );
    });
  });

  group('OpenAiSseParser', () {
    test('跨分片解析文本增量并在 DONE 时收尾', () {
      final parser = OpenAiSseParser();
      final events = <LlmStreamEvent>[];

      events.addAll(
        parser.addChunk(
          _sse({
            'choices': [
              {
                'delta': {'content': '你'},
              },
            ],
          }),
        ),
      );
      events.addAll(
        parser.addChunk(
          _sse({
            'choices': [
              {
                'delta': {'content': '好'},
                'finish_reason': 'stop',
              },
            ],
          }),
        ),
      );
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

      events.addAll(
        parser.addChunk(
          _sse({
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
          }),
        ),
      );
      events.addAll(
        parser.addChunk(
          _sse({
            'choices': [
              {
                'delta': {
                  'tool_calls': [
                    {
                      'index': 0,
                      'function': {'arguments': 'request": "2.0mm 铝板"}'},
                    },
                  ],
                },
              },
            ],
          }),
        ),
      );
      events.addAll(parser.finish());

      final call = events.whereType<LlmToolCalls>().single.calls.single;
      expect(call.id, 'call_1');
      expect(call.name, 'create_inquiry');
      expect(call.argumentsMap['raw_request'], '2.0mm 铝板');
    });

    test('解析 reasoning_content 思考增量', () {
      final parser = OpenAiSseParser();
      final events = parser.addChunk(
        _sse({
          'choices': [
            {
              'delta': {'reasoning_content': '先确认规格', 'content': ''},
            },
          ],
        }),
      );
      expect(
        events.whereType<LlmReasoningDelta>().map((e) => e.text).join(),
        '先确认规格',
      );
      expect(events.whereType<LlmTextDelta>(), isEmpty);
    });

    test('解析 usage（含缓存命中）', () {
      final parser = OpenAiSseParser();
      final events = <LlmStreamEvent>[];
      events.addAll(
        parser.addChunk(
          _sse({
            'choices': <Object?>[],
            'usage': {
              'prompt_tokens': 120,
              'completion_tokens': 30,
              'prompt_tokens_details': {'cached_tokens': 80},
            },
          }),
        ),
      );
      events.addAll(parser.finish());

      final usage = events.whereType<LlmStreamDone>().single.usage!;
      expect(usage.promptTokens, 120);
      expect(usage.completionTokens, 30);
      expect(usage.cachedTokens, 80);
      expect(usage.totalTokens, 150);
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

  group('Anthropic', () {
    test('请求体：system 提取、工具调用与结果、max_tokens 必填', () {
      final body = buildAnthropicRequestBody(
        config: const LlmConfig(
          protocol: LlmApiProtocol.anthropic,
          model: 'claude-sonnet-5-5',
          reasoningEffort: LlmReasoningEffort.off,
        ),
        messages: const <LlmMessage>[
          LlmMessage(role: LlmRole.system, content: '系统提示'),
          LlmMessage(role: LlmRole.user, content: '你好'),
          LlmMessage(
            role: LlmRole.assistant,
            content: '',
            toolCalls: <LlmToolCall>[
              LlmToolCall(
                id: 'toolu_1',
                name: 'get_inquiry',
                arguments: '{"id":3}',
              ),
            ],
          ),
          LlmMessage(
            role: LlmRole.tool,
            content: '任务 #3',
            toolCallId: 'toolu_1',
          ),
        ],
        tools: quoteAgentTools.take(1).toList(),
      );

      expect(body['system'], '系统提示');
      expect(body['max_tokens'], anthropicDefaultMaxTokens);
      expect(body.containsKey('temperature'), isFalse);

      final messages = body['messages'] as List;
      expect(messages, hasLength(3));
      final assistant = messages[1] as Map;
      final blocks = assistant['content'] as List;
      final toolUse = blocks.last as Map;
      expect(toolUse['type'], 'tool_use');
      expect(toolUse['id'], 'toolu_1');
      expect(toolUse['input'], <String, Object?>{'id': 3});

      final toolResult =
          ((messages[2] as Map)['content'] as List).single as Map;
      expect(toolResult['type'], 'tool_result');
      expect(toolResult['tool_use_id'], 'toolu_1');
      expect(toolResult['content'], '任务 #3');

      final tools = body['tools'] as List;
      expect((tools.single as Map)['name'], 'create_inquiry');
      expect((tools.single as Map)['input_schema'], isA<Map>());
    });

    test('思考强度映射到 thinking.budget_tokens 并回传思考块', () {
      final body = buildAnthropicRequestBody(
        config: const LlmConfig(
          protocol: LlmApiProtocol.anthropic,
          model: 'claude-sonnet-5-5',
          reasoningEffort: LlmReasoningEffort.high,
        ),
        messages: const <LlmMessage>[
          LlmMessage(
            role: LlmRole.assistant,
            content: '答案',
            reasoning: '先确认数量',
          ),
        ],
      );
      final thinking = body['thinking'] as Map;
      expect(thinking['type'], 'enabled');
      expect(thinking['budget_tokens'], LlmReasoningEffort.high.budget);
      expect(
        body['max_tokens'],
        anthropicDefaultMaxTokens + LlmReasoningEffort.high.budget,
      );

      final assistant = (body['messages'] as List).single as Map;
      final blocks = assistant['content'] as List;
      expect(blocks.first['type'], 'thinking');
      expect(blocks.first['thinking'], '先确认数量');
    });

    test('连续同类消息合并成一个 turn', () {
      final body = buildAnthropicRequestBody(
        config: const LlmConfig(model: 'claude-sonnet-5-5'),
        messages: const <LlmMessage>[
          LlmMessage(role: LlmRole.user, content: '第一句'),
          LlmMessage(role: LlmRole.user, content: '第二句'),
        ],
      );
      final messages = body['messages'] as List;
      expect(messages, hasLength(1));
      expect((messages.single as Map)['content'], hasLength(2));
    });

    test('SSE 解析文本增量、工具调用与 stop_reason', () {
      final parser = AnthropicSseParser();
      final events = <LlmStreamEvent>[];
      events.addAll(
        parser.addChunk(
          _sse({
            'type': 'message_start',
            'message': {
              'usage': {
                'input_tokens': 100,
                'cache_read_input_tokens': 800,
                'cache_creation_input_tokens': 50,
                'output_tokens': 1,
              },
            },
          }),
        ),
      );
      events.addAll(
        parser.addChunk(
          _sse({
            'type': 'content_block_start',
            'index': 0,
            'content_block': {'type': 'text', 'text': ''},
          }),
        ),
      );
      events.addAll(
        parser.addChunk(
          _sse({
            'type': 'content_block_delta',
            'index': 0,
            'delta': {'type': 'text_delta', 'text': '你好'},
          }),
        ),
      );
      events.addAll(
        parser.addChunk(
          _sse({
            'type': 'content_block_start',
            'index': 1,
            'content_block': {
              'type': 'tool_use',
              'id': 'toolu_1',
              'name': 'get_inquiry',
              'input': <String, Object?>{},
            },
          }),
        ),
      );
      events.addAll(
        parser.addChunk(
          _sse({
            'type': 'content_block_delta',
            'index': 1,
            'delta': {'type': 'input_json_delta', 'partial_json': '{"id": 3}'},
          }),
        ),
      );
      events.addAll(
        parser.addChunk(
          _sse({
            'type': 'message_delta',
            'delta': {'stop_reason': 'tool_use'},
            'usage': {'output_tokens': 25},
          }),
        ),
      );
      events.addAll(parser.addChunk(_sse({'type': 'message_stop'})));

      expect(events.whereType<LlmTextDelta>().single.text, '你好');
      final call = events.whereType<LlmToolCalls>().single.calls.single;
      expect(call.id, 'toolu_1');
      expect(call.name, 'get_inquiry');
      expect(call.argumentsMap['id'], 3);
      expect(
        events.whereType<LlmStreamDone>().single.finishReason,
        'tool_calls',
      );
      final usage = events.whereType<LlmStreamDone>().single.usage!;
      expect(usage.promptTokens, 950);
      expect(usage.cachedTokens, 800);
      expect(usage.completionTokens, 25);
    });

    test('错误事件转成 LlmException', () {
      final parser = AnthropicSseParser();
      expect(
        () => parser.addChunk(
          _sse({
            'type': 'error',
            'error': {'type': 'overloaded_error', 'message': '服务繁忙'},
          }),
        ),
        throwsA(
          isA<LlmException>().having(
            (error) => error.message,
            'message',
            '服务繁忙',
          ),
        ),
      );
    });
  });

  group('Gemini', () {
    test('请求体：systemInstruction、角色映射与 functionResponse 名称', () {
      final body = buildGeminiRequestBody(
        config: const LlmConfig(
          protocol: LlmApiProtocol.gemini,
          model: 'gemini-3.8-flash',
        ),
        messages: const <LlmMessage>[
          LlmMessage(role: LlmRole.system, content: '系统提示'),
          LlmMessage(role: LlmRole.user, content: '你好'),
          LlmMessage(
            role: LlmRole.assistant,
            content: '',
            toolCalls: <LlmToolCall>[
              LlmToolCall(
                id: 'call_0',
                name: 'get_inquiry',
                arguments: '{"id":3}',
                thoughtSignature: 'sig-1',
              ),
            ],
          ),
          LlmMessage(
            role: LlmRole.tool,
            content: '任务 #3',
            toolCallId: 'call_0',
          ),
        ],
        tools: quoteAgentTools.take(1).toList(),
        maxTokens: 128,
      );

      final system = body['systemInstruction'] as Map;
      expect((system['parts'] as List).single, {'text': '系统提示'});

      final contents = body['contents'] as List;
      expect((contents[0] as Map)['role'], 'user');
      final modelTurn = contents[1] as Map;
      expect(modelTurn['role'], 'model');
      final callPart = (modelTurn['parts'] as List).last as Map;
      expect(callPart['thoughtSignature'], 'sig-1');
      final functionCall = callPart['functionCall'] as Map;
      expect(functionCall['name'], 'get_inquiry');
      expect(functionCall['args'], {'id': 3});

      final toolTurn = contents[2] as Map;
      final response =
          ((toolTurn['parts'] as List).single as Map)['functionResponse']
              as Map;
      expect(response['name'], 'get_inquiry');

      final generation = body['generationConfig'] as Map;
      expect(generation['maxOutputTokens'], 128);

      final declarations =
          ((body['tools'] as List).single as Map)['functionDeclarations']
              as List;
      final parameters = (declarations.single as Map)['parameters'] as Map;
      // minimum / maximum 不在 Gemini 支持的字段里，应被剔除。
      expect(jsonEncode(parameters), isNot(contains('minimum')));
      expect(parameters['type'], 'object');
    });

    test('无参数工具省略 parameters', () {
      final body = buildGeminiRequestBody(
        config: const LlmConfig(model: 'gemini-3.8-flash'),
        messages: const <LlmMessage>[
          LlmMessage(role: LlmRole.user, content: 'hi'),
        ],
        tools: <LlmTool>[
          quoteAgentTools.firstWhere((tool) => tool.name == 'open_workbench'),
        ],
      );
      final declaration =
          (((body['tools'] as List).single as Map)['functionDeclarations']
                      as List)
                  .single
              as Map;
      expect(declaration.containsKey('parameters'), isFalse);
    });

    test('SSE 解析文本、functionCall 与 finishReason', () {
      final parser = GeminiSseParser();
      final events = <LlmStreamEvent>[];
      events.addAll(
        parser.addChunk(
          _sse({
            'candidates': [
              {
                'content': {
                  'role': 'model',
                  'parts': [
                    {'text': '你好'},
                  ],
                },
              },
            ],
          }),
        ),
      );
      events.addAll(
        parser.addChunk(
          _sse({
            'candidates': [
              {
                'content': {
                  'role': 'model',
                  'parts': [
                    {
                      'functionCall': {
                        'name': 'list_inquiries',
                        'args': {'limit': 5},
                      },
                      'thoughtSignature': 'sig-1',
                    },
                  ],
                },
                'finishReason': 'STOP',
              },
            ],
            'usageMetadata': {
              'promptTokenCount': 90,
              'candidatesTokenCount': 12,
              'cachedContentTokenCount': 40,
            },
          }),
        ),
      );
      events.addAll(parser.finish());

      expect(events.whereType<LlmTextDelta>().single.text, '你好');
      final call = events.whereType<LlmToolCalls>().single.calls.single;
      expect(call.name, 'list_inquiries');
      expect(call.argumentsMap['limit'], 5);
      expect(call.thoughtSignature, 'sig-1');
      expect(events.whereType<LlmStreamDone>().single.finishReason, 'stop');
      final usage = events.whereType<LlmStreamDone>().single.usage!;
      expect(usage.promptTokens, 90);
      expect(usage.completionTokens, 12);
      expect(usage.cachedTokens, 40);
    });

    test('思考增量来自 thought part，强度映射到 thinkingConfig', () {
      final body = buildGeminiRequestBody(
        config: const LlmConfig(
          protocol: LlmApiProtocol.gemini,
          model: 'gemini-3.8-flash',
          reasoningEffort: LlmReasoningEffort.low,
        ),
        messages: const <LlmMessage>[
          LlmMessage(role: LlmRole.user, content: 'hi'),
        ],
      );
      final generation = body['generationConfig'] as Map;
      final thinking = generation['thinkingConfig'] as Map;
      expect(thinking['thinkingBudget'], LlmReasoningEffort.low.budget);
      expect(thinking['includeThoughts'], isTrue);

      final parser = GeminiSseParser();
      final events = parser.addChunk(
        _sse({
          'candidates': [
            {
              'content': {
                'parts': <Object?>[
                  {'text': '先拆解需求', 'thought': true},
                  {'text': '最终答案'},
                ],
              },
            },
          ],
        }),
      );
      expect(
        events.whereType<LlmReasoningDelta>().map((e) => e.text).join(),
        '先拆解需求',
      );
      expect(events.whereType<LlmTextDelta>().single.text, '最终答案');
    });

    test('安全拦截转成可读异常', () {
      final parser = GeminiSseParser();
      expect(
        () => parser.addChunk(
          _sse({
            'promptFeedback': {'blockReason': 'SAFETY'},
          }),
        ),
        throwsA(
          isA<LlmException>().having(
            (error) => error.message,
            'message',
            contains('SAFETY'),
          ),
        ),
      );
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
        response.add(
          utf8.encode(
            _sse({
              'choices': [
                {
                  'delta': {'content': '你好'},
                },
              ],
            }),
          ),
        );
        response.add(
          utf8.encode(
            _sse({
              'choices': [
                {'delta': <String, Object?>{}, 'finish_reason': 'stop'},
              ],
            }),
          ),
        );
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
      expect(received[1], contains('"stream_options"'));
      expect(received[1], contains('"include_usage":true'));
      await server.close(force: true);
    });

    test('讯飞星辰请求省略 temperature 并发送 max_completion_tokens', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      String? requestBody;
      server.listen((request) async {
        requestBody = await utf8.decoder.bind(request).join();
        final response = request.response
          ..headers.contentType = ContentType('text', 'event-stream');
        response.add(utf8.encode('data: [DONE]\n'));
        await response.close();
      });

      await const OpenAiCompatibleClient()
          .streamChat(
            config: LlmConfig(
              providerId: 'xfyun',
              baseUrl: 'http://127.0.0.1:${server.port}/v2',
              apiKey: 'ak-test',
              model: 'spark-x2.6-4b',
            ),
            messages: const <LlmMessage>[
              LlmMessage(role: LlmRole.user, content: 'hi'),
            ],
            maxTokens: 16,
          )
          .toList();

      final body = jsonDecode(requestBody!) as Map<String, Object?>;
      expect(body.containsKey('temperature'), isFalse);
      expect(body['max_completion_tokens'], 16);
      expect(body.containsKey('max_tokens'), isFalse);
      expect(body['model'], 'spark-x2.6-4b');
      await server.close(force: true);
    });

    test('MiMo 使用 api-key 请求头而不是 Bearer', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      String? apiKey;
      String? authorization;
      String? requestBody;
      server.listen((request) async {
        apiKey = request.headers.value('api-key');
        authorization = request.headers.value(HttpHeaders.authorizationHeader);
        requestBody = await utf8.decoder.bind(request).join();
        final response = request.response
          ..headers.contentType = ContentType('text', 'event-stream');
        response.add(utf8.encode('data: [DONE]\n'));
        await response.close();
      });

      await const OpenAiCompatibleClient()
          .streamChat(
            config: LlmConfig(
              providerId: 'mimo',
              baseUrl: 'http://127.0.0.1:${server.port}/v1',
              apiKey: 'mimo-key',
              model: 'mimo-v2.6-pro',
            ),
            messages: const <LlmMessage>[
              LlmMessage(role: LlmRole.user, content: 'hi'),
            ],
          )
          .toList();

      expect(apiKey, 'mimo-key');
      expect(authorization, isNull);
      final body = jsonDecode(requestBody!) as Map<String, Object?>;
      expect(body['reasoning_effort'], 'medium');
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

  group('AnthropicClient / GeminiClient 传输', () {
    test('Anthropic 请求 /v1/messages 并携带 x-api-key 与版本头', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      String? path;
      String? apiKey;
      String? version;
      String? body;
      server.listen((request) async {
        path = request.uri.path;
        apiKey = request.headers.value('x-api-key');
        version = request.headers.value('anthropic-version');
        body = await utf8.decoder.bind(request).join();
        final response = request.response
          ..headers.contentType = ContentType('text', 'event-stream');
        response.add(utf8.encode(_sse({'type': 'message_stop'})));
        await response.close();
      });

      final events = await const AnthropicClient()
          .streamChat(
            config: LlmConfig(
              protocol: LlmApiProtocol.anthropic,
              baseUrl: 'http://127.0.0.1:${server.port}',
              apiKey: 'sk-ant-test',
              model: 'claude-sonnet-5-5',
              reasoningEffort: LlmReasoningEffort.off,
            ),
            messages: const <LlmMessage>[
              LlmMessage(role: LlmRole.user, content: 'hi'),
            ],
          )
          .toList();

      expect(path, '/v1/messages');
      expect(apiKey, 'sk-ant-test');
      expect(version, '2023-06-01');
      final request = jsonDecode(body!) as Map<String, Object?>;
      expect(request['model'], 'claude-sonnet-5-5');
      expect(request['max_tokens'], anthropicDefaultMaxTokens);
      expect(events.whereType<LlmStreamDone>(), hasLength(1));
      await server.close(force: true);
    });

    test(
      'Gemini 请求 streamGenerateContent?alt=sse 并携带 x-goog-api-key',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        String? path;
        String? query;
        String? apiKey;
        server.listen((request) async {
          path = request.uri.path;
          query = request.uri.query;
          apiKey = request.headers.value('x-goog-api-key');
          await utf8.decoder.bind(request).join();
          final response = request.response
            ..headers.contentType = ContentType('text', 'event-stream');
          response.add(
            utf8.encode(
              _sse({
                'candidates': [
                  {
                    'content': {
                      'role': 'model',
                      'parts': [
                        {'text': 'ok'},
                      ],
                    },
                    'finishReason': 'STOP',
                  },
                ],
              }),
            ),
          );
          await response.close();
        });

        final events = await const GeminiClient()
            .streamChat(
              config: LlmConfig(
                protocol: LlmApiProtocol.gemini,
                baseUrl: 'http://127.0.0.1:${server.port}/v1beta',
                apiKey: 'gem-key',
                model: 'gemini-3.8-flash',
              ),
              messages: const <LlmMessage>[
                LlmMessage(role: LlmRole.user, content: 'hi'),
              ],
            )
            .toList();

        expect(path, '/v1beta/models/gemini-3.8-flash:streamGenerateContent');
        expect(query, 'alt=sse');
        expect(apiKey, 'gem-key');
        expect(events.whereType<LlmTextDelta>().single.text, 'ok');
        await server.close(force: true);
      },
    );
  });

  group('客户端工厂', () {
    test('按协议返回对应客户端', () {
      expect(
        createLlmClient(const LlmConfig(protocol: LlmApiProtocol.anthropic)),
        isA<AnthropicClient>(),
      );
      expect(
        createLlmClient(const LlmConfig(protocol: LlmApiProtocol.gemini)),
        isA<GeminiClient>(),
      );
      expect(
        createLlmClient(
          const LlmConfig(protocol: LlmApiProtocol.openAiCompatible),
        ),
        isA<OpenAiCompatibleClient>(),
      );
    });
  });

  group('ChatAgent', () {
    test('工具调用后把结果回填并继续生成', () async {
      final client = _ScriptedClient(<List<LlmStreamEvent>>[
        <LlmStreamEvent>[
          const LlmReasoningDelta('先确认需求是否完整。'),
          const LlmTextDelta('我来帮你创建任务。'),
          const LlmToolCalls(<LlmToolCall>[
            LlmToolCall(
              id: 'call_1',
              name: 'create_inquiry',
              arguments: '{"raw_request":"304 不锈钢法兰 DN50 100 件"}',
            ),
          ]),
          const LlmStreamDone(
            finishReason: 'tool_calls',
            usage: LlmUsage(
              promptTokens: 100,
              completionTokens: 10,
              cachedTokens: 60,
            ),
          ),
        ],
        <LlmStreamEvent>[
          const LlmTextDelta('任务已创建，编号 #7。'),
          const LlmStreamDone(
            finishReason: 'stop',
            usage: LlmUsage(promptTokens: 150, completionTokens: 20),
          ),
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
            .whereType<AgentReasoningDelta>()
            .map((event) => event.text)
            .join(),
        '先确认需求是否完整。',
      );
      expect(
        client.requests[1]
            .firstWhere((message) => message.role == LlmRole.assistant)
            .reasoning,
        '先确认需求是否完整。',
      );
      expect(
        events.whereType<AgentTextDelta>().map((event) => event.text).join(),
        '我来帮你创建任务。任务已创建，编号 #7。',
      );
      expect(
        events.whereType<AgentToolFinished>().single.outcome.cardTitle,
        '询价任务已创建',
      );
      expect(events.last, isA<AgentFinished>());

      // 多轮用量累加；上下文取最后一轮的输入规模。流式期间会多次发
      // AgentUsage（本地估算 → 真实值校正），最后一个才是最终结果。
      final usageEvent = events.whereType<AgentUsage>().last;
      expect(usageEvent.usage.promptTokens, 250);
      expect(usageEvent.usage.completionTokens, 30);
      expect(usageEvent.usage.cachedTokens, 60);
      expect(usageEvent.contextTokens, 150);

      // 第二次请求应包含助手工具调用与工具结果，模型才能接着回答。
      final second = client.requests[1];
      expect(
        second.any(
          (message) =>
              message.role == LlmRole.assistant && message.toolCalls.isNotEmpty,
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

  group('本地 token 估算', () {
    test('中文按字、英文按 4 字符一词估算', () {
      expect(estimateTokens('你好世界'), 4);
      expect(estimateTokens('abcd efgh'), 2);
      expect(estimateTokens(''), 0);
    });

    test('把 system、工具定义计入输入规模', () {
      final plain = estimateMessagesTokens(<LlmMessage>[
        const LlmMessage(role: LlmRole.user, content: '你好'),
      ]);
      final withTool = estimateMessagesTokens(<LlmMessage>[
        const LlmMessage(role: LlmRole.user, content: '你好'),
      ], tools: quoteAgentTools);
      expect(withTool, greaterThan(plain));
    });
  });

  group('ChatAgent 实时用量', () {
    test('输出 token 随文本增长，服务商未返回 usage 时保留估算', () async {
      final client = _ScriptedClient(<List<LlmStreamEvent>>[
        <LlmStreamEvent>[
          const LlmTextDelta('你好'),
          const LlmTextDelta('世界'),
          const LlmStreamDone(finishReason: 'stop'),
        ],
      ]);

      final events = await ChatAgent(client: client)
          .run(
            config: const LlmConfig(
              baseUrl: 'http://localhost/v1',
              model: 'demo',
            ),
            conversation: const <LlmMessage>[
              LlmMessage(role: LlmRole.user, content: '你好'),
            ],
            tools: const <LlmTool>[],
            executeTool: (call) async => const ToolOutcome(content: ''),
          )
          .toList();

      final usages = events.whereType<AgentUsage>().toList();
      expect(usages.length, greaterThan(2));
      expect(usages.first.usage.promptTokens, greaterThan(0));
      expect(usages.first.usage.completionTokens, 0);
      expect(usages[1].usage.completionTokens, 2);
      expect(usages.last.usage.completionTokens, 4);
      expect(events.last, isA<AgentFinished>());
    });
  });

  group('会话标题生成', () {
    test('根据模型回复生成标题并去掉引号', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        await utf8.decoder.bind(request).join();
        final response = request.response
          ..headers.contentType = ContentType('text', 'event-stream');
        response.add(
          utf8.encode(
            _sse({
              'choices': [
                {
                  'delta': {'content': '“铝板报价”'},
                },
              ],
            }),
          ),
        );
        response.add(utf8.encode('data: [DONE]\n'));
        await response.close();
      });

      final title = await generateChatTitle(
        config: LlmConfig(
          baseUrl: 'http://127.0.0.1:${server.port}/v1',
          model: 'demo-model',
        ),
        conversation: const <LlmMessage>[
          LlmMessage(role: LlmRole.user, content: '帮我问 2.0mm 铝板的价格'),
        ],
      );

      expect(title, '铝板报价');
      await server.close(force: true);
    });

    test('模型未返回内容时返回 null', () async {
      final title = await generateChatTitle(
        config: const LlmConfig(),
        conversation: const <LlmMessage>[],
      );
      expect(title, isNull);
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
      const call = LlmToolCall(
        id: 'c1',
        name: 'get_inquiry',
        arguments: '{oops',
      );
      expect(call.argumentsMap, isEmpty);
    });
  });
}
