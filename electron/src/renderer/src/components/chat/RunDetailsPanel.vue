<script setup lang="ts">
import { computed, onBeforeUnmount, ref } from 'vue'
import type { ChatStats } from '@shared/chat'
import type { LlmReasoningEffort } from '@shared/llm'
import { LLM_REASONING_EFFORTS, reasoningEffortOption } from '@shared/llm'
import { AppStrings } from '../../constants/appConstants'
import {
  cacheHitRate,
  compactTokens,
  formatDuration,
  formatTokenRate
} from '../../utils/format'
import AppDialog from '../ui/AppDialog.vue'
import AppIcon from '../icons/AppIcon.vue'

const props = withDefaults(
  defineProps<{
    stats: ChatStats
    /** 弹窗打开期间读取最新统计；流式生成时明细会随之刷新。 */
    statsProvider?: () => ChatStats
    reasoningEffort?: LlmReasoningEffort
    reasoningEnabled?: boolean
  }>(),
  {
    statsProvider: undefined,
    reasoningEffort: undefined,
    reasoningEnabled: true
  }
)

const emit = defineEmits<{ 'reasoning-effort-change': [value: LlmReasoningEffort] }>()

const open = ref(false)
const liveStats = ref<ChatStats>()
const effort = ref<LlmReasoningEffort>(props.reasoningEffort ?? 'medium')
let ticker: number | undefined

const displayed = computed<ChatStats>(
  () => liveStats.value ?? props.statsProvider?.() ?? props.stats
)

const hasStats = computed(() => {
  const stats = displayed.value
  return (
    stats.durationMs > 0 ||
    stats.promptTokens > 0 ||
    stats.completionTokens > 0
  )
})

const rows = computed(() => {
  const stats = displayed.value
  return [
    { label: AppStrings.statDuration, value: formatDuration(stats.durationMs) },
    { label: AppStrings.statOutputSpeed, value: `${formatTokenRate(stats)} t/s` },
    { label: AppStrings.statInputTokens, value: compactTokens(stats.promptTokens) },
    {
      label: AppStrings.statOutputTokens,
      value: compactTokens(stats.completionTokens)
    },
    { label: AppStrings.statCacheHit, value: compactTokens(stats.cachedTokens) },
    { label: AppStrings.statCacheRate, value: `${cacheHitRate(stats)}%` },
    {
      label: AppStrings.statTotalTokens,
      value: compactTokens(stats.promptTokens + stats.completionTokens)
    }
  ]
})

function showDetails(): void {
  liveStats.value = props.statsProvider?.()
  open.value = true
  if (props.statsProvider !== undefined) {
    ticker = window.setInterval(() => {
      liveStats.value = props.statsProvider?.()
    }, 500)
  }
}

function close(): void {
  open.value = false
  if (ticker !== undefined) {
    window.clearInterval(ticker)
    ticker = undefined
  }
}

function changeEffort(value: LlmReasoningEffort): void {
  effort.value = value
  emit('reasoning-effort-change', value)
}

function onSliderInput(event: Event): void {
  const index = Number((event.target as HTMLInputElement).value)
  const option = LLM_REASONING_EFFORTS[index]
  if (option !== undefined) changeEffort(option.id)
}

onBeforeUnmount(() => {
  if (ticker !== undefined) window.clearInterval(ticker)
})
</script>

<template>
  <button
    type="button"
    class="speed-button"
    :title="AppStrings.runDetailsTitle"
    @click="showDetails"
  >
    <AppIcon name="lightning" :size="13" />
    <span>{{ formatTokenRate(stats) }} t/s</span>
  </button>

  <AppDialog v-if="open" :title="AppStrings.runDetailsTitle" :width="320" @close="close">
    <div class="stats">
      <template v-if="hasStats">
        <div v-for="row in rows" :key="row.label" class="stat-row">
          <span class="stat-label">{{ row.label }}</span>
          <span class="stat-value">{{ row.value }}</span>
        </div>
      </template>
      <p v-else class="empty">{{ AppStrings.runDetailsEmpty }}</p>
    </div>

    <template v-if="reasoningEffort !== undefined">
      <hr class="divider" />
      <div class="effort-header">
        <span class="stat-label">{{ AppStrings.reasoningEffortLabel }}</span>
        <span class="stat-value">{{ reasoningEffortOption(effort).label }}</span>
      </div>
      <input
        class="effort-slider"
        type="range"
        min="0"
        :max="LLM_REASONING_EFFORTS.length - 1"
        step="1"
        :value="LLM_REASONING_EFFORTS.findIndex((item) => item.id === effort)"
        :disabled="!reasoningEnabled"
        @input="onSliderInput"
      />
    </template>

    <template #actions>
      <button type="button" class="primary-button" @click="close">
        {{ AppStrings.confirmAction }}
      </button>
    </template>
  </AppDialog>
</template>

<style scoped>
.speed-button {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  height: 26px;
  padding: 0 7px;
  border-radius: var(--radius-small);
  color: var(--text-tertiary);
  font-family: var(--font-mono);
  font-size: 13px;
  font-weight: 500;
  white-space: nowrap;
  transition: background var(--motion-fast) var(--ease-standard);
}

.speed-button:hover {
  background: var(--fill);
  color: var(--text-secondary);
}

.stat-row {
  display: flex;
  align-items: center;
  padding: 4px 0;
}

.stat-label {
  color: var(--text-secondary);
  font-size: 14.5px;
}

.stat-value {
  margin-left: auto;
  font-family: var(--font-mono);
  font-size: 14px;
  font-weight: 600;
}

.empty {
  padding: 4px 0;
  color: var(--text-secondary);
  font-size: 14.5px;
}

.divider {
  border: none;
  height: 1px;
  background: var(--hairline);
  margin: 10px 0;
}

.effort-header {
  display: flex;
  align-items: center;
}

.effort-slider {
  width: 100%;
  margin-top: 6px;
  accent-color: var(--accent);
}
</style>
