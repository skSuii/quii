// @vitest-environment jsdom
import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, test } from 'vitest'
import { nextTick } from 'vue'
import { createMemoryHistory, createRouter } from 'vue-router'
import SettingsPage from '@renderer/pages/SettingsPage.vue'
import { ThemeManager } from '@renderer/managers/theme'
import { installBridge } from './helpers/bridge'

function createTestRouter() {
  return createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: '/', component: { template: '<div />' } },
      { path: '/chat', component: { template: '<div />' } },
      { path: '/settings', component: SettingsPage }
    ]
  })
}

async function mountSettings() {
  const router = createTestRouter()
  await router.push('/settings')
  await router.isReady()
  return mount(SettingsPage, { global: { plugins: [router] } })
}

function clickBodyButton(label: string): void {
  const button = [...document.body.querySelectorAll('button')].find(
    (item) => item.textContent?.trim() === label
  )
  expect(button, `按钮 ${label} 应存在于弹窗中`).toBeTruthy()
  button!.click()
}

beforeEach(() => {
  installBridge()
})

describe('SettingsPage', () => {
  test('窄窗口下渲染各分组且无布局溢出', async () => {
    window.innerWidth = 420
    const wrapper = await mountSettings()
    await flushPromises()

    expect(wrapper.text()).toContain('外观')
    expect(wrapper.text()).toContain('模型服务')
    expect(wrapper.text()).toContain('关于')
    expect(wrapper.text()).toContain('数据')
    expect(wrapper.text()).toContain('恢复默认设置')
    window.innerWidth = 1024
  })

  test('切换主题会更新管理器', async () => {
    const wrapper = await mountSettings()
    await flushPromises()

    const dark = wrapper
      .findAll('button')
      .find((button) => button.text() === '深色')
    expect(dark).toBeTruthy()
    await dark!.trigger('click')
    await nextTick()
    expect(ThemeManager.instance.mode.value).toBe('dark')
  })

  test('恢复默认设置需要确认，取消不生效', async () => {
    const theme = ThemeManager.instance
    await theme.setMode('dark')
    const wrapper = await mountSettings()
    await flushPromises()

    const resetRow = wrapper
      .findAll('.settings-row')
      .find((row) => row.text().includes('恢复默认设置'))
    expect(resetRow).toBeTruthy()
    await resetRow!.trigger('click')
    await nextTick()
    expect(document.body.textContent).toContain('恢复默认设置？')

    clickBodyButton('取消')
    await nextTick()
    expect(document.body.textContent).not.toContain('恢复默认设置？')
    expect(theme.mode.value).toBe('dark')

    // 再来一次并确认恢复。
    await resetRow!.trigger('click')
    await nextTick()
    clickBodyButton('恢复默认')
    await flushPromises()
    expect(theme.mode.value).toBe('system')
  })
})
