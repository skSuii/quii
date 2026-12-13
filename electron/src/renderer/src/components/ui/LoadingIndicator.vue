<script setup lang="ts">
import { computed } from 'vue'
import AppSpinner from './AppSpinner.vue'

const props = withDefaults(
  defineProps<{
    message?: string
    progress?: number | null
    color?: string
  }>(),
  {
    message: '正在加载...',
    progress: null,
    color: '#ffffff'
  }
)

const trackStyle = computed(() => ({
  color: props.color,
  background:
    props.progress === null
      ? 'none'
      : `color-mix(in srgb, ${props.color} 20%, transparent)`
}))
</script>

<template>
  <div class="loading-indicator" :style="trackStyle">
    <span class="spinner-wrap">
      <AppSpinner :size="22" :color="color" />
    </span>
    <span class="message">{{ message }}</span>
  </div>
</template>

<style scoped>
.loading-indicator {
  display: inline-flex;
  align-items: center;
  gap: 12px;
}

.message {
  font-size: 16.5px;
  font-weight: 500;
  letter-spacing: 0.5px;
  color: currentColor;
}
</style>
