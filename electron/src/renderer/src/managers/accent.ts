/**
 * 强调色管理器：设置页选择后立即生效，并跨启动保存。
 *
 * 与主题明暗是两条独立的偏好，同时作用于 CSS 变量。
 */

import { ref, type Ref } from 'vue'
import { AppAccentIds, type AppAccentId } from '../theme/designSystem'
import { PersistenceKeys, PersistenceManager } from './persistence'

class AccentManager {
  static readonly instance = new AccentManager()
  readonly accent: Ref<AppAccentId> = ref('blue')

  private constructor() {}

  async init(): Promise<void> {
    const stored = await PersistenceManager.instance.getString(
      PersistenceKeys.accentColor
    )
    this.accent.value = AppAccentIds.includes(stored as AppAccentId)
      ? (stored as AppAccentId)
      : 'blue'
    this.apply()
  }

  async setAccent(accent: AppAccentId): Promise<void> {
    if (this.accent.value === accent) return
    this.accent.value = accent
    this.apply()
    await PersistenceManager.instance.setString(
      PersistenceKeys.accentColor,
      accent
    )
  }

  async reset(): Promise<void> {
    this.accent.value = 'blue'
    this.apply()
    await PersistenceManager.instance.remove(PersistenceKeys.accentColor)
  }

  apply(): void {
    document.documentElement.dataset.accent = this.accent.value
  }
}

export { AccentManager }
