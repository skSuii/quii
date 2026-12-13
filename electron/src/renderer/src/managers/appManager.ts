/**
 * 应用启动管理器。
 *
 * 在 Splash 页调用 initialize：启动后端（配置校验 → 数据库迁移 → 健康检查），
 * 完成后才跳转首页；失败时 Splash 展示错误并允许重试。
 */

import { ref, type Ref } from 'vue'
import type { BootstrapResult, HealthResult } from '@shared/models'
import { api } from '../api/client'
import { AppDurations } from '../constants/appConstants'

class AppManager {
  static readonly instance = new AppManager()

  readonly initialized: Ref<boolean> = ref(false)
  readonly bootstrapResult: Ref<BootstrapResult | null> = ref(null)
  readonly healthResult: Ref<HealthResult | null> = ref(null)

  private constructor() {}

  async initialize(): Promise<void> {
    if (this.initialized.value) return

    const bootstrap = await api.bootstrap()
    const health = await api.health()
    if (!health.ok) {
      throw new Error('底层框架健康检查失败，请查看日志')
    }

    await this.loadResources()
    this.bootstrapResult.value = bootstrap
    this.healthResult.value = health
    this.initialized.value = true
  }

  /** 模拟启动阶段的数据加载；真实资源初始化可放在这里。 */
  private async loadResources(): Promise<void> {
    await new Promise<void>((resolve) =>
      window.setTimeout(resolve, AppDurations.simulatedLoad)
    )
  }
}

export { AppManager }
