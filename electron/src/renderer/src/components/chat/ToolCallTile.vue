<script setup lang="ts">
import { computed, ref } from 'vue'
import type { ChatToolRecord } from '@shared/chat'
import { AppStrings } from '../../constants/appConstants'
import { prettyJson, toolLabel } from '../../utils/format'
import AppIcon from '../icons/AppIcon.vue'

const props = defineProps<{ record: ChatToolRecord }>()

const expanded = ref(false)
const label = computed(() => toolLabel(props.record.name))
const done = computed(() => props.record.finished)
</script>

<template>
  <div class="tool-tile">
    <button type="button" class="header" @click="expanded = !expanded">
      <span class="icon-box" :class="{ done }">
        <AppIcon :name="done ? 'check' : 'time'" :size="11" />
      </span>
      <span class="label">{{ label }}</span>
      <span class="state" :class="{ done }">{{
        done ? AppStrings.toolDone : AppStrings.toolRunning
      }}</span>
      <AppIcon
        :name="expanded ? 'up' : 'down'"
        :size="12"
        color="var(--text)"
      />
    </button>
    <div class="collapsible" :class="{ open: expanded }">
      <div class="inner">
        <div class="detail">
          <p class="detail-label">{{ AppStrings.toolArguments }}</p>
          <pre class="detail-value">{{ prettyJson(record.arguments) }}</pre>
        </div>
        <div v-if="done" class="detail">
          <p class="detail-label">{{ AppStrings.toolResult }}</p>
          <pre class="detail-value">{{ record.result.length === 0 ? '—' : record.result }}</pre>
        </div>
      </div>
    </div>
  </div>
</template>

<style scoped>
.tool-tile {
  margin-bottom: 6px;
  border-radius: var(--radius-control);
  background: var(--surface-low);
  overflow: hidden;
}

.header {
  display: flex;
  align-items: center;
  gap: 8px;
  width: 100%;
  padding: 6px 9px;
}

.icon-box {
  display: flex;
  align-items: center;
  justify-content: center;
  flex: none;
  color: var(--text);
}

.icon-box.done {
  color: var(--accent);
}

.label {
  flex: 1;
  min-width: 0;
  text-align: left;
  font-family: var(--font-mono);
  font-size: 14px;
  font-weight: 600;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.state {
  font-size: 13.5px;
  color: var(--text-tertiary);
}

.state.done {
  color: var(--accent);
}

.collapsible {
  display: grid;
  grid-template-rows: 0fr;
  transition: grid-template-rows var(--motion-normal) var(--ease-standard);
}

.collapsible.open {
  grid-template-rows: 1fr;
}

.inner {
  overflow: hidden;
  min-height: 0;
  padding: 0 10px;
}

.collapsible.open .inner {
  padding-bottom: 9px;
}

.detail {
  padding: 4px 0;
}

.detail-label {
  font-size: 13.5px;
  color: var(--text-tertiary);
}

.detail-value {
  margin: 2px 0 0;
  max-height: 220px;
  overflow: auto;
  font-family: var(--font-mono);
  font-size: 14px;
  line-height: 1.5;
  white-space: pre-wrap;
  word-break: break-word;
  user-select: text;
}
</style>
