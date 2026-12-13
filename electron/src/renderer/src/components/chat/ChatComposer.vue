<script setup lang="ts">
import { computed, nextTick, ref, watch } from 'vue'
import type { ChatAttachment, ChatStats } from '@shared/chat'
import type { LlmReasoningEffort } from '@shared/llm'
import { AppStrings } from '../../constants/appConstants'
import { attachmentIcon } from '../../utils/format'
import AppIcon from '../icons/AppIcon.vue'
import SoftIconButton from '../ui/SoftIconButton.vue'
import RunDetailsPanel from './RunDetailsPanel.vue'

const props = withDefaults(
  defineProps<{
    modelValue: string
    attachments: ChatAttachment[]
    generating: boolean
    canSend: boolean
    stats: ChatStats | null
    modelName: string
    modelConfigured: boolean
    reasoningEffort: LlmReasoningEffort
    reasoningEnabled: boolean
    contentMaxWidth?: number
  }>(),
  { contentMaxWidth: 800 }
)

const emit = defineEmits<{
  'update:modelValue': [value: string]
  send: []
  stop: []
  attach: []
  'remove-attachment': [attachment: ChatAttachment]
  'reasoning-effort-change': [value: LlmReasoningEffort]
  'open-settings': []
}>()

const focused = ref(false)
const textarea = ref<HTMLTextAreaElement | null>(null)

const displayStats = computed<ChatStats>(
  () =>
    props.stats ?? {
      promptTokens: 0,
      completionTokens: 0,
      cachedTokens: 0,
      contextTokens: 0,
      durationMs: 0,
      tools: []
    }
)

function resize(): void {
  const element = textarea.value
  if (element === null) return
  element.style.height = 'auto'
  element.style.height = `${Math.min(element.scrollHeight, 190)}px`
}

watch(
  () => props.modelValue,
  () => nextTick(resize)
)

function onInput(event: Event): void {
  emit('update:modelValue', (event.target as HTMLTextAreaElement).value)
  resize()
}

function onKeydown(event: KeyboardEvent): void {
  if (event.key === 'Enter' && !event.shiftKey && !event.isComposing) {
    event.preventDefault()
    emit('send')
  }
}

function focus(): void {
  textarea.value?.focus()
}

defineExpose({ focus })
</script>

<template>
  <div class="composer-wrap">
    <div class="composer-col" :style="{ maxWidth: `${contentMaxWidth}px` }">
      <div class="composer" :class="{ focused, generating }">
        <div v-if="attachments.length > 0" class="attachment-chips">
          <span
            v-for="(attachment, index) in attachments"
            :key="`${attachment.path}-${index}`"
            class="chip"
          >
            <AppIcon :name="attachmentIcon(attachment)" :size="13" />
            <span class="chip-label">{{ attachment.name }}</span>
            <button
              type="button"
              class="chip-remove"
              :title="AppStrings.removeAttachment"
              @click="emit('remove-attachment', attachment)"
            >
              <AppIcon name="close" :size="9" />
            </button>
          </span>
        </div>

        <div class="input-row">
          <textarea
            ref="textarea"
            class="input"
            rows="1"
            :value="modelValue"
            :placeholder="AppStrings.inputHint"
            @input="onInput"
            @keydown="onKeydown"
            @focus="focused = true"
            @blur="focused = false"
          />
          <span class="enter-hint">
            <span class="hint-key">Enter</span> 发送
          </span>
          <button
            type="button"
            class="send-button"
            :class="{
              active: canSend && !generating,
              generating
            }"
            :title="generating ? AppStrings.stop : AppStrings.send"
            @click="generating ? emit('stop') : canSend && emit('send')"
          >
            <AppIcon
              :name="generating ? 'pause' : 'send'"
              :size="14"
              :color="
                generating
                  ? 'var(--text)'
                  : canSend
                    ? 'var(--accent)'
                    : 'var(--text-tertiary)'
              "
            />
          </button>
        </div>

        <div class="composer-toolbar">
          <SoftIconButton
            icon="paperclip"
            :tooltip="AppStrings.addAttachment"
            :size="26"
            :icon-size="14"
            @click="emit('attach')"
          />
          <button type="button" class="model-chip" @click="emit('open-settings')">
            <span
              class="model-dot"
              :style="{
                background: modelConfigured ? 'var(--accent)' : 'var(--hairline-strong)'
              }"
            />
            <span class="model-name">{{
              modelConfigured ? modelName : AppStrings.modelNotReady
            }}</span>
            <AppIcon name="down" :size="9" color="var(--text)" />
          </button>

          <div class="toolbar-spacer" />

          <RunDetailsPanel
            :stats="displayStats"
            :reasoning-effort="reasoningEffort"
            :reasoning-enabled="reasoningEnabled"
            @reasoning-effort-change="
              (value) => emit('reasoning-effort-change', value)
            "
          />
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.composer-wrap {
  padding: 6px 24px 16px;
  flex: none;
}

.composer-col {
  margin: 0 auto;
  width: 100%;
}

.composer {
  padding: 10px 10px 8px;
  border-radius: 20px;
  background: var(--surface);
  box-shadow: var(--shadow-composer);
  transition:
    box-shadow var(--motion-normal) var(--ease-standard),
    transform var(--motion-normal) var(--ease-standard);
}

.composer.focused {
  box-shadow: var(--shadow-composer-focus);
  transform: translateY(-1px);
}

.attachment-chips {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
  padding: 0 2px 8px;
}

.chip {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  max-width: 220px;
  padding: 3px 5px 3px 7px;
  border-radius: var(--radius-pill);
  background: var(--fill);
  font-size: 14px;
  color: var(--text-secondary);
  animation: fade-in-up 180ms var(--ease-decelerate) both;
}

.chip-label {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.chip-remove {
  width: 15px;
  height: 15px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  border-radius: 50%;
  color: var(--text-secondary);
}

.chip-remove:hover {
  background: color-mix(in srgb, var(--text) 10%, transparent);
}

.input-row {
  display: flex;
  align-items: flex-end;
  gap: 6px;
}

.input {
  flex: 1;
  min-width: 0;
  resize: none;
  max-height: 190px;
  padding: 4px 6px 5px;
  font-size: 16.5px;
  line-height: 1.6;
  overflow-y: auto;
  transition: height var(--motion-fast) var(--ease-standard);
}

.input::placeholder {
  color: color-mix(in srgb, var(--text-secondary) 60%, transparent);
}

.send-button {
  width: 30px;
  height: 30px;
  margin-bottom: 1px;
  flex: none;
  border-radius: 8px;
  display: flex;
  align-items: center;
  justify-content: center;
  background: transparent;
  transition:
    opacity var(--motion-fast) var(--ease-standard),
    transform var(--motion-fast) var(--ease-standard);
}

.send-button:active {
  transform: scale(0.92);
}

.send-button:hover {
  opacity: 0.72;
}

.composer-toolbar {
  display: flex;
  align-items: center;
  gap: 3px;
  margin-top: 4px;
  padding-top: 5px;
}

.toolbar-spacer {
  flex: 1;
}

.model-chip {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  min-width: 0;
  height: 26px;
  padding: 0 7px;
  border-radius: var(--radius-small);
  color: var(--text-secondary);
  font-size: 14px;
  transition: background var(--motion-fast) var(--ease-standard);
}

.model-chip:hover {
  background: var(--fill);
  color: var(--text);
}

.model-dot {
  width: 5px;
  height: 5px;
  border-radius: 50%;
  flex: none;
}

.model-name {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  max-width: 240px;
}

.enter-hint {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  margin-bottom: 8px;
  font-size: 13px;
  color: var(--text-tertiary);
  white-space: nowrap;
  flex: none;
}

.hint-key {
  font-family: var(--font-mono);
  font-size: 12.5px;
  color: var(--text-tertiary);
}

@media (max-width: 720px) {
  .enter-hint {
    display: none;
  }
}
</style>
