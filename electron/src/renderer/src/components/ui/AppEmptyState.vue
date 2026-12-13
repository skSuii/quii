<script setup lang="ts">
import AppIcon from '../icons/AppIcon.vue'

withDefaults(
  defineProps<{
    icon: string
    title: string
    description?: string
    compact?: boolean
  }>(),
  { description: undefined, compact: false }
)
</script>

<template>
  <div class="empty-state" :class="{ compact }">
    <div class="icon-box">
      <AppIcon :name="icon" :size="compact ? 18 : 22" color="var(--text)" />
    </div>
    <p class="title">{{ title }}</p>
    <p v-if="description" class="description">{{ description }}</p>
    <div v-if="$slots.action" class="action">
      <slot name="action" />
    </div>
  </div>
</template>

<style scoped>
.empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  text-align: center;
  padding: 30px;
}

.empty-state.compact {
  padding: 18px;
}

.icon-box {
  display: flex;
  align-items: center;
  justify-content: center;
}



.title {
  margin-top: 12px;
  font-size: 16px;
  font-weight: 600;
}

.description {
  margin-top: 4px;
  max-width: 320px;
  font-size: 14.5px;
  line-height: 1.6;
  color: var(--text-secondary);
}

.action {
  margin-top: 14px;
}
</style>
