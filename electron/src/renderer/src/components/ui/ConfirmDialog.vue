<script setup lang="ts">
import AppDialog from './AppDialog.vue'

withDefaults(
  defineProps<{
    title: string
    body?: string
    confirmLabel?: string
    cancelLabel?: string
    destructive?: boolean
  }>(),
  {
    body: '',
    confirmLabel: '确定',
    cancelLabel: '取消',
    destructive: false
  }
)

const emit = defineEmits<{ close: [confirmed: boolean] }>()
</script>

<template>
  <AppDialog :title="title" :width="420" @close="emit('close', false)">
    <p v-if="body" class="body-text">{{ body }}</p>
    <template #actions>
      <button type="button" class="text-button" @click="emit('close', false)">
        {{ cancelLabel }}
      </button>
      <button
        v-if="destructive"
        type="button"
        class="danger-button"
        @click="emit('close', true)"
      >
        {{ confirmLabel }}
      </button>
      <button v-else type="button" class="primary-button" @click="emit('close', true)">
        {{ confirmLabel }}
      </button>
    </template>
  </AppDialog>
</template>

<style scoped>
.body-text {
  color: var(--text-secondary);
  font-size: 16.5px;
  line-height: 1.6;
}
</style>
