import type {
  LlmConfig,
  LlmMessage,
  LlmTool,
  LlmToolCall,
  LlmUsage,
  ToolOutcome
} from '@shared/llm'
import { addUsage, emptyUsage, usageIsEmpty } from '@shared/llm'
import type { LlmClient, LlmStreamOptions } from './llmClient'
import { createLlmClient } from './llmClientFactory'
import { estimateMessagesTokens, estimateTokens } from './tokenEstimator'

/** 对话助手的系统提示：约束它能做什么、不能做什么。 */
export const quoteAgentSystemPrompt =
  '你是 Quote 询价助手，运行在「报价复用与复核系统」的对话窗口中。\n' +
  '职责：\n' +
  '- 帮用户把采购需求整理清楚：物料、规格、数量、交期等；缺什么就追问什么。\n' +
  '- 需要落地成任务时，调用 create_inquiry 创建询价任务；需要查看进度时调用 list_inquiries / get_inquiry。\n' +
  '- 创建任务前先确认物料、规格和数量足够明确；信息不足时先向用户提问，不要编造。\n' +
  '- 查找本地资料时用 search_files（按文件名）、search_file_content（按内容）和 read_file（读正文）；' +
  '这些工具只能访问「文件工作目录」，越界路径会被拒绝，也不要去读取密钥、口令等敏感文件。\n' +
  '- 需要最新外部信息时调用 web_search，并在回答中注明来源链接；不要编造搜索结果。\n' +
  '- 不要编造任务编号、价格、库存或审批结果；所有业务数据只能来自工具返回。\n' +
  '- 用简短、专业的中文回答，必要时分点说明。'

/** 对话代理产生的事件，供界面层消费。 */
export type ChatAgentEvent =
  | { type: 'text'; text: string }
  | { type: 'reasoning'; text: string }
  | { type: 'tool-started'; call: LlmToolCall }
  | { type: 'tool-finished'; call: LlmToolCall; outcome: ToolOutcome }
  | { type: 'usage'; usage: LlmUsage; contextTokens: number }
  | { type: 'finished' }

export interface ChatAgentOptions {
  /** 注入的客户端（测试用）；为空时按配置的协议创建。 */
  client?: LlmClient
  maxToolRounds?: number
}

/**
 * 对话代理：负责多轮工具调用循环。
 *
 * 一轮对话 = 请求模型 → 若模型要求调用工具，则执行工具并把结果回填 →
 * 再次请求模型，直到模型给出最终文本（最多 maxToolRounds 轮）。
 */
export class ChatAgent {
  readonly client?: LlmClient
  readonly maxToolRounds: number

  constructor(options: ChatAgentOptions = {}) {
    this.client = options.client
    this.maxToolRounds = options.maxToolRounds ?? 4
  }

  async *run(options: {
    config: LlmConfig
    conversation: LlmMessage[]
    tools: LlmTool[]
    executeTool: (call: LlmToolCall) => Promise<ToolOutcome>
    signal?: AbortSignal
  }): AsyncGenerator<ChatAgentEvent> {
    const client = this.client ?? createLlmClient(options.config)
    const messages: LlmMessage[] = [
      { role: 'system', content: quoteAgentSystemPrompt },
      ...options.conversation.map((message) => ({ ...message }))
    ]

    /**
     * 服务商已确认的用量与当前轮次的本地估算分开维护：真实值到达时覆盖估算，
     * 这样流式期间展示的数字会持续增长，最终值与服务商统计一致。
     */
    let realUsage = emptyUsage()
    let estimated = emptyUsage()
    let contextTokens = 0
    let lastEmitted = emptyUsage()
    let lastContext = -1

    const changed = (value: LlmUsage): boolean =>
      value.promptTokens !== lastEmitted.promptTokens ||
      value.completionTokens !== lastEmitted.completionTokens ||
      value.cachedTokens !== lastEmitted.cachedTokens ||
      contextTokens !== lastContext

    for (let round = 0; round <= this.maxToolRounds; round++) {
      let text = ''
      let reasoning = ''
      const toolCalls: LlmToolCall[] = []

      // 输入 token 在请求发出时即可估算，不必等流末尾的 usage 分片。
      const promptEstimate = estimateMessagesTokens(messages, options.tools)
      estimated = { promptTokens: promptEstimate, completionTokens: 0, cachedTokens: 0 }
      contextTokens = promptEstimate
      const startUsage = addUsage(realUsage, estimated)
      yield { type: 'usage', usage: startUsage, contextTokens }
      lastEmitted = startUsage
      lastContext = contextTokens

      const streamOptions: LlmStreamOptions = {
        config: options.config,
        messages,
        tools: options.tools,
        signal: options.signal
      }
      for await (const event of client.streamChat(streamOptions)) {
        if (event.type === 'text') {
          text += event.text
          yield { type: 'text', text: event.text }
          estimated = addUsage(estimated, {
            promptTokens: 0,
            completionTokens: estimateTokens(event.text),
            cachedTokens: 0
          })
        } else if (event.type === 'reasoning') {
          reasoning += event.text
          yield { type: 'reasoning', text: event.text }
          estimated = addUsage(estimated, {
            promptTokens: 0,
            completionTokens: estimateTokens(event.text),
            cachedTokens: 0
          })
        } else if (event.type === 'tool-calls') {
          toolCalls.push(...event.calls)
          for (const call of event.calls) {
            estimated = addUsage(estimated, {
              promptTokens: 0,
              completionTokens:
                estimateTokens(call.name) + estimateTokens(call.arguments),
              cachedTokens: 0
            })
          }
        } else if (event.type === 'done') {
          const roundUsage = event.usage
          if (roundUsage != null && !usageIsEmpty(roundUsage)) {
            realUsage = addUsage(realUsage, roundUsage)
            contextTokens = roundUsage.promptTokens
          } else {
            // 服务商没给 usage：把本轮估算计入总量，避免丢失。
            realUsage = addUsage(realUsage, estimated)
          }
          estimated = emptyUsage()
        }

        // 只在数字真的变化时发事件，避免每个 SSE 分片都触发界面重建。
        const current = addUsage(realUsage, estimated)
        if (changed(current)) {
          yield { type: 'usage', usage: current, contextTokens }
          lastEmitted = current
          lastContext = contextTokens
        }
      }

      if (toolCalls.length === 0) {
        // 流未发 done 时，兜底把本轮估算计入总量。
        if (!usageIsEmpty(estimated)) {
          realUsage = addUsage(realUsage, estimated)
          estimated = emptyUsage()
          if (changed(realUsage)) {
            yield { type: 'usage', usage: realUsage, contextTokens }
          }
        }
        yield { type: 'finished' }
        return
      }

      messages.push({
        role: 'assistant',
        content: text,
        toolCalls,
        reasoning
      })
      for (const call of toolCalls) {
        yield { type: 'tool-started', call }
        let outcome: ToolOutcome
        try {
          outcome = await options.executeTool(call)
        } catch (error) {
          outcome = { content: `工具 ${call.name} 执行失败：${String(error)}` }
        }
        messages.push({
          role: 'tool',
          content: outcome.content,
          toolCallId: call.id
        })
        yield { type: 'tool-finished', call, outcome }
      }
    }

    if (!usageIsEmpty(estimated)) {
      realUsage = addUsage(realUsage, estimated)
    }
    if (!usageIsEmpty(realUsage) && changed(realUsage)) {
      yield { type: 'usage', usage: realUsage, contextTokens }
    }
    yield { type: 'finished' }
  }
}
