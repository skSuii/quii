import type { QuoteBackend } from '../backend/backend'
import type { LanApi } from './lanApi'

/** 把应用内后端 QuoteBackend 适配成局域网接口。 */
export class BackendLanApi implements LanApi {
  private readonly backend: QuoteBackend

  constructor(backend: QuoteBackend) {
    this.backend = backend
  }

  health(): Record<string, unknown> {
    return this.backend.health()
  }

  bootstrap(): Record<string, unknown> {
    return this.backend.bootstrap()
  }

  listInquiries(options: { limit?: number } = {}): Record<string, unknown> {
    return this.backend.listInquiries({ limit: options.limit ?? 20 })
  }

  getInquiry(id: number): Record<string, unknown> | null {
    return this.backend.getInquiry(id)
  }
}
