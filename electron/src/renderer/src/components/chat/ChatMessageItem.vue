<script setup lang="ts">
import type { ChatMessage } from '@shared/chat'
import { chatMessageTimeLabel } from '@shared/chat'
import { AppRoutes } from '@shared/routes'
import { AppStrings } from '../../constants/appConstants'
import AppIcon from '../icons/AppIcon.vue'
import AppIconTile from '../ui/AppIconTile.vue'
import AttachmentTile from './AttachmentTile.vue'
import ContextBadge from './ContextBadge.vue'
import MarkdownText from './MarkdownText.vue'
import ReasoningBlock from './ReasoningBlock.vue'
import ToolCallTile from './ToolCallTile.vue'

const props = defineProps<{
  message: ChatMessage
}>()

const emit = defineEmits<{ retry: []; 'open-workspace': []; 'open-route': [route: string] }>()

function openAction(): void {
  const route = props.message.actionRoute
  if (route === undefined) return
  if (route === AppRoutes.workspaceAction || route === AppRoutes.legacyWorkAction) {
    emit('open-workspace')
    return
  }
  emit('open-route', route)
}

async function copyReply(): Promise<void> {
  await navigator.clipboard.writeText(props.message.content)
}
</script>

<template>
  <!-- 用户消息：右对齐的浅色气泡，强调色只留给交互元素。 -->
  <div v-if="message.role === 'user'" class="user-message">
    <div class="user-bubble">{{ message.content }}</div>
    <AttachmentTile
      v-for="(attachment, index) in message.attachments"
      :key="`${attachment.path}-${index}`"
      :attachment="attachment"
      class="attachment"
    />
    <span class="time">{{ chatMessageTimeLabel(message) }}</span>
  </div>

  <!-- 助手消息：署名行 + 平铺正文，不套气泡。 -->
  <div v-else-if="message.role === 'assistant'" class="assistant-message">
    <div class="message-head">
      <span class="assistant-mark">
        <AppIcon name="quote" :size="10" color="var(--accent-contrast)" />
      </span>
      <span class="assistant-name">Quote</span>
      <span class="head-sep" />
      <span class="time">{{ chatMessageTimeLabel(message) }}</span>
    </div>

    <ReasoningBlock
      v-if="message.reasoning.trim().length > 0"
      :text="message.reasoning"
    />
    <MarkdownText v-if="message.content.trim().length > 0" :text="message.content" />
    <template v-if="message.toolRecords.length > 0">
      <div class="tool-spacer" />
      <ToolCallTile
        v-for="(record, index) in message.toolRecords"
        :key="index"
        :record="record"
      />
    </template>
    <div v-if="message.stats && message.stats.contextTokens > 0" class="badge-row">
      <ContextBadge :tokens="message.stats.contextTokens" />
    </div>
    <div v-if="message.content.trim().length > 0" class="assistant-footer">
      <button type="button" class="message-action" @click="copyReply">
        <AppIcon name="copy" :size="11" />
        {{ AppStrings.copyReply }}
      </button>
      <button
        v-if="message.failed"
        type="button"
        class="message-action"
        @click="emit('retry')"
      >
        <AppIcon name="refresh" :size="11" />
        {{ AppStrings.retryReply }}
      </button>
    </div>
    <AttachmentTile
      v-for="(attachment, index) in message.attachments"
      :key="`${attachment.path}-${index}`"
      :attachment="attachment"
      class="attachment"
    />
  </div>

  <!-- 系统消息：任务创建结果等业务反馈，用带图标的窄卡片承载。 -->
  <div v-else class="system-message">
    <div class="system-card">
      <AppIconTile
        icon="check"
        :size="28"
        :color="'var(--text)'"
      />
      <div class="system-body">
        <p class="system-content">{{ message.content }}</p>
        <p v-if="message.cardDetail" class="system-detail">{{ message.cardDetail }}</p>
        <button
          v-if="message.actionRoute"
          type="button"
          class="system-action"
          @click="openAction"
        >
          <AppIcon name="right" :size="13" />
          {{ message.actionLabel ?? AppStrings.goToWorkbench }}
        </button>
      </div>
    </div>
  </div>
</template>

<style scoped>
.user-message {
  display: flex;
  flex-direction: column;
  align-items: flex-end;
  gap: 5px;
  padding: 10px 0;
}

.user-bubble {
  max-width: 540px;
  padding: 9px 13px;
  border-radius: 16px 16px 6px 16px;
  background: var(--fill);
  color: var(--text);
  font-size: 16px;
  line-height: 1.55;
  white-space: pre-wrap;
  word-break: break-word;
  user-select: text;
}

.time {
  font-family: var(--font-mono);
  font-size: 12.5px;
  color: var(--text-tertiary);
}

.assistant-message {
  padding: 12px 0 8px;
}

.message-head {
  display: flex;
  align-items: center;
  gap: 7px;
  margin-bottom: 7px;
}

.assistant-mark {
  width: 18px;
  height: 18px;
  border-radius: 5px;
  display: flex;
  align-items: center;
  justify-content: center;
  flex: none;
  background: var(--accent);
}

.assistant-name {
  font-size: 14.5px;
  font-weight: 600;
}

.head-sep {
  width: 2px;
  height: 2px;
  border-radius: 50%;
  background: var(--text-tertiary);
}

.tool-spacer {
  height: 10px;
}

.badge-row {
  margin-top: 8px;
}

.assistant-footer {
  display: flex;
  align-items: center;
  gap: 4px;
  margin-top: 5px;
  opacity: 0;
  transition: opacity var(--motion-fast) var(--ease-standard);
}

.assistant-message:hover .assistant-footer {
  opacity: 1;
}

.message-action {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  min-height: 24px;
  padding: 0 6px;
  border-radius: 5px;
  color: var(--text-secondary);
  font-size: 14px;
  font-weight: 500;
}

.message-action:hover {
  background: var(--fill);
  color: var(--text);
}

.attachment {
  margin-top: 8px;
}

.system-message {
  display: flex;
  justify-content: center;
  padding: 10px 0;
}

.system-card {
  display: flex;
  align-items: flex-start;
  gap: 10px;
  max-width: 540px;
  width: 100%;
  padding: 11px 12px 10px;
  border-radius: var(--radius-card);
  background: var(--surface-low);
}

.system-body {
  flex: 1;
  min-width: 0;
}

.system-content {
  font-size: 16px;
  font-weight: 500;
  line-height: 1.5;
  word-break: break-word;
}

.system-detail {
  margin-top: 2px;
  font-size: 14.5px;
  color: var(--text-secondary);
}

.system-action {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  margin-top: 2px;
  padding: 0 6px;
  min-height: 28px;
  border-radius: var(--radius-small);
  color: var(--accent);
  font-size: 14.5px;
  font-weight: 500;
}

.system-action:hover {
  background: var(--accent-soft);
}
</style>
