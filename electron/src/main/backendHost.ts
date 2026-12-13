/**
 * 后端宿主：懒启动并缓存 QuoteBackend 及其派生服务（对话、局域网）。
 *
 * 启动失败时保持为空，Splash 页的重试会再次调用 ensure 重新打开，
 * 与旧版 AppManager.initialize 的行为一致。
 */

import type { LlmChatEventEnvelope } from '@shared/llm'
import { AppError } from './backend/errors'
import { QuoteBackend } from './backend/backend'
import { LlmService } from './managers/llmService'
import { LanManager } from './managers/lanManager'

export class BackendHost {
  private backend: QuoteBackend | null = null
  private opening: Promise<QuoteBackend> | null = null
  private readonly emitLlmEvent: (event: LlmChatEventEnvelope) => void
  private readonly loadPhonePage: () => string
  private readonly migrationSql: string[]
  private readonly baseDir: string
  private llmService: LlmService | null = null
  private lanManager: LanManager | null = null

  constructor(options: {
    baseDir: string
    emitLlmEvent: (event: LlmChatEventEnvelope) => void
    loadPhonePage: () => string
    migrationSql: string[]
  }) {
    this.emitLlmEvent = options.emitLlmEvent
    this.loadPhonePage = options.loadPhonePage
    this.migrationSql = options.migrationSql
    this.baseDir = options.baseDir
  }

  /** 已启动的后端；未启动时返回 null。 */
  get current(): QuoteBackend | null {
    return this.backend
  }

  async ensure(): Promise<QuoteBackend> {
    if (this.backend !== null) return this.backend
    if (this.opening === null) {
      this.opening = QuoteBackend.open({
        migrationSql: this.migrationSql,
        baseDir: this.baseDir
      })
        .then((backend) => {
          this.backend = backend
          this.llmService = new LlmService(backend, this.emitLlmEvent)
          this.lanManager = new LanManager(backend, this.loadPhonePage)
          return backend
        })
        .finally(() => {
          this.opening = null
        })
    }
    return this.opening
  }

  get llm(): LlmService {
    if (this.llmService === null) throw AppError.internal('后端尚未启动')
    return this.llmService
  }

  get lan(): LanManager {
    if (this.lanManager === null) throw AppError.internal('后端尚未启动')
    return this.lanManager
  }

  async close(): Promise<void> {
    await this.lanManager?.stop()
    this.lanManager = null
    this.llmService = null
    this.backend?.close()
    this.backend = null
  }
}
