<script setup lang="ts">
import { computed, ref } from 'vue'

const props = withDefaults(
  defineProps<{
    padding?: string
    radius?: number
    selected?: boolean
    color?: string
    borderColor?: string
    hoverable?: boolean
    clickable?: boolean
  }>(),
  {
    padding: '16px',
    radius: 10,
    selected: false,
    color: undefined,
    borderColor: undefined,
    hoverable: true,
    clickable: false
  }
)

const emit = defineEmits<{ click: [] }>()
const hovered = ref(false)

const background = computed(() => {
  if (props.selected) return 'color-mix(in srgb, var(--accent) 8%, transparent)'
  if (props.hoverable && props.clickable && hovered.value) {
    return 'var(--surface-low)'
  }
  return props.color ?? 'var(--surface)'
})

const border = computed(() => {
  if (props.selected) return 'color-mix(in srgb, var(--accent) 45%, transparent)'
  return props.borderColor ?? 'transparent'
})
</script>

<template>
  <div
    class="app-surface"
    :style="{
      padding,
      borderRadius: `${radius}px`,
      background,
      borderColor: border
    }"
    :role="clickable ? 'button' : undefined"
    :tabindex="clickable ? 0 : undefined"
    @mouseenter="hovered = true"
    @mouseleave="hovered = false"
    @click="clickable && emit('click')"
    @keydown.enter="clickable && emit('click')"
  >
    <slot />
  </div>
</template>

<style scoped>
.app-surface {
  border: 0.8px solid;
  transition:
    background var(--motion-fast) var(--ease-standard),
    border-color var(--motion-fast) var(--ease-standard);
}

.app-surface[role='button'] {
  cursor: pointer;
}
</style>
