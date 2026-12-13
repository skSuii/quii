<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRouter } from 'vue-router'
import type { ChatAttachment, ChatConversation } from '@shared/chat'
import { conversationUpdatedLabel } from '@shared/chat'
import type { LlmReasoningEffort } from '@shared/llm'
import { AppRoutes } from '@shared/routes'
import { AppStrings } from '../constants/appConstants'
import { ChatHistoryManager } from '../managers/chatHistory'
import { LlmConfigManager } from '../managers/llmConfig'
import { ThemeManager } from '../managers/theme'
import { createWorkspaceController, useChat } from '../composables/useChat'
import { compactTokens } from '../utils/format'
import type { CommandPaletteEntry } from '../types/commandPalette'
import AppIcon from '../components/icons/AppIcon.vue'
import AppSpinner from '../components/ui/AppSpinner.vue'
import AppDialog from '../components/ui/AppDialog.vue'
import AnimatedEnter from '../components/ui/AnimatedEnter.vue'
import ConfirmDialog from '../components/ui/ConfirmDialog.vue'
import Hairline from '../components/ui/Hairline.vue'
import PromptDialog from '../components/ui/PromptDialog.vue'
import SoftIconButton from '../components/ui/SoftIconButton.vue'
import ChatComposer from '../components/chat/ChatComposer.vue'
import ChatMessageItem from '../components/chat/ChatMessageItem.vue'
import ChatSidebar from '../components/chat/ChatSidebar.vue'
import ChatWorkspacePanel from '../components/chat/ChatWorkspacePanel.vue'
import AttachmentPickerDialog from '../components/chat/AttachmentPickerDialog.vue'
import CommandPalette from '../components/shell/CommandPalette.vue'
import CreateTaskDialog from '../components/work/CreateTaskDialog.vue'

const router = useRouter()
const theme = ThemeManager.instance

// ---- 窗口宽度：决定内容宽度与工作区形态 ----

const windowWidth = ref(window.innerWidth)
const windowHeight = ref(window.innerHeight)
function onResize(): void {
  windowWidth.value = window.innerWidth
  windowHeight.value = window.innerHeight
}

const workspaceDialogHeight = computed(() =>
  Math.min(680, Math.max(320, windowHeight.value - 96))
)

const contentMaxWidth = computed(() =>
  windowWidth.value >= 1500 ? 880 : windowWidth.value >= 1100 ? 820 : 760
)
const isWideWorkspace = computed(() => windowWidth.value >= 1240)

// ---- 问候语：按时段与节日变化 ----

const now = ref(new Date())
let clockTimer: number | undefined

const greeting = computed(() => {
  const date = now.value
  const month = date.getMonth() + 1
  const day = date.getDate()
  if (month === 1 && day === 1) return '新年快乐，想做点什么？'
  if (month === 10 && day === 1) return '国庆快乐，想做点什么？'
  const hour = date.getHours()
  if (hour >= 5 && hour < 11) return '早上好，今天想做点什么？'
  if (hour >= 11 && hour < 13) return '中午好，想做点什么？'
  if (hour >= 13 && hour < 18) return '下午好，想做点什么？'
  return '晚上好，想做点什么？'
})

// ---- 弹层状态 ----

const createTaskOpen = ref(false)
let createTaskResolver: ((id: number | null) => void) | null = null

function showCreateTaskDialog(): Promise<number | null> {
  createTaskOpen.value = true
  return new Promise((resolve) => {
    createTaskResolver = resolve
  })
}

function onCreateTaskClose(id: number | null): void {
  createTaskOpen.value = false
  createTaskResolver?.(id)
  createTaskResolver = null
}

const attachmentOpen = ref(false)
const paletteOpen = ref(false)
const workspaceOpen = ref(false)
const workspaceDialogOpen = ref(false)
const renameOpen = ref(false)
const deleteOpen = ref(false)
const clearOpen = ref(false)
const deleteTarget = ref<ChatConversation | null>(null)

const workspace = createWorkspaceController()
const composer = ref<InstanceType<typeof ChatComposer> | null>(null)

// ---- 对话状态 ----

const chat = useChat({
  showCreateTaskDialog,
  workspace,
  isWideWorkspace: () => isWideWorkspace.value,
  openWorkspacePanel: () => {
    workspaceDialogOpen.value = true
  },
  closeWorkspacePanel: () => {
    workspaceDialogOpen.value = false
  },
  isWorkspaceOpen: () => workspaceOpen.value,
  setWorkspaceOpen: (open) => {
    workspaceOpen.value = open
  },
  focusInput: () => composer.value?.focus()
})

const {
  conversationId,
  messages,
  pendingAttachments,
  generating,
  awaitingFirstToken,
  pinnedToBottom,
  sidebarCollapsed,
  input,
  scrollContainer,
  currentConversation,
  totalContextTokens,
  composerStats,
  canSend
} = chat

// ---- 空态 → 对话：输入框从居中位置平滑落到下方 ----
let flipTimer: number | undefined

watch(
  () => messages.value.length,
  async (length, previous) => {
    if (previous !== 0 || length === 0) return
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return
    const element = composer.value?.$el as HTMLElement | undefined
    if (element === undefined) return
    const before = element.getBoundingClientRect().top
    await nextTick()
    const after = element.getBoundingClientRect().top
    const delta = before - after
    if (!Number.isFinite(delta) || Math.abs(delta) < 1) return
    // FLIP：先瞬移到旧位置，再过渡回真实位置。
    element.style.transition = 'none'
    element.style.transform = `translateY(${delta}px)`
    void element.offsetHeight
    element.style.transition = 'transform 360ms cubic-bezier(0.16, 1, 0.3, 1)'
    element.style.transform = ''
    if (flipTimer !== undefined) window.clearTimeout(flipTimer)
    flipTimer = window.setTimeout(() => {
      flipTimer = undefined
      element.style.transition = ''
      element.style.transform = ''
    }, 420)
  }
)

function onAttachmentsPicked(attachments: ChatAttachment[] | null): void {
  attachmentOpen.value = false
  if (attachments === null) return
  pendingAttachments.value = [...pendingAttachments.value, ...attachments]
}

function openSettings(): void {
  void router.push(AppRoutes.settings)
}

function onOpenRoute(route: string): void {
  void router.push(route)
}

async function setReasoningEffort(effort: LlmReasoningEffort): Promise<void> {
  const config = LlmConfigManager.instance.current.value
  await LlmConfigManager.instance.save(config.copyWith({ reasoningEffort: effort }))
}

// ---- 会话操作弹窗 ----

function onRenameClose(title: string | null): void {
  renameOpen.value = false
  if (title === null) return
  ChatHistoryManager.instance.rename(currentConversation.value.id, title)
}

function openDelete(): void {
  deleteTarget.value = currentConversation.value
  deleteOpen.value = true
}

function onDeleteClose(confirmed: boolean): void {
  deleteOpen.value = false
  const target = deleteTarget.value
  deleteTarget.value = null
  if (target === null || !confirmed) return
  chat.deleteConversation(target)
}

function onClearClose(confirmed: boolean): void {
  clearOpen.value = false
  if (!confirmed) return
  chat.clearCurrent()
}

// ---- 命令面板 ----

const paletteEntries = computed<CommandPaletteEntry[]>(() => {
  const conversation = currentConversation.value
  const recent = ChatHistoryManager.instance.sorted
    .filter((item) => item.messages.length > 0 && item.id !== conversation.id)
    .slice(0, 5)
  return [
    {
      icon: 'add',
      title: AppStrings.newChat,
      hint: 'Ctrl N',
      group: AppStrings.quickActions,
      onSelected: () => chat.newChat()
    },
    {
      icon: 'right',
      title: sidebarCollapsed.value
        ? AppStrings.sidebarExpand
        : AppStrings.sidebarCollapse,
      hint: 'Ctrl B',
      group: AppStrings.quickActions,
      onSelected: () => {
        sidebarCollapsed.value = !sidebarCollapsed.value
      }
    },
    {
      icon: 'lightning',
      title: AppStrings.newTask,
      subtitle: AppStrings.createTaskBody,
      group: AppStrings.quickActions,
      onSelected: () => void chat.createTaskFromChat()
    },
    {
      icon: conversation.pinned ? 'star' : 'pin',
      title: conversation.pinned
        ? AppStrings.unpinConversation
        : AppStrings.pinConversation,
      subtitle: conversation.title,
      group: AppStrings.quickActions,
      onSelected: () => ChatHistoryManager.instance.togglePin(conversation.id)
    },
    {
      icon: 'edit-one',
      title: AppStrings.renameAction,
      subtitle: conversation.title,
      group: AppStrings.quickActions,
      onSelected: () => {
        renameOpen.value = true
      }
    },
    {
      icon: 'download',
      title: AppStrings.exportConversation,
      group: AppStrings.quickActions,
      onSelected: () => void chat.exportCurrent()
    },
    {
      icon: 'refresh',
      title: AppStrings.clearConversation,
      subtitle: conversation.title,
      group: AppStrings.quickActions,
      onSelected: () => {
        clearOpen.value = true
      }
    },
    {
      icon: 'delete',
      title: AppStrings.deleteAction,
      subtitle: conversation.title,
      group: AppStrings.quickActions,
      onSelected: openDelete
    },
    {
      icon: 'workbench',
      title: AppStrings.workspaceOpen,
      hint: 'Ctrl ⇧ W',
      group: AppStrings.workspaceSection,
      onSelected: () => chat.openWorkspace()
    },
    {
      icon: 'setting',
      title: AppStrings.settings,
      hint: 'Ctrl ,',
      group: AppStrings.quickActions,
      onSelected: openSettings
    },
    {
      icon: 'theme',
      title: AppStrings.toggleTheme,
      group: AppStrings.quickActions,
      onSelected: () => theme.toggle()
    },
    ...recent.map<CommandPaletteEntry>((item) => ({
      icon: item.pinned ? 'pin' : 'message',
      title: item.title,
      subtitle: `${conversationUpdatedLabel(item)} · ${item.messages.length} 条消息`,
      group: AppStrings.recentChats,
      keywords: item.messages.slice(0, 3).map((message) => message.content),
      onSelected: () => chat.switchConversation(item)
    }))
  ]
})

// ---- 键盘快捷键 ----

function onKeydown(event: KeyboardEvent): void {
  if (!(event.ctrlKey || event.metaKey) || event.repeat) return
  // 弹层打开时交给弹层自己处理按键，避免误触发全局快捷键。
  if (
    paletteOpen.value ||
    createTaskOpen.value ||
    attachmentOpen.value ||
    renameOpen.value ||
    deleteOpen.value ||
    clearOpen.value ||
    workspaceDialogOpen.value
  ) {
    return
  }
  const key = event.key.toLowerCase()
  if (key === 'k') {
    event.preventDefault()
    paletteOpen.value = true
  } else if (key === 'n') {
    event.preventDefault()
    if (event.shiftKey) {
      void chat.createTaskFromChat()
    } else {
      chat.newChat()
    }
  } else if (key === ',') {
    event.preventDefault()
    openSettings()
  } else if (key === 'w' && event.shiftKey) {
    event.preventDefault()
    chat.toggleWorkspace()
  } else if (key === 'b') {
    event.preventDefault()
    sidebarCollapsed.value = !sidebarCollapsed.value
  }
}

onMounted(() => {
  window.addEventListener('resize', onResize)
  window.addEventListener('keydown', onKeydown)
  clockTimer = window.setInterval(() => {
    now.value = new Date()
  }, 60_000)
})

onBeforeUnmount(() => {
  window.removeEventListener('resize', onResize)
  window.removeEventListener('keydown', onKeydown)
  if (clockTimer !== undefined) window.clearInterval(clockTimer)
  if (flipTimer !== undefined) window.clearTimeout(flipTimer)
})
</script>

<template>
  <div class="home">
    <ChatSidebar
      :active-id="conversationId"
      :collapsed="sidebarCollapsed"
      @select="chat.switchConversation"
      @new="chat.newChat"
      @delete="chat.deleteConversation"
      @open-palette="paletteOpen = true"
      @toggle-collapsed="sidebarCollapsed = !sidebarCollapsed"
    />

    <div class="main">
      <div class="chat-area">
        <!-- 会话标题栏：IDE 风格的页签条，标题与统计居左，操作居右。 -->
        <header class="chat-header">
          <div class="tab-strip">
            <div class="tab">
              <span class="tab-dot" />
              <AppIcon
                v-if="currentConversation.pinned"
                name="pin"
                :size="10"
                color="var(--text)"
              />
              <span class="tab-title">{{ currentConversation.title }}</span>
              <span class="tab-meta">
                {{ currentConversation.messages.length }} 条 ·
                {{ compactTokens(totalContextTokens) }}
              </span>
            </div>
            <button
              type="button"
              class="tab-add"
              :title="AppStrings.newChat"
              @click="chat.newChat()"
            >
              <AppIcon name="add" :size="13" />
            </button>
          </div>
          <div class="header-actions">
            <SoftIconButton
              icon="right"
              :tooltip="
                sidebarCollapsed ? AppStrings.sidebarExpand : AppStrings.sidebarCollapse
              "
              :quarter-turns="sidebarCollapsed ? 0 : 2"
              :size="28"
              :icon-size="14"
              @click="sidebarCollapsed = !sidebarCollapsed"
            />
            <SoftIconButton
              icon="add"
              :tooltip="AppStrings.newChat"
              :size="28"
              :icon-size="14"
              @click="chat.newChat()"
            />
            <SoftIconButton
              icon="command"
              :tooltip="AppStrings.commandTooltip"
              :size="28"
              :icon-size="14"
              @click="paletteOpen = true"
            />
            <SoftIconButton
              icon="setting"
              :tooltip="AppStrings.settings"
              :size="28"
              :icon-size="14"
              @click="openSettings"
            />
            <SoftIconButton
              icon="workbench"
              :tooltip="workspaceOpen ? AppStrings.workspaceClose : AppStrings.workspaceOpen"
              :selected="workspaceOpen"
              :size="28"
              :icon-size="14"
              @click="chat.toggleWorkspace()"
            />
          </div>
        </header>
        <Hairline />

        <div class="chat-body" :class="{ 'is-empty': messages.length === 0 }">
          <!-- 空会话：只保留一句按时段变化的问候。 -->
          <div v-if="messages.length === 0" class="empty-scroll">
            <div
              class="empty-inner"
              :style="{ maxWidth: `${contentMaxWidth}px` }"
            >
              <h2 class="empty-title">{{ greeting }}</h2>
            </div>
          </div>

          <div v-else class="messages-region">
            <div ref="scrollContainer" class="message-scroll">
              <div class="message-column" :style="{ maxWidth: `${contentMaxWidth}px` }">
                <AnimatedEnter v-for="message in messages" :key="message.id">
                  <ChatMessageItem
                    :message="message"
                    @retry="chat.retryLast()"
                    @open-workspace="chat.openWorkspace()"
                    @open-route="onOpenRoute"
                  />
                </AnimatedEnter>
                <AnimatedEnter v-if="generating && awaitingFirstToken">
                  <div class="typing">
                    <AppSpinner :size="12" />
                    <span>{{ AppStrings.thinkingNow }}</span>
                  </div>
                </AnimatedEnter>
              </div>
            </div>

            <transition name="fade">
              <button
                v-if="!pinnedToBottom"
                type="button"
                class="scroll-bottom"
                :title="AppStrings.scrollToBottom"
                @click="chat.scrollToBottom(true)"
              >
                <AppIcon name="down" :size="15" />
              </button>
            </transition>
          </div>

          <ChatComposer
            ref="composer"
            :model-value="input"
            :attachments="pendingAttachments"
            :generating="generating"
            :can-send="canSend"
            :stats="composerStats"
            :model-name="LlmConfigManager.instance.current.value.displayName"
            :model-configured="LlmConfigManager.instance.current.value.isConfigured"
            :reasoning-effort="LlmConfigManager.instance.current.value.reasoningEffort"
            :reasoning-enabled="!generating"
            :content-max-width="contentMaxWidth"
            @update:model-value="chat.setInput"
            @send="chat.send()"
            @stop="chat.stop()"
            @attach="attachmentOpen = true"
            @remove-attachment="chat.removeAttachment"
            @reasoning-effort-change="setReasoningEffort"
            @open-settings="openSettings"
          />
        </div>
      </div>

      <template v-if="workspaceOpen && isWideWorkspace">
        <div class="workspace-side">
          <ChatWorkspacePanel
            :controller="workspace"
            show-close
            @close="workspaceOpen = false"
          />
        </div>
      </template>
    </div>

    <!-- 窄屏工作区弹窗 -->
    <AppDialog
      v-if="workspaceDialogOpen"
      :width="480"
      max-height="680px"
      flush
      @close="workspaceDialogOpen = false"
    >
      <div
        class="workspace-dialog-body"
        :style="{ height: `${workspaceDialogHeight}px` }"
      >
        <ChatWorkspacePanel
          :controller="workspace"
          in-dialog
          show-close
          @close="workspaceDialogOpen = false"
        />
      </div>
    </AppDialog>

    <CreateTaskDialog v-if="createTaskOpen" @close="onCreateTaskClose" />
    <AttachmentPickerDialog
      v-if="attachmentOpen"
      @close="onAttachmentsPicked"
    />
    <CommandPalette
      v-if="paletteOpen"
      :entries="paletteEntries"
      @close="paletteOpen = false"
    />
    <PromptDialog
      v-if="renameOpen"
      :title="AppStrings.renameConversation"
      :initial-value="currentConversation.title"
      hint="输入新的会话名称"
      @close="onRenameClose"
    />
    <ConfirmDialog
      v-if="deleteOpen"
      :title="AppStrings.deleteConversationTitle"
      :body="AppStrings.deleteConversationBody"
      :confirm-label="AppStrings.deleteAction"
      destructive
      @close="onDeleteClose"
    />
    <ConfirmDialog
      v-if="clearOpen"
      :title="AppStrings.clearConversation"
      body="清空后不可撤销，会话本身会保留。"
      confirm-label="确定"
      @close="onClearClose"
    />
  </div>
</template>

<style scoped>
.home {
  display: flex;
  height: 100%;
  min-height: 0;
}

.main {
  flex: 1;
  min-width: 0;
  display: flex;
}

.chat-area {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  background: var(--bg);
}

.chat-header {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 6px 12px 6px 14px;
  flex: none;
}

.tab-strip {
  flex: 1;
  min-width: 0;
  display: flex;
  align-items: center;
  gap: 3px;
}

.tab {
  display: flex;
  align-items: center;
  gap: 7px;
  min-width: 0;
  max-width: 460px;
  height: 28px;
  padding: 0 10px;
  border-radius: var(--radius-small);
  background: var(--surface);
}

.tab-dot {
  width: 6px;
  height: 6px;
  border-radius: 50%;
  background: var(--accent);
  flex: none;
}

.tab-title {
  min-width: 0;
  font-size: 15px;
  font-weight: 500;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.tab-meta {
  font-family: var(--font-mono);
  font-size: 12.5px;
  color: var(--text-tertiary);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.tab-add {
  width: 26px;
  height: 26px;
  border-radius: 6px;
  display: flex;
  align-items: center;
  justify-content: center;
  color: var(--text-tertiary);
  flex: none;
}

.tab-add:hover {
  background: var(--fill);
  color: var(--text-secondary);
}

.header-actions {
  display: flex;
  align-items: center;
  gap: 4px;
}

.chat-body {
  position: relative;
  flex: 1;
  min-height: 0;
  display: flex;
  flex-direction: column;
}

.empty-scroll {
  flex: none;
  padding: 24px 24px 12px;
}

.empty-inner {
  position: relative;
  margin: 0 auto;
  text-align: center;
}

.empty-title {
  position: relative;
  font-size: 36px;
  font-weight: 600;
  letter-spacing: -0.6px;
  line-height: 1.25;
  animation: fade-in-up 460ms var(--ease-decelerate) both;
}

/* 空态：问候语和输入框作为一组在可用区域内垂直居中。 */
.chat-body.is-empty {
  justify-content: safe center;
  overflow-y: auto;
}

.messages-region {
  position: relative;
  flex: 1;
  min-height: 0;
  display: flex;
  flex-direction: column;
}

.message-scroll {
  flex: 1;
  min-height: 0;
  overflow-y: auto;
}

.message-column {
  margin: 0 auto;
  padding: 22px 24px 16px;
}

.typing {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 12px 0;
  font-size: 15px;
  color: var(--text-secondary);
}

.scroll-bottom {
  position: absolute;
  right: 24px;
  bottom: 14px;
  width: 30px;
  height: 30px;
  border-radius: 50%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: var(--elevated);
  color: var(--text-secondary);
  box-shadow: var(--shadow-popover);
}

.scroll-bottom:hover {
  color: var(--text);
}

.fade-enter-active,
.fade-leave-active {
  transition: opacity var(--motion-fast) var(--ease-standard);
}

.fade-enter-from,
.fade-leave-to {
  opacity: 0;
}

.workspace-side {
  width: 390px;
  flex: none;
  min-height: 0;
}

.workspace-dialog-body {
  display: flex;
  flex-direction: column;
  min-height: 0;
}
</style>
