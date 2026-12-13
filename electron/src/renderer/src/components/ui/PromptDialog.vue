<script setup lang="ts">
import { onMounted, ref } from 'vue'
import AppDialog from './AppDialog.vue'

const props = withDefaults(
  defineProps<{
    title: string
    initialValue?: string
    hint?: string
    maxlength?: number
    confirmLabel?: string
  }>(),
  {
    initialValue: '',
    hint: '',
    maxlength: 40,
    confirmLabel: '确定'
  }
)

const emit = defineEmits<{ close: [value: string | null] }>()

const value = ref(props.initialValue)
const input = ref<HTMLInputElement | null>(null)

onMounted(() => input.value?.focus())

function confirm(): void {
  const trimmed = value.value.trim()
  emit('close', trimmed.length === 0 ? null : trimmed)
}
</script>

<template>
  <AppDialog :title="title" :width="420" @close="emit('close', null)">
    <input
      ref="input"
      v-model="value"
      class="text-field"
      :maxlength="maxlength"
      :placeholder="hint"
      @keydown.enter.prevent="confirm"
    />
    <template #actions>
      <button type="button" class="text-button" @click="emit('close', null)">
        取消
      </button>
      <button type="button" class="primary-button" @click="confirm">
        {{ confirmLabel }}
      </button>
    </template>
  </AppDialog>
</template>
