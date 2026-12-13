<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import type { ThemeMode } from '../managers/theme'
import { AppStrings } from '../constants/appConstants'
import { AppManager } from '../managers/appManager'
import { AccentManager } from '../managers/accent'
import { LlmConfigManager } from '../managers/llmConfig'
import { ThemeManager } from '../managers/theme'
import { ToastManager } from '../managers/toast'
import { AppAccents } from '../theme/designSystem'
import AppPageHeader from '../components/ui/AppPageHeader.vue'
import AppleSegmentedControl from '../components/ui/AppleSegmentedControl.vue'
import ConfirmDialog from '../components/ui/ConfirmDialog.vue'
import Hairline from '../components/ui/Hairline.vue'
import KeyCap from '../components/ui/KeyCap.vue'
import SoftIconButton from '../components/ui/SoftIconButton.vue'
import AppIcon from '../components/icons/AppIcon.vue'
import SettingsSection from '../components/settings/SettingsSection.vue'
import SettingsCard from '../components/settings/SettingsCard.vue'
import SettingsRow from '../components/settings/SettingsRow.vue'
import ModelSettingsSection from '../components/settings/ModelSettingsSection.vue'
import LanAccessCard from '../components/settings/LanAccessCard.vue'

const router = useRouter()
const theme = ThemeManager.instance
const accent = AccentManager.instance
const resetOpen = ref(false)

const themeSegments = [
  { value: 'system' as ThemeMode, label: AppStrings.systemTheme },
  { value: 'light' as ThemeMode, label: AppStrings.lightTheme },
  { value: 'dark' as ThemeMode, label: AppStrings.darkTheme }
]

const shortcuts = [
  { title: AppStrings.shortcutPalette, keys: 'Ctrl K', icon: 'command' },
  { title: AppStrings.shortcutNewChat, keys: 'Ctrl N', icon: 'message' },
  { title: AppStrings.newTask, keys: 'Ctrl ⇧ N', icon: 'add' },
  { title: AppStrings.shortcutSettings, keys: 'Ctrl ,', icon: 'setting' },
  { title: AppStrings.workspaceOpen, keys: 'Ctrl ⇧ W', icon: 'workbench' }
]

const sections = [
  { id: 'appearance', label: AppStrings.appearanceSection, icon: 'theme' },
  { id: 'shortcuts', label: AppStrings.shortcutsSection, icon: 'keyboard' },
  { id: 'model', label: AppStrings.modelSection, icon: 'robot' },
  { id: 'lan', label: AppStrings.lanSection, icon: 'switch' },
  { id: 'about', label: AppStrings.aboutSection, icon: 'quote' },
  { id: 'data', label: AppStrings.dataSection, icon: 'inbox' }
] as const

const scrollEl = ref<HTMLElement | null>(null)
const activeSection = ref<string>('appearance')

function sectionElement(id: string): HTMLElement | null {
  return document.getElementById(`settings-section-${id}`)
}

function scrollToSection(id: string): void {
  activeSection.value = id
  sectionElement(id)?.scrollIntoView({ behavior: 'smooth', block: 'start' })
}

function onScroll(): void {
  const container = scrollEl.value
  if (container === null) return
  const containerTop = container.getBoundingClientRect().top
  const threshold = containerTop + 80
  let current: string = sections[0].id
  for (const section of sections) {
    const element = sectionElement(section.id)
    if (element !== null && element.getBoundingClientRect().top <= threshold) {
      current = section.id
    }
  }
  activeSection.value = current
}

onMounted(() => {
  scrollEl.value?.addEventListener('scroll', onScroll, { passive: true })
})

onBeforeUnmount(() => {
  scrollEl.value?.removeEventListener('scroll', onScroll)
})

const frameworkStatus = computed(() =>
  AppManager.instance.bootstrapResult.value === null
    ? AppStrings.notInitialized
    : `已就绪 · Schema v${AppManager.instance.bootstrapResult.value.schemaVersion}`
)

async function confirmReset(): Promise<void> {
  resetOpen.value = false
  await theme.setMode('system')
  await accent.reset()
  await LlmConfigManager.instance.reset()
  ToastManager.instance.show(AppStrings.settingsReset)
}

function goBack(): void {
  router.back()
}

// 直接打开设置页时也能拿到启动摘要（已初始化时立即返回）。
void AppManager.instance.initialize().catch(() => undefined)
</script>

<template>
  <div class="settings-page">
    <div class="settings-header">
      <div class="header-inner">
        <AppPageHeader
          :title="AppStrings.settingsHeroTitle"
          :subtitle="AppStrings.settingsHeroBody"
        >
          <template #leading>
            <SoftIconButton
              icon="right"
              tooltip="返回"
              :quarter-turns="2"
              :size="30"
              :icon-size="14"
              @click="goBack"
            />
          </template>
          <template #actions>
            <span class="version-chip">{{ AppStrings.version }}</span>
            <SoftIconButton
              :icon="theme.isDark.value ? 'sun' : 'moon'"
              :tooltip="AppStrings.toggleTheme"
              :size="30"
              :icon-size="14"
              @click="theme.toggle()"
            />
          </template>
        </AppPageHeader>
      </div>
    </div>
    <Hairline />

    <div class="settings-layout">
      <!-- 左侧目录：随滚动高亮当前分组 -->
      <nav class="settings-nav">
        <button
          v-for="section in sections"
          :key="section.id"
          type="button"
          class="nav-item"
          :class="{ active: activeSection === section.id }"
          @click="scrollToSection(section.id)"
        >
          <AppIcon
            :name="section.icon"
            :size="13"
            :color="'var(--text)'"
          />
          <span>{{ section.label }}</span>
        </button>
        <div class="nav-footer">
          <span class="nav-footer-line" />
          <span>{{ AppStrings.appName }} · {{ AppStrings.version }}</span>
        </div>
      </nav>

      <div ref="scrollEl" class="settings-scroll">
        <div class="settings-column">
          <!-- 外观 -->
          <div id="settings-section-appearance" class="anchor">
            <SettingsSection :title="AppStrings.appearanceSection">
              <SettingsCard>
                <SettingsRow icon="theme" :title="AppStrings.themeModeLabel">
                  <template #trailing>
                    <AppleSegmentedControl
                      :segments="themeSegments"
                      :selected="theme.mode.value"
                      expanded
                      @change="(value: ThemeMode) => theme.setMode(value)"
                    />
                  </template>
                </SettingsRow>
                <Hairline :indent="13" :end-indent="13" />
                <SettingsRow
                  icon="star"
                  :title="AppStrings.accentColorLabel"
                  :subtitle="AppStrings.accentColorHint"
                >
                  <template #trailing>
                    <button
                      v-for="option in AppAccents"
                      :key="option.id"
                      type="button"
                      class="accent-dot"
                      :class="{ selected: option.id === accent.accent.value }"
                      :title="option.label"
                      :style="{
                        background: theme.isDark.value ? option.dark : option.light
                      }"
                      @click="accent.setAccent(option.id)"
                    >
                      <AppIcon
                        v-if="option.id === accent.accent.value"
                        name="check"
                        :size="11"
                        color="var(--accent-contrast)"
                      />
                    </button>
                  </template>
                </SettingsRow>
              </SettingsCard>
            </SettingsSection>
          </div>

          <!-- 快捷键 -->
          <div id="settings-section-shortcuts" class="anchor">
            <SettingsSection :title="AppStrings.shortcutsSection">
              <SettingsCard>
                <template v-for="(shortcut, index) in shortcuts" :key="shortcut.title">
                  <Hairline v-if="index > 0" :indent="13" :end-indent="13" />
                  <SettingsRow :icon="shortcut.icon" :title="shortcut.title">
                    <template #trailing>
                      <KeyCap :label="shortcut.keys" />
                    </template>
                  </SettingsRow>
                </template>
                <Hairline :indent="13" :end-indent="13" />
                <div class="shortcuts-hint">
                  <AppIcon name="keyboard" :size="12" color="var(--text)" />
                  <span>{{ AppStrings.shortcutsHint }}</span>
                </div>
              </SettingsCard>
            </SettingsSection>
          </div>

          <!-- 模型服务 -->
          <div id="settings-section-model" class="anchor">
            <SettingsSection :title="AppStrings.modelSection">
              <ModelSettingsSection />
            </SettingsSection>
          </div>

          <!-- 手机访问 -->
          <div id="settings-section-lan" class="anchor">
            <SettingsSection :title="AppStrings.lanSection">
              <LanAccessCard />
            </SettingsSection>
          </div>

          <!-- 关于 -->
          <div id="settings-section-about" class="anchor">
            <SettingsSection :title="AppStrings.aboutSection">
              <SettingsCard>
                <SettingsRow
                  icon="quote"
                  :title="AppStrings.aboutAppName"
                  :subtitle="AppStrings.aboutAppBody"
                >
                  <template #trailing>
                    <span class="value-text">{{ AppStrings.version }}</span>
                  </template>
                </SettingsRow>
                <Hairline :indent="13" :end-indent="13" />
                <SettingsRow icon="lightning" :title="AppStrings.frameworkLabel">
                  <template #trailing>
                    <span class="value-text">{{ frameworkStatus }}</span>
                  </template>
                </SettingsRow>
              </SettingsCard>
            </SettingsSection>
          </div>

          <!-- 数据 -->
          <div id="settings-section-data" class="anchor">
            <SettingsSection :title="AppStrings.dataSection">
              <SettingsCard>
                <SettingsRow
                  icon="refresh"
                  :title="AppStrings.resetSettings"
                  :subtitle="AppStrings.settingsResetHint"
                  destructive
                  clickable
                  @click="resetOpen = true"
                />
                <Hairline :indent="13" :end-indent="13" />
                <SettingsRow
                  icon="inbox"
                  :title="AppStrings.dataLocalTitle"
                  :subtitle="AppStrings.dataLocalBody"
                />
              </SettingsCard>
            </SettingsSection>
          </div>

          <p class="footer-version">
            {{ AppStrings.appName }} · {{ AppStrings.version }} · Electron
          </p>
        </div>
      </div>
    </div>

    <ConfirmDialog
      v-if="resetOpen"
      :title="AppStrings.settingsResetConfirmTitle"
      :body="AppStrings.settingsResetConfirmBody"
      :confirm-label="AppStrings.settingsResetConfirmAction"
      @close="(confirmed: boolean) => (confirmed ? confirmReset() : (resetOpen = false))"
    />
  </div>
</template>

<style scoped>
.settings-page {
  display: flex;
  flex-direction: column;
  height: 100%;
  background: var(--bg);
}

.settings-header {
  padding: 11px 16px 10px;
}

.header-inner {
  max-width: 980px;
  margin: 0 auto;
}

.version-chip {
  padding: 3px 8px;
  border-radius: var(--radius-pill);
  background: var(--fill);
  font-family: var(--font-mono);
  font-size: 13px;
  color: var(--text-tertiary);
}

.settings-layout {
  flex: 1;
  min-height: 0;
  display: flex;
  width: 100%;
  max-width: 980px;
  margin: 0 auto;
  padding: 0 16px;
}

.settings-nav {
  width: 168px;
  flex: none;
  display: flex;
  flex-direction: column;
  gap: 1px;
  padding: 22px 12px 20px 4px;
}

.nav-item {
  display: flex;
  align-items: center;
  gap: 8px;
  height: 30px;
  padding: 0 9px;
  border-radius: var(--radius-small);
  font-size: 15px;
  color: var(--text-secondary);
  text-align: left;
  transition:
    background var(--motion-fast) var(--ease-standard),
    color var(--motion-fast) var(--ease-standard);
}

.nav-item:hover {
  background: color-mix(in srgb, var(--text) 4%, transparent);
  color: var(--text);
}

.nav-item.active {
  background: var(--fill);
  color: var(--text);
  font-weight: 600;
}

.nav-footer {
  margin-top: auto;
  display: flex;
  flex-direction: column;
  gap: 8px;
  padding: 0 9px;
  font-family: var(--font-mono);
  font-size: 12px;
  color: var(--text-tertiary);
}

.nav-footer-line {
  height: 1px;
  background: var(--hairline);
}

.settings-scroll {
  flex: 1;
  min-width: 0;
  min-height: 0;
  overflow-y: auto;
  padding: 22px 4px 40px 20px;
}

.settings-column {
  max-width: 720px;
  display: flex;
  flex-direction: column;
  gap: 26px;
}

.anchor {
  scroll-margin-top: 16px;
}

.accent-dot {
  width: 22px;
  height: 22px;
  border-radius: 50%;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  transition:
    transform var(--motion-fast) var(--ease-standard),
    box-shadow var(--motion-fast) var(--ease-standard);
}

.accent-dot:hover {
  transform: scale(1.08);
}

.accent-dot.selected {
  box-shadow: 0 0 0 2.5px color-mix(in srgb, var(--text) 28%, transparent);
}

.shortcuts-hint {
  display: flex;
  align-items: center;
  gap: 7px;
  padding: 9px 14px 11px;
  font-size: 14px;
  color: var(--text-secondary);
}

.value-text {
  font-family: var(--font-mono);
  font-size: 13.5px;
  color: var(--text-secondary);
  white-space: nowrap;
}

.footer-version {
  margin-top: 4px;
  text-align: center;
  font-family: var(--font-mono);
  font-size: 13px;
  letter-spacing: 0.3px;
  color: var(--text-tertiary);
}

/* 窄窗口：目录变成顶部横向胶囊条，内容区占满。 */
@media (max-width: 760px) {
  .settings-layout {
    flex-direction: column;
    padding: 0;
  }

  .settings-nav {
    width: 100%;
    flex-direction: row;
    gap: 4px;
    overflow-x: auto;
    padding: 10px 16px;
  }

  .nav-item {
    flex: none;
    height: 28px;
    background: var(--fill);
    border-radius: var(--radius-pill);
    font-size: 14px;
  }

  .nav-item.active {
    background: var(--fill-strong);
  }

  .nav-footer {
    display: none;
  }

  .settings-scroll {
    padding: 18px 16px 40px;
  }
}
</style>
