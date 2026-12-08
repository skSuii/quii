import 'package:quote/llm/llm_types.dart';
import 'package:quote/llm/openai_client.dart';
import 'package:quote/llm/quote_tools.dart';

/// 对话助手的系统提示：约束它能做什么、不能做什么。
const String quoteAgentSystemPrompt =
    '你是 Quote 询价助手，运行在「报价复用与复核系统」的对话窗口中。\n'
    '职责：\n'
    '- 帮用户把采购需求整理清楚：物料、规格、数量、交期等；缺什么就追问什么。\n'
    '- 需要落地成任务时，调用 create_inquiry 创建询价任务；需要查看进度时调用 list_inquiries / get_inquiry。\n'
    '- 创建任务前先确认物料、规格和数量足够明确；信息不足时先向用户提问，不要编造。\n'
    '- 查找本地资料时用 search_files（按文件名）、search_file_content（按内容）和 read_file（读正文）；'
    '这些工具只能访问「文件工作目录」，越界路径会被拒绝，也不要去读取密钥、口令等敏感文件。\n'
    '- 需要最新外部信息时调用 web_search，并在回答中注明来源链接；不要编造搜索结果。\n'
    '- 不要编造任务编号、价格、库存或审批结果；所有业务数据只能来自工具返回。\n'
    '- 用简短、专业的中文回答，必要时分点说明。';

/// 对话代理产生的事件，供界面层消费。
sealed class ChatAgentEvent {
  const ChatAgentEvent();
}

class AgentTextDelta extends ChatAgentEvent {
  const AgentTextDelta(this.text);

  final String text;
}

class AgentToolStarted extends ChatAgentEvent {
  const AgentToolStarted(this.call);

  final LlmToolCall call;
}

class AgentToolFinished extends ChatAgentEvent {
  const AgentToolFinished(this.call, this.outcome);

  final LlmToolCall call;
  final ToolOutcome outcome;
}

class AgentFinished extends ChatAgentEvent {
  const AgentFinished();
}

/// 对话代理：负责多轮工具调用循环。
///
/// 一轮对话 = 请求模型 → 若模型要求调用工具，则执行工具并把结果回填 →
/// 再次请求模型，直到模型给出最终文本（最多 [maxToolRounds] 轮）。
class ChatAgent {
  ChatAgent({OpenAiCompatibleClient? client, this.maxToolRounds = 4})
      : _client = client ?? const OpenAiCompatibleClient();

  final OpenAiCompatibleClient _client;
  final int maxToolRounds;

  Stream<ChatAgentEvent> run({
    required LlmConfig config,
    required List<LlmMessage> conversation,
    required List<LlmTool> tools,
    required Future<ToolOutcome> Function(LlmToolCall call) executeTool,
  }) async* {
    final messages = <LlmMessage>[
      const LlmMessage(role: LlmRole.system, content: quoteAgentSystemPrompt),
      ...conversation,
    ];

    for (var round = 0; round <= maxToolRounds; round++) {
      final text = StringBuffer();
      final toolCalls = <LlmToolCall>[];
      await for (final event in _client.streamChat(
        config: config,
        messages: messages,
        tools: tools,
      )) {
        if (event is LlmTextDelta) {
          text.write(event.text);
          yield AgentTextDelta(event.text);
        } else if (event is LlmToolCalls) {
          toolCalls.addAll(event.calls);
        }
      }

      if (toolCalls.isEmpty) {
        yield const AgentFinished();
        return;
      }

      messages.add(
        LlmMessage(
          role: LlmRole.assistant,
          content: text.toString(),
          toolCalls: toolCalls,
        ),
      );
      for (final call in toolCalls) {
        yield AgentToolStarted(call);
        ToolOutcome outcome;
        try {
          outcome = await executeTool(call);
        } catch (error) {
          outcome = ToolOutcome(content: '工具 ${call.name} 执行失败：$error');
        }
        messages.add(
          LlmMessage(
            role: LlmRole.tool,
            content: outcome.content,
            toolCallId: call.id,
          ),
        );
        yield AgentToolFinished(call, outcome);
      }
    }

    yield const AgentFinished();
  }
}
