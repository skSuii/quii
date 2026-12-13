<script setup lang="ts">
withDefaults(defineProps<{ label: string; compact?: boolean }>(), {
  compact: false
})
</script>

<template>
  <span class="keycap" :class="{ compact }">{{ label }}</span>
</template>

<style scoped>
.keycap {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  padding: 2px 5px;
  border-radius: 5px;
  background: var(--fill-strong);
  font-family: var(--font-mono);
  font-size: 13px;
  font-weight: 500;
  line-height: 1.2;
  color: var(--text-secondary);
  white-space: nowrap;
}

.keycap.compact {
  padding: 1.5px 4px;
  font-size: 12.5px;
}
</style>
