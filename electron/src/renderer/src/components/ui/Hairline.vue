<script setup lang="ts">
withDefaults(defineProps<{ indent?: number; endIndent?: number }>(), {
  indent: 0,
  endIndent: 0
})
</script>

<template>
  <div
    class="hairline"
    :style="{ marginLeft: `${indent}px`, marginRight: `${endIndent}px` }"
  />
</template>

<style scoped>
.hairline {
  height: 0.8px;
  flex: none;
  background: var(--hairline);
}
</style>
