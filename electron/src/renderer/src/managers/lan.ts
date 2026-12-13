/** 管理局域网服务的启停，供设置页展示二维码。 */

import { reactive } from 'vue'
import type { LanAccessState } from '@shared/models'
import { api } from '../api/client'

class LanManager {
  static readonly instance = new LanManager()
  readonly state = reactive<LanAccessState>({ running: false, urls: [] })

  private constructor() {}

  private apply(next: LanAccessState): void {
    this.state.running = next.running
    this.state.url = next.url
    this.state.urls = next.urls
    this.state.error = next.error
  }

  async start(): Promise<void> {
    if (this.state.running) return
    try {
      this.apply(await api.lanStart())
    } catch (error) {
      this.apply({ running: false, urls: [], error: String(error) })
    }
  }

  async stop(): Promise<void> {
    try {
      this.apply(await api.lanStop())
    } catch (error) {
      this.apply({ running: false, urls: [], error: String(error) })
    }
  }

  async refresh(): Promise<void> {
    try {
      this.apply(await api.lanState())
    } catch {
      // 后端尚未启动时保持当前状态。
    }
  }

  async toggle(): Promise<void> {
    if (this.state.running) {
      await this.stop()
    } else {
      await this.start()
    }
  }
}

export { LanManager }
