/**
 * 对话主页的状态与流程：发送、流式回复、工具调用、统计、会话管理。
 *
 * 与旧 Flutter 客户端 HomePage 的 State 一一对应；所有视图状态都用 Vue
 * 的 ref / computed 表达，界面只负责渲染和弹窗。
 */

import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
  type Ref
} from 'vue'
import type { ChatAttachment, ChatMessage, ChatStats, ChatToolRecord } from '@shared/chat'
import { createChatMessage } from '@shared/chat'
import type { LlmChatEvent, LlmMessage, LlmUsage } from '@shared/llm'
import { emptyUsage } from '@shared/llm'
import { AppRoutes } from '@shared/routes'
import { AppStrings } from '../constants/appConstants'
import { api, ApiException } from '../api/client'
import { ChatHistoryManager } from '../managers/chatHistory'
import { LlmConfigManager } from '../managers/llmConfig'
import { PersistenceKeys, PersistenceManager } from '../managers/persistence'
import { ToastManager } from '../managers/toast'

const scrollThreshold = 96
const maxContextMessages = 30

/**
 * 消息 id 必须跨重启 / 热重载唯一：只用自增 token 会和已持久化的旧消息撞车，
 * 导致 Vue 的重复 key 警告与消息错乱。这里给每次运行加一个会话级前缀。
 */
const messageSessionTag = Date.now().toString(36)

function messageId(kind: string, token: number): string {
  return `${kind}-${messageSessionTag}-${token}`
}

export interface ChatWorkspaceController {
  inquiryId: Ref<number | null>
  open: (id: number) => void
  clear: () => void
}

export function createWorkspaceController(): ChatWorkspaceController {
  const inquiryId = ref<number | null>(null)
  return {
    inquiryId,
    open(id: number) {
      inquiryId.value = id
    },
    clear() {
      inquiryId.value = null
    }
  }
}

export interface UseChatOptions {
  showCreateTaskDialog: () => Promise<number | null>
  workspace: ChatWorkspaceController
  isWideWorkspace: () => boolean
  openWorkspacePanel: () => void
  closeWorkspacePanel: () => void
  isWorkspaceOpen: () => boolean
  setWorkspaceOpen: (open: boolean) => void
  focusInput: () => void
}

export function useChat(options: UseChatOptions) {
  const conversationId = ref<string | null>(null)
  const messages = ref<ChatMessage[]>([])
  const pendingAttachments = ref<ChatAttachment[]>([])
  const generating = ref(false)
  const awaitingFirstToken = ref(false)
  const streamingAssistantId = ref<string | null>(null)
  const pinnedToBottom = ref(true)
  const sidebarCollapsed = ref(false)
  const generationToken = ref(0)
  const input = ref('')
  const inputFocused = ref(false)
  const elapsedMs = ref(0)
  const pendingUsage = ref<LlmUsage>(emptyUsage())
  const pendingContextTokens = ref(0)
  const scrollContainer = ref<HTMLElement | null>(null)

  let pendingTools: string[] = []
  let pendingReasoning = ''
  let pendingToolRecords: ChatToolRecord[] = []
  let generationStartedAt = 0
  let ticker: number | undefined
  let replyRequestId: string | null = null
  let unsubscribe: (() => void) | null = null
  let requestSequence = 0

  // ---- 派生状态 ----

  const currentConversation = computed(() => {
    // 读取响应式列表建立依赖：重命名 / 删除 / 保存后标题栏会自动刷新。
    const list = ChatHistoryManager.instance.items.value
    const id = conversationId.value
    const found = id === null ? undefined : list.find((item) => item.id === id)
    const activeId = ChatHistoryManager.instance.activeId.value
    return (
      found ??
      list.find((item) => item.id === activeId) ??
      ChatHistoryManager.instance.active
    )
  })

  const totalContextTokens = computed(() =>
    messages.value.reduce(
      (sum, message) => sum + (message.stats?.contextTokens ?? 0),
      0
    )
  )

  function currentGenerationStats(): ChatStats {
    // 读取 elapsedMs 建立响应式依赖：每秒的 ticker 会让耗时实时刷新。
    const durationMs =
      generationStartedAt === 0
        ? 0
        : Math.max(elapsedMs.value, Date.now() - generationStartedAt)
    return {
      promptTokens: pendingUsage.value.promptTokens,
      completionTokens: pendingUsage.value.completionTokens,
      cachedTokens: pendingUsage.value.cachedTokens,
      contextTokens: pendingContextTokens.value,
      durationMs,
      tools: [...pendingTools]
    }
  }

  /** 输入框里展示的运行详情：生成中用实时统计，否则用最近一次完成的统计。 */
  const composerStats = computed<ChatStats | null>(() => {
    if (generating.value) return currentGenerationStats()
    for (let index = messages.value.length - 1; index >= 0; index--) {
      const stats = messages.value[index]!.stats
      if (stats !== undefined) return stats
    }
    return null
  })

  const canSend = computed(
    () => input.value.trim().length > 0 || pendingAttachments.value.length > 0
  )

  // ---- 滚动 ----

  function handleScroll(): void {
    const element = scrollContainer.value
    if (element === null) return
    const pinned =
      element.scrollTop + element.clientHeight >=
      element.scrollHeight - scrollThreshold
    if (pinned === pinnedToBottom.value) return
    pinnedToBottom.value = pinned
  }

  function scrollToBottom(force = false): void {
    if (!force && !pinnedToBottom.value) return
    void nextTick(() => {
      const element = scrollContainer.value
      if (element === null) return
      const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches
      element.scrollTo({
        top: element.scrollHeight,
        behavior: reduced ? 'auto' : 'smooth'
      })
    })
  }

  // ---- 生成统计 ----

  function beginGenerationStats(): void {
    stopGenerationTicker()
    generationStartedAt = Date.now()
    elapsedMs.value = 0
    ticker = window.setInterval(() => {
      if (generating.value) elapsedMs.value = Date.now() - generationStartedAt
    }, 1000)
    pendingUsage.value = emptyUsage()
    pendingContextTokens.value = 0
    pendingTools = []
    pendingReasoning = ''
    pendingToolRecords = []
  }

  function stopGenerationTicker(): void {
    if (ticker !== undefined) {
      window.clearInterval(ticker)
      ticker = undefined
    }
  }

  // ---- 消息 ----

  function toLlmConversation(): LlmMessage[] {
    const result: LlmMessage[] = []
    for (const message of messages.value) {
      if (message.role === 'user') {
        const names = message.attachments.map((file) => file.name)
        const suffix = names.length === 0 ? '' : `\n[附件：${names.join('、')}]`
        result.push({ role: 'user', content: `${message.content}${suffix}` })
      } else if (message.role === 'assistant') {
        if (
          message.content.trim().length > 0 ||
          message.reasoning.trim().length > 0
        ) {
          result.push({
            role: 'assistant',
            content: message.content,
            // 思考块只回传给需要它的协议（Anthropic / Gemini）。
            reasoning: message.reasoning
          })
        }
      }
    }
    // 只带最近 30 条，避免上下文无限增长。
    return result.length > maxContextMessages
      ? result.slice(result.length - maxContextMessages)
      : result
  }

  function updateStreamingMessage(
    token: number,
    patch: {
      text?: string
      reasoning?: string
      toolRecords?: ChatToolRecord[]
    }
  ): void {
    awaitingFirstToken.value = false
    const stats = currentGenerationStats()
    const id = streamingAssistantId.value
    if (id === null) {
      const newId = messageId('assistant', token)
      streamingAssistantId.value = newId
      messages.value = [
        ...messages.value,
        createChatMessage({
          id: newId,
          role: 'assistant',
          content: patch.text ?? '',
          reasoning: patch.reasoning ?? '',
          toolRecords: patch.toolRecords ?? [],
          stats
        })
      ]
      return
    }
    const index = messages.value.findIndex((message) => message.id === id)
    if (index < 0) return
    const current = messages.value[index]!
    const updated: ChatMessage = {
      ...current,
      content:
        patch.text === undefined ? current.content : `${current.content}${patch.text}`,
      reasoning: patch.reasoning ?? current.reasoning,
      toolRecords: patch.toolRecords ?? current.toolRecords,
      stats
    }
    const next = [...messages.value]
    next[index] = updated
    messages.value = next
  }

  function persistConversation(): void {
    const id = conversationId.value
    if (id === null) return
    ChatHistoryManager.instance.saveConversation(id, messages.value)
  }

  // ---- 流式回复 ----

  function handleAgentEvent(event: LlmChatEvent, token: number): void {
    if (token !== generationToken.value) return
    switch (event.type) {
      case 'reasoning':
        pendingReasoning += event.text
        updateStreamingMessage(token, { reasoning: pendingReasoning })
        scrollToBottom()
        break
      case 'text':
        updateStreamingMessage(token, { text: event.text })
        scrollToBottom()
        break
      case 'usage':
        // 本地估算随文本增长、服务商真实用量到达时覆盖：两种情况下都实时刷新界面。
        pendingUsage.value = event.usage
        pendingContextTokens.value = event.contextTokens
        break
      case 'tool-started':
        pendingTools.push(event.call.name)
        pendingToolRecords.push({
          name: event.call.name,
          arguments: event.call.arguments,
          result: '',
          finished: false
        })
        updateStreamingMessage(token, {
          toolRecords: [...pendingToolRecords]
        })
        scrollToBottom()
        break
      case 'tool-finished': {
        const index = pendingToolRecords.findLastIndex(
          (record) => record.name === event.call.name && !record.finished
        )
        if (index >= 0) {
          pendingToolRecords[index] = {
            name: event.call.name,
            arguments: event.call.arguments,
            result: event.outcome.content,
            finished: true
          }
        }
        updateStreamingMessage(token, {
          toolRecords: [...pendingToolRecords]
        })
        // 有业务卡片的结果单独展示（任务创建、工作台入口等）。
        if (
          event.outcome.cardTitle !== undefined ||
          event.outcome.actionRoute !== undefined
        ) {
          messages.value = [
            ...messages.value,
            createChatMessage({
              id: `${messageId('tool-result', token)}-${event.call.id}`,
              role: 'system',
              content: event.outcome.cardTitle ?? event.outcome.content,
              cardTitle: event.outcome.cardTitle,
              cardDetail: event.outcome.cardDetail,
              actionRoute: event.outcome.actionRoute,
              actionLabel: event.outcome.actionLabel
            })
          ]
        }
        persistConversation()
        scrollToBottom()
        break
      }
      case 'error':
        failGeneration(token, new Error(event.message))
        break
      case 'finished':
        finishGeneration(token)
        break
    }
  }

  function cleanupReply(): void {
    unsubscribe?.()
    unsubscribe = null
    replyRequestId = null
  }

  async function replyLater(token: number): Promise<void> {
    const config = LlmConfigManager.instance.current.value
    if (!config.isConfigured) {
      if (token !== generationToken.value) return
      messages.value = [
        ...messages.value,
        createChatMessage({
          id: messageId('config', token),
          role: 'system',
          content: AppStrings.modelNotConfigured,
          cardTitle: AppStrings.modelNotConfigured,
          cardDetail: AppStrings.modelNotConfiguredDetail,
          actionRoute: AppRoutes.settings,
          actionLabel: AppStrings.openSettings
        })
      ]
      generating.value = false
      persistConversation()
      scrollToBottom()
      return
    }

    const conversation = toLlmConversation()
    streamingAssistantId.value = null
    awaitingFirstToken.value = true

    const requestId = `chat_${Date.now()}_${++requestSequence}`
    replyRequestId = requestId
    unsubscribe = api.onLlmEvent((envelope) => {
      if (envelope.requestId !== requestId) return
      handleAgentEvent(envelope.event, token)
    })

    try {
      await api.llmChat(requestId, {
        config: config.toJSON(),
        conversation
      })
    } catch (error) {
      failGeneration(token, error)
    }
  }

  function finishGeneration(token: number): void {
    if (token !== generationToken.value || !generating.value) return
    cleanupReply()
    stopGenerationTicker()
    const id = streamingAssistantId.value
    if (id !== null) {
      const index = messages.value.findIndex((item) => item.id === id)
      if (index >= 0) {
        const next = [...messages.value]
        next[index] = {
          ...next[index]!,
          stats: {
            promptTokens: pendingUsage.value.promptTokens,
            completionTokens: pendingUsage.value.completionTokens,
            cachedTokens: pendingUsage.value.cachedTokens,
            contextTokens: pendingContextTokens.value,
            durationMs: Date.now() - generationStartedAt,
            tools: [...pendingTools]
          },
          reasoning: pendingReasoning,
          toolRecords: [...pendingToolRecords]
        }
        messages.value = next
      }
    }
    generating.value = false
    awaitingFirstToken.value = false
    streamingAssistantId.value = null
    persistConversation()
    void maybeGenerateTitle(token)
  }

  /** 首次回复完成时，让模型根据对话内容生成会话标题。 */
  async function maybeGenerateTitle(token: number): Promise<void> {
    const id = conversationId.value
    if (id === null) return
    const conversation = ChatHistoryManager.instance.byId(id)
    if (conversation === null || conversation.modelTitled) return

    const config = LlmConfigManager.instance.current.value
    const llmMessages = toLlmConversation()
    const title = await api.llmGenerateTitle(
      config.toJSON(),
      llmMessages.length > 8
        ? llmMessages.slice(llmMessages.length - 8)
        : llmMessages
    )
    if (title === null || token !== generationToken.value) return
    ChatHistoryManager.instance.rename(id, title, { fromModel: true })
  }

  function failGeneration(token: number, error: unknown): void {
    if (token !== generationToken.value) return
    cleanupReply()
    stopGenerationTicker()
    const message =
      error instanceof ApiException || error instanceof Error
        ? error.message
        : String(error)
    generating.value = false
    awaitingFirstToken.value = false
    const id = streamingAssistantId.value
    streamingAssistantId.value = null
    if (id !== null) {
      const index = messages.value.findIndex((item) => item.id === id)
      if (index >= 0) {
        const next = [...messages.value]
        const current = next[index]!
        next[index] = {
          ...current,
          content: `${current.content}\n\n（生成中断：${message}）`,
          failed: true,
          reasoning: pendingReasoning,
          toolRecords: [...pendingToolRecords]
        }
        messages.value = next
      }
    } else {
      messages.value = [
        ...messages.value,
        createChatMessage({
          id: messageId('error', token),
          role: 'assistant',
          content: `回复失败：${message}`,
          failed: true,
          reasoning: pendingReasoning,
          toolRecords: [...pendingToolRecords]
        })
      ]
    }
    persistConversation()
  }

  // ---- 发送 / 停止 / 重试 ----

  /** 输入框内容的受控更新（供 v-model 使用，避免在模板里直接改 ref）。 */
  function setInput(value: string): void {
    input.value = value
  }

  function send(text?: string): void {
    const content = (text ?? input.value).trim()
    if (generating.value) return
    if (content.length === 0 && pendingAttachments.value.length === 0) return

    const attachments = [...pendingAttachments.value]
    input.value = ''
    if (conversationId.value !== null) drafts.delete(conversationId.value)
    beginGenerationStats()
    const token = ++generationToken.value
    messages.value = [
      ...messages.value,
      createChatMessage({
        id: messageId('user', token),
        role: 'user',
        content,
        attachments
      })
    ]
    pendingAttachments.value = []
    generating.value = true
    persistConversation()
    scrollToBottom(true)

    if (content === AppStrings.commandAnalyze) {
      void createTask(token, attachments)
    } else if (content === AppStrings.commandExport) {
      respondCanned(token, AppStrings.exportSoon)
    } else {
      void replyLater(token)
    }
  }

  /** 重试：删除最后一条用户消息之后的失败内容，重新请求模型。 */
  function retryLast(): void {
    if (generating.value) return
    const lastUser = messages.value.findLastIndex(
      (message) => message.role === 'user'
    )
    if (lastUser < 0) return
    const token = ++generationToken.value
    beginGenerationStats()
    messages.value = messages.value.slice(0, lastUser + 1)
    generating.value = true
    persistConversation()
    void replyLater(token)
  }

  /** 不需要模型参与的固定回复（如尚未上线的导出）。 */
  function respondCanned(token: number, reply: string): void {
    messages.value = [
      ...messages.value,
      createChatMessage({
        id: messageId('assistant', token),
        role: 'assistant',
        content: reply
      })
    ]
    generating.value = false
    awaitingFirstToken.value = false
    persistConversation()
    scrollToBottom()
  }

  function stop(): void {
    generationToken.value++
    if (replyRequestId !== null) {
      void api.llmStop(replyRequestId).catch(() => undefined)
    }
    cleanupReply()
    stopGenerationTicker()
    generating.value = false
    awaitingFirstToken.value = false
    streamingAssistantId.value = null
    persistConversation()
  }

  // ---- /analyze 任务 ----

  async function createTask(token: number, attachments: ChatAttachment[]): Promise<void> {
    const request = [
      '来自聊天模式的询价请求',
      ...(attachments.length > 0
        ? [`附件：${attachments.map((file) => file.name).join(', ')}`]
        : [])
    ].join('\n')

    try {
      const id = await api.createInquiry({
        sourceChannel: 'chat_export',
        rawRequest: request,
        sourceTag: 'open'
      })
      if (token !== generationToken.value) return
      messages.value = [
        ...messages.value,
        createChatMessage({
          id: messageId('task', token),
          role: 'system',
          content: `${AppStrings.taskCreated} #${id}`,
          cardTitle: AppStrings.taskCreated,
          cardDetail: `任务编号 #${id} · ${AppStrings.workspaceTitle}`,
          actionRoute: AppRoutes.workspaceAction,
          actionLabel: AppStrings.workspaceOpen
        })
      ]
      generating.value = false
      showInWorkspace(id)
      persistConversation()
    } catch (error) {
      if (token !== generationToken.value) return
      messages.value = [
        ...messages.value,
        createChatMessage({
          id: messageId('task-error', token),
          role: 'system',
          content: `${AppStrings.taskFailed}: ${String(error)}`
        })
      ]
      generating.value = false
      persistConversation()
    }
    scrollToBottom()
  }

  async function createTaskFromChat(): Promise<void> {
    const id = await options.showCreateTaskDialog()
    if (id === null) return
    messages.value = [
      ...messages.value,
      createChatMessage({
        id: `task-${Date.now()}`,
        role: 'system',
        content: `${AppStrings.createTaskSuccess} #${id}`,
        cardTitle: AppStrings.createTaskSuccess,
        cardDetail: `${AppStrings.taskIdLabel} #${id}`,
        actionRoute: AppRoutes.workspaceAction,
        actionLabel: AppStrings.workspaceOpen
      })
    ]
    showInWorkspace(id)
    persistConversation()
    scrollToBottom(true)
  }

  // ---- 会话管理 ----

  /** 未发送的草稿：按会话缓存并持久化，切换 / 新建 / 重启后都不丢输入内容。 */
  interface ChatDraft {
    input: string
    attachments: ChatAttachment[]
  }

  const drafts = new Map<string, ChatDraft>()
  let draftPersistTimer: number | undefined

  function parseDraft(value: unknown): ChatDraft | null {
    if (value === null || typeof value !== 'object') return null
    const record = value as Record<string, unknown>
    const draftInput = typeof record.input === 'string' ? record.input : ''
    const attachments: ChatAttachment[] = []
    if (Array.isArray(record.attachments)) {
      for (const item of record.attachments) {
        if (item === null || typeof item !== 'object') continue
        const file = item as Record<string, unknown>
        if (typeof file.path === 'string' && typeof file.name === 'string') {
          attachments.push({
            name: file.name,
            path: file.path,
            size: typeof file.size === 'number' ? file.size : 0
          })
        }
      }
    }
    if (draftInput.length === 0 && attachments.length === 0) return null
    return { input: draftInput, attachments }
  }

  async function persistDrafts(): Promise<void> {
    const data: Record<string, ChatDraft> = {}
    for (const [id, draft] of drafts) data[id] = draft
    await PersistenceManager.instance.setString(
      PersistenceKeys.chatDrafts,
      JSON.stringify(data)
    )
  }

  function schedulePersistDrafts(): void {
    if (draftPersistTimer !== undefined) window.clearTimeout(draftPersistTimer)
    draftPersistTimer = window.setTimeout(() => {
      draftPersistTimer = undefined
      void persistDrafts()
    }, 300)
  }

  async function loadDrafts(): Promise<void> {
    const raw = await PersistenceManager.instance.getString(
      PersistenceKeys.chatDrafts
    )
    if (raw !== null && raw.length > 0) {
      try {
        const decoded = JSON.parse(raw) as Record<string, unknown>
        for (const [id, value] of Object.entries(decoded)) {
          // 会话已被删除时，对应草稿一并丢弃。
          if (ChatHistoryManager.instance.byId(id) === null) continue
          const draft = parseDraft(value)
          if (draft !== null) drafts.set(id, draft)
        }
      } catch {
        // 草稿损坏时忽略，不影响启动。
      }
    }
    if (conversationId.value !== null) loadDraft(conversationId.value)
  }

  function stashDraft(): void {
    const id = conversationId.value
    if (id === null) return
    if (input.value.length === 0 && pendingAttachments.value.length === 0) {
      drafts.delete(id)
    } else {
      drafts.set(id, {
        input: input.value,
        attachments: [...pendingAttachments.value]
      })
    }
    schedulePersistDrafts()
  }

  function loadDraft(id: string): void {
    const draft = drafts.get(id)
    input.value = draft?.input ?? ''
    pendingAttachments.value = draft === undefined ? [] : [...draft.attachments]
  }

  async function restoreConversation(): Promise<void> {
    const manager = ChatHistoryManager.instance
    await manager.init()
    const conversation = manager.active
    conversationId.value = conversation.id
    messages.value = [...conversation.messages]
    await loadDrafts()
    scrollToBottom(true)
  }

  function cleanupActive(): void {
    generationToken.value++
    if (replyRequestId !== null) {
      void api.llmStop(replyRequestId).catch(() => undefined)
    }
    cleanupReply()
    stopGenerationTicker()
    generating.value = false
    awaitingFirstToken.value = false
    streamingAssistantId.value = null
  }

  /**
   * 新建会话：当前还是一条空会话时直接复用，不再堆出多条空记录；
   * 已有内容时优先复用历史里已有的空会话，否则才真正新建。
   * 未发送的输入会先暂存，切回该会话时恢复。
   */
  function newChat(): void {
    stashDraft()
    if (messages.value.length === 0) {
      loadDraft(conversationId.value ?? '')
      options.focusInput()
      return
    }

    const empty = ChatHistoryManager.instance.sorted.find(
      (item) => item.messages.length === 0 && item.id !== conversationId.value
    )
    cleanupActive()

    if (empty !== undefined) {
      ChatHistoryManager.instance.select(empty.id)
      conversationId.value = empty.id
      messages.value = [...empty.messages]
    } else {
      const conversation = ChatHistoryManager.instance.newConversation()
      conversationId.value = conversation.id
      messages.value = []
    }
    loadDraft(conversationId.value)
    options.focusInput()
  }

  function switchConversation(conversation: import('@shared/chat').ChatConversation): void {
    if (conversation.id === conversationId.value) return
    stashDraft()
    cleanupActive()
    ChatHistoryManager.instance.select(conversation.id)
    conversationId.value = conversation.id
    messages.value = [...conversation.messages]
    loadDraft(conversation.id)
    scrollToBottom(true)
  }

  function deleteConversation(
    conversation: import('@shared/chat').ChatConversation
  ): void {
    ChatHistoryManager.instance.delete(conversation.id)
    drafts.delete(conversation.id)
    schedulePersistDrafts()
    if (conversationId.value === conversation.id) {
      const active = ChatHistoryManager.instance.active
      cleanupActive()
      conversationId.value = active.id
      messages.value = [...active.messages]
      loadDraft(active.id)
    }
  }

  async function exportCurrent(): Promise<void> {
    const conversation = currentConversation.value
    try {
      const savedPath = await api.exportConversation(conversation)
      ToastManager.instance.show(
        `${AppStrings.exportConversationSuccess} · ${savedPath}`
      )
    } catch (error) {
      ToastManager.instance.show(
        `${AppStrings.exportConversationFailed}：${String(error)}`
      )
    }
  }

  function clearCurrent(): void {
    if (messages.value.length === 0) return
    generationToken.value++
    cleanupReply()
    stopGenerationTicker()
    messages.value = []
    generating.value = false
    awaitingFirstToken.value = false
    streamingAssistantId.value = null
    persistConversation()
  }

  // ---- 工作区 ----

  function showInWorkspace(id: number): void {
    options.workspace.open(id)
    if (options.isWideWorkspace() && !options.isWorkspaceOpen()) {
      options.setWorkspaceOpen(true)
    }
  }

  function toggleWorkspace(): void {
    if (options.isWideWorkspace()) {
      options.setWorkspaceOpen(!options.isWorkspaceOpen())
      return
    }
    options.openWorkspacePanel()
  }

  function openWorkspace(): void {
    if (options.isWideWorkspace()) {
      if (!options.isWorkspaceOpen()) options.setWorkspaceOpen(true)
      return
    }
    options.openWorkspacePanel()
  }

  // ---- 附件 ----

  async function pickAttachments(): Promise<void> {
    const files = await api.pickAttachments()
    if (files.length === 0) return
    pendingAttachments.value = [...pendingAttachments.value, ...files]
  }

  function removeAttachment(attachment: ChatAttachment): void {
    pendingAttachments.value = pendingAttachments.value.filter(
      (item) => item !== attachment
    )
  }

  // ---- 生命周期 ----

  onMounted(() => {
    void restoreConversation()
  })

  // 消息列表在空状态与列表之间切换时元素会被重建，监听需要跟着迁移。
  watch(scrollContainer, (element, previous) => {
    previous?.removeEventListener('scroll', handleScroll)
    element?.addEventListener('scroll', handleScroll, { passive: true })
  })

  // 输入内容实时写入草稿缓存：即使不切换会话、直接关闭应用，重启后也能恢复。
  watch([input, pendingAttachments], () => {
    const id = conversationId.value
    if (id === null) return
    if (input.value.length === 0 && pendingAttachments.value.length === 0) {
      drafts.delete(id)
    } else {
      drafts.set(id, {
        input: input.value,
        attachments: [...pendingAttachments.value]
      })
    }
    schedulePersistDrafts()
  })

  onBeforeUnmount(() => {
    scrollContainer.value?.removeEventListener('scroll', handleScroll)
    if (replyRequestId !== null) {
      void api.llmStop(replyRequestId).catch(() => undefined)
    }
    cleanupReply()
    stopGenerationTicker()
    if (draftPersistTimer !== undefined) {
      window.clearTimeout(draftPersistTimer)
      draftPersistTimer = undefined
      void persistDrafts()
    }
  })

  return {
    conversationId,
    messages,
    pendingAttachments,
    generating,
    awaitingFirstToken,
    pinnedToBottom,
    sidebarCollapsed,
    input,
    inputFocused,
    elapsedMs,
    scrollContainer,
    currentConversation,
    totalContextTokens,
    composerStats,
    canSend,
    setInput,
    send,
    retryLast,
    stop,
    newChat,
    switchConversation,
    deleteConversation,
    exportCurrent,
    clearCurrent,
    createTaskFromChat,
    showInWorkspace,
    toggleWorkspace,
    openWorkspace,
    pickAttachments,
    removeAttachment,
    scrollToBottom,
    persistConversation,
    toLlmConversation
  }
}

export type ChatController = ReturnType<typeof useChat>
