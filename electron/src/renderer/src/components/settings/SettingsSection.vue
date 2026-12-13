<script setup lang="ts">
defineProps<{ title: string }>()
</script>

<template>
  <section class="settings-section">
    <h2 class="section-title">{{ title }}</h2>
    <slot />
  </section>
</template>

<style scoped>
.settings-section {
  display: flex;
  flex-direction: column;
}

.section-title {
  padding: 0 4px 7px;
  font-family: var(--font-mono);
  font-size: 13px;
  font-weight: 600;
  letter-spacing: 1px;
  text-transform: uppercase;
  color: var(--text-tertiary);
}
</style>
