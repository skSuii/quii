/**
 * 主题管理器：system / light / dark 三态，跟随系统时监听系统外观。
 *
 * 只负责偏好与 DOM 标记；具体颜色由 styles/tokens.css 的 CSS 变量决定。
 */

import { computed, ref, type ComputedRef, type Ref } from 'vue'
import { PersistenceKeys, PersistenceManager } from './persistence'
import { WindowChromeManager } from './windowChrome'

export type ThemeMode = 'system' | 'light' | 'dark'

class ThemeManager {
  static readonly instance = new ThemeManager()

  readonly mode: Ref<ThemeMode> = ref('system')
  readonly systemDark: Ref<boolean> = ref(false)
  readonly isDark: ComputedRef<boolean>

  private readonly media = window.matchMedia('(prefers-color-scheme: dark)')

  private constructor() {
    this.systemDark.value = this.media.matches
    this.isDark = computed(
      () =>
        this.mode.value === 'dark' ||
        (this.mode.value === 'system' && this.systemDark.value)
    )
    this.media.addEventListener('change', (event) => {
      this.systemDark.value = event.matches
      this.apply()
    })
  }

  /** 启动时读取已保存的主题设置。 */
  async init(): Promise<void> {
    const stored = await PersistenceManager.instance.getString(
      PersistenceKeys.themeMode
    )
    this.mode.value =
      stored === 'dark' || stored === 'light' ? stored : 'system'
    this.apply()
  }

  /** 在深色 / 浅色之间切换。 */
  async toggle(): Promise<void> {
    await this.setMode(this.isDark.value ? 'light' : 'dark')
  }

  /** 设置主题模式，先通知 UI 刷新，再异步持久化。 */
  async setMode(mode: ThemeMode): Promise<void> {
    if (this.mode.value === mode) return
    this.mode.value = mode
    this.apply()
    await PersistenceManager.instance.setString(PersistenceKeys.themeMode, mode)
  }

  /** 把当前主题写到 DOM 与原生窗口标题栏。 */
  apply(): void {
    document.documentElement.dataset.theme = this.isDark.value ? 'dark' : 'light'
    WindowChromeManager.instance.syncWithTheme(this.mode.value)
  }
}

export { ThemeManager }
