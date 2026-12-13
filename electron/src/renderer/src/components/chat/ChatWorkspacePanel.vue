<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import type {
  InquiryDetail,
  InquirySummary,
  TaskRunInfo
} from '@shared/models'
import { AppStrings } from '../../constants/appConstants'
import { api, ApiException } from '../../api/client'
import type { ChatWorkspaceController } from '../../composables/useChat'
import { ToastManager } from '../../managers/toast'
import AppIcon from '../icons/AppIcon.vue'
import AppBadge from '../ui/AppBadge.vue'
import AppEmptyState from '../ui/AppEmptyState.vue'
import AppSpinner from '../ui/AppSpinner.vue'
import Hairline from '../ui/Hairline.vue'
import SoftIconButton from '../ui/SoftIconButton.vue'
import CreateTaskDialog from '../work/CreateTaskDialog.vue'
import {
  isRunTerminal,
  runStateColor,
  runStateLabel,
  taskStatusColor,
  taskStatusLabel
} from '../work/taskStatus'

const props = withDefaults(
  defineProps<{
    controller: ChatWorkspaceController
    inDialog?: boolean
    showClose?: boolean
  }>(),
  { inDialog: false, showClose: false }
)

const emit = defineEmits<{ close: [] }>()

const tasks = ref<InquirySummary[]>([])
const selectedId = ref<number | null>(null)
const detail = ref<InquiryDetail | null>(null)
const run = ref<TaskRunInfo | null>(null)
const loadingTasks = ref(true)
const detailLoading = ref(false)
const runBusy = ref(false)
const tasksError = ref<unknown>(null)
const runError = ref<string | null>(null)
const createTaskOpen = ref(false)

const selectorValue = computed(() =>
  tasks.value.some((task) => task.id === selectedId.value)
    ? `${selectedId.value}`
    : ''
)

let requestSeq = 0

function message(error: unknown): string {
  return error instanceof ApiException ? error.message : String(error)
}

function toast(text: string): void {
  ToastManager.instance.show(text)
}

async function loadTasks(): Promise<void> {
  loadingTasks.value = true
  tasksError.value = null
  try {
    const list = await api.listInquiries({ limit: 100 })
    tasks.value = list
    loadingTasks.value = false
    const pending = props.controller.inquiryId.value
    if (pending !== null && pending !== selectedId.value) {
      await selectTask(pending)
    }
  } catch (error) {
    tasksError.value = error
    loadingTasks.value = false
  }
}

async function selectTask(id: number): Promise<void> {
  if (selectedId.value === id && detail.value !== null) return
  selectedId.value = id
  detail.value = null
  run.value = null
  runError.value = null
  detailLoading.value = true
  await loadDetail(id)
}

async function loadDetail(id: number): Promise<void> {
  const seq = ++requestSeq
  if (!detailLoading.value) detailLoading.value = true
  try {
    const result = await api.getInquiry(id)
    if (seq !== requestSeq || selectedId.value !== id) return
    detail.value = result
    detailLoading.value = false
  } catch (error) {
    if (seq !== requestSeq || selectedId.value !== id) return
    detailLoading.value = false
    toast(`${AppStrings.loadFailed}: ${message(error)}`)
  }
}

function openCreateTask(): void {
  createTaskOpen.value = true
}

async function onCreateTaskClose(id: number | null): Promise<void> {
  createTaskOpen.value = false
  if (id === null) return
  await loadTasks()
  props.controller.open(id)
}

async function analyze(): Promise<void> {
  const id = selectedId.value
  if (id === null || runBusy.value) return
  runBusy.value = true
  runError.value = null
  try {
    const started = await api.analyzeInquiry(id)
    if (selectedId.value !== id) return
    run.value = started
    toast(AppStrings.analysisSubmitted)
    await pollRun(id, started.id)
  } catch (error) {
    if (selectedId.value !== id) return
    runError.value = message(error)
  } finally {
    runBusy.value = false
  }
}

async function pollRun(inquiryId: number, runId: number): Promise<void> {
  for (let attempt = 0; attempt < 90; attempt++) {
    await new Promise<void>((resolve) => window.setTimeout(resolve, 1000))
    if (selectedId.value !== inquiryId) return
    try {
      const updated = await api.getTaskRun(runId)
      if (selectedId.value !== inquiryId) return
      run.value = updated
      if (isRunTerminal(updated.state)) {
        toast(
          updated.state.toLowerCase() === 'succeeded'
            ? AppStrings.analysisDone
            : AppStrings.analysisFailed
        )
        await loadDetail(inquiryId)
        return
      }
    } catch (error) {
      if (selectedId.value !== inquiryId) return
      runError.value = message(error)
      return
    }
  }
  if (selectedId.value === inquiryId) {
    runError.value = AppStrings.runPollTimeout
  }
}

async function refreshRun(): Promise<void> {
  const current = run.value
  if (current === null) return
  try {
    const updated = await api.getTaskRun(current.id)
    run.value = updated
    if (isRunTerminal(updated.state) && selectedId.value !== null) {
      await loadDetail(selectedId.value)
    }
  } catch (error) {
    runError.value = message(error)
  }
}

async function copyRequest(): Promise<void> {
  const text = detail.value?.rawRequest
  if (text === null || text === undefined || text.length === 0) {
    toast(AppStrings.taskNoRequest)
    return
  }
  await navigator.clipboard.writeText(text)
  toast(AppStrings.copySuccess)
}

function prettyJson(raw: string | null | undefined): string | null {
  if (raw === null || raw === undefined || raw.trim().length === 0) return null
  try {
    return JSON.stringify(JSON.parse(raw), null, 2)
  } catch {
    return raw
  }
}

function onSelectChange(event: Event): void {
  const value = Number((event.target as HTMLSelectElement).value)
  if (!Number.isNaN(value)) props.controller.open(value)
}

watch(
  () => props.controller.inquiryId.value,
  (id) => {
    if (id === null) {
      selectedId.value = null
      detail.value = null
      run.value = null
      runError.value = null
      return
    }
    void selectTask(id)
  }
)

onMounted(() => {
  void loadTasks()
})
</script>

<template>
  <div class="workspace" :class="{ 'in-dialog': inDialog }">
    <div class="workspace-header">
      <AppIcon name="workbench" :size="15" color="var(--text)" />
      <span class="workspace-title">{{ AppStrings.workspaceTitle }}</span>
      <SoftIconButton
        icon="refresh"
        :tooltip="AppStrings.taskRefresh"
        :size="28"
        :icon-size="14"
        @click="loadTasks"
      />
      <SoftIconButton
        icon="add"
        :tooltip="AppStrings.newTask"
        :size="28"
        :icon-size="14"
        @click="openCreateTask"
      />
      <SoftIconButton
        v-if="showClose"
        icon="close"
        :tooltip="AppStrings.workspaceClose"
        :size="28"
        :icon-size="14"
        @click="emit('close')"
      />
    </div>
    <Hairline />

    <!-- 任务选择器 -->
    <div v-if="loadingTasks" class="selector-loading">
      <AppSpinner :size="14" />
    </div>
    <div v-else-if="tasksError !== null" class="selector-error">
      <span>{{ AppStrings.loadFailed }}: {{ message(tasksError) }}</span>
      <button type="button" class="text-button" @click="loadTasks">
        {{ AppStrings.retry }}
      </button>
    </div>
    <div v-else class="selector-wrap">
      <div class="selector">
        <select class="selector-input" :value="selectorValue" @change="onSelectChange">
          <option value="" disabled>{{ AppStrings.workspaceSelectHint }}</option>
          <option v-for="task in tasks" :key="task.id" :value="task.id">
            #{{ task.id }} · {{ task.sourceChannel }} ·
            {{ taskStatusLabel(task.status) }}
          </option>
        </select>
        <AppIcon name="right" :size="12" color="var(--text)" :quarter-turns="1" />
      </div>
    </div>
    <Hairline />

    <!-- 详情 -->
    <div class="workspace-body">
      <div v-if="detailLoading && detail === null" class="body-loading">
        <AppSpinner />
      </div>
      <AppEmptyState
        v-else-if="detail === null"
        icon="workbench"
        :title="selectedId === null ? AppStrings.workspaceEmptyTitle : AppStrings.taskEmptyTitle"
        :description="selectedId === null ? AppStrings.workspaceEmptyBody : AppStrings.taskEmptyBody"
      >
        <template #action>
          <button
            v-if="selectedId === null"
            type="button"
            class="primary-button"
            @click="openCreateTask"
          >
            <AppIcon name="add" :size="14" color="var(--accent-contrast)" />
            {{ AppStrings.newTask }}
          </button>
          <button
            v-else
            type="button"
            class="text-button"
            @click="loadDetail(selectedId)"
          >
            {{ AppStrings.retry }}
          </button>
        </template>
      </AppEmptyState>

      <div v-else class="detail-scroll">
        <div class="detail-head">
          <h3 class="detail-title">#{{ detail.id }} · {{ detail.sourceChannel }}</h3>
          <AppBadge
            :label="taskStatusLabel(detail.status)"
            :color="taskStatusColor(detail.status)"
            dense
          />
        </div>
        <p class="detail-meta">
          {{ detail.startedAt }} · v{{ detail.contentVersion
          }}<template v-if="detail.sourceTag.length > 0"> · {{ detail.sourceTag }}</template>
        </p>

        <div class="section-label">
          <AppIcon name="edit-one" :size="13" color="var(--text)" />
          <span>{{ AppStrings.rawRequest }}</span>
        </div>
        <div class="request-box">
          {{ detail.rawRequest ?? AppStrings.taskNoRequest }}
        </div>

        <div class="detail-actions">
          <button type="button" class="primary-button" :disabled="runBusy" @click="analyze">
            <AppSpinner v-if="runBusy" :size="12" color="var(--accent-contrast)" />
            <AppIcon v-else name="lightning" :size="14" color="var(--accent-contrast)" />
            {{ runBusy ? AppStrings.analyzeRunning : AppStrings.analyzeTask }}
          </button>
          <button type="button" class="secondary-button" @click="loadDetail(detail.id)">
            <AppIcon name="refresh" :size="14" />
            {{ AppStrings.refreshDetail }}
          </button>
          <button type="button" class="text-button" @click="copyRequest">
            <AppIcon name="copy" :size="13" />
            {{ AppStrings.copyRequest }}
          </button>
        </div>
        <p class="manual-hint">{{ AppStrings.workbenchManualHint }}</p>

        <Hairline />
        <div class="run-section">
          <div class="section-row">
            <div class="section-label">
              <AppIcon name="lightning" :size="13" color="var(--text)" />
              <span>{{ AppStrings.runPanelTitle }}</span>
            </div>
            <AppSpinner v-if="runBusy" :size="12" />
          </div>

          <p v-if="run === null" class="run-empty">{{ AppStrings.runEmptyBody }}</p>
          <template v-else>
            <div class="run-head">
              <AppBadge
                :label="runStateLabel(run.state)"
                :color="runStateColor(run.state)"
                dense
              />
              <span class="run-id">#{{ run.id }} · {{ run.traceId }}</span>
              <button type="button" class="text-button small" @click="refreshRun">
                {{ AppStrings.runRefresh }}
              </button>
            </div>
            <div class="meta-line">
              <span class="meta-label">{{ AppStrings.runStateLabel }}</span>
              <span class="meta-value">{{ runStateLabel(run.state) }}</span>
            </div>
            <div class="meta-line">
              <span class="meta-label">{{ AppStrings.runAttemptsLabel }}</span>
              <span class="meta-value">{{ run.attempts }}</span>
            </div>
            <div v-if="run.createdAt.length > 0" class="meta-line">
              <span class="meta-label">{{ AppStrings.runCreatedAtLabel }}</span>
              <span class="meta-value">{{ run.createdAt }}</span>
            </div>
            <div v-if="run.errorCode !== null" class="meta-line">
              <span class="meta-label">{{ AppStrings.runErrorLabel }}</span>
              <span class="meta-value">{{ run.errorCode }}</span>
            </div>
            <template v-if="run.candidateJson && run.candidateJson.trim().length > 0">
              <p class="candidate-title">{{ AppStrings.runCandidateTitle }}</p>
              <pre class="candidate-box">{{ prettyJson(run.candidateJson) ?? run.candidateJson }}</pre>
            </template>
          </template>

          <p v-if="runError !== null" class="run-error">{{ runError }}</p>
        </div>

        <Hairline />
        <div class="evidence">
          <div class="section-label">
            <AppIcon name="chart-pie" :size="13" color="var(--text)" />
            <span>{{ AppStrings.evidenceChain }}</span>
          </div>
          <AppEmptyState
            icon="inbox"
            :title="AppStrings.evidenceEmptyTitle"
            :description="AppStrings.evidenceEmptyBody"
            compact
          />
        </div>
      </div>
    </div>

    <CreateTaskDialog v-if="createTaskOpen" @close="onCreateTaskClose" />
  </div>
</template>

<style scoped>
.workspace {
  display: flex;
  flex-direction: column;
  min-height: 0;
  height: 100%;
  background: var(--surface);
}

.workspace.in-dialog {
  border-radius: var(--radius-card);
  overflow: hidden;
}

.workspace-header {
  display: flex;
  align-items: center;
  gap: 7px;
  padding: 8px 8px 8px 13px;
  flex: none;
}

.workspace-title {
  flex: 1;
  font-size: 15px;
  font-weight: 600;
}

.selector-loading {
  display: flex;
  justify-content: center;
  padding: 18px 0;
}

.selector-error {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 8px 8px 8px 14px;
  font-size: 15px;
}

.selector-error span {
  flex: 1;
  min-width: 0;
  overflow: hidden;
  text-overflow: ellipsis;
  display: -webkit-box;
  -webkit-line-clamp: 2;
  -webkit-box-orient: vertical;
}

.selector-wrap {
  padding: 8px 11px;
}

.selector {
  display: flex;
  align-items: center;
  padding: 0 9px;
  border-radius: var(--radius-small);
  background: var(--fill);
}

.selector-input {
  flex: 1;
  min-width: 0;
  padding: 7px 0;
  font-size: 14.5px;
  appearance: none;
  background: transparent;
  border: none;
  outline: none;
}

.selector:focus-within {
  background: var(--fill-strong);
}

.workspace-body {
  flex: 1;
  min-height: 0;
  display: flex;
  flex-direction: column;
}

.body-loading {
  flex: 1;
  display: flex;
  align-items: center;
  justify-content: center;
}

.detail-scroll {
  flex: 1;
  min-height: 0;
  overflow-y: auto;
  padding: 12px 14px 20px;
}

.detail-head {
  display: flex;
  align-items: center;
  gap: 8px;
}

.detail-title {
  flex: 1;
  min-width: 0;
  font-size: 15.5px;
  font-weight: 600;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.detail-meta {
  margin-top: 2px;
  font-family: var(--font-mono);
  font-size: 13px;
  color: var(--text-tertiary);
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.section-label {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  font-size: 14px;
  font-weight: 600;
}

.detail-scroll .section-label {
  margin-top: 14px;
  margin-bottom: 6px;
}

.request-box {
  padding: 9px;
  border-radius: var(--radius-small);
  background: var(--fill);
  font-size: 14.5px;
  line-height: 1.55;
  white-space: pre-wrap;
  word-break: break-word;
  user-select: text;
}

.detail-actions {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin-top: 10px;
}

.manual-hint {
  margin-top: 6px;
  font-size: 13.5px;
  color: var(--text-tertiary);
}

.run-section {
  padding: 11px 0;
}

.section-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.run-empty {
  margin-top: 8px;
  font-size: 14.5px;
  color: var(--text);
}

.run-head {
  display: flex;
  align-items: center;
  gap: 8px;
  margin-top: 8px;
}

.run-id {
  flex: 1;
  min-width: 0;
  font-family: var(--font-mono);
  font-size: 13px;
  color: var(--text-tertiary);
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.text-button.small {
  min-height: 26px;
  padding: 0 6px;
  font-size: 14px;
}

.meta-line {
  display: flex;
  gap: 4px;
  padding: 2px 0;
  font-size: 14.5px;
}

.meta-label {
  width: 64px;
  flex: none;
  color: var(--text-secondary);
  font-size: 14px;
  line-height: 1.7;
}

.meta-value {
  flex: 1;
  min-width: 0;
  word-break: break-word;
}

.candidate-title {
  margin-top: 8px;
  font-size: 14px;
  font-weight: 600;
}

.candidate-box {
  margin: 5px 0 0;
  padding: 8px;
  border-radius: var(--radius-small);
  background: var(--fill);
  font-family: var(--font-mono);
  font-size: 13.5px;
  line-height: 1.5;
  max-height: 240px;
  overflow: auto;
  white-space: pre-wrap;
  word-break: break-word;
  user-select: text;
}

.run-error {
  margin-top: 8px;
  font-size: 14.5px;
  color: var(--error);
}

.evidence {
  padding: 11px 0;
}
</style>
