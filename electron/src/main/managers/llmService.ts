/**
 * main 进程里的对话服务：管理进行中的流式请求，把代理事件转发给 renderer，
 * 并负责「测试连接」与「生成会话标题」两个一次性请求。
 */

import type {
  ChatStartPayload,
  LlmChatEvent,
  LlmChatEventEnvelope,
  LlmConfigShape,
  LlmMessage,
  LlmTestResult
} from '@shared/llm'
import { LlmConfig } from '@shared/llm'
import type { QuoteBackend } from '../backend/backend'
import { ChatAgent } from '../llm/chatAgent'
import { generateChatTitle } from '../llm/chatTitleGenerator'
import { createLlmClient } from '../llm/llmClientFactory'
import { isAbortError, LlmException } from '../llm/llmClient'
import {
  QuoteToolExecutor,
  quoteAgentTools,
  type InquiryToolApi
} from '../llm/quoteTools'

interface ActiveRequest {
  controller: AbortController
  stopped: boolean
}

/** 把应用内后端适配成对话工具需要的窄接口。 */
export function inquiryApiFromBackend(backend: QuoteBackend): InquiryToolApi {
  return {
    async createInquiry(input): Promise<number> {
      const data = backend.createInquiry({
        sourceChannel: input.sourceChannel,
        rawRequest: input.rawRequest,
        sourceTag: input.sourceTag
      })
      return Number(data.id ?? 0)
    },
    async listInquiries(options) {
      const data = backend.listInquiries({ limit: options.limit })
      const items = Array.isArray(data.items)
        ? (data.items as Record<string, unknown>[])
        : []
      return items.map((item) => ({
        id: Number(item.id),
        status: String(item.status),
        sourceChannel: String(item.sourceChannel),
        startedAt: String(item.startedAt)
      }))
    },
    async getInquiry(id) {
      const data = backend.getInquiry(id)
      if (data === null) return null
      return {
        id: Number(data.id),
        status: String(data.status),
        sourceChannel: String(data.sourceChannel),
        sourceTag: String(data.sourceTag),
        rawRequest:
          data.rawRequest == null ? null : String(data.rawRequest)
      }
    }
  }
}

export class LlmService {
  private readonly backend: QuoteBackend
  private readonly emit: (envelope: LlmChatEventEnvelope) => void
  private readonly requests = new Map<string, ActiveRequest>()

  constructor(
    backend: QuoteBackend,
    emit: (envelope: LlmChatEventEnvelope) => void
  ) {
    this.backend = backend
    this.emit = emit
  }

  /** 启动一轮流式对话；requestId 由 renderer 生成。 */
  start(requestId: string, payload: ChatStartPayload): void {
    if (this.requests.has(requestId)) {
      throw new Error(`重复的请求编号：${requestId}`)
    }
    const controller = new AbortController()
    const record: ActiveRequest = { controller, stopped: false }
    this.requests.set(requestId, record)
    void this.run(requestId, payload, record)
  }

  stop(requestId: string): void {
    const record = this.requests.get(requestId)
    if (record === undefined) return
    record.stopped = true
    record.controller.abort()
  }

  private send(requestId: string, event: LlmChatEvent): void {
    this.emit({ requestId, event })
  }

  private async run(
    requestId: string,
    payload: ChatStartPayload,
    record: ActiveRequest
  ): Promise<void> {
    const config = new LlmConfig(payload.config)
    const executor = new QuoteToolExecutor({
      api: inquiryApiFromBackend(this.backend),
      fileRoot: config.fileRoot
    })
    const agent = new ChatAgent()
    try {
      const stream = agent.run({
        config,
        conversation: payload.conversation as LlmMessage[],
        tools: quoteAgentTools,
        executeTool: (call) => executor.execute(call),
        signal: record.controller.signal
      })
      for await (const event of stream) {
        if (record.stopped) break
        switch (event.type) {
          case 'text':
            this.send(requestId, { type: 'text', text: event.text })
            break
          case 'reasoning':
            this.send(requestId, { type: 'reasoning', text: event.text })
            break
          case 'usage':
            this.send(requestId, {
              type: 'usage',
              usage: event.usage,
              contextTokens: event.contextTokens
            })
            break
          case 'tool-started':
            this.send(requestId, { type: 'tool-started', call: event.call })
            break
          case 'tool-finished':
            this.send(requestId, {
              type: 'tool-finished',
              call: event.call,
              outcome: event.outcome
            })
            break
          case 'finished':
            // 统一在 finally 里发送一次 finished。
            break
        }
      }
    } catch (error) {
      if (!record.stopped && !isAbortError(error)) {
        const message =
          error instanceof LlmException ? error.message : String(error)
        this.send(requestId, { type: 'error', message })
      }
    } finally {
      this.requests.delete(requestId)
      this.send(requestId, { type: 'finished' })
    }
  }

  /** 真实发起一次极小的请求，验证 Key / 地址 / 模型。 */
  async test(configShape: LlmConfigShape): Promise<LlmTestResult> {
    const config = new LlmConfig(configShape)
    if (!config.isConfigured) {
      return { ok: false, message: '请先填写接口地址与模型名称' }
    }
    try {
      const client = createLlmClient(config)
      for await (const event of client.streamChat({
        config,
        messages: [{ role: 'user', content: '请只回复：OK' }],
        maxTokens: 16,
        signal: AbortSignal.timeout(60000)
      })) {
        if (event.type === 'text' || event.type === 'done') {
          return { ok: true, message: '连接成功，可以开始对话了' }
        }
      }
      return { ok: false, message: '模型没有返回内容' }
    } catch (error) {
      if (error instanceof Error && error.name === 'TimeoutError') {
        return {
          ok: false,
          message:
            '连接超时：模型服务在 60 秒内没有响应\n免费模型高峰期会排队或限流；若连接超时，可换用另一个免费模型或稍后再试。'
        }
      }
      const message =
        error instanceof LlmException ? error.message : String(error)
      return {
        ok: false,
        message: `连接失败：${message}\n请确认 API Key、接口地址与模型名；模型名可直接点选上方推荐项。`
      }
    }
  }

  /** 根据对话内容生成会话标题；失败返回 null。 */
  async generateTitle(
    configShape: LlmConfigShape,
    conversation: LlmMessage[]
  ): Promise<string | null> {
    return generateChatTitle({
      config: new LlmConfig(configShape),
      conversation
    })
  }
}
