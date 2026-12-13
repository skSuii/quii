/**
 * 模型服务配置管理器：跨页面读取、跨启动持久化。
 *
 * 配置保存在 PersistenceManager（preferences.json）。API Key 只留在本机，
 * 不进入仓库、不进入数据库，也不会出现在日志里。
 */

import { shallowRef, type ShallowRef } from 'vue'
import { LlmConfig } from '@shared/llm'
import { PersistenceKeys, PersistenceManager } from './persistence'

class LlmConfigManager {
  static readonly instance = new LlmConfigManager()
  readonly current: ShallowRef<LlmConfig> = shallowRef(new LlmConfig())
  initialized = false

  private constructor() {}

  /** 启动时读取已保存的配置；可重复调用。 */
  async init(): Promise<void> {
    if (this.initialized) return
    const raw = await PersistenceManager.instance.getString(
      PersistenceKeys.llmConfig
    )
    if (raw !== null && raw.length > 0) {
      try {
        const decoded = JSON.parse(raw) as unknown
        if (decoded !== null && typeof decoded === 'object' && !Array.isArray(decoded)) {
          this.current.value = LlmConfig.fromJSON(
            decoded as Record<string, unknown>
          )
        }
      } catch {
        // 配置损坏时回到空配置，不阻断启动。
      }
    }
    this.initialized = true
  }

  /** 保存并立即生效。 */
  async save(config: LlmConfig): Promise<void> {
    this.current.value = config
    await PersistenceManager.instance.setString(
      PersistenceKeys.llmConfig,
      JSON.stringify(config.toJSON())
    )
  }

  /** 清空模型配置（恢复默认设置时使用）。 */
  async reset(): Promise<void> {
    this.current.value = new LlmConfig()
    await PersistenceManager.instance.remove(PersistenceKeys.llmConfig)
  }
}

export { LlmConfigManager }
