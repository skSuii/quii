import type { LlmTool, LlmToolCall, LlmUsage } from '@shared/llm'
import {
  jsonDecodeLoose,
  llmMessageToJson,
  llmToolToJson,
  reasoningEffortOption
} from '@shared/llm'
import type { LlmClient, LlmStreamEvent, LlmStreamOptions } from './llmClient'
import {
  LlmException,
  parseSseStream,
  postJsonSse,
  SseStreamParser
} from './llmClient'

/** 一个流式工具调用的累积状态（参数会被拆成多个分片返回）。 */
class ToolCallAccumulator {
  id?: string
  name = ''
  arguments = ''

  build(index: number): LlmToolCall {
    return {
      id: this.id === undefined || this.id.length === 0 ? `call_${index}` : this.id,
      name: this.name,
      arguments: this.arguments
    }
  }
}

/**
 * OpenAI 兼容的 SSE 解析器：把字节流增量解析成文本增量与工具调用。
 *
 * 独立于 HTTP 传输，便于单元测试。
 */
export class OpenAiSseParser extends SseStreamParser {
  private readonly toolCalls = new Map<number, ToolCallAccumulator>()
  private finishReason?: string
  private usage?: LlmUsage

  onData(data: string, events: LlmStreamEvent[]): void {
    if (data === '[DONE]') {
      this.emitFinalOnce(events)
      return
    }
    let decoded: unknown
    try {
      decoded = jsonDecodeLoose(data)
    } catch {
      return
    }
    if (decoded === null || typeof decoded !== 'object' || Array.isArray(decoded)) {
      return
    }
    const record = decoded as Record<string, unknown>
    const error = record.error
    if (error !== null && typeof error === 'object') {
      const message = (error as Record<string, unknown>).message
      throw new LlmException(
        typeof message === 'string' && message.length > 0
          ? message
          : '模型服务返回错误'
      )
    }
    // 开启 stream_options.include_usage 后，用量在最后一个空 choices 分片里。
    const usage = record.usage
    if (usage !== null && typeof usage === 'object') {
      this.usage = parseOpenAiUsage(usage as Record<string, unknown>)
    }
    const choices = record.choices
    if (!Array.isArray(choices) || choices.length === 0) return
    const choice = choices[0]
    if (choice === null || typeof choice !== 'object') return
    const choiceRecord = choice as Record<string, unknown>

    const delta = choiceRecord.delta
    if (delta !== null && typeof delta === 'object') {
      const deltaRecord = delta as Record<string, unknown>
      const content = deltaRecord.content
      if (typeof content === 'string' && content.length > 0) {
        events.push({ type: 'text', text: content })
      } else if (Array.isArray(content)) {
        // 部分服务商把 content 拆成内容块数组返回。
        for (const part of content) {
          if (
            part !== null &&
            typeof part === 'object' &&
            typeof (part as Record<string, unknown>).text === 'string'
          ) {
            const text = (part as Record<string, unknown>).text as string
            if (text.length > 0) events.push({ type: 'text', text })
          }
        }
      }
      // DeepSeek / MiMo / 混元等把推理过程放在 reasoning_content 里。
      const reasoning = deltaRecord.reasoning_content ?? deltaRecord.reasoning
      if (typeof reasoning === 'string' && reasoning.length > 0) {
        events.push({ type: 'reasoning', text: reasoning })
      }
      const toolCalls = deltaRecord.tool_calls
      if (Array.isArray(toolCalls)) {
        for (const raw of toolCalls) {
          if (raw === null || typeof raw !== 'object') continue
          const rawRecord = raw as Record<string, unknown>
          const index =
            typeof rawRecord.index === 'number' ? rawRecord.index : 0
          let accumulator = this.toolCalls.get(index)
          if (accumulator === undefined) {
            accumulator = new ToolCallAccumulator()
            this.toolCalls.set(index, accumulator)
          }
          const id = rawRecord.id
          if (typeof id === 'string' && id.length > 0) accumulator.id = id
          const fn = rawRecord.function
          if (fn !== null && typeof fn === 'object') {
            const fnRecord = fn as Record<string, unknown>
            const name = fnRecord.name
            if (typeof name === 'string' && name.length > 0) {
              accumulator.name = name
            }
            const args = fnRecord.arguments
            if (typeof args === 'string') accumulator.arguments += args
          }
        }
      }
    }
    const reason = choiceRecord.finish_reason
    if (typeof reason === 'string') this.finishReason = reason
  }

  emitFinal(events: LlmStreamEvent[]): void {
    if (this.toolCalls.size > 0) {
      const indexes = [...this.toolCalls.keys()].sort((a, b) => a - b)
      events.push({
        type: 'tool-calls',
        calls: indexes.map((index) => this.toolCalls.get(index)!.build(index))
      })
      this.toolCalls.clear()
    }
    events.push({
      type: 'done',
      finishReason: this.finishReason,
      usage: this.usage
    })
  }
}

/** 解析 OpenAI 兼容的 usage；兼容 DeepSeek 等把缓存命中放在顶层的写法。 */
export function parseOpenAiUsage(usage: Record<string, unknown>): LlmUsage {
  const details = usage.prompt_tokens_details
  const cachedFromDetails =
    details !== null && typeof details === 'object'
      ? Number((details as Record<string, unknown>).cached_tokens ?? 0)
      : 0
  const cached =
    cachedFromDetails > 0
      ? cachedFromDetails
      : Number(usage.prompt_cache_hit_tokens ?? usage.cached_tokens ?? 0)
  return {
    promptTokens: Number(usage.prompt_tokens ?? 0),
    completionTokens: Number(usage.completion_tokens ?? 0),
    cachedTokens: Number.isFinite(cached) ? cached : 0
  }
}

/** 组装 OpenAI 兼容的 Chat Completions 请求体。 */
export function buildOpenAiRequestBody(options: {
  config: LlmStreamOptions['config']
  messages: LlmStreamOptions['messages']
  tools?: LlmTool[]
  maxTokens?: number
}): Record<string, unknown> {
  const { config, messages } = options
  const tools = options.tools ?? []
  return {
    model: config.model.trim(),
    messages: messages.map(llmMessageToJson),
    stream: true,
    // 让服务商在流末尾返回 token 用量（不支持该字段的实现会忽略它）。
    stream_options: { include_usage: true },
    ...(config.sendsReasoningEffort
      ? { reasoning_effort: reasoningEffortOption(config.reasoningEffort).openAiValue }
      : {}),
    // 讯飞星辰、OpenAI 推理模型等固定采样参数，显式传入会被拒绝。
    ...(config.sendsSamplingParams ? { temperature: config.temperature } : {}),
    ...(options.maxTokens !== undefined
      ? { [config.maxTokensField]: options.maxTokens }
      : {}),
    ...(tools.length > 0
      ? { tools: tools.map(llmToolToJson), tool_choice: 'auto' }
      : {})
  }
}

/**
 * OpenAI 兼容的流式对话客户端。
 *
 * 请求发往用户配置的 Base URL；鉴权头按服务商决定。
 */
export class OpenAiCompatibleClient implements LlmClient {
  async *streamChat(options: LlmStreamOptions): AsyncGenerator<LlmStreamEvent> {
    const headers: Record<string, string> = {}
    const apiKey = options.config.apiKey.trim()
    if (apiKey.length > 0) {
      // 多数服务商是 Authorization: Bearer；MiMo 用 api-key。
      const header = options.config.authHeaderName
      headers[header] =
        header.toLowerCase() === 'authorization' ? `Bearer ${apiKey}` : apiKey
    }
    const endpoint = new URL(options.config.endpointUrl)
    yield* parseSseStream(
      postJsonSse({
        endpoint,
        headers,
        body: buildOpenAiRequestBody(options),
        signal: options.signal
      }),
      new OpenAiSseParser()
    )
  }
}
