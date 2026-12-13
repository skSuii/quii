<script setup lang="ts">
import AppIcon from '../icons/AppIcon.vue'

defineProps<{ icon: string; title: string; description: string }>()
</script>

<template>
  <div class="app-card">
    <div class="icon-box">
      <AppIcon :name="icon" :size="22" color="var(--text)" />
    </div>
    <div class="body">
      <p class="title">{{ title }}</p>
      <p class="description">{{ description }}</p>
    </div>
    <slot name="trailing" />
  </div>
</template>

<style scoped>
.app-card {
  display: flex;
  align-items: center;
  gap: 16px;
  padding: 16px;
  border-radius: var(--radius-card);
  background: var(--surface);
  box-shadow: var(--shadow-card);
}

.icon-box {
  width: 44px;
  height: 44px;
  border-radius: 12px;
  background: color-mix(in srgb, var(--accent) 12%, transparent);
  display: flex;
  align-items: center;
  justify-content: center;
  flex: none;
}

.body {
  flex: 1;
  min-width: 0;
}

.title {
  font-size: 16.5px;
  font-weight: 600;
}

.description {
  margin-top: 4px;
  font-size: 15px;
  color: var(--text-secondary);
}
</style>
