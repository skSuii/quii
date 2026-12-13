<script setup lang="ts">
import { computed } from 'vue'

const props = withDefaults(
  defineProps<{
    name: string
    size?: number
    color?: string
    label?: string
    quarterTurns?: number
  }>(),
  { size: 24, color: undefined, label: undefined, quarterTurns: 0 }
)

const icons = import.meta.glob('../../assets/icons/*.svg', {
  eager: true,
  query: '?url',
  import: 'default'
}) as Record<string, string>

const url = computed(() => icons[`../../assets/icons/${props.name}.svg`] ?? '')

const style = computed(() => {
  const mask = url.value.length > 0 ? `url("${url.value}")` : 'none'
  // 尺寸经 --icon-scale 统一缩放：字号变大时图标跟着变大，不用逐个改调用点。
  const scaled = `calc(${props.size}px * var(--icon-scale, 1))`
  return {
    width: scaled,
    height: scaled,
    backgroundColor: props.color ?? 'currentColor',
    maskImage: mask,
    WebkitMaskImage: mask,
    transform:
      props.quarterTurns !== 0
        ? `rotate(${props.quarterTurns * 90}deg)`
        : undefined
  }
})
</script>

<template>
  <span
    v-if="url"
    class="app-icon"
    :style="style"
    role="img"
    :aria-label="label"
    :aria-hidden="label === undefined ? 'true' : undefined"
  />
</template>

<style scoped>
.app-icon {
  display: inline-block;
  flex: none;
  mask-size: contain;
  mask-repeat: no-repeat;
  mask-position: center;
  -webkit-mask-size: contain;
  -webkit-mask-repeat: no-repeat;
  -webkit-mask-position: center;
}
</style>
