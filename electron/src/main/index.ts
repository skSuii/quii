/**
 * Electron 主进程入口：窗口生命周期、后端宿主与 IPC 注册。
 */

import path from 'node:path'
import { app, BrowserWindow, Menu } from 'electron'
import { IpcChannels } from '@shared/ipc'
import { AppPaths } from './backend/appPaths'
import { BackendHost } from './backendHost'
import { registerIpc } from './ipc'
import { FileStorageBackend } from './managers/persistence'
import {
  ensureDefaultConfig,
  readMigrationSql,
  readPhonePage,
  resourceRoot
} from './resources'

// 与旧版 Flutter 客户端共用同一偏好目录（%APPDATA%/quote），
// 已有的主题、模型配置与对话历史无需迁移。
app.setPath('userData', path.join(app.getPath('appData'), 'quote'))

let mainWindow: BrowserWindow | null = null
let backendHost: BackendHost | null = null
let storage: FileStorageBackend | null = null

async function bootstrap(): Promise<void> {
  const baseDir = app.isPackaged
    ? app.getPath('userData')
    : AppPaths.resolve({
        isPackaged: false,
        executableDir: path.dirname(app.getPath('exe')),
        cwd: process.cwd()
      }).baseDir
  const root = resourceRoot({
    isPackaged: app.isPackaged,
    resourcesPath: process.resourcesPath,
    baseDir
  })
  if (app.isPackaged) ensureDefaultConfig(baseDir, root)

  storage = await FileStorageBackend.open(app.getPath('userData'))
  backendHost = new BackendHost({
    baseDir,
    migrationSql: readMigrationSql(root),
    loadPhonePage: () => readPhonePage(root),
    emitLlmEvent: (event) => {
      mainWindow?.webContents.send(IpcChannels.llmEvent, event)
    }
  })
  registerIpc({
    host: backendHost,
    storage,
    getWindow: () => mainWindow
  })
}

function createWindow(): void {
  mainWindow = new BrowserWindow({
    width: 1280,
    height: 840,
    minWidth: 900,
    minHeight: 600,
    title: 'Quote',
    show: false,
    autoHideMenuBar: true,
    backgroundColor: '#f5f5f7',
    webPreferences: {
      preload: path.join(__dirname, '../preload/index.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true
    }
  })

  mainWindow.on('ready-to-show', () => {
    mainWindow?.show()
  })
  mainWindow.on('closed', () => {
    mainWindow = null
  })
  mainWindow.webContents.once('did-finish-load', () => {
    if (process.env.ELECTRON_RENDERER_URL) {
      console.log('[main] renderer loaded from dev server')
    }
  })
  mainWindow.webContents.on(
    'did-fail-load',
    (_event, code, description, url) => {
      console.error(`[main] renderer failed to load (${code}) ${description}: ${url}`)
    }
  )

  const rendererUrl = process.env.ELECTRON_RENDERER_URL
  if (rendererUrl !== undefined && rendererUrl.length > 0) {
    void mainWindow.loadURL(rendererUrl)
  } else {
    void mainWindow.loadFile(path.join(__dirname, '../renderer/index.html'))
  }
}

app.whenReady().then(async () => {
  // 关闭默认菜单：快捷键由页面自己处理（与旧版客户端一致）。
  Menu.setApplicationMenu(null)
  await bootstrap()
  createWindow()

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow()
  })
})

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit()
})

app.on('before-quit', () => {
  void backendHost?.close()
})
