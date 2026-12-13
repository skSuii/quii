<script setup lang="ts">
import { ref } from 'vue'
import { api, ApiException } from '../../api/client'
import { AppStrings } from '../../constants/appConstants'
import AppDialog from '../ui/AppDialog.vue'
import AppIcon from '../icons/AppIcon.vue'
import AppIconTile from '../ui/AppIconTile.vue'
import AppSpinner from '../ui/AppSpinner.vue'

const emit = defineEmits<{ close: [id: number | null] }>()

const request = ref('')
const tag = ref('')
const source = ref('manual')
const busy = ref(false)
const error = ref<string | null>(null)

async function submit(): Promise<void> {
  const text = request.value.trim()
  if (text.length === 0) {
    error.value = AppStrings.createTaskEmpty
    return
  }
  busy.value = true
  error.value = null
  try {
    const id = await api.createInquiry({
      sourceChannel: source.value,
      rawRequest: text,
      sourceTag: tag.value.trim().length === 0 ? null : tag.value.trim()
    })
    emit('close', id)
  } catch (caught) {
    busy.value = false
    error.value = caught instanceof ApiException ? caught.message : String(caught)
  }
}
</script>

<template>
  <AppDialog :width="520" @close="emit('close', null)">
    <template #header>
      <AppIconTile icon="add" :size="34" color="var(--text)" />
      <div class="heading">
        <h2 class="title">{{ AppStrings.createTaskTitle }}</h2>
        <p class="subtitle">{{ AppStrings.createTaskBody }}</p>
      </div>
    </template>

    <div class="form">
      <label class="field">
        <span class="field-label">{{ AppStrings.createTaskSourceLabel }}</span>
        <select v-model="source" class="text-field" :disabled="busy">
          <option value="manual">{{ AppStrings.createTaskSourceManual }}</option>
          <option value="chat_export">{{ AppStrings.createTaskSourceChat }}</option>
          <option value="api">{{ AppStrings.createTaskSourceApi }}</option>
        </select>
      </label>

      <label class="field">
        <span class="field-label">{{ AppStrings.createTaskRequestLabel }}</span>
        <textarea
          v-model="request"
          class="text-field"
          rows="5"
          autofocus
          :disabled="busy"
          :placeholder="AppStrings.createTaskRequestHint"
          @keydown.ctrl.enter.prevent="submit"
        />
      </label>

      <label class="field">
        <span class="field-label">{{ AppStrings.createTaskTagLabel }}</span>
        <input
          v-model="tag"
          class="text-field"
          :disabled="busy"
          :placeholder="AppStrings.createTaskTagHint"
          @keydown.enter.prevent="submit"
        />
      </label>

      <div v-if="error" class="error-banner">
        <AppIcon name="close" :size="14" color="var(--error)" />
        <span>{{ error }}</span>
      </div>
    </div>

    <template #actions>
      <button
        type="button"
        class="text-button"
        :disabled="busy"
        @click="emit('close', null)"
      >
        {{ AppStrings.cancel }}
      </button>
      <button type="button" class="primary-button" :disabled="busy" @click="submit">
        <AppSpinner v-if="busy" :size="13" color="var(--accent-contrast)" />
        <AppIcon v-else name="check" :size="15" color="var(--accent-contrast)" />
        {{ busy ? AppStrings.loadingMessage : AppStrings.newTask }}
      </button>
    </template>
  </AppDialog>
</template>

<style scoped>
.heading {
  flex: 1;
  min-width: 0;
}

.title {
  font-size: 16.5px;
  font-weight: 600;
}

.subtitle {
  margin-top: 1px;
  font-size: 14px;
  color: var(--text-secondary);
}

.form {
  display: flex;
  flex-direction: column;
  gap: 12px;
}

.error-banner {
  display: flex;
  align-items: center;
  gap: 7px;
  padding: 9px 12px;
  border-radius: var(--radius-small);
  background: color-mix(in srgb, var(--error) 8%, transparent);
  color: var(--error);
  font-size: 15px;
}
</style>
