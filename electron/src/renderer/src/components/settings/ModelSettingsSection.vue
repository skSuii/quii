<script setup lang="ts">
import { computed, ref } from 'vue'
import type { LlmApiProtocol } from '@shared/llm'
import {
  LlmConfig,
  llmPresetById,
  llmProviderPresets,
  LLM_PROTOCOL_LABELS,
  LLM_PROTOCOL_ORDER
} from '@shared/llm'
import { AppStrings } from '../../constants/appConstants'
import { api } from '../../api/client'
import { LlmConfigManager } from '../../managers/llmConfig'
import AppIcon from '../icons/AppIcon.vue'
import AppSpinner from '../ui/AppSpinner.vue'

const manager = LlmConfigManager.instance
const initial = manager.current.value

const providerId = ref(
  llmProviderPresets.some((preset) => preset.id === initial.providerId)
    ? initial.providerId
    : 'custom'
)
const protocol = ref<LlmApiProtocol>(initial.protocol)
const baseUrl = ref(initial.baseUrl)
const apiKey = ref(initial.apiKey)
const model = ref(initial.model)
const fileRoot = ref(initial.fileRoot)
const obscureKey = ref(true)
const busy = ref(false)
const advancedOpen = ref(false)
const status = ref<string | null>(null)
const statusOk = ref(false)

const config = computed(
  () =>
    new LlmConfig({
      providerId: providerId.value,
      protocol: protocol.value,
      baseUrl: baseUrl.value,
      apiKey: apiKey.value,
      model: model.value,
      temperature: manager.current.value.temperature,
      fileRoot: fileRoot.value
    })
)

const configured = computed(() => config.value.isConfigured)
const preset = computed(() => llmPresetById(providerId.value))
const suggestedModels = computed(() => preset.value?.suggestedModels ?? [])

function applyPreset(event: Event): void {
  const id = (event.target as HTMLSelectElement).value
  const item = llmProviderPresets.find((entry) => entry.id === id)
  if (item === undefined) return
  providerId.value = id
  protocol.value = item.protocol
  if (item.baseUrl.length > 0) baseUrl.value = item.baseUrl
  if (item.defaultModel.length > 0) model.value = item.defaultModel
  status.value = null
}

function onProtocolChange(event: Event): void {
  protocol.value = (event.target as HTMLSelectElement).value as LlmApiProtocol
  status.value = null
}

async function save(): Promise<void> {
  await manager.save(config.value)
  status.value = AppStrings.modelSaved
  statusOk.value = true
}

async function test(): Promise<void> {
  if (!config.value.isConfigured) {
    status.value = AppStrings.modelMissingFields
    statusOk.value = false
    return
  }
  busy.value = true
  status.value = AppStrings.modelTesting
  statusOk.value = false
  try {
    const result = await api.llmTest(config.value.toJSON())
    status.value = result.message
    statusOk.value = result.ok
  } catch (error) {
    status.value = `${AppStrings.modelTestFailed}：${String(error)}\n${AppStrings.modelCheckHint}`
    statusOk.value = false
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <div class="model-card">
    <div class="model-header">
      <div class="model-icon">
        <AppIcon name="robot" :size="20" color="var(--text)" />
      </div>
      <div class="model-heading">
        <p class="model-title">{{ AppStrings.modelCardTitle }}</p>
        <p class="model-hint">{{ AppStrings.modelCardHint }}</p>
      </div>
      <span class="status-pill" :class="{ ready: configured }">
        <span class="status-dot" />
        {{ configured ? AppStrings.modelReady : AppStrings.modelNotReady }}
      </span>
    </div>

    <div class="form-grid">
      <label class="field">
        <span class="field-label">{{ AppStrings.modelProviderLabel }}</span>
        <select
          class="text-field"
          :value="providerId"
          :disabled="busy"
          @change="applyPreset"
        >
          <option v-for="item in llmProviderPresets" :key="item.id" :value="item.id">
            {{ item.name }}
          </option>
        </select>
      </label>
      <label class="field">
        <span class="field-label">{{ AppStrings.modelProtocolLabel }}</span>
        <select
          class="text-field"
          :value="protocol"
          :disabled="busy"
          @change="onProtocolChange"
        >
          <option v-for="item in LLM_PROTOCOL_ORDER" :key="item" :value="item">
            {{ LLM_PROTOCOL_LABELS[item] }}
          </option>
        </select>
        <span class="field-helper">{{ AppStrings.modelProtocolHint }}</span>
      </label>
    </div>

    <label class="field stacked">
      <span class="field-label">{{ AppStrings.modelBaseUrlLabel }}</span>
      <input
        v-model="baseUrl"
        class="text-field"
        :disabled="busy"
        :placeholder="AppStrings.modelBaseUrlHint"
      />
    </label>

    <label class="field stacked">
      <span class="field-label">{{ AppStrings.modelApiKeyLabel }}</span>
      <span class="input-with-suffix">
        <input
          v-model="apiKey"
          class="text-field"
          :type="obscureKey ? 'password' : 'text'"
          :disabled="busy"
          :placeholder="AppStrings.modelApiKeyHint"
        />
        <button
          type="button"
          class="suffix-button"
          :title="obscureKey ? '显示' : '隐藏'"
          @click="obscureKey = !obscureKey"
        >
          <AppIcon :name="obscureKey ? 'search' : 'close'" :size="16" />
        </button>
      </span>
    </label>

    <label class="field stacked">
      <span class="field-label">{{ AppStrings.modelNameLabel }}</span>
      <input
        v-model="model"
        class="text-field"
        list="model-suggestions"
        :disabled="busy"
        :placeholder="AppStrings.modelNameHint"
      />
      <datalist id="model-suggestions">
        <option v-for="item in suggestedModels" :key="item" :value="item" />
      </datalist>
    </label>

    <p v-if="(preset?.note ?? '').length > 0" class="preset-note">
      {{ preset?.note }}
    </p>

    <button
      type="button"
      class="advanced-toggle"
      :disabled="busy"
      @click="advancedOpen = !advancedOpen"
    >
      <AppIcon
        name="right"
        :size="14"
        :quarter-turns="advancedOpen ? 1 : 0"
      />
      {{
        advancedOpen ? AppStrings.settingsAdvancedHide : AppStrings.settingsAdvanced
      }}
    </button>

    <div class="collapsible" :class="{ open: advancedOpen }">
      <div class="inner">
        <label class="field">
          <span class="field-label">{{ AppStrings.modelFileRootLabel }}</span>
          <input
            v-model="fileRoot"
            class="text-field"
            :disabled="busy"
            :placeholder="AppStrings.modelFileRootHint"
          />
          <span class="field-helper">{{ AppStrings.modelFileRootHelper }}</span>
        </label>
      </div>
    </div>

    <div class="actions">
      <button type="button" class="secondary-button" :disabled="busy" @click="test">
        <AppSpinner v-if="busy" :size="14" />
        <AppIcon v-else name="lightning" :size="16" />
        {{ AppStrings.modelTest }}
      </button>
      <button type="button" class="primary-button" :disabled="busy" @click="save">
        <AppIcon name="check" :size="16" color="var(--accent-contrast)" />
        {{ AppStrings.modelSave }}
      </button>
    </div>

    <div v-if="status !== null" class="status-banner" :class="{ ok: statusOk }">
      <AppIcon
        :name="statusOk ? 'check' : 'close'"
        :size="16"
        :color="statusOk ? 'var(--accent)' : 'var(--error)'"
      />
      <span>{{ status }}</span>
    </div>

    <p class="local-note">{{ AppStrings.modelLocalNote }}</p>
  </div>
</template>

<style scoped>
.model-card {
  padding: 16px;
  border-radius: var(--radius-card);
  background: var(--surface);
  box-shadow: var(--shadow-card);
  display: flex;
  flex-direction: column;
  gap: 11px;
}

.model-header {
  display: flex;
  align-items: flex-start;
  gap: 11px;
}

.model-icon {
  display: flex;
  align-items: center;
  justify-content: center;
  flex: none;
}

.model-heading {
  flex: 1;
  min-width: 0;
}

.model-title {
  font-size: 15.5px;
  font-weight: 600;
}

.model-hint {
  margin-top: 1px;
  font-size: 14px;
  color: var(--text-secondary);
}

.status-pill {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 3px 8px;
  border-radius: var(--radius-pill);
  background: var(--fill);
  color: var(--text-secondary);
  font-family: var(--font-mono);
  font-size: 12.5px;
  font-weight: 600;
  white-space: nowrap;
}

.status-pill.ready {
  background: var(--accent-soft);
  color: var(--accent);
}

.status-dot {
  width: 5px;
  height: 5px;
  border-radius: 50%;
  background: currentColor;
}

.form-grid {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(220px, 1fr));
  gap: 12px;
}

.field.stacked {
  margin-top: 0;
}

.field-helper {
  font-size: 14px;
  line-height: 1.5;
  color: var(--text-secondary);
}

.input-with-suffix {
  position: relative;
  display: block;
}

.input-with-suffix .text-field {
  padding-right: 38px;
}

.suffix-button {
  position: absolute;
  right: 4px;
  top: 50%;
  transform: translateY(-50%);
  width: 30px;
  height: 30px;
  display: flex;
  align-items: center;
  justify-content: center;
  border-radius: var(--radius-small);
  color: var(--text-secondary);
}

.suffix-button:hover {
  background: color-mix(in srgb, var(--text) 6%, transparent);
}

.preset-note {
  font-size: 14px;
  color: var(--text-secondary);
}

.advanced-toggle {
  align-self: flex-start;
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 4px 8px;
  border-radius: var(--radius-small);
  color: var(--accent);
  font-size: 14.5px;
  font-weight: 500;
}

.advanced-toggle:hover {
  background: var(--accent-soft);
}

.collapsible {
  display: grid;
  grid-template-rows: 0fr;
  transition: grid-template-rows var(--motion-normal) var(--ease-standard);
}

.collapsible.open {
  grid-template-rows: 1fr;
}

.collapsible .inner {
  overflow: hidden;
  min-height: 0;
}

.collapsible.open .inner {
  padding-bottom: 4px;
}

.actions {
  display: flex;
  justify-content: flex-end;
  gap: 10px;
  flex-wrap: wrap;
}

.status-banner {
  display: flex;
  align-items: flex-start;
  gap: 8px;
  padding: 9px 11px;
  border-radius: var(--radius-control);
  background: color-mix(in srgb, var(--error) 8%, transparent);
  color: var(--error);
  font-size: 14px;
  white-space: pre-wrap;
}

.status-banner.ok {
  background: var(--accent-soft);
  color: var(--accent);
}

.local-note {
  font-size: 13.5px;
  color: var(--text-tertiary);
}
</style>
