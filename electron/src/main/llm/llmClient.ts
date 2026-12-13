/**
 * 大模型客户端的公共协议：流式事件、异常、统一接口与 SSE 基础设施。
 *
 * 各服务商的差异封装在各自的客户端里：
 * - OpenAiCompatibleClient：OpenAI Chat Completions 兼容协议；
 * - AnthropicClient：Anthropic Messages 协议；
 * - GeminiClient：Google Gemini generateContent 协议。
 */

import type {
  LlmConfig,
  LlmMessage,
  LlmTool,
  LlmToolCall,
  LlmUsage
} from '@shared/llm'

/** 流式对话事件。 */
export type LlmStreamEvent =
  | { type: 'text'; text: string }
  | { type: 'reasoning'; text: string }
  | { type: 'tool-calls'; calls: LlmToolCall[] }
  | { type: 'done'; finishReason?: string | null; usage?: LlmUsage | null }

/** 模型服务调用失败（网络、鉴权、限流、服务端错误等）。 */
export class LlmException extends Error {
  readonly statusCode?: number

  constructor(message: string, statusCode?: number) {
    super(message)
    this.name = 'LlmException'
    this.statusCode = statusCode
  }
}

export interface LlmStreamOptions {
  config: LlmConfig
  messages: LlmMessage[]
  tools?: LlmTool[]
  maxTokens?: number
  signal?: AbortSignal
}

/** 所有模型客户端实现的统一接口。 */
export interface LlmClient {
  /** 发送一轮对话并返回流式事件。 */
  streamChat(options: LlmStreamOptions): AsyncGenerator<LlmStreamEvent>
}

/** SSE 行缓冲：把任意分片的文本还原成完整行。 */
export class SseLineSplitter {
  private pending = ''

  /** 喂入一段文本，返回已经完整的行（不含换行符）。 */
  add(chunk: string): string[] {
    this.pending += chunk
    let text = this.pending
    const lines: string[] = []
    while (true) {
      const newline = text.indexOf('\n')
      if (newline < 0) break
      lines.push(text.substring(0, newline).replace(/\r/g, ''))
      text = text.substring(newline + 1)
    }
    this.pending = text
    return lines
  }

  /** 尚未消费的残留内容。 */
  get rest(): string {
    return this.pending.trim()
  }
}

/** SSE 解析器基类：只管 `data:` 行，具体协议由子类实现 onData。 */
export abstract class SseStreamParser {
  private readonly splitter = new SseLineSplitter()
  private finalEmitted = false

  /** 喂入一段解码后的文本，返回已经完整的增量事件。 */
  addChunk(chunk: string): LlmStreamEvent[] {
    const events: LlmStreamEvent[] = []
    for (const line of this.splitter.add(chunk)) {
      this.consumeLine(line, events)
    }
    return events
  }

  /** 流结束时调用：处理残留行并确保最终事件只发一次。 */
  finish(): LlmStreamEvent[] {
    const events: LlmStreamEvent[] = []
    const rest = this.splitter.rest
    if (rest.length > 0) this.consumeLine(rest, events)
    this.emitFinalOnce(events)
    return events
  }

  /** 只发一次最终事件（[DONE]、message_stop 与流结束都可能触发）。 */
  emitFinalOnce(events: LlmStreamEvent[]): void {
    if (this.finalEmitted) return
    this.finalEmitted = true
    this.emitFinal(events)
  }

  private consumeLine(line: string, events: LlmStreamEvent[]): void {
    if (!line.startsWith('data:')) return
    const data = line.substring(5).trim()
    if (data.length === 0) return
    this.onData(data, events)
  }

  /** 解析一条 `data:` 内容。 */
  abstract onData(data: string, events: LlmStreamEvent[]): void

  /** 产出本轮最后的工具调用与结束事件；默认只有结束事件。 */
  emitFinal(events: LlmStreamEvent[]): void {
    events.push({ type: 'done' })
  }
}

/** 把 SSE 文本分片流变成模型事件流。 */
export async function* parseSseStream(
  chunks: AsyncIterable<string>,
  parser: SseStreamParser
): AsyncGenerator<LlmStreamEvent> {
  for await (const chunk of chunks) {
    for (const event of parser.addChunk(chunk)) {
      yield event
    }
  }
  for (const event of parser.finish()) {
    yield event
  }
}

/** 以 JSON POST 发起 SSE 请求，返回解码后的响应文本分片。 */
export async function* postJsonSse(options: {
  endpoint: URL
  headers: Record<string, string>
  body: unknown
  signal?: AbortSignal
}): AsyncGenerator<string> {
  let response: Response
  try {
    response = await fetch(options.endpoint, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        accept: 'text/event-stream',
        ...options.headers
      },
      body: JSON.stringify(options.body),
      signal: options.signal
    })
  } catch (error) {
    if (isAbortError(error)) throw error
    throw new LlmException(`请求模型服务失败：${String(error)}`)
  }

  if (!response.ok) {
    const errorText = await response.text()
    throw new LlmException(
      errorMessageFromBody(errorText, response.status),
      response.status
    )
  }
  if (response.body === null) {
    throw new LlmException('模型服务没有返回响应体')
  }

  const reader = response.body.getReader()
  const decoder = new TextDecoder()
  try {
    while (true) {
      const { done, value } = await reader.read()
      if (done) break
      yield decoder.decode(value, { stream: true })
    }
    const tail = decoder.decode()
    if (tail.length > 0) yield tail
  } finally {
    try {
      await reader.cancel()
    } catch {
      // 连接已关闭时忽略。
    }
  }
}

export function isAbortError(error: unknown): boolean {
  return (
    (error instanceof DOMException && error.name === 'AbortError') ||
    (error instanceof Error && error.name === 'AbortError')
  )
}

/** 从服务商的错误响应里提取可读信息，避免把整段 HTML 抛给用户。 */
export function errorMessageFromBody(body: string, statusCode: number): string {
  try {
    const decoded = JSON.parse(body) as unknown
    if (decoded !== null && typeof decoded === 'object') {
      const record = decoded as Record<string, unknown>
      const error = record.error
      if (
        error !== null &&
        typeof error === 'object' &&
        typeof (error as Record<string, unknown>).message === 'string'
      ) {
        return (error as Record<string, unknown>).message as string
      }
      if (typeof error === 'string' && error.length > 0) return error
      if (typeof record.message === 'string') return record.message
    }
  } catch {
    // 非 JSON 错误体：走下面的截断展示。
  }
  const trimmed = body.trim()
  if (trimmed.length === 0) return `模型服务返回 HTTP ${statusCode}`
  const preview = trimmed.length > 300 ? `${trimmed.substring(0, 300)}…` : trimmed
  return `模型服务返回 HTTP ${statusCode}：${preview}`
}
