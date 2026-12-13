/**
 * 路由表：启动页、对话主页与设置页。
 *
 * 应用只有一个主页面（对话），工作区是对话内的一部分；设置页用 push 压栈。
 * 使用 hash 历史，打包后以 file:// 加载也能工作。
 */

import { createRouter, createWebHashHistory } from 'vue-router'
import { AppRoutes } from '@shared/routes'
import { AppStrings } from '../constants/appConstants'
import { WindowChromeManager } from '../managers/windowChrome'
import SplashPage from '../pages/SplashPage.vue'
import HomePage from '../pages/HomePage.vue'
import SettingsPage from '../pages/SettingsPage.vue'

export const router = createRouter({
  history: createWebHashHistory(),
  routes: [
    { path: AppRoutes.splash, name: 'splash', component: SplashPage },
    { path: AppRoutes.chat, name: 'chat', component: HomePage },
    { path: AppRoutes.settings, name: 'settings', component: SettingsPage }
  ]
})

const windowTitles: Record<string, string> = {
  [AppRoutes.chat]: AppStrings.appName,
  [AppRoutes.settings]: `${AppStrings.appName} - ${AppStrings.settingsTitle}`
}

router.afterEach((to) => {
  WindowChromeManager.instance.setTitle(
    windowTitles[to.path] ?? AppStrings.appName
  )
})
