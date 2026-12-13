<script setup lang="ts">
import { ref } from 'vue'
import { AppStrings } from '../../constants/appConstants'
import AppIcon from '../icons/AppIcon.vue'
import AppSpinner from '../ui/AppSpinner.vue'

withDefaults(defineProps<{ text: string; streaming?: boolean }>(), {
  streaming: false
})

const expanded = ref(false)
</script>

<template>
  <div class="reasoning">
    <button type="button" class="header" @click="expanded = !expanded">
      <AppIcon name="lightning" :size="11" color="var(--text)" />
      <span class="title">{{
        streaming ? AppStrings.thinkingNow : AppStrings.thinkingDone
      }}</span>
      <AppSpinner v-if="streaming" :size="11" />
      <AppIcon
        :name="expanded || streaming ? 'up' : 'down'"
        :size="12"
        color="var(--text)"
      />
    </button>
    <div class="collapsible" :class="{ open: expanded || streaming }">
      <div class="inner">
        <pre class="body">{{ text }}</pre>
      </div>
    </div>
  </div>
</template>

<style scoped>
.reasoning {
  margin-bottom: 8px;
  border-radius: var(--radius-control);
  background: var(--surface-low);
  overflow: hidden;
}

.header {
  display: flex;
  align-items: center;
  gap: 6px;
  width: 100%;
  padding: 6px 10px;
}

.title {
  flex: 1;
  text-align: left;
  font-size: 14px;
  font-weight: 500;
  color: var(--text-secondary);
}

.collapsible {
  display: grid;
  grid-template-rows: 0fr;
  transition: grid-template-rows var(--motion-normal) var(--ease-standard);
}

.collapsible.open {
  grid-template-rows: 1fr;
}

.inner {
  overflow: hidden;
  min-height: 0;
}

.body {
  margin: 0;
  padding: 0 10px 10px;
  font-family: var(--font-family);
  font-size: 14.5px;
  line-height: 1.7;
  color: var(--text-secondary);
  white-space: pre-wrap;
  word-break: break-word;
  user-select: text;
}
</style>
