<script setup lang="ts">
withDefaults(defineProps<{ title: string; subtitle?: string; compact?: boolean }>(), {
  subtitle: undefined,
  compact: false
})
</script>

<template>
  <div class="page-header">
    <div v-if="$slots.leading" class="leading">
      <slot name="leading" />
    </div>
    <div class="titles">
      <h1 class="title" :class="{ compact }">{{ title }}</h1>
      <p v-if="subtitle" class="subtitle">{{ subtitle }}</p>
    </div>
    <div v-if="$slots.actions" class="actions">
      <slot name="actions" />
    </div>
  </div>
</template>

<style scoped>
.page-header {
  display: flex;
  align-items: center;
  gap: 11px;
  min-width: 0;
}

.titles {
  flex: 1;
  min-width: 0;
}

.title {
  font-size: 19px;
  font-weight: 700;
  letter-spacing: -0.2px;
  line-height: 1.3;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.title.compact {
  font-size: 16.5px;
}

.subtitle {
  margin-top: 1px;
  font-size: 14px;
  color: var(--text-secondary);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.actions {
  display: flex;
  align-items: center;
  gap: 6px;
  flex-wrap: wrap;
}
</style>
