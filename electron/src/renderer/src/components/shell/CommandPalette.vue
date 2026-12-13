<script setup lang="ts">
import { computed, nextTick, onMounted, ref, watch } from 'vue'
import type { CommandPaletteEntry } from '../../types/commandPalette'
import AppIcon from '../icons/AppIcon.vue'
import AppEmptyState from '../ui/AppEmptyState.vue'
import Hairline from '../ui/Hairline.vue'
import KeyCap from '../ui/KeyCap.vue'

const props = defineProps<{ entries: CommandPaletteEntry[] }>()
const emit = defineEmits<{ close: [] }>()

const query = ref('')
const selected = ref(0)
const input = ref<HTMLInputElement | null>(null)
const list = ref<HTMLElement | null>(null)

// 键盘移动选中项时，让列表滚动跟随光标，选中项始终可见。
watch(selected, async () => {
  await nextTick()
  list.value
    ?.querySelector('.row.selected')
    ?.scrollIntoView({ block: 'nearest' })
})

const filtered = computed<CommandPaletteEntry[]>(() => {
  const value = query.value.trim().toLowerCase()
  if (value.length === 0) return props.entries
  const scored: Array<{ entry: CommandPaletteEntry; score: number }> = []
  for (const entry of props.entries) {
    const title = entry.title.toLowerCase()
    const subtitle = (entry.subtitle ?? '').toLowerCase()
    const keywords = (entry.keywords ?? []).join(' ').toLowerCase()
    let score = 0
    if (title === value) score = 100
    else if (title.startsWith(value)) score = 80
    else if (title.includes(value)) score = 60
    else if (subtitle.includes(value) || keywords.includes(value)) score = 30
    if (score > 0) scored.push({ entry, score })
  }
  scored.sort((a, b) => b.score - a.score)
  return scored.map((item) => item.entry)
})

/** 列表行：分组标题与操作条目交替出现，索引仍对应过滤后的扁平列表。 */
const rows = computed(() => {
  const result: Array<
    | { kind: 'group'; label: string; key: string }
    | { kind: 'entry'; entry: CommandPaletteEntry; index: number; key: string }
  > = []
  let lastGroup: string | undefined
  filtered.value.forEach((entry, index) => {
    if (entry.group !== undefined && entry.group !== lastGroup) {
      lastGroup = entry.group
      result.push({ kind: 'group', label: entry.group, key: `group-${entry.group}-${index}` })
    }
    result.push({ kind: 'entry', entry, index, key: `${entry.title}-${index}` })
  })
  return result
})

function run(entry: CommandPaletteEntry): void {
  emit('close')
  // 等浮层关闭后再执行，避免连续打开两层界面时动画互相打断。
  requestAnimationFrame(() => entry.onSelected())
}

function onKeydown(event: KeyboardEvent): void {
  const items = filtered.value
  if (event.key === 'Escape') {
    event.preventDefault()
    emit('close')
    return
  }
  if (items.length === 0) return
  if (event.key === 'ArrowDown') {
    event.preventDefault()
    selected.value = (selected.value + 1) % items.length
  } else if (event.key === 'ArrowUp') {
    event.preventDefault()
    selected.value = (selected.value - 1 + items.length) % items.length
  } else if (event.key === 'Enter') {
    event.preventDefault()
    const item = items[Math.min(Math.max(selected.value, 0), items.length - 1)]
    if (item) run(item)
  }
}

function onQuery(): void {
  selected.value = 0
}

onMounted(() => input.value?.focus())
</script>

<template>
  <Teleport to="body">
    <div class="overlay" @mousedown.self="emit('close')">
      <div class="palette" @keydown="onKeydown">
        <div class="search-row">
          <AppIcon name="search" :size="15" color="var(--text)" />
          <input
            ref="input"
            v-model="query"
            class="search-input"
            placeholder="搜索操作、会话或页面…"
            @input="onQuery"
          />
          <KeyCap label="esc" />
        </div>
        <Hairline />

        <div v-if="filtered.length === 0" class="empty">
          <AppEmptyState
            icon="search"
            title="没有匹配的操作"
            description="换个关键词试试，或按 esc 关闭。"
            compact
          />
        </div>
        <div v-else ref="list" class="list">
          <template v-for="row in rows" :key="row.key">
            <p v-if="row.kind === 'group'" class="group-label">{{ row.label }}</p>
            <button
              v-else
              type="button"
              class="row"
              :class="{ selected: row.index === selected }"
              @mouseenter="selected = row.index"
              @click="run(row.entry)"
            >
              <AppIcon
                :name="row.entry.icon"
                :size="14"
                :color="'var(--text)'"
              />
              <span class="row-text">
                <span class="row-title">{{ row.entry.title }}</span>
                <span v-if="row.entry.subtitle" class="row-subtitle">{{ row.entry.subtitle }}</span>
              </span>
              <KeyCap v-if="row.entry.hint" :label="row.entry.hint" compact />
              <AppIcon
                v-if="row.index === selected"
                name="right"
                :size="11"
                color="var(--text)"
              />
            </button>
          </template>
        </div>

        <Hairline />
        <div class="footer">
          <KeyCap label="↑" compact />
          <KeyCap label="↓" compact />
          <span>选择</span>
          <KeyCap label="↵" compact />
          <span>打开</span>
          <span class="count">{{ filtered.length }} 个操作</span>
        </div>
      </div>
    </div>
  </Teleport>
</template>

<style scoped>
.overlay {
  position: fixed;
  inset: 0;
  z-index: 1300;
  display: flex;
  align-items: flex-start;
  justify-content: center;
  padding: 42px 24px;
  background: var(--scrim);
  animation: fade-in var(--motion-fast) var(--ease-standard);
}

.palette {
  width: 580px;
  max-width: 100%;
  max-height: 520px;
  display: flex;
  flex-direction: column;
  border-radius: var(--radius-panel);
  background: var(--elevated);
  box-shadow: var(--shadow-popover);
  overflow: hidden;
  animation: fade-in-up var(--motion-normal) var(--ease-decelerate);
}

.search-row {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 6px 12px 6px 15px;
  transition: background var(--motion-fast) var(--ease-standard);
}

.search-row:focus-within {
  background: color-mix(in srgb, var(--text) 3%, transparent);
}

.search-input {
  flex: 1;
  min-width: 0;
  padding: 10px 0;
  font-size: 16.5px;
}

.search-input::placeholder {
  color: color-mix(in srgb, var(--text-secondary) 60%, transparent);
}

.list {
  flex: 1;
  min-height: 0;
  overflow-y: auto;
  padding: 6px 6px 8px;
}

.group-label {
  padding: 9px 9px 3px;
  font-family: var(--font-mono);
  font-size: 12px;
  font-weight: 600;
  letter-spacing: 1px;
  text-transform: uppercase;
  color: var(--text-tertiary);
}

.row {
  display: flex;
  align-items: center;
  gap: 10px;
  width: 100%;
  padding: 7px 9px;
  margin: 1px 0;
  border-radius: var(--radius-small);
  text-align: left;
}

.row.selected {
  background: var(--fill);
}

.row-text {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
}

.row-title {
  font-size: 15.5px;
  font-weight: 500;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.row-subtitle {
  font-size: 14px;
  color: var(--text-secondary);
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.empty {
  padding: 16px 0;
}

.footer {
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 8px 14px;
  font-size: 13.5px;
  color: var(--text-tertiary);
}

.footer .count {
  margin-left: auto;
  font-family: var(--font-mono);
  font-size: 13px;
}
</style>
