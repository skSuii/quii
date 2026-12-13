<script setup lang="ts">
import { computed } from 'vue'
import AppIcon from '../icons/AppIcon.vue'

const props = withDefaults(
  defineProps<{
    icon: string
    color?: string
    size?: number
    radius?: number
    filled?: boolean
  }>(),
  { color: undefined, size: 30, radius: 8, filled: false }
)

const accent = computed(() => props.color ?? 'var(--text)')
const style = computed(() => ({
  width: `${props.size}px`,
  height: `${props.size}px`,
  borderRadius: `${props.radius}px`,
  background: props.filled
    ? `color-mix(in srgb, ${accent.value} 12%, transparent)`
    : 'transparent'
}))
</script>

<template>
  <span class="icon-tile" :style="style">
    <AppIcon :name="icon" :size="size * 0.52" :color="accent" />
  </span>
</template>

<style scoped>
.icon-tile {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex: none;
}
</style>
