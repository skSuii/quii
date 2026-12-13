<script setup lang="ts">
import AppIcon from '../icons/AppIcon.vue'

withDefaults(
  defineProps<{
    label: string
    color?: string
    icon?: string
    dense?: boolean
  }>(),
  { color: undefined, icon: undefined, dense: false }
)
</script>

<template>
  <span
    class="badge"
    :class="{ dense }"
    :style="{ '--badge-color': color ?? 'var(--accent)' }"
  >
    <AppIcon v-if="icon" :name="icon" :size="dense ? 10 : 11" />
    <span v-else class="dot" />
    <span class="label">{{ label }}</span>
  </span>
</template>

<style scoped>
.badge {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  padding: 2px 7px;
  border-radius: var(--radius-pill);
  background: color-mix(in srgb, var(--badge-color) 11%, transparent);
  color: var(--badge-color);
  white-space: nowrap;
}

.badge.dense {
  padding: 1px 6px;
}

.dot {
  width: 5px;
  height: 5px;
  border-radius: 50%;
  background: var(--badge-color);
}

.label {
  font-family: var(--font-mono);
  font-size: 13px;
  font-weight: 600;
  letter-spacing: 0.1px;
}

.dense .label {
  font-size: 12.5px;
}
</style>
