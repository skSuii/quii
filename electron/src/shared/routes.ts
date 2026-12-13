/** 应用路由常量：renderer 的页面路径与对话卡片动作标记。 */

export const AppRoutes = {
  splash: '/',
  chat: '/chat',
  settings: '/settings',
  /** 聊天卡片上的动作标记：打开对话内工作区，而不是跳转独立页面。 */
  workspaceAction: 'workspace:open',
  /** 旧版本聊天卡片保存过的工作台跳转；仅为兼容历史消息保留。 */
  legacyWorkAction: '/work'
} as const
