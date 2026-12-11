import 'dart:async';

import 'package:quote/llm/llm_client.dart';
import 'package:quote/llm/llm_client_factory.dart';
import 'package:quote/llm/llm_types.dart';

/// 根据对话内容生成会话标题（而非截取第一条用户消息）。
const String chatTitleSystemPrompt =
    '你是会话标题生成器。根据下面的对话，生成一个简短、准确的中文标题。\n'
    '要求：不超过 14 个字；只输出标题本身，不要引号、编号、解释或 Markdown；'
    '不要原样复述用户第一句话，要概括整段对话的主题与任务；'
    '不要用「新对话」「对话」「你好」这类空泛词。';

/// 用用户配置的模型生成标题；失败或模型未返回时返回 null，保持原标题。
Future<String?> generateChatTitle({
  required LlmConfig config,
  required List<LlmMessage> conversation,
}) async {
  if (!config.isConfigured || conversation.isEmpty) return null;
  final client = createLlmClient(config);
  final buffer = StringBuffer();

  try {
    await for (final event in client.streamChat(
      config: config,
      messages: <LlmMessage>[
        const LlmMessage(role: LlmRole.system, content: chatTitleSystemPrompt),
        ...conversation,
      ],
      maxTokens: 32,
    )) {
      if (event is LlmTextDelta) {
        buffer.write(event.text);
      } else if (event is LlmStreamDone) {
        break;
      }
    }
  } on Object {
    // 标题失败不影响对话本身，调用方保留原标题。
    return null;
  }

  final title = buffer
      .toString()
      .replaceAll(RegExp(r'["“”「」\n\r]'), '')
      .replaceAll(RegExp(r'^\s*\d+[.、)]\s*'), '')
      .trim();
  if (title.isEmpty) return null;
  return title.length <= 14 ? title : '${title.substring(0, 14)}…';
}
