/** 管理局域网服务的启停，供设置页展示二维码。 */

import type { LanAccessState } from '@shared/models'
import type { QuoteBackend } from '../backend/backend'
import { BackendLanApi } from '../server/backendLanApi'
import { LanServer } from '../server/lanServer'

export class LanManager {
  private readonly backend: QuoteBackend
  private readonly loadIndexHtml: () => string
  private server: LanServer | null = null
  private current: LanAccessState = { running: false, urls: [] }

  constructor(backend: QuoteBackend, loadIndexHtml: () => string) {
    this.backend = backend
    this.loadIndexHtml = loadIndexHtml
  }

  get state(): LanAccessState {
    return this.current
  }

  async start(): Promise<LanAccessState> {
    if (this.server !== null) return this.current
    try {
      const server = await LanServer.start({
        api: new BackendLanApi(this.backend),
        indexHtml: this.loadIndexHtml()
      })
      this.server = server
      this.current = {
        running: true,
        url: server.url,
        urls: server.urls
      }
    } catch (error) {
      this.current = {
        running: false,
        urls: [],
        error: String(error)
      }
    }
    return this.current
  }

  async stop(): Promise<LanAccessState> {
    const server = this.server
    this.server = null
    await server?.stop()
    this.current = { running: false, urls: [] }
    return this.current
  }
}
