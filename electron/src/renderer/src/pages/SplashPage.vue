<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import { AppRoutes } from '@shared/routes'
import { AppStrings } from '../constants/appConstants'
import { AppManager } from '../managers/appManager'
import { ThemeManager } from '../managers/theme'
import AppIcon from '../components/icons/AppIcon.vue'

const router = useRouter()
const loadError = ref<unknown>(null)

async function load(): Promise<void> {
  try {
    await AppManager.instance.initialize()
    // 启动完成后重新下发主题（原生标题栏在窗口就绪前可能拿不到）。
    ThemeManager.instance.apply()
    await router.replace(AppRoutes.chat)
  } catch (error) {
    loadError.value = error
  }
}

function retry(): void {
  loadError.value = null
  void load()
}

onMounted(() => {
  void load()
})
</script>

<template>
  <div class="splash">
    <div class="glow" aria-hidden="true" />
    <div class="center">
      <div class="intro">
        <div class="brand-mark">
          <AppIcon name="quote" :size="26" color="var(--accent-contrast)" />
        </div>
        <h1 class="app-name">{{ AppStrings.appName }}</h1>
        <p class="subtitle">{{ AppStrings.splashSubtitle }}</p>

        <div class="status-area">
          <div v-if="loadError === null" class="progress">
            <div class="progress-track">
              <span class="progress-bar" />
            </div>
            <p class="loading-text">{{ AppStrings.loadingMessage }}</p>
          </div>
          <div v-else class="error">
            <p class="error-text">
              {{ AppStrings.loadFailed }}：{{ String(loadError) }}
            </p>
            <button type="button" class="secondary-button" @click="retry">
              {{ AppStrings.retry }}
            </button>
          </div>
        </div>
      </div>
    </div>

    <p class="footer">{{ AppStrings.appName }} · {{ AppStrings.version }}</p>
  </div>
</template>

<style scoped>
.splash {
  position: relative;
  height: 100%;
  display: flex;
  align-items: center;
  justify-content: center;
  background: var(--bg);
  overflow: hidden;
}

.glow {
  position: absolute;
  inset: 0;
  background: radial-gradient(
    ellipse 420px 320px at 50% 42%,
    var(--accent-soft),
    transparent 70%
  );
  pointer-events: none;
}

.center {
  position: relative;
  display: flex;
  align-items: center;
  justify-content: center;
}

.intro {
  display: flex;
  flex-direction: column;
  align-items: center;
  animation: splash-intro 720ms var(--ease-decelerate) both;
}

@keyframes splash-intro {
  from {
    opacity: 0;
    transform: translateY(12px);
  }
  to {
    opacity: 1;
    transform: translateY(0);
  }
}

.brand-mark {
  width: 56px;
  height: 56px;
  border-radius: 14px;
  background: var(--accent);
  display: flex;
  align-items: center;
  justify-content: center;
  box-shadow: 0 12px 32px color-mix(in srgb, var(--accent) 22%, transparent);
}

.app-name {
  margin-top: 20px;
  font-size: 28px;
  font-weight: 700;
  letter-spacing: -0.4px;
  line-height: 1.2;
}

.subtitle {
  margin-top: 6px;
  font-family: var(--font-mono);
  font-size: 13px;
  letter-spacing: 2.2px;
  color: var(--text-tertiary);
}

.status-area {
  margin-top: 32px;
}

.progress {
  width: 148px;
  display: flex;
  flex-direction: column;
  align-items: center;
}

.progress-track {
  position: relative;
  width: 100%;
  height: 2px;
  border-radius: 2px;
  background: var(--hairline-strong);
  overflow: hidden;
}

.progress-bar {
  position: absolute;
  left: 0;
  top: 0;
  width: 38%;
  height: 2px;
  border-radius: 2px;
  background: var(--accent);
  animation: progress-line 1400ms var(--ease-standard) infinite;
}

.loading-text {
  margin-top: 12px;
  font-size: 13.5px;
  letter-spacing: 0.2px;
  color: var(--text-tertiary);
}

.error {
  max-width: 360px;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 8px;
}

.error-text {
  text-align: center;
  font-size: 14.5px;
  color: var(--error);
  word-break: break-word;
}

.footer {
  position: absolute;
  left: 0;
  right: 0;
  bottom: 20px;
  text-align: center;
  font-family: var(--font-mono);
  font-size: 13px;
  letter-spacing: 0.5px;
  color: var(--text-tertiary);
}
</style>
