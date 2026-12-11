import 'package:quote/llm/llm_client.dart';
import 'package:quote/llm/llm_client_factory.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/llm/quote_tools.dart';
import 'package:quote/llm/token_estimator.dart';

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

/// 思考过程增量（流式展示用）。
class AgentReasoningDelta extends ChatAgentEvent {
  const AgentReasoningDelta(this.text);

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

/// 本次生成累计的 token 用量（流式期间会多次发出）。
///
/// [usage] 是各轮请求之和：服务商返回真实 usage 前用本地估算值实时刷新，
/// 真实值到达后覆盖对应轮次的估算；[contextTokens] 是当前一轮的输入规模，
/// 即当前对话实际占用的上下文。
class AgentUsage extends ChatAgentEvent {
  const AgentUsage({required this.usage, required this.contextTokens});

  final LlmUsage usage;
  final int contextTokens;
}

/// 对话代理：负责多轮工具调用循环。
///
/// 一轮对话 = 请求模型 → 若模型要求调用工具，则执行工具并把结果回填 →
/// 再次请求模型，直到模型给出最终文本（最多 [maxToolRounds] 轮）。
class ChatAgent {
  ChatAgent({this.client, this.maxToolRounds = 4});

  /// 注入的客户端（测试用）；为空时按配置的协议在 [run] 中创建。
  final LlmClient? client;
  final int maxToolRounds;

  Stream<ChatAgentEvent> run({
    required LlmConfig config,
    required List<LlmMessage> conversation,
    required List<LlmTool> tools,
    required Future<ToolOutcome> Function(LlmToolCall call) executeTool,
  }) async* {
    final client = this.client ?? createLlmClient(config);
    final messages = <LlmMessage>[
      const LlmMessage(role: LlmRole.system, content: quoteAgentSystemPrompt),
      ...conversation,
    ];

    /// 服务商已确认的用量与当前轮次的本地估算分开维护：真实值到达时覆盖估算，
    /// 这样流式期间展示的数字会持续增长，最终值与服务商统计一致。
    var realUsage = const LlmUsage();
    var estimated = const LlmUsage();
    var contextTokens = 0;
    var lastEmitted = const LlmUsage();
    var lastContext = -1;

    for (var round = 0; round <= maxToolRounds; round++) {
      final text = StringBuffer();
      final reasoning = StringBuffer();
      final toolCalls = <LlmToolCall>[];

      // 输入 token 在请求发出时即可估算，不必等流末尾的 usage 分片。
      final promptEstimate = estimateMessagesTokens(messages, tools: tools);
      estimated = LlmUsage(promptTokens: promptEstimate);
      contextTokens = promptEstimate;
      final startUsage = realUsage + estimated;
      yield AgentUsage(usage: startUsage, contextTokens: contextTokens);
      lastEmitted = startUsage;
      lastContext = contextTokens;

      await for (final event in client.streamChat(
        config: config,
        messages: messages,
        tools: tools,
      )) {
        if (event is LlmTextDelta) {
          text.write(event.text);
          yield AgentTextDelta(event.text);
          estimated =
              estimated +
              LlmUsage(completionTokens: estimateTokens(event.text));
        } else if (event is LlmReasoningDelta) {
          reasoning.write(event.text);
          yield AgentReasoningDelta(event.text);
          estimated =
              estimated +
              LlmUsage(completionTokens: estimateTokens(event.text));
        } else if (event is LlmToolCalls) {
          toolCalls.addAll(event.calls);
          for (final call in event.calls) {
            estimated =
                estimated +
                LlmUsage(
                  completionTokens:
                      estimateTokens(call.name) +
                      estimateTokens(call.arguments),
                );
          }
        } else if (event is LlmStreamDone) {
          final roundUsage = event.usage;
          if (roundUsage != null && !roundUsage.isEmpty) {
            realUsage = realUsage + roundUsage;
            contextTokens = roundUsage.promptTokens;
          } else {
            // 服务商没给 usage：把本轮估算计入总量，避免丢失。
            realUsage = realUsage + estimated;
          }
          estimated = const LlmUsage();
        }

        // 只在数字真的变化时发事件，避免每个 SSE 分片都触发界面重建。
        final current = realUsage + estimated;
        if (current.promptTokens != lastEmitted.promptTokens ||
            current.completionTokens != lastEmitted.completionTokens ||
            current.cachedTokens != lastEmitted.cachedTokens ||
            contextTokens != lastContext) {
          yield AgentUsage(usage: current, contextTokens: contextTokens);
          lastEmitted = current;
          lastContext = contextTokens;
        }
      }

      if (toolCalls.isEmpty) {
        // 流未发 LlmStreamDone 时，兜底把本轮估算计入总量。
        if (!estimated.isEmpty) {
          realUsage = realUsage + estimated;
          estimated = const LlmUsage();
          final current = realUsage;
          if (current.promptTokens != lastEmitted.promptTokens ||
              current.completionTokens != lastEmitted.completionTokens ||
              current.cachedTokens != lastEmitted.cachedTokens ||
              contextTokens != lastContext) {
            yield AgentUsage(usage: current, contextTokens: contextTokens);
          }
        }
        yield const AgentFinished();
        return;
      }

      messages.add(
        LlmMessage(
          role: LlmRole.assistant,
          content: text.toString(),
          toolCalls: toolCalls,
          reasoning: reasoning.toString(),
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

    if (!estimated.isEmpty) {
      realUsage = realUsage + estimated;
    }
    if (!realUsage.isEmpty &&
        (realUsage.promptTokens != lastEmitted.promptTokens ||
            realUsage.completionTokens != lastEmitted.completionTokens ||
            realUsage.cachedTokens != lastEmitted.cachedTokens)) {
      yield AgentUsage(usage: realUsage, contextTokens: contextTokens);
    }
    yield const AgentFinished();
  }
}
