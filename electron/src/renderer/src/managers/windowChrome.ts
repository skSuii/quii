/**
 * 原生窗口标题栏管理器。
 *
 * 标题与主题由 main 进程的 BrowserWindow / nativeTheme 更新；
 * 重复调用会被去重，启动早期失败时清空缓存等待下次重试。
 */

import { api } from '../api/client'
import type { ThemeMode } from './theme'

class WindowChromeManager {
  static readonly instance = new WindowChromeManager()

  private requestedTheme?: ThemeMode
  private requestedTitle?: string

  private appliedTheme?: ThemeMode
  private appliedTitle?: string

  private themeRequest = 0
  private titleRequest = 0

  private constructor() {}

  /** 把原生标题栏配色同步为当前主题；重复调用会被去重。 */
  syncWithTheme(mode: ThemeMode): void {
    this.requestedTheme = mode
    void this.flushTheme()
  }

  /** 更新原生窗口标题；重复调用会被去重。 */
  setTitle(title: string): void {
    this.requestedTitle = title
    void this.flushTitle()
  }

  private async flushTheme(): Promise<void> {
    const mode = this.requestedTheme
    if (mode === undefined || mode === this.appliedTheme) return
    this.appliedTheme = mode
    const request = ++this.themeRequest
    try {
      await api.windowSetTheme(mode)
    } catch {
      // 窗口尚未就绪：清空缓存，等待下次重试。
      if (request === this.themeRequest) this.appliedTheme = undefined
    }
  }

  private async flushTitle(): Promise<void> {
    const title = this.requestedTitle
    if (title === undefined || title === this.appliedTitle) return
    this.appliedTitle = title
    const request = ++this.titleRequest
    try {
      await api.windowSetTitle(title)
    } catch {
      if (request === this.titleRequest) this.appliedTitle = undefined
    }
  }
}

export { WindowChromeManager }
