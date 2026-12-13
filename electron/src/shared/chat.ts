/** 聊天消息与对话模型：renderer 展示、main 导出共用的纯数据结构。 */

export type ChatRole = 'user' | 'assistant' | 'system'

/** 本地附件：记录文件路径、名称与大小。 */
export interface ChatAttachment {
  name: string
  path: string
  size: number
}

export function attachmentExtension(attachment: ChatAttachment): string {
  const dot = attachment.name.lastIndexOf('.')
  return dot < 0 ? '' : attachment.name.slice(dot + 1).toLowerCase()
}

export function attachmentIsImage(attachment: ChatAttachment): boolean {
  return ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'].includes(
    attachmentExtension(attachment)
  )
}

export function attachmentSizeLabel(attachment: ChatAttachment): string {
  if (attachment.size >= 1024 * 1024) {
    return `${(attachment.size / (1024 * 1024)).toFixed(1)} MB`
  }
  return `${(attachment.size / 1024).toFixed(0)} KB`
}

/** 一次工具调用的记录：工具名、参数与返回结果。 */
export interface ChatToolRecord {
  name: string
  /** 原始参数 JSON（展示时格式化）。 */
  arguments: string
  /** 工具返回结果；调用中为空。 */
  result: string
  finished: boolean
}

/** 一次助手回复的运行统计：token、耗时与调用过的工具。 */
export interface ChatStats {
  /** 各轮请求的输入 token 之和。 */
  promptTokens: number
  /** 各轮请求的输出 token 之和。 */
  completionTokens: number
  /** 输入中命中缓存的部分。 */
  cachedTokens: number
  /** 最后一轮请求的输入规模（当前上下文）。 */
  contextTokens: number
  /** 从发起到结束的耗时。 */
  durationMs: number
  /** 本轮调用过的工具名（按调用顺序）。 */
  tools: string[]
}

export function emptyChatStats(): ChatStats {
  return {
    promptTokens: 0,
    completionTokens: 0,
    cachedTokens: 0,
    contextTokens: 0,
    durationMs: 0,
    tools: []
  }
}

export function chatStatsTotal(stats: ChatStats): number {
  return stats.promptTokens + stats.completionTokens
}

/** 一条聊天消息。 */
export interface ChatMessage {
  id: string
  role: ChatRole
  content: string
  createdAt: string
  attachments: ChatAttachment[]
  cardTitle?: string
  cardDetail?: string
  actionRoute?: string
  /** 卡片按钮文案；为空时由界面使用默认文案。 */
  actionLabel?: string
  /** 生成统计；流式过程中为空，结束时写入。 */
  stats?: ChatStats
  /** 生成是否失败（界面据此提供重试入口）。 */
  failed: boolean
  /** 思考过程（可折叠展示）。 */
  reasoning: string
  /** 本轮工具调用记录（含参数与结果）。 */
  toolRecords: ChatToolRecord[]
}

export function createChatMessage(
  init: Partial<ChatMessage> & Pick<ChatMessage, 'id' | 'role'>
): ChatMessage {
  return {
    content: '',
    createdAt: new Date().toISOString(),
    attachments: [],
    failed: false,
    reasoning: '',
    toolRecords: [],
    ...init
  }
}

export function chatMessageTimeLabel(message: ChatMessage): string {
  const date = new Date(message.createdAt)
  if (Number.isNaN(date.getTime())) return ''
  return `${String(date.getHours()).padStart(2, '0')}:${String(
    date.getMinutes()
  ).padStart(2, '0')}`
}

/** 一段完整的对话：标题、时间与消息列表。 */
export interface ChatConversation {
  id: string
  title: string
  createdAt: string
  updatedAt: string
  messages: ChatMessage[]
  /** 标题是否已由模型生成；避免再被首条消息覆盖。 */
  modelTitled: boolean
  /** 是否置顶到会话列表顶部。 */
  pinned: boolean
}

export function conversationUpdatedLabel(
  conversation: ChatConversation
): string {
  const local = new Date(conversation.updatedAt)
  if (Number.isNaN(local.getTime())) return ''
  const now = new Date()
  const sameDay =
    local.getFullYear() === now.getFullYear() &&
    local.getMonth() === now.getMonth() &&
    local.getDate() === now.getDate()
  const hh = String(local.getHours()).padStart(2, '0')
  const mm = String(local.getMinutes()).padStart(2, '0')
  return sameDay ? `${hh}:${mm}` : `${local.getMonth() + 1}-${local.getDate()} ${hh}:${mm}`
}

/** 从持久化 JSON 恢复对话；损坏字段回退默认值。 */
export function chatConversationFromJSON(json: Record<string, unknown>): ChatConversation {
  const rawMessages = json.messages
  return {
    id:
      typeof json.id === 'string'
        ? json.id
        : String(Date.now() * 1000),
    title: typeof json.title === 'string' ? json.title : '新会话',
    createdAt:
      typeof json.createdAt === 'string' && !Number.isNaN(Date.parse(json.createdAt))
        ? json.createdAt
        : new Date().toISOString(),
    updatedAt:
      typeof json.updatedAt === 'string' && !Number.isNaN(Date.parse(json.updatedAt))
        ? json.updatedAt
        : new Date().toISOString(),
    messages: Array.isArray(rawMessages)
      ? rawMessages
          .filter((item): item is Record<string, unknown> => typeof item === 'object' && item !== null)
          .map(chatMessageFromJSON)
      : [],
    modelTitled: json.modelTitled === true,
    pinned: json.pinned === true
  }
}

export function chatMessageFromJSON(json: Record<string, unknown>): ChatMessage {
  const rawAttachments = json.attachments
  const stats = json.stats
  const toolRecords = json.toolRecords
  const role = json.role
  return {
    id: typeof json.id === 'string' ? json.id : '',
    role: role === 'user' || role === 'assistant' ? role : 'system',
    content: typeof json.content === 'string' ? json.content : '',
    createdAt:
      typeof json.createdAt === 'string' && !Number.isNaN(Date.parse(json.createdAt))
        ? json.createdAt
        : new Date().toISOString(),
    attachments: Array.isArray(rawAttachments)
      ? rawAttachments
          .filter((item): item is Record<string, unknown> => typeof item === 'object' && item !== null)
          .map((item) => ({
            name: typeof item.name === 'string' ? item.name : '',
            path: typeof item.path === 'string' ? item.path : '',
            size: typeof item.size === 'number' ? item.size : 0
          }))
      : [],
    cardTitle: typeof json.cardTitle === 'string' ? json.cardTitle : undefined,
    cardDetail: typeof json.cardDetail === 'string' ? json.cardDetail : undefined,
    actionRoute: typeof json.actionRoute === 'string' ? json.actionRoute : undefined,
    actionLabel: typeof json.actionLabel === 'string' ? json.actionLabel : undefined,
    stats:
      typeof stats === 'object' && stats !== null
        ? chatStatsFromJSON(stats as Record<string, unknown>)
        : undefined,
    failed: json.failed === true,
    reasoning: typeof json.reasoning === 'string' ? json.reasoning : '',
    toolRecords: Array.isArray(toolRecords)
      ? toolRecords
          .filter((item): item is Record<string, unknown> => typeof item === 'object' && item !== null)
          .map((item) => ({
            name: typeof item.name === 'string' ? item.name : '',
            arguments: typeof item.arguments === 'string' ? item.arguments : '',
            result: typeof item.result === 'string' ? item.result : '',
            finished: item.finished === true
          }))
      : []
  }
}

export function chatStatsFromJSON(json: Record<string, unknown>): ChatStats {
  const tools = json.tools
  return {
    promptTokens: numberOr(json.promptTokens, 0),
    completionTokens: numberOr(json.completionTokens, 0),
    cachedTokens: numberOr(json.cachedTokens, 0),
    contextTokens: numberOr(json.contextTokens, 0),
    durationMs: numberOr(json.durationMs, 0),
    tools: Array.isArray(tools)
      ? tools.filter((item): item is string => typeof item === 'string')
      : []
  }
}

function numberOr(value: unknown, fallback: number): number {
  return typeof value === 'number' && Number.isFinite(value) ? value : fallback
}
