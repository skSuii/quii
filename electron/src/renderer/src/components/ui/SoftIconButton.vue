<script setup lang="ts">
import { computed, ref } from 'vue'
import AppIcon from '../icons/AppIcon.vue'

const props = withDefaults(
  defineProps<{
    icon: string
    tooltip: string
    size?: number
    iconSize?: number
    selected?: boolean
    color?: string
    background?: string
    quarterTurns?: number
    disabled?: boolean
  }>(),
  {
    size: 32,
    iconSize: 16,
    selected: false,
    color: undefined,
    background: undefined,
    quarterTurns: 0,
    disabled: false
  }
)

const emit = defineEmits<{ click: [] }>()

const hovered = ref(false)

const foreground = computed(
  () => props.color ?? (props.selected ? 'var(--accent)' : 'var(--text)')
)

const background = computed(() => {
  if (props.background !== undefined) return props.background
  if (props.selected) {
    return 'color-mix(in srgb, var(--accent) 12%, transparent)'
  }
  if (hovered.value && !props.disabled) return 'var(--fill)'
  return 'transparent'
})
</script>

<template>
  <button
    type="button"
    class="soft-icon-button"
    :title="tooltip"
    :aria-label="tooltip"
    :disabled="disabled"
    :style="{
      width: `${size}px`,
      height: `${size}px`,
      background
    }"
    @mouseenter="hovered = true"
    @mouseleave="hovered = false"
    @click="emit('click')"
  >
    <AppIcon
      :name="icon"
      :size="iconSize"
      :color="disabled ? `color-mix(in srgb, ${foreground} 35%, transparent)` : foreground"
      :quarter-turns="quarterTurns"
    />
  </button>
</template>

<style scoped>
.soft-icon-button {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex: none;
  border-radius: var(--radius-small);
  transition: background var(--motion-fast) var(--ease-standard);
}

.soft-icon-button:disabled {
  cursor: default;
}
</style>
