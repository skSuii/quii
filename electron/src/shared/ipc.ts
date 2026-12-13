/**
 * 进程间接口契约：preload 暴露给 renderer 的 `window.quoteBridge` 与 main 的 IPC 处理器共用。
 *
 * 所有业务调用都返回 ApiResult：错误以结构化数据跨进程传递，
 * 由 renderer 的 api 客户端统一转成 ApiException。
 */

import type { ChatConversation, ChatAttachment } from './chat'
import type {
  ChatStartPayload,
  LlmChatEventEnvelope,
  LlmConfigShape,
  LlmMessage,
  LlmTestResult
} from './llm'
import type {
  ApiErrorPayload,
  BootstrapResult,
  ConfigInfo,
  CreateInquiryInput,
  HealthResult,
  InquiryDetail,
  InquirySummary,
  LanAccessState,
  TaskRunInfo
} from './models'

/** 所有 invoke 通道名集中于此，避免字符串拼写错误。 */
export const IpcChannels = {
  bootstrap: 'app:bootstrap',
  health: 'app:health',
  configInfo: 'app:configInfo',

  inquiryList: 'inquiry:list',
  inquiryCreate: 'inquiry:create',
  inquiryGet: 'inquiry:get',
  inquiryAnalyze: 'inquiry:analyze',
  taskRunGet: 'taskRun:get',

  llmChatStart: 'llm:chatStart',
  llmChatStop: 'llm:chatStop',
  llmTest: 'llm:test',
  llmTitle: 'llm:title',
  llmEvent: 'llm:event',

  prefsGet: 'prefs:get',
  prefsSet: 'prefs:set',
  prefsRemove: 'prefs:remove',
  prefsClear: 'prefs:clear',

  filesPickAttachments: 'files:pickAttachments',
  filesResolveAttachments: 'files:resolveAttachments',
  filesReadImage: 'files:readImageDataUrl',

  lanStart: 'lan:start',
  lanStop: 'lan:stop',
  lanState: 'lan:state',

  windowSetTitle: 'window:setTitle',
  windowSetTheme: 'window:setTheme',

  conversationExport: 'conversation:export'
} as const

export type ApiResult<T> =
  | { ok: true; value: T }
  | { ok: false; error: ApiErrorPayload }

/** preload 通过 contextBridge 暴露的原始接口（扁平通道，便于映射类型）。 */
export interface QuoteBridge {
  bootstrap(): Promise<ApiResult<BootstrapResult>>
  health(): Promise<ApiResult<HealthResult>>
  configInfo(): Promise<ApiResult<ConfigInfo>>

  listInquiries(options?: { limit?: number }): Promise<ApiResult<InquirySummary[]>>
  createInquiry(input: CreateInquiryInput): Promise<ApiResult<number>>
  getInquiry(id: number): Promise<ApiResult<InquiryDetail | null>>
  analyzeInquiry(id: number): Promise<ApiResult<TaskRunInfo>>
  getTaskRun(id: number): Promise<ApiResult<TaskRunInfo>>

  /** 启动一轮流式对话；requestId 由 renderer 生成，便于先订阅后发送。 */
  llmChat(requestId: string, payload: ChatStartPayload): Promise<ApiResult<void>>
  /** 停止指定请求（关闭底层连接）。 */
  llmStop(requestId: string): Promise<ApiResult<void>>
  /** 订阅流式事件；返回取消订阅函数。 */
  onLlmEvent(listener: (event: LlmChatEventEnvelope) => void): () => void
  /** 真实发起一次极小请求验证 Key / 地址 / 模型。 */
  llmTest(config: LlmConfigShape): Promise<ApiResult<LlmTestResult>>
  /** 根据对话内容生成会话标题；失败返回 null。 */
  llmGenerateTitle(
    config: LlmConfigShape,
    conversation: LlmMessage[]
  ): Promise<ApiResult<string | null>>

  prefsGet(key: string): Promise<ApiResult<string | null>>
  prefsSet(key: string, value: string): Promise<ApiResult<void>>
  prefsRemove(key: string): Promise<ApiResult<void>>
  prefsClear(): Promise<ApiResult<void>>

  pickAttachments(): Promise<ApiResult<ChatAttachment[]>>
  /** 校验手动输入的路径：只返回真实存在的文件。 */
  resolveAttachments(paths: string[]): Promise<ApiResult<ChatAttachment[]>>
  readImageDataUrl(path: string): Promise<ApiResult<string | null>>

  lanStart(): Promise<ApiResult<LanAccessState>>
  lanStop(): Promise<ApiResult<LanAccessState>>
  lanState(): Promise<ApiResult<LanAccessState>>

  windowSetTitle(title: string): Promise<ApiResult<void>>
  windowSetTheme(mode: 'system' | 'light' | 'dark'): Promise<ApiResult<void>>

  /** 导出为 Markdown，返回保存路径。 */
  exportConversation(conversation: ChatConversation): Promise<ApiResult<string>>
}

/** 把 ApiResult 包着的接口展开成「直接返回数据、失败抛异常」的便捷接口。 */
type UnwrapResult<T> = T extends Promise<ApiResult<infer R>> ? Promise<R> : T
export type QuoteApi = {
  [K in keyof QuoteBridge]: QuoteBridge[K] extends (
    ...args: infer A
  ) => infer R
    ? (...args: A) => UnwrapResult<R>
    : QuoteBridge[K]
}
