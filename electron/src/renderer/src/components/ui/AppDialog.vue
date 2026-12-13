<script setup lang="ts">
import { onBeforeUnmount, onMounted } from 'vue'

withDefaults(
  defineProps<{
    title?: string
    width?: number
    maxHeight?: string
    /** 内容区不加内边距（用于嵌入完整面板）。 */
    flush?: boolean
  }>(),
  { title: undefined, width: undefined, maxHeight: '85vh', flush: false }
)

const emit = defineEmits<{ close: [] }>()

function onKeydown(event: KeyboardEvent): void {
  if (event.key === 'Escape') {
    event.stopPropagation()
    emit('close')
  }
}

onMounted(() => window.addEventListener('keydown', onKeydown))
onBeforeUnmount(() => window.removeEventListener('keydown', onKeydown))
</script>

<template>
  <Teleport to="body">
    <div class="overlay" @mousedown.self="emit('close')">
      <div
        class="dialog"
        role="dialog"
        aria-modal="true"
        :style="{ width: width ? `${width}px` : undefined, maxHeight }"
      >
        <header v-if="title || $slots.header" class="header">
          <slot name="header">
            <h2 class="title">{{ title }}</h2>
          </slot>
          <slot name="header-actions" />
        </header>
        <div class="content" :class="{ flush }">
          <slot />
        </div>
        <footer v-if="$slots.actions" class="actions">
          <slot name="actions" />
        </footer>
      </div>
    </div>
  </Teleport>
</template>

<style scoped>
.overlay {
  position: fixed;
  inset: 0;
  z-index: 1200;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 24px;
  background: var(--scrim);
  animation: fade-in var(--motion-fast) var(--ease-standard);
}

.dialog {
  width: 460px;
  max-width: calc(100vw - 48px);
  display: flex;
  flex-direction: column;
  border-radius: var(--radius-sheet);
  background: var(--elevated);
  box-shadow: var(--shadow-popover);
  animation: dialog-in var(--motion-normal) var(--ease-decelerate);
  overflow: hidden;
}

@keyframes dialog-in {
  from {
    opacity: 0;
    transform: translateY(8px) scale(0.98);
  }
  to {
    opacity: 1;
    transform: translateY(0) scale(1);
  }
}

.header {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 16px 18px 0;
}

.title {
  font-size: 17px;
  font-weight: 600;
  letter-spacing: -0.1px;
  flex: 1;
  min-width: 0;
}

.content {
  padding: 14px 18px;
  overflow: auto;
}

.content.flush {
  padding: 0;
  overflow: hidden;
  flex: 1;
  min-height: 0;
}

.actions {
  display: flex;
  justify-content: flex-end;
  align-items: center;
  gap: 8px;
  padding: 0 18px 16px;
}
</style>
