/**
 * renderer 访问 main 进程的统一入口。
 *
 * 原始 bridge 返回 ApiResult；这里统一解包，失败时抛出 ApiException，
 * 页面只处理「数据」或「可读错误」两种情况。
 */

import type { QuoteApi, QuoteBridge } from '@shared/ipc'
import type { ApiErrorPayload } from '@shared/models'

/** 后端返回的稳定错误码，UI 按 code / fields 处理。 */
export class ApiException extends Error {
  readonly code: string
  readonly fields: string[]
  readonly statusCode: number

  constructor(payload: ApiErrorPayload) {
    super(payload.message)
    this.name = 'ApiException'
    this.code = payload.code
    this.fields = payload.fields ?? []
    this.statusCode = payload.statusCode
  }

  override toString(): string {
    return `${this.code}: ${this.message}`
  }
}

function bridge(): QuoteBridge {
  // 延迟读取：便于测试在导入后注入 window.quoteBridge。
  return window.quoteBridge
}

async function unwrap<T>(promise: Promise<import('@shared/ipc').ApiResult<T>>): Promise<T> {
  const result = await promise
  if (!result.ok) throw new ApiException(result.error)
  return result.value
}

export const api: QuoteApi = {
  bootstrap: () => unwrap(bridge().bootstrap()),
  health: () => unwrap(bridge().health()),
  configInfo: () => unwrap(bridge().configInfo()),

  listInquiries: (options) => unwrap(bridge().listInquiries(options)),
  createInquiry: (input) => unwrap(bridge().createInquiry(input)),
  getInquiry: (id) => unwrap(bridge().getInquiry(id)),
  analyzeInquiry: (id) => unwrap(bridge().analyzeInquiry(id)),
  getTaskRun: (id) => unwrap(bridge().getTaskRun(id)),

  llmChat: (requestId, payload) =>
    unwrap(bridge().llmChat(requestId, payload)),
  llmStop: (requestId) => unwrap(bridge().llmStop(requestId)),
  onLlmEvent: (listener) => bridge().onLlmEvent(listener),
  llmTest: (config) => unwrap(bridge().llmTest(config)),
  llmGenerateTitle: (config, conversation) =>
    unwrap(bridge().llmGenerateTitle(config, conversation)),

  prefsGet: (key) => unwrap(bridge().prefsGet(key)),
  prefsSet: (key, value) => unwrap(bridge().prefsSet(key, value)),
  prefsRemove: (key) => unwrap(bridge().prefsRemove(key)),
  prefsClear: () => unwrap(bridge().prefsClear()),

  pickAttachments: () => unwrap(bridge().pickAttachments()),
  resolveAttachments: (paths) => unwrap(bridge().resolveAttachments(paths)),
  readImageDataUrl: (path) => unwrap(bridge().readImageDataUrl(path)),

  lanStart: () => unwrap(bridge().lanStart()),
  lanStop: () => unwrap(bridge().lanStop()),
  lanState: () => unwrap(bridge().lanState()),

  windowSetTitle: (title) => unwrap(bridge().windowSetTitle(title)),
  windowSetTheme: (mode) => unwrap(bridge().windowSetTheme(mode)),

  exportConversation: (conversation) =>
    unwrap(bridge().exportConversation(conversation))
}
