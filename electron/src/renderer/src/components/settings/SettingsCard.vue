<script setup lang="ts"></script>

<template>
  <div class="settings-card">
    <slot />
  </div>
</template>

<style scoped>
.settings-card {
  border-radius: var(--radius-card);
  background: var(--surface);
  box-shadow: var(--shadow-card);
  overflow: hidden;
}
</style>
