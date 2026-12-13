<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import type { ChatAttachment } from '@shared/chat'
import {
  attachmentExtension,
  attachmentIsImage,
  attachmentSizeLabel
} from '@shared/chat'
import { api } from '../../api/client'
import AppIcon from '../icons/AppIcon.vue'

const props = defineProps<{ attachment: ChatAttachment }>()

const dataUrl = ref<string | null>(null)

const extensionIcons: Record<string, string> = {
  pdf: 'file-pdf',
  doc: 'file-doc',
  docx: 'file-doc',
  xls: 'file-excel',
  xlsx: 'file-excel',
  csv: 'file-excel'
}

const icon = computed(
  () => extensionIcons[attachmentExtension(props.attachment)] ?? 'file-doc'
)

onMounted(async () => {
  if (!attachmentIsImage(props.attachment)) return
  try {
    dataUrl.value = await api.readImageDataUrl(props.attachment.path)
  } catch {
    // 文件不存在时退回图标。
  }
})
</script>

<template>
  <div class="attachment-tile">
    <div class="thumb">
      <img v-if="dataUrl" :src="dataUrl" alt="" />
      <AppIcon
        v-else
        :name="attachmentIsImage(attachment) ? 'picture' : icon"
        :size="18"
      />
    </div>
    <div class="meta">
      <span class="name">{{ attachment.name }}</span>
      <span class="size">{{ attachmentSizeLabel(attachment) }}</span>
    </div>
  </div>
</template>

<style scoped>
.attachment-tile {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  padding: 5px 8px 5px 5px;
  border-radius: var(--radius-small);
  background: var(--fill);
  max-width: 250px;
}

.thumb {
  width: 30px;
  height: 30px;
  border-radius: 4px;
  overflow: hidden;
  display: flex;
  align-items: center;
  justify-content: center;
  flex: none;
  color: var(--text-secondary);
}

.thumb img {
  width: 100%;
  height: 100%;
  object-fit: cover;
}

.meta {
  display: flex;
  flex-direction: column;
  min-width: 0;
}

.name {
  font-size: 14px;
  font-weight: 500;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.size {
  font-family: var(--font-mono);
  font-size: 12.5px;
  color: var(--text-tertiary);
}
</style>
