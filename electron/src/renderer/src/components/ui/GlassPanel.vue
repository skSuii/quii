<script setup lang="ts">
withDefaults(
  defineProps<{
    radius?: number
    tint?: string
    borderColor?: string
    padding?: string
    margin?: string
  }>(),
  {
    radius: 12,
    tint: undefined,
    borderColor: undefined,
    padding: undefined,
    margin: undefined
  }
)
</script>

<template>
  <div class="glass-panel" :style="{ margin, padding }">
    <div
      class="panel-inner"
      :style="{
        borderRadius: `${radius}px`,
        background: tint ?? 'var(--surface)',
        borderColor: borderColor ?? 'transparent'
      }"
    >
      <slot />
    </div>
  </div>
</template>

<style scoped>
.glass-panel {
  display: contents;
}

.panel-inner {
  /* 实色浮层面板：不做背景模糊或半透明叠加，只用实色与阴影表达层级。 */
  border: 0;
  box-shadow: var(--shadow-card);
  overflow: hidden;
}
</style>
