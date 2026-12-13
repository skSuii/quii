<script setup lang="ts">
import { ref, watch } from 'vue'
import QRCode from 'qrcode'
import { AppStrings } from '../../constants/appConstants'
import { LanManager } from '../../managers/lan'
import AppIcon from '../icons/AppIcon.vue'
import AppIconTile from '../ui/AppIconTile.vue'

const lan = LanManager.instance
const qrDataUrl = ref<string | null>(null)

watch(
  () => lan.state.url,
  async (url) => {
    if (url === undefined || url === null || url.length === 0) {
      qrDataUrl.value = null
      return
    }
    try {
      qrDataUrl.value = await QRCode.toDataURL(url, {
        width: 264,
        margin: 1,
        color: { dark: '#000000', light: '#ffffff' }
      })
    } catch {
      qrDataUrl.value = null
    }
  },
  { immediate: true }
)
</script>

<template>
  <div class="lan-card">
    <div class="lan-head">
      <AppIconTile icon="switch" :size="30" />
      <div class="lan-heading">
        <p class="lan-title">{{ AppStrings.lanTitle }}</p>
        <p class="lan-body">{{ AppStrings.lanBody }}</p>
      </div>
      <button
        v-if="lan.state.running"
        type="button"
        class="secondary-button"
        @click="lan.stop()"
      >
        {{ AppStrings.lanStop }}
      </button>
      <button v-else type="button" class="primary-button" @click="lan.start()">
        {{ AppStrings.lanStart }}
      </button>
    </div>

    <p v-if="lan.state.error" class="lan-error">{{ lan.state.error }}</p>

    <div v-if="lan.state.running && lan.state.url" class="lan-detail">
      <div class="qr-box">
        <img v-if="qrDataUrl" :src="qrDataUrl" alt="局域网访问二维码" />
      </div>
      <div class="lan-info">
        <p class="lan-url">{{ lan.state.url }}</p>
        <p class="lan-note">{{ AppStrings.lanFirewallHint }}</p>
        <template v-if="lan.state.urls.length > 1">
          <p class="lan-note">{{ AppStrings.lanUrlHint }}</p>
          <p
            v-for="url in lan.state.urls.slice(1)"
            :key="url"
            class="lan-url secondary"
          >
            {{ url }}
          </p>
        </template>
      </div>
    </div>
  </div>
</template>

<style scoped>
.lan-card {
  padding: 14px;
  border-radius: var(--radius-card);
  background: var(--surface);
  box-shadow: var(--shadow-card);
}

.lan-head {
  display: flex;
  align-items: center;
  gap: 11px;
}

.lan-heading {
  flex: 1;
  min-width: 0;
}

.lan-title {
  font-size: 15.5px;
  font-weight: 500;
}

.lan-body {
  margin-top: 1px;
  font-size: 14px;
  line-height: 1.5;
  color: var(--text-secondary);
}

.lan-error {
  margin-top: 10px;
  font-size: 14px;
  color: var(--error);
  word-break: break-word;
}

.lan-detail {
  display: flex;
  align-items: flex-start;
  gap: 14px;
  margin-top: 14px;
}

.qr-box {
  padding: 9px;
  border-radius: var(--radius-control);
  background: #ffffff;
  flex: none;
}

.qr-box img {
  display: block;
  width: 132px;
  height: 132px;
  image-rendering: pixelated;
}

.lan-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.lan-url {
  font-family: var(--font-mono);
  font-size: 13.5px;
  color: var(--text-secondary);
  word-break: break-all;
  user-select: text;
}

.lan-url.secondary {
  margin-top: -4px;
  color: var(--text-tertiary);
}

.lan-note {
  font-size: 13.5px;
  line-height: 1.5;
  color: var(--text-secondary);
}
</style>
