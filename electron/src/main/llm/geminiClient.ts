/**
 * Google Gemini generateContent 协议客户端。
 *
 * 与 OpenAI 兼容协议的主要差异：
 * - 鉴权用 `x-goog-api-key` 请求头；
 * - 对话是 contents（角色只有 user / model），system 提示走 systemInstruction；
 * - 工具声明是 functionDeclarations，工具结果以 functionResponse part 回填（按函数名匹配）；
 * - 流式接口是 models/{model}:streamGenerateContent?alt=sse。
 */

import type { LlmTool, LlmToolCall, LlmUsage } from '@shared/llm'
import { reasoningEffortOption, toolArgumentsMap } from '@shared/llm'
import type { LlmClient, LlmStreamEvent, LlmStreamOptions } from './llmClient'
import {
  LlmException,
  parseSseStream,
  postJsonSse,
  SseStreamParser
} from './llmClient'

/** Gemini 函数声明只接受 JSON Schema 的子集，这里只保留确定支持的字段。 */
function sanitizeSchema(schema: unknown): Record<string, unknown> {
  if (schema === null || typeof schema !== 'object' || Array.isArray(schema)) {
    return { type: 'object' }
  }
  const supported = new Set([
    'type',
    'format',
    'title',
    'description',
    'nullable',
    'enum',
    'items',
    'properties',
    'required',
    'minItems',
    'maxItems',
    'anyOf',
    'default',
    'example',
    'propertyOrdering',
    'pattern',
    'minLength',
    'maxLength'
  ])
  const record = schema as Record<string, unknown>
  const result: Record<string, unknown> = {}
  for (const [key, value] of Object.entries(record)) {
    if (!supported.has(key)) continue
    if (key === 'properties' && value !== null && typeof value === 'object' && !Array.isArray(value)) {
      result[key] = Object.fromEntries(
        Object.entries(value as Record<string, unknown>).map(([name, property]) => [
          name,
          sanitizeSchema(property)
        ])
      )
    } else if (key === 'items') {
      result[key] = sanitizeSchema(value)
    } else {
      result[key] = value
    }
  }
  return result
}

type Part = Record<string, unknown>
type Content = { role: string; parts: Part[] }

/** 组装 Gemini generateContent 请求体。 */
export function buildGeminiRequestBody(options: {
  config: LlmStreamOptions['config']
  messages: LlmStreamOptions['messages']
  tools?: LlmTool[]
  maxTokens?: number
}): Record<string, unknown> {
  const { config, messages } = options
  const tools = options.tools ?? []
  const systemParts: string[] = []
  const contents: Content[] = []

  // functionResponse 只认函数名，先把工具调用 id → 名称的映射建好。
  const toolNames = new Map<string, string>()
  for (const message of messages) {
    for (const call of message.toolCalls ?? []) {
      toolNames.set(call.id, call.name)
    }
  }

  const appendContent = (role: string, parts: Part[]): void => {
    if (parts.length === 0) return
    const last = contents[contents.length - 1]
    if (last !== undefined && last.role === role) {
      last.parts.push(...parts)
      return
    }
    contents.push({ role, parts })
  }

  for (const message of messages) {
    switch (message.role) {
      case 'system':
        if (message.content.trim().length > 0) systemParts.push(message.content)
        break
      case 'user':
        appendContent('user', [{ text: message.content }])
        break
      case 'assistant': {
        const parts: Part[] = []
        if (config.sendsReasoningEffort && (message.reasoning ?? '').length > 0) {
          parts.push({ text: message.reasoning, thought: true })
        }
        if (message.content.length > 0) {
          parts.push({ text: message.content })
        }
        for (const call of message.toolCalls ?? []) {
          parts.push({
            functionCall: {
              name: call.name,
              args: toolArgumentsMap(call)
            },
            // 思考模型要求把签名原样回传，否则会拒绝后续请求。
            ...(call.thoughtSignature != null
              ? { thoughtSignature: call.thoughtSignature }
              : {})
          })
        }
        appendContent('model', parts)
        break
      }
      case 'tool':
        appendContent('user', [
          {
            functionResponse: {
              name: toolNames.get(message.toolCallId ?? '') ?? 'tool',
              response: { content: message.content }
            }
          }
        ])
        break
    }
  }

  const generationConfig: Record<string, unknown> = {
    ...(config.sendsSamplingParams ? { temperature: config.temperature } : {}),
    ...(options.maxTokens !== undefined
      ? { maxOutputTokens: options.maxTokens }
      : {}),
    ...(config.sendsReasoningEffort
      ? {
          thinkingConfig: {
            thinkingBudget: reasoningEffortOption(config.reasoningEffort).budget,
            includeThoughts: true
          }
        }
      : {})
  }

  return {
    contents,
    ...(systemParts.length > 0
      ? {
          systemInstruction: {
            parts: [{ text: systemParts.join('\n\n') }]
          }
        }
      : {}),
    ...(Object.keys(generationConfig).length > 0 ? { generationConfig } : {}),
    ...(tools.length > 0
      ? {
          tools: [
            {
              functionDeclarations: tools.map((tool) => ({
                name: tool.name,
                description: tool.description,
                // 无参数工具省略 parameters，避免空 properties 被拒绝。
                ...(tool.parameters.properties !== null &&
                typeof tool.parameters.properties === 'object' &&
                Object.keys(
                  tool.parameters.properties as Record<string, unknown>
                ).length > 0
                  ? { parameters: sanitizeSchema(tool.parameters) }
                  : {})
              }))
            }
          ]
        }
      : {})
  }
}

/** Gemini 流式响应的 SSE 解析器。 */
export class GeminiSseParser extends SseStreamParser {
  private readonly toolCalls: LlmToolCall[] = []
  private finishReason?: string
  private callIndex = 0
  private usage?: LlmUsage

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

    const error = record.error
    if (error !== null && typeof error === 'object') {
      const message = (error as Record<string, unknown>).message
      throw new LlmException(
        typeof message === 'string' && message.length > 0
          ? message
          : '模型服务返回错误'
      )
    }
    // 每个分片都可能带累计用量，取最后一次。
    const usageMetadata = record.usageMetadata
    if (usageMetadata !== null && typeof usageMetadata === 'object') {
      const usageRecord = usageMetadata as Record<string, unknown>
      this.usage = {
        promptTokens: Number(usageRecord.promptTokenCount ?? 0),
        completionTokens: Number(usageRecord.candidatesTokenCount ?? 0),
        cachedTokens: Number(usageRecord.cachedContentTokenCount ?? 0)
      }
    }
    const feedback = record.promptFeedback
    if (
      feedback !== null &&
      typeof feedback === 'object' &&
      (feedback as Record<string, unknown>).blockReason != null
    ) {
      throw new LlmException(
        `请求被模型安全策略拦截：${String(
          (feedback as Record<string, unknown>).blockReason
        )}`
      )
    }

    const candidates = record.candidates
    if (!Array.isArray(candidates) || candidates.length === 0) return
    const candidate = candidates[0]
    if (candidate === null || typeof candidate !== 'object') return
    const candidateRecord = candidate as Record<string, unknown>

    const content = candidateRecord.content
    if (content !== null && typeof content === 'object') {
      const parts = (content as Record<string, unknown>).parts
      if (Array.isArray(parts)) {
        for (const part of parts) {
          if (part === null || typeof part !== 'object') continue
          const partRecord = part as Record<string, unknown>
          const text = partRecord.text
          if (partRecord.thought === true) {
            // 思考内容单独作为事件，正文只保留最终回答。
            if (typeof text === 'string' && text.length > 0) {
              events.push({ type: 'reasoning', text })
            }
            continue
          }
          if (typeof text === 'string' && text.length > 0) {
            events.push({ type: 'text', text })
          }
          const call = partRecord.functionCall
          if (call !== null && typeof call === 'object') {
            const callRecord = call as Record<string, unknown>
            const name =
              typeof callRecord.name === 'string' ? callRecord.name : ''
            const args = callRecord.args
            const signature = partRecord.thoughtSignature
            this.toolCalls.push({
              id: `call_${this.callIndex++}`,
              name,
              arguments: JSON.stringify(args ?? {}),
              thoughtSignature: typeof signature === 'string' ? signature : null
            })
          }
        }
      }
    }
    const reason = candidateRecord.finishReason
    if (typeof reason === 'string') this.finishReason = reason
  }

  emitFinal(events: LlmStreamEvent[]): void {
    if (this.toolCalls.length > 0) {
      events.push({ type: 'tool-calls', calls: [...this.toolCalls] })
    }
    events.push({
      type: 'done',
      finishReason: mapFinishReason(this.finishReason),
      usage: this.usage
    })
  }
}

function mapFinishReason(reason?: string): string | undefined {
  if (reason === undefined) return undefined
  switch (reason) {
    case 'STOP':
      return 'stop'
    case 'MAX_TOKENS':
      return 'length'
    case 'SAFETY':
    case 'RECITATION':
    case 'BLOCKLIST':
    case 'PROHIBITED_CONTENT':
      return 'content_filter'
    default:
      return reason.toLowerCase()
  }
}

/** Google Gemini 的流式客户端。 */
export class GeminiClient implements LlmClient {
  async *streamChat(options: LlmStreamOptions): AsyncGenerator<LlmStreamEvent> {
    const headers: Record<string, string> = {}
    const apiKey = options.config.apiKey.trim()
    if (apiKey.length > 0) headers['x-goog-api-key'] = apiKey
    yield* parseSseStream(
      postJsonSse({
        endpoint: new URL(options.config.geminiStreamUrl),
        headers,
        body: buildGeminiRequestBody(options),
        signal: options.signal
      }),
      new GeminiSseParser()
    )
  }
}
