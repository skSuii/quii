<script setup lang="ts" generic="T extends string | number">
import AppIcon from '../icons/AppIcon.vue'

interface AppleSegmentItem<V> {
  value: V
  label: string
  icon?: string
}

withDefaults(
  defineProps<{
    segments: AppleSegmentItem<T>[]
    selected: T
    height?: number
    expanded?: boolean
  }>(),
  { height: 26, expanded: false }
)

const emit = defineEmits<{ change: [value: T] }>()
</script>

<template>
  <div class="segmented" :class="{ expanded }" :style="{ height: `${height + 4}px` }">
    <button
      v-for="(segment, index) in segments"
      :key="String(segment.value)"
      type="button"
      class="segment"
      :class="{ active: segment.value === selected }"
      :style="{
        height: `${height}px`,
        flex: expanded ? 1 : '0 0 auto',
        marginLeft: index > 0 ? '2px' : undefined
      }"
      @click="emit('change', segment.value)"
    >
      <AppIcon v-if="segment.icon" :name="segment.icon" :size="12" />
      <span class="segment-label">{{ segment.label }}</span>
    </button>
  </div>
</template>

<style scoped>
.segmented {
  display: flex;
  align-items: center;
  padding: 2px;
  border-radius: var(--radius-small);
  background: var(--fill);
  min-width: 0;
}

.segmented.expanded {
  width: 100%;
}

.segment {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 5px;
  padding: 0 11px;
  border-radius: 7px;
  color: var(--text-secondary);
  font-size: 14px;
  font-weight: 500;
  white-space: nowrap;
  overflow: hidden;
  transition:
    background var(--motion-fast) var(--ease-standard),
    color var(--motion-fast) var(--ease-standard);
}

.segment:hover {
  color: var(--text);
}

.segment.active {
  background: var(--surface);
  color: var(--text);
  font-weight: 600;
  box-shadow: var(--shadow-panel);
}

.segment-label {
  overflow: hidden;
  text-overflow: ellipsis;
}
</style>
