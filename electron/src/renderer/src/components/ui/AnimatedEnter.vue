<script setup lang="ts">
withDefaults(
  defineProps<{ durationMs?: number; beginOffset?: number; once?: boolean }>(),
  { durationMs: 220, beginOffset: 6, once: true }
)
</script>

<template>
  <div
    class="animated-enter"
    :style="{
      animationDuration: `${durationMs}ms`,
      '--enter-offset': `${beginOffset}px`
    }"
  >
    <slot />
  </div>
</template>

<style scoped>
.animated-enter {
  animation-name: fade-in-up;
  animation-timing-function: var(--ease-decelerate);
  animation-fill-mode: both;
}
</style>
