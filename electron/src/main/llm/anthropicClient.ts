/**
 * Anthropic Messages 协议（Claude）客户端。
 *
 * 与 OpenAI 兼容协议的主要差异：
 * - 鉴权用 `x-api-key` + `anthropic-version` 请求头，而不是 Bearer；
 * - system 提示是顶层 `system` 字段，不在 messages 里；
 * - 工具调用是 assistant 的 `tool_use` 块，工具结果是 user 的 `tool_result` 块；
 * - `max_tokens` 必填；
 * - 流式事件是带类型的 message_start / content_block_delta / message_stop 等。
 */

import type { LlmTool, LlmToolCall, LlmUsage } from '@shared/llm'
import { reasoningEffortOption } from '@shared/llm'
import type { LlmClient, LlmStreamEvent, LlmStreamOptions } from './llmClient'
import {
  LlmException,
  parseSseStream,
  postJsonSse,
  SseStreamParser
} from './llmClient'

/** API 要求 max_tokens 必填；未指定时的默认输出上限。 */
export const anthropicDefaultMaxTokens = 4096

type Block = Record<string, unknown>
type Turn = { role: string; content: Block[] }

/**
 * 组装 Anthropic Messages 请求体。
 *
 * 连续的同类消息会合并成一个 turn；assistant 的工具调用转成 tool_use
 * 内容块，工具结果转成 user 的 tool_result 内容块。
 */
export function buildAnthropicRequestBody(options: {
  config: LlmStreamOptions['config']
  messages: LlmStreamOptions['messages']
  tools?: LlmTool[]
  maxTokens?: number
}): Record<string, unknown> {
  const { config, messages } = options
  const tools = options.tools ?? []
  const systemParts: string[] = []
  const turns: Turn[] = []

  const appendTurn = (role: string, blocks: Block[]): void => {
    if (blocks.length === 0) return
    const last = turns[turns.length - 1]
    if (last !== undefined && last.role === role) {
      last.content.push(...blocks)
      return
    }
    turns.push({ role, content: blocks })
  }

  for (const message of messages) {
    switch (message.role) {
      case 'system':
        if (message.content.trim().length > 0) systemParts.push(message.content)
        break
      case 'user':
        appendTurn('user', [{ type: 'text', text: message.content }])
        break
      case 'assistant': {
        const blocks: Block[] = []
        // 思考模型要求把上一轮思考块原样带回，否则多轮工具调用会报错。
        if (config.sendsReasoningEffort && (message.reasoning ?? '').length > 0) {
          blocks.push({ type: 'thinking', thinking: message.reasoning })
        }
        if (message.content.length > 0) {
          blocks.push({ type: 'text', text: message.content })
        }
        for (const call of message.toolCalls ?? []) {
          blocks.push({
            type: 'tool_use',
            id: call.id,
            name: call.name,
            input: parseArguments(call.arguments)
          })
        }
        appendTurn('assistant', blocks)
        break
      }
      case 'tool':
        appendTurn('user', [
          {
            type: 'tool_result',
            tool_use_id: message.toolCallId ?? '',
            content: message.content
          }
        ])
        break
    }
  }

  // Claude 要求 max_tokens 大于思考预算，否则会拒绝请求。
  const thinkingBudget = config.sendsReasoningEffort
    ? reasoningEffortOption(config.reasoningEffort).budget
    : 0
  const outputLimit = options.maxTokens ?? anthropicDefaultMaxTokens
  const effectiveMaxTokens =
    thinkingBudget > 0 ? outputLimit + thinkingBudget : outputLimit

  return {
    model: config.model.trim(),
    max_tokens: effectiveMaxTokens,
    messages: turns,
    ...(systemParts.length > 0 ? { system: systemParts.join('\n\n') } : {}),
    stream: true,
    ...(config.sendsReasoningEffort
      ? {
          thinking: {
            type: 'enabled',
            budget_tokens: reasoningEffortOption(config.reasoningEffort).budget
          }
        }
      : {}),
    ...(config.sendsSamplingParams
      ? { temperature: Math.min(1, Math.max(0, config.temperature)) }
      : {}),
    ...(tools.length > 0
      ? {
          tools: tools.map((tool) => ({
            name: tool.name,
            description: tool.description,
            input_schema: tool.parameters
          })),
          tool_choice: { type: 'auto' }
        }
      : {})
  }
}

function parseArguments(raw: string): Record<string, unknown> {
  try {
    const text = raw.trim()
    if (text.length === 0) return {}
    const decoded = JSON.parse(text) as unknown
    if (decoded !== null && typeof decoded === 'object' && !Array.isArray(decoded)) {
      return decoded as Record<string, unknown>
    }
  } catch {
    // 不完整 JSON 按空参数处理。
  }
  return {}
}

/** 一个流式内容块（文本 / 思考 / 工具调用）的累积状态。 */
class AnthropicBlock {
  readonly type: string
  readonly toolId?: string
  readonly toolName?: string
  text = ''
  thinking = ''
  signature = ''
  argumentsText = ''

  constructor(type: string, toolId?: string, toolName?: string) {
    this.type = type
    this.toolId = toolId
    this.toolName = toolName
  }

  static fromStart(raw: Record<string, unknown>): AnthropicBlock {
    const block = new AnthropicBlock(
      typeof raw.type === 'string' ? raw.type : 'text',
      typeof raw.id === 'string' ? raw.id : undefined,
      typeof raw.name === 'string' ? raw.name : undefined
    )
    if (typeof raw.text === 'string') block.text += raw.text
    if (typeof raw.thinking === 'string') block.thinking += raw.thinking
    if (typeof raw.signature === 'string') block.signature += raw.signature
    const input = raw.input
    // tool_use 起始时 input 通常是空对象，真正参数由 input_json_delta 拼接。
    if (input !== null && typeof input === 'object' && Object.keys(input).length > 0) {
      block.argumentsText = JSON.stringify(input)
    }
    return block
  }

  get isToolUse(): boolean {
    return this.type === 'tool_use'
  }

  toToolCall(index: number): LlmToolCall {
    return {
      id:
        this.toolId === undefined || this.toolId.length === 0
          ? `tool_${index}`
          : this.toolId,
      name: this.toolName ?? '',
      arguments: this.argumentsText
    }
  }
}

/** Anthropic Messages 的 SSE 解析器。 */
export class AnthropicSseParser extends SseStreamParser {
  private readonly blocks = new Map<number, AnthropicBlock>()
  private stopReason?: string
  private promptTokens = 0
  private cachedTokens = 0
  private completionTokens = 0

  onData(data: string, events: LlmStreamEvent[]): void {
    let decoded: unknown
    try {
      decoded = JSON.parse(data)
    } catch {
      return
    }
    if (decoded === null || typeof decoded !== 'object' || Array.isArray(decoded)) {
      return
    }
    const record = decoded as Record<string, unknown>
    switch (record.type) {
      case 'message_start': {
        // 输入用量在 message_start 里：普通输入 + 缓存写入 + 缓存命中。
        const message = record.message
        const usage =
          message !== null && typeof message === 'object'
            ? (message as Record<string, unknown>).usage
            : null
        if (usage !== null && typeof usage === 'object') {
          const usageRecord = usage as Record<string, unknown>
          const input = Number(usageRecord.input_tokens ?? 0)
          const cacheRead = Number(usageRecord.cache_read_input_tokens ?? 0)
          const cacheCreation = Number(
            usageRecord.cache_creation_input_tokens ?? 0
          )
          this.promptTokens = input + cacheRead + cacheCreation
          this.cachedTokens = cacheRead
          this.completionTokens = Number(usageRecord.output_tokens ?? 0)
        }
        break
      }
      case 'content_block_start': {
        const index = Number(record.index ?? 0)
        const raw = record.content_block
        if (raw !== null && typeof raw === 'object') {
          const block = AnthropicBlock.fromStart(raw as Record<string, unknown>)
          this.blocks.set(index, block)
          if (block.type === 'text' && block.text.length > 0) {
            events.push({ type: 'text', text: block.text })
          }
        }
        break
      }
      case 'content_block_delta': {
        const index = Number(record.index ?? 0)
        const block = this.blocks.get(index)
        const delta = record.delta
        if (block === undefined || delta === null || typeof delta !== 'object') {
          break
        }
        const deltaRecord = delta as Record<string, unknown>
        switch (deltaRecord.type) {
          case 'text_delta': {
            const text = deltaRecord.text
            if (typeof text === 'string' && text.length > 0) {
              block.text += text
              events.push({ type: 'text', text })
            }
            break
          }
          case 'input_json_delta': {
            const partial = deltaRecord.partial_json
            if (typeof partial === 'string') block.argumentsText += partial
            break
          }
          case 'thinking_delta': {
            const thinking = deltaRecord.thinking
            if (typeof thinking === 'string' && thinking.length > 0) {
              block.thinking += thinking
              events.push({ type: 'reasoning', text: thinking })
            }
            break
          }
          case 'signature_delta': {
            const signature = deltaRecord.signature
            if (typeof signature === 'string') block.signature += signature
            break
          }
        }
        break
      }
      case 'message_delta': {
        const delta = record.delta
        if (
          delta !== null &&
          typeof delta === 'object' &&
          typeof (delta as Record<string, unknown>).stop_reason === 'string'
        ) {
          this.stopReason = (delta as Record<string, unknown>).stop_reason as string
        }
        // 输出用量是累计值，直接覆盖。
        const usage = record.usage
        if (
          usage !== null &&
          typeof usage === 'object' &&
          typeof (usage as Record<string, unknown>).output_tokens === 'number'
        ) {
          this.completionTokens = (usage as Record<string, unknown>)
            .output_tokens as number
        }
        break
      }
      case 'message_stop':
        this.emitFinalOnce(events)
        break
      case 'error': {
        const error = record.error
        const message =
          error !== null && typeof error === 'object'
            ? (error as Record<string, unknown>).message
            : null
        throw new LlmException(
          typeof message === 'string' && message.length > 0
            ? message
            : '模型服务返回错误'
        )
      }
    }
  }

  emitFinal(events: LlmStreamEvent[]): void {
    const toolIndexes = [...this.blocks.entries()]
      .filter(([, block]) => block.isToolUse)
      .map(([index]) => index)
      .sort((a, b) => a - b)
    if (toolIndexes.length > 0) {
      events.push({
        type: 'tool-calls',
        calls: toolIndexes.map((index) => this.blocks.get(index)!.toToolCall(index))
      })
    }
    const usage: LlmUsage = {
      promptTokens: this.promptTokens,
      completionTokens: this.completionTokens,
      cachedTokens: this.cachedTokens
    }
    const isEmpty =
      usage.promptTokens === 0 &&
      usage.completionTokens === 0 &&
      usage.cachedTokens === 0
    events.push({
      type: 'done',
      finishReason: mapStopReason(this.stopReason),
      usage: isEmpty ? null : usage
    })
  }
}

function mapStopReason(reason?: string): string | undefined {
  if (reason === undefined) return undefined
  switch (reason) {
    case 'end_turn':
    case 'stop_sequence':
      return 'stop'
    case 'tool_use':
      return 'tool_calls'
    case 'max_tokens':
      return 'length'
    case 'refusal':
      return 'content_filter'
    default:
      return reason
  }
}

/** Anthropic Messages 协议的流式客户端。 */
export class AnthropicClient implements LlmClient {
  async *streamChat(options: LlmStreamOptions): AsyncGenerator<LlmStreamEvent> {
    const headers: Record<string, string> = {
      // 版本头是 Anthropic 协议必填项。
      'anthropic-version': '2023-06-01'
    }
    const apiKey = options.config.apiKey.trim()
    if (apiKey.length > 0) headers['x-api-key'] = apiKey
    yield* parseSseStream(
      postJsonSse({
        endpoint: new URL(options.config.anthropicMessagesUrl),
        headers,
        body: buildAnthropicRequestBody(options),
        signal: options.signal
      }),
      new AnthropicSseParser()
    )
  }
}
