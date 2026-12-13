<script setup lang="ts">
import { useRouter } from 'vue-router'
import { AppRoutes } from '@shared/routes'
import { AppStrings } from '../../constants/appConstants'
import AppIcon from '../icons/AppIcon.vue'
import ThemeToggleButton from './ThemeToggleButton.vue'

defineProps<{ title: string }>()
const router = useRouter()
</script>

<template>
  <header class="system-app-bar">
    <div class="spacer" />
    <h1 class="title">{{ title }}</h1>
    <div class="actions">
      <slot name="extra" />
      <slot name="actions">
        <button
          type="button"
          class="bar-button"
          :title="AppStrings.settings"
          @click="router.push(AppRoutes.settings)"
        >
          <AppIcon name="setting" :size="18" />
        </button>
        <ThemeToggleButton />
        <span class="right-gap" />
      </slot>
    </div>
  </header>
</template>

<style scoped>
.system-app-bar {
  display: flex;
  align-items: center;
  height: 56px;
  padding: 0 8px 0 16px;
  flex: none;
}

.spacer {
  width: 48px;
}

.title {
  flex: 1;
  text-align: center;
  font-size: 18px;
  font-weight: 600;
  letter-spacing: -0.1px;
}

.actions {
  display: flex;
  align-items: center;
  gap: 2px;
  min-width: 48px;
  justify-content: flex-end;
}

.bar-button {
  width: 36px;
  height: 36px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  border-radius: var(--radius-small);
  color: var(--text-secondary);
  transition: background var(--motion-fast) var(--ease-standard);
}

.bar-button:hover {
  background: var(--fill);
}

.right-gap {
  width: 8px;
}
</style>
