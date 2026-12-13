<script setup lang="ts">
import { computed } from 'vue'
import { AppStrings } from '../../constants/appConstants'
import { compactTokens } from '../../utils/format'

const props = defineProps<{ tokens: number }>()

const label = computed(
  () => `${AppStrings.statContext} ${compactTokens(props.tokens)}`
)
</script>

<template>
  <span class="context-badge">{{ label }}</span>
</template>

<style scoped>
.context-badge {
  display: inline-flex;
  align-items: center;
  padding: 2px 6px;
  border-radius: 5px;
  background: var(--fill);
  color: var(--text-tertiary);
  font-family: var(--font-mono);
  font-size: 12.5px;
  font-weight: 500;
  white-space: nowrap;
}
</style>
