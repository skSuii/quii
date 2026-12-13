<script setup lang="ts">
import { computed } from 'vue'

const props = withDefaults(
  defineProps<{ size?: number; color?: string }>(),
  { size: 16, color: undefined }
)

const style = computed(() => ({
  width: `calc(${props.size}px * var(--icon-scale, 1))`,
  height: `calc(${props.size}px * var(--icon-scale, 1))`,
  borderTopColor: props.color ?? 'var(--accent)',
  borderColor: `color-mix(in srgb, ${props.color ?? 'var(--accent)'} 22%, transparent)`,
  borderTopWidth: '1.8px'
}))
</script>

<template>
  <span class="spinner" :style="style" role="progressbar" aria-label="加载中" />
</template>

<style scoped>
.spinner {
  display: inline-block;
  flex: none;
  border-style: solid;
  border-radius: 50%;
  animation: spin 0.8s linear infinite;
}
</style>
