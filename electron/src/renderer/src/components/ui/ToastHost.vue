<script setup lang="ts">
import { ToastManager } from '../../managers/toast'

const toasts = ToastManager.instance.items
</script>

<template>
  <div class="toast-host" aria-live="polite">
    <transition-group name="toast">
      <div
        v-for="item in toasts"
        :key="item.id"
        class="toast"
        role="status"
        @click="ToastManager.instance.dismiss(item.id)"
      >
        {{ item.message }}
      </div>
    </transition-group>
  </div>
</template>

<style scoped>
.toast-host {
  position: fixed;
  left: 50%;
  bottom: 20px;
  transform: translateX(-50%);
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 8px;
  z-index: 2000;
  pointer-events: none;
}

.toast {
  pointer-events: auto;
  max-width: min(560px, 80vw);
  padding: 8px 13px;
  border-radius: var(--radius-control);
  background: var(--inverse-surface);
  color: var(--inverse-text);
  font-size: 15px;
  line-height: 1.5;
  box-shadow: var(--shadow-popover);
  cursor: pointer;
  text-align: center;
}

.toast-enter-active,
.toast-leave-active {
  transition:
    opacity var(--motion-normal) var(--ease-standard),
    transform var(--motion-normal) var(--ease-standard);
}
.toast-enter-from,
.toast-leave-to {
  opacity: 0;
  transform: translateY(8px);
}
</style>
