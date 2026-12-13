<script setup lang="ts">
import { computed } from 'vue'
import { ThemeManager } from '../../managers/theme'
import AppIcon from '../icons/AppIcon.vue'

const theme = ThemeManager.instance
const isDark = computed(() => theme.isDark.value)
const tooltip = computed(() =>
  isDark.value ? '切换到浅色模式' : '切换到深色模式'
)
</script>

<template>
  <button
    type="button"
    class="theme-toggle"
    :title="tooltip"
    :aria-label="tooltip"
    @click="theme.toggle()"
  >
    <transition name="icon-switch" mode="out-in">
      <AppIcon
        :key="isDark ? 'sun' : 'moon'"
        :name="isDark ? 'sun' : 'moon'"
        :size="18"
      />
    </transition>
  </button>
</template>

<style scoped>
.theme-toggle {
  width: 36px;
  height: 36px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  border-radius: var(--radius-small);
  color: var(--text-secondary);
  transition: background var(--motion-fast) var(--ease-standard);
}

.theme-toggle:hover {
  background: var(--fill);
}

.icon-switch-enter-active,
.icon-switch-leave-active {
  transition:
    opacity var(--motion-fast) var(--ease-standard),
    transform var(--motion-fast) var(--ease-standard);
}

.icon-switch-enter-from {
  opacity: 0;
  transform: scale(0.72);
}

.icon-switch-leave-to {
  opacity: 0;
  transform: scale(0.72);
}
</style>
