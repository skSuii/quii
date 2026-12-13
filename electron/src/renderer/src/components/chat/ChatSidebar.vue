<script setup lang="ts">
import { computed, ref } from 'vue'
import type { ChatConversation } from '@shared/chat'
import { conversationUpdatedLabel } from '@shared/chat'
import { AppStrings } from '../../constants/appConstants'
import { api } from '../../api/client'
import { ChatHistoryManager } from '../../managers/chatHistory'
import { ToastManager } from '../../managers/toast'
import AppIcon from '../icons/AppIcon.vue'
import Hairline from '../ui/Hairline.vue'
import PromptDialog from '../ui/PromptDialog.vue'
import ConfirmDialog from '../ui/ConfirmDialog.vue'

const props = withDefaults(
  defineProps<{
    activeId: string | null
    collapsed?: boolean
    inDrawer?: boolean
  }>(),
  { collapsed: false, inDrawer: false }
)

const emit = defineEmits<{
  select: [conversation: ChatConversation]
  new: []
  delete: [conversation: ChatConversation]
  'open-palette': []
  'toggle-collapsed': []
}>()

const history = ChatHistoryManager.instance
const search = ref('')

const isCollapsed = computed(() => props.collapsed && !props.inDrawer)

const conversations = computed(() => {
  const query = search.value.trim().toLowerCase()
  return history.sorted.filter((item) => {
    if (query.length === 0) return true
    return (
      item.title.toLowerCase().includes(query) ||
      item.messages.some((message) =>
        message.content.toLowerCase().includes(query)
      )
    )
  })
})

const pinnedConversations = computed(() =>
  conversations.value.filter((item) => item.pinned)
)
const recentConversations = computed(() =>
  conversations.value.filter((item) => !item.pinned)
)

interface ConversationGroup {
  id: string
  label: string
  items: ChatConversation[]
}

/** 历史记录按日期分组：置顶单独一组，其余按最后更新时间归入今天 / 昨天 / 更早。 */
const conversationGroups = computed<ConversationGroup[]>(() => {
  const now = new Date()
  const startOfToday = new Date(
    now.getFullYear(),
    now.getMonth(),
    now.getDate()
  ).getTime()
  const startOfYesterday = startOfToday - 24 * 60 * 60 * 1000

  const groups: ConversationGroup[] = [
    { id: 'pinned', label: '置顶', items: pinnedConversations.value },
    { id: 'today', label: '今天', items: [] },
    { id: 'yesterday', label: '昨天', items: [] },
    { id: 'earlier', label: '更早', items: [] }
  ]

  for (const conversation of recentConversations.value) {
    const stamp = Date.parse(conversation.updatedAt)
    if (!Number.isNaN(stamp) && stamp >= startOfToday) {
      groups[1].items.push(conversation)
    } else if (!Number.isNaN(stamp) && stamp >= startOfYesterday) {
      groups[2].items.push(conversation)
    } else {
      groups[3].items.push(conversation)
    }
  }

  return groups.filter((group) => group.items.length > 0)
})

type MenuAction = 'pin' | 'rename' | 'export' | 'delete'

interface MenuState {
  conversation: ChatConversation
  x: number
  y: number
}

const menu = ref<MenuState | null>(null)
const renameTarget = ref<ChatConversation | null>(null)
const deleteTarget = ref<ChatConversation | null>(null)

function openMenu(event: MouseEvent, conversation: ChatConversation): void {
  const rect = (event.currentTarget as HTMLElement).getBoundingClientRect()
  menu.value = {
    conversation,
    x: Math.min(rect.left, window.innerWidth - 190),
    y: Math.min(rect.bottom + 4, window.innerHeight - 190)
  }
}

function runMenu(action: MenuAction): void {
  const target = menu.value?.conversation
  menu.value = null
  if (target === undefined || target === null) return
  switch (action) {
    case 'pin':
      history.togglePin(target.id)
      break
    case 'rename':
      renameTarget.value = target
      break
    case 'export':
      void exportConversation(target)
      break
    case 'delete':
      deleteTarget.value = target
      break
  }
}

async function exportConversation(conversation: ChatConversation): Promise<void> {
  try {
    const savedPath = await api.exportConversation(conversation)
    ToastManager.instance.show(
      `${AppStrings.exportConversationSuccess} · ${savedPath}`
    )
  } catch (error) {
    ToastManager.instance.show(`${AppStrings.exportConversationFailed}：${String(error)}`)
  }
}

function rename(title: string | null): void {
  const target = renameTarget.value
  renameTarget.value = null
  if (target === null || title === null) return
  history.rename(target.id, title)
}

function confirmDelete(confirmed: boolean): void {
  const target = deleteTarget.value
  deleteTarget.value = null
  if (target === null || !confirmed) return
  emit('delete', target)
}
</script>

<template>
  <aside class="sidebar" :class="{ collapsed: isCollapsed, drawer: inDrawer }">
    <div v-if="!isCollapsed" class="expanded">
      <!-- 主操作：新建会话 + 收起侧边栏 -->
      <div class="primary-row">
        <button
          type="button"
          class="new-chat"
          :title="AppStrings.newChat"
          @click="emit('new')"
        >
          <AppIcon name="add" :size="14" color="var(--text)" />
          <span class="new-chat-label">{{ AppStrings.newChat }}</span>
          <span class="new-chat-key">Ctrl N</span>
        </button>
        <button
          type="button"
          class="collapse-button"
          :title="AppStrings.sidebarCollapse"
          @click="emit('toggle-collapsed')"
        >
          <AppIcon name="right" :size="14" :quarter-turns="2" />
        </button>
      </div>

      <!-- 搜索 -->
      <div class="search-row">
        <div class="search-field">
          <AppIcon name="search" :size="12" color="var(--text)" />
          <input v-model="search" :placeholder="AppStrings.searchChats" />
          <button
            type="button"
            class="palette-trigger"
            :title="AppStrings.commandTooltip"
            @click="emit('open-palette')"
          >
            <AppIcon name="command" :size="11" />
          </button>
        </div>
      </div>

      <!-- 会话列表 -->
      <div class="list">
        <p v-if="conversations.length === 0" class="list-empty">
          {{ search.trim().length === 0 ? AppStrings.chatHistoryEmpty : AppStrings.noChatMatches }}
        </p>

        <template v-for="group in conversationGroups" :key="group.id">
          <div class="list-header">
            <span class="list-title">{{ group.label }}</span>
            <span class="list-count">{{ group.items.length }}</span>
          </div>
          <div
            v-for="conversation in group.items"
            :key="conversation.id"
            class="conversation"
            :class="{ selected: conversation.id === activeId }"
            @click="emit('select', conversation)"
          >
            <div class="conversation-body">
              <div class="conversation-title-row">
                <AppIcon
                  v-if="conversation.pinned"
                  name="pin"
                  :size="10"
                  color="var(--text)"
                />
                <span class="conversation-title">{{ conversation.title }}</span>
              </div>
              <span class="conversation-meta">
                {{ conversationUpdatedLabel(conversation) }} ·
                {{ conversation.messages.length }} 条
              </span>
            </div>
            <button
              type="button"
              class="more-button"
              :title="AppStrings.moreActions"
              @click.stop="openMenu($event, conversation)"
            >
              <AppIcon name="more" :size="14" />
            </button>
          </div>
        </template>
      </div>

      <Hairline />
    </div>

    <!-- 会话操作菜单（fixed 定位，避免被列表滚动区裁掉）。 -->
    <Teleport to="body">
      <div v-if="menu" class="menu-backdrop" @click="menu = null">
        <div
          class="menu"
          :style="{ left: `${menu.x}px`, top: `${menu.y}px` }"
          @click.stop
        >
          <button type="button" class="menu-item" @click="runMenu('pin')">
            <AppIcon name="pin" :size="14" />
            {{ menu.conversation.pinned ? AppStrings.unpinConversation : AppStrings.pinConversation }}
          </button>
          <button type="button" class="menu-item" @click="runMenu('rename')">
            <AppIcon name="edit-one" :size="14" />
            {{ AppStrings.renameAction }}
          </button>
          <button type="button" class="menu-item" @click="runMenu('export')">
            <AppIcon name="download" :size="14" />
            {{ AppStrings.exportConversation }}
          </button>
          <div class="menu-divider" />
          <button type="button" class="menu-item destructive" @click="runMenu('delete')">
            <AppIcon name="delete" :size="14" />
            {{ AppStrings.deleteAction }}
          </button>
        </div>
      </div>
    </Teleport>

    <PromptDialog
      v-if="renameTarget"
      :title="AppStrings.renameConversation"
      :initial-value="renameTarget.title"
      hint="输入新的会话名称"
      @close="rename"
    />
    <ConfirmDialog
      v-if="deleteTarget"
      :title="AppStrings.deleteConversationTitle"
      :body="AppStrings.deleteConversationBody"
      :confirm-label="AppStrings.deleteAction"
      destructive
      @close="confirmDelete"
    />
  </aside>
</template>

<style scoped>
.sidebar {
  width: 272px;
  flex: none;
  display: flex;
  flex-direction: column;
  background: var(--sidebar);
  min-height: 0;
  transition: width var(--motion-normal) var(--ease-standard);
}

.sidebar.collapsed {
  width: 0;
  overflow: hidden;
}

.sidebar.drawer {
  width: 100%;
}

.expanded {
  display: flex;
  flex-direction: column;
  min-height: 0;
  height: 100%;
}

.primary-row {
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 12px 10px 8px;
  flex: none;
}

.new-chat {
  display: flex;
  align-items: center;
  gap: 8px;
  flex: 1;
  min-width: 0;
  height: 30px;
  padding: 0 9px;
  border-radius: var(--radius-control);
  background: var(--fill);
  transition: background var(--motion-fast) var(--ease-standard);
}

.new-chat:hover {
  background: var(--fill-strong);
}

.new-chat-label {
  flex: 1;
  text-align: left;
  font-size: 15.5px;
  font-weight: 500;
}

.new-chat-key {
  font-family: var(--font-mono);
  font-size: 13px;
  color: var(--text-tertiary);
}

.search-row {
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 0 10px 8px;
  flex: none;
}

.search-field {
  flex: 1;
  min-width: 0;
  display: flex;
  align-items: center;
  gap: 6px;
  height: 30px;
  padding: 0 6px 0 9px;
  border-radius: var(--radius-control);
  background: var(--fill);
  transition:
    background var(--motion-fast) var(--ease-standard),
    box-shadow var(--motion-fast) var(--ease-standard);
}

.search-field:focus-within {
  background: var(--fill-strong);
}

.collapse-button {
  width: 30px;
  height: 30px;
  flex: none;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: var(--radius-control);
  background: var(--fill);
  color: var(--text-secondary);
  transition:
    background var(--motion-fast) var(--ease-standard),
    color var(--motion-fast) var(--ease-standard);
}

.collapse-button:hover {
  background: var(--fill-strong);
  color: var(--text);
}

.search-field input {
  flex: 1;
  min-width: 0;
  font-size: 15px;
}

.search-field input::placeholder {
  color: color-mix(in srgb, var(--text-secondary) 62%, transparent);
}

.palette-trigger {
  width: 20px;
  height: 20px;
  border-radius: 4px;
  display: flex;
  align-items: center;
  justify-content: center;
  color: var(--text-tertiary);
  flex: none;
}

.palette-trigger:hover {
  background: var(--fill);
  color: var(--text-secondary);
}

.list {
  flex: 1;
  min-height: 0;
  overflow-y: auto;
  padding: 0 8px 8px;
}

.list-header {
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 12px 8px 5px;
}

.list-title {
  flex: 1;
  font-family: var(--font-mono);
  font-size: 13px;
  font-weight: 600;
  letter-spacing: 0.8px;
  text-transform: uppercase;
  color: var(--text-tertiary);
}

.list-count {
  font-family: var(--font-mono);
  font-size: 13px;
  color: var(--text-tertiary);
}

.list-empty {
  padding: 18px 12px;
  text-align: center;
  font-size: 15px;
  color: var(--text-secondary);
}

.conversation {
  position: relative;
  display: flex;
  align-items: center;
  gap: 2px;
  padding: 7px 4px 7px 11px;
  margin: 3px 0;
  border-radius: var(--radius-control);
  background: transparent;
  cursor: pointer;
  transition: background var(--motion-fast) var(--ease-standard);
}

.conversation:hover {
  background: color-mix(in srgb, var(--text) 5%, transparent);
}

.conversation.selected {
  background: var(--accent-soft);
}

.conversation-body {
  flex: 1;
  min-width: 0;
}

.conversation-title-row {
  display: flex;
  align-items: center;
  gap: 4px;
}

.conversation-title {
  flex: 1;
  min-width: 0;
  font-size: 15.5px;
  font-weight: 500;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.conversation.selected .conversation-title {
  font-weight: 600;
}

.conversation-meta {
  display: block;
  margin-top: 1px;
  font-size: 13px;
  color: var(--text-tertiary);
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.more-button {
  width: 22px;
  height: 22px;
  border-radius: 5px;
  display: flex;
  align-items: center;
  justify-content: center;
  color: var(--text-secondary);
  opacity: 0;
  transition: opacity var(--motion-fast) var(--ease-standard);
}

.conversation:hover .more-button,
.conversation.selected .more-button {
  opacity: 1;
}

.more-button:hover {
  background: color-mix(in srgb, var(--text) 7%, transparent);
}

.menu-backdrop {
  position: fixed;
  inset: 0;
  z-index: 1500;
}

.menu {
  position: fixed;
  width: 180px;
  padding: 4px;
  border-radius: var(--radius-panel);
  background: var(--elevated);
  box-shadow: var(--shadow-popover);
  animation: fade-in var(--motion-fast) var(--ease-standard);
}

.menu-item {
  display: flex;
  align-items: center;
  gap: 9px;
  width: 100%;
  height: 30px;
  padding: 0 9px;
  border-radius: 6px;
  font-size: 15px;
  color: var(--text);
  text-align: left;
}

.menu-item:hover {
  background: var(--fill);
}

.menu-item.destructive {
  color: var(--error);
}

.menu-divider {
  height: 1px;
  margin: 4px 6px;
  background: var(--hairline);
}
</style>
