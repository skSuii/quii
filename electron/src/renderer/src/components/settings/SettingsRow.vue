<script setup lang="ts">
import AppIcon from '../icons/AppIcon.vue'
import AppIconTile from '../ui/AppIconTile.vue'

const props = withDefaults(
  defineProps<{
    icon: string
    title: string
    subtitle?: string
    destructive?: boolean
    clickable?: boolean
  }>(),
  { subtitle: undefined, destructive: false, clickable: false }
)

const emit = defineEmits<{ click: [] }>()
</script>

<template>
  <div
    class="settings-row"
    :class="{ clickable }"
    :role="clickable ? 'button' : undefined"
    :tabindex="clickable ? 0 : undefined"
    @click="clickable && emit('click')"
    @keydown.enter="clickable && emit('click')"
  >
    <AppIconTile
      :icon="icon"
      :size="26"
      :radius="6"
      :color="destructive ? 'var(--error)' : 'var(--text)'"
    />
    <div class="row-text">
      <p class="row-title" :class="{ destructive }">{{ title }}</p>
      <p v-if="subtitle" class="row-subtitle">{{ subtitle }}</p>
    </div>
    <div v-if="$slots.trailing" class="row-trailing">
      <slot name="trailing" />
    </div>
    <AppIcon
      v-else-if="clickable"
      name="right"
      :size="12"
      color="color-mix(in srgb, var(--text-secondary) 60%, transparent)"
    />
  </div>
</template>

<style scoped>
.settings-row {
  display: flex;
  align-items: center;
  gap: 11px;
  padding: 11px 13px;
  min-width: 0;
}

.settings-row.clickable {
  cursor: pointer;
  transition: background var(--motion-fast) var(--ease-standard);
}

.settings-row.clickable:hover {
  background: color-mix(in srgb, var(--text) 3%, transparent);
}

.row-text {
  flex: 1;
  min-width: 0;
}

.row-title {
  font-size: 15.5px;
  font-weight: 500;
  color: var(--text);
}

.row-title.destructive {
  color: var(--error);
}

.row-subtitle {
  margin-top: 1px;
  font-size: 14px;
  line-height: 1.5;
  color: var(--text-secondary);
}

.row-trailing {
  max-width: 360px;
  min-width: 0;
  display: flex;
  align-items: center;
  justify-content: flex-end;
  flex-wrap: wrap;
  gap: 7px;
}

@media (max-width: 640px) {
  .settings-row {
    flex-wrap: wrap;
  }

  .row-trailing {
    width: 100%;
    max-width: none;
    justify-content: flex-start;
    padding-left: 37px;
  }
}
</style>
