<script setup lang="ts">
import { ref } from 'vue'
import type { ChatAttachment } from '@shared/chat'
import { api } from '../../api/client'
import { AppStrings } from '../../constants/appConstants'
import AppDialog from '../ui/AppDialog.vue'
import AppIcon from '../icons/AppIcon.vue'
import AppSpinner from '../ui/AppSpinner.vue'

const emit = defineEmits<{ close: [attachments: ChatAttachment[] | null] }>()

const paths = ref('')
const browsing = ref(false)
const resolving = ref(false)
const error = ref<string | null>(null)

async function browse(): Promise<void> {
  browsing.value = true
  try {
    const files = await api.pickAttachments()
    if (files.length === 0) {
      error.value = AppStrings.manualPathNote
      return
    }
    paths.value = files.map((file) => file.path).join('; ')
  } finally {
    browsing.value = false
  }
}

async function confirm(): Promise<void> {
  const list = paths.value
    .split(';')
    .map((item) => item.trim())
    .filter((item) => item.length > 0)
  if (list.length === 0) {
    emit('close', null)
    return
  }
  resolving.value = true
  error.value = null
  try {
    const attachments = await api.resolveAttachments(list)
    if (attachments.length === 0) {
      error.value = AppStrings.noValidFiles
      return
    }
    emit('close', attachments)
  } catch (caught) {
    error.value = String(caught)
  } finally {
    resolving.value = false
  }
}
</script>

<template>
  <AppDialog :width="460" @close="emit('close', null)">
    <template #header>
      <AppIcon name="paperclip" :size="20" color="var(--text)" />
      <h2 class="title">{{ AppStrings.attachmentDialogTitle }}</h2>
    </template>

    <textarea
      v-model="paths"
      class="text-field"
      rows="3"
      :placeholder="AppStrings.attachmentPathHint"
    />
    <p v-if="error" class="error-text">{{ error }}</p>
    <div class="browse-row">
      <button type="button" class="text-button" :disabled="browsing" @click="browse">
        <AppSpinner v-if="browsing" :size="16" />
        <AppIcon v-else name="add" :size="16" />
        {{ AppStrings.browseFiles }}
      </button>
    </div>

    <template #actions>
      <button type="button" class="text-button" @click="emit('close', null)">
        {{ AppStrings.cancel }}
      </button>
      <button
        type="button"
        class="primary-button"
        :disabled="resolving"
        @click="confirm"
      >
        {{ AppStrings.confirm }}
      </button>
    </template>
  </AppDialog>
</template>

<style scoped>
.title {
  font-size: 16.5px;
  font-weight: 600;
}

.browse-row {
  margin-top: 8px;
}

.error-text {
  margin-top: 6px;
  color: var(--error);
  font-size: 15px;
}
</style>
