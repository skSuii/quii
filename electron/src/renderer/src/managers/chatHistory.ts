/**
 * 对话历史管理器：多会话的创建、切换、删除与持久化。
 *
 * 通过 PersistenceManager 保存；HomePage 在消息变化时调用 saveConversation。
 */

import { ref, type Ref } from 'vue'
import {
  chatConversationFromJSON,
  type ChatConversation,
  type ChatMessage
} from '@shared/chat'
import { PersistenceKeys, PersistenceManager } from './persistence'

const titleMaxLength = 24

class ChatHistoryManager {
  static readonly instance = new ChatHistoryManager()

  readonly items: Ref<ChatConversation[]> = ref([])
  readonly activeId: Ref<string> = ref('')
  initialized = false

  private store: ChatConversation[] = []
  private sequence = 0

  constructor() {}

  /** 当前会话；为空时自动创建一个空会话。 */
  get active(): ChatConversation {
    if (this.store.length === 0) {
      const conversation = this.createConversation()
      this.store.push(conversation)
      this.activeId.value = conversation.id
      this.publish()
    }
    return (
      this.store.find((item) => item.id === this.activeId.value) ??
      this.store[0]!
    )
  }

  /** 读取历史；可重复调用。 */
  async init(): Promise<void> {
    if (this.initialized) return
    const raw = await PersistenceManager.instance.getString(
      PersistenceKeys.chatConversations
    )
    if (raw !== null && raw.length > 0) {
      try {
        const decoded = JSON.parse(raw) as unknown
        if (Array.isArray(decoded)) {
          for (const item of decoded) {
            if (item !== null && typeof item === 'object') {
              this.store.push(
                chatConversationFromJSON(item as Record<string, unknown>)
              )
            }
          }
        }
      } catch {
        // 历史损坏时从空列表开始，不阻断启动。
      }
    }
    if (this.store.length === 0) {
      this.store.push(this.createConversation())
    }
    const storedActive = await PersistenceManager.instance.getString(
      PersistenceKeys.chatActiveConversation
    )
    this.activeId.value = this.store.some((item) => item.id === storedActive)
      ? storedActive!
      : this.store[0]!.id
    this.initialized = true
    this.publish()
  }

  /** 新建会话并切换过去。 */
  newConversation(): ChatConversation {
    const conversation = this.createConversation()
    this.store.unshift(conversation)
    this.activeId.value = conversation.id
    this.publish()
    void this.persist()
    return conversation
  }

  /** 切换当前会话。 */
  select(id: string): void {
    if (!this.store.some((item) => item.id === id) || this.activeId.value === id) {
      return
    }
    this.activeId.value = id
    this.publish()
    void this.persist()
  }

  /** 删除会话；删光时自动补一个空会话。 */
  delete(id: string): void {
    this.store = this.store.filter((item) => item.id !== id)
    if (this.store.length === 0) {
      this.store.push(this.createConversation())
    }
    if (this.activeId.value === id) {
      this.activeId.value = this.store[0]!.id
    }
    this.publish()
    void this.persist()
  }

  /** 保存某段会话的消息；首条用户消息自动作为标题。 */
  saveConversation(id: string, messages: ChatMessage[]): void {
    const conversation = this.find(id)
    if (conversation === null) return
    conversation.messages = [...messages]
    conversation.updatedAt = new Date().toISOString()
    // 模型生成过标题后，不再用首条消息覆盖。
    if (!conversation.modelTitled) {
      const title = this.titleFrom(messages)
      if (title !== null) conversation.title = title
    }
    this.publish()
    void this.persist()
  }

  rename(id: string, title: string, options: { fromModel?: boolean } = {}): void {
    const conversation = this.find(id)
    const trimmed = title.trim()
    if (conversation === null || trimmed.length === 0) return
    conversation.title = trimmed
    if (options.fromModel === true) conversation.modelTitled = true
    conversation.updatedAt = new Date().toISOString()
    this.publish()
    void this.persist()
  }

  /** 置顶 / 取消置顶；置顶会话排在列表最前面。 */
  togglePin(id: string): void {
    const conversation = this.find(id)
    if (conversation === null) return
    conversation.pinned = !conversation.pinned
    this.publish()
    void this.persist()
  }

  /** 会话按「置顶优先、最近更新优先」排序后的只读视图。 */
  get sorted(): ChatConversation[] {
    // 读取响应式列表建立依赖，界面才能在保存 / 删除后自动刷新。
    const items = [...this.items.value]
    items.sort((a, b) => {
      if (a.pinned !== b.pinned) return a.pinned ? -1 : 1
      // 旧数据可能混有本地时间与 UTC 的 ISO 字符串，按时间戳比较。
      return Date.parse(b.updatedAt) - Date.parse(a.updatedAt)
    })
    return items
  }

  /** 按 id 查找会话；供标题生成等外部流程使用。 */
  byId(id: string): ChatConversation | null {
    return this.find(id)
  }

  private find(id: string): ChatConversation | null {
    return this.store.find((item) => item.id === id) ?? null
  }

  private createConversation(): ChatConversation {
    const now = new Date().toISOString()
    const id = `chat_${Date.now() * 1000 + (this.sequence++ % 1000)}`
    return {
      id,
      title: '新会话',
      createdAt: now,
      updatedAt: now,
      messages: [],
      modelTitled: false,
      pinned: false
    }
  }

  private titleFrom(messages: ChatMessage[]): string | null {
    for (const message of messages) {
      if (message.role !== 'user') continue
      const text = message.content.replace(/\s+/g, ' ').trim()
      if (text.length === 0) continue
      return text.length <= titleMaxLength
        ? text
        : `${text.substring(0, titleMaxLength)}…`
    }
    return null
  }

  private publish(): void {
    this.items.value = [...this.store]
  }

  private async persist(): Promise<void> {
    await PersistenceManager.instance.setString(
      PersistenceKeys.chatConversations,
      JSON.stringify(this.store)
    )
    await PersistenceManager.instance.setString(
      PersistenceKeys.chatActiveConversation,
      this.activeId.value
    )
  }
}

export { ChatHistoryManager }
