/**
 * renderer 入口：接入持久化后端、恢复各项偏好，再挂载 Vue 应用。
 */

import { createApp } from 'vue'
import App from './App.vue'
import { router } from './router'
import './styles/tokens.css'
import './styles/base.css'
import { IpcStorageBackend, PersistenceManager } from './managers/persistence'
import { ThemeManager } from './managers/theme'
import { AccentManager } from './managers/accent'
import { LlmConfigManager } from './managers/llmConfig'
import { ChatHistoryManager } from './managers/chatHistory'

async function start(): Promise<void> {
  // 优先接入文件持久化，让主题、强调色、模型配置与对话历史跨启动保留。
  PersistenceManager.instance.setBackend(new IpcStorageBackend())
  try {
    await ThemeManager.instance.init()
    await AccentManager.instance.init()
    await LlmConfigManager.instance.init()
    await ChatHistoryManager.instance.init()
  } catch (error) {
    // 本地偏好读取失败不应阻止应用启动。
    console.error('读取本地偏好失败', error)
  }

  createApp(App).use(router).mount('#app')
}

void start()
