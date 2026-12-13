// @vitest-environment jsdom
import { flushPromises, mount } from '@vue/test-utils'
import { expect, test } from 'vitest'
import { createMemoryHistory, createRouter } from 'vue-router'
import App from '@renderer/App.vue'
import SplashPage from '@renderer/pages/SplashPage.vue'
import HomePage from '@renderer/pages/HomePage.vue'
import { AppStrings } from '@renderer/constants/appConstants'
import { ChatHistoryManager } from '@renderer/managers/chatHistory'
import { installBridge } from './helpers/bridge'

test('Splash 异步加载完成后跳转到 Home', async () => {
  installBridge()
  await ChatHistoryManager.instance.init()

  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: '/', component: SplashPage },
      { path: '/chat', component: HomePage }
    ]
  })
  await router.push('/')
  await router.isReady()

  const wrapper = mount(App, { global: { plugins: [router] } })
  expect(wrapper.text()).toContain(AppStrings.appName)

  // 初始化（模拟 600ms 资源加载）+ 跳转动画完成后应停留在首页。
  await new Promise((resolve) => setTimeout(resolve, 1000))
  await flushPromises()

  expect(router.currentRoute.value.path).toBe('/chat')
  // 首页是聊天模式：问候语空态 + 常驻输入区。
  expect(wrapper.find('.empty-title').exists()).toBe(true)
  expect(wrapper.find('textarea').attributes('placeholder')).toBe(
    AppStrings.inputHint
  )
  wrapper.unmount()
})
