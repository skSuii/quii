/**
 * Preload：通过 contextBridge 把受控的 IPC 接口暴露给 renderer。
 *
 * 不暴露任何 Node.js 能力；renderer 只能调用这里列出的通道。
 */

import { contextBridge, ipcRenderer } from 'electron'
import { IpcChannels, type ApiResult, type QuoteBridge } from '@shared/ipc'

function invoke<T>(channel: string, ...args: unknown[]): Promise<ApiResult<T>> {
  return ipcRenderer.invoke(channel, ...args) as Promise<ApiResult<T>>
}

const bridge: QuoteBridge = {
  bootstrap: () => invoke(IpcChannels.bootstrap),
  health: () => invoke(IpcChannels.health),
  configInfo: () => invoke(IpcChannels.configInfo),

  listInquiries: (options) => invoke(IpcChannels.inquiryList, options),
  createInquiry: (input) => invoke(IpcChannels.inquiryCreate, input),
  getInquiry: (id) => invoke(IpcChannels.inquiryGet, id),
  analyzeInquiry: (id) => invoke(IpcChannels.inquiryAnalyze, id),
  getTaskRun: (id) => invoke(IpcChannels.taskRunGet, id),

  llmChat: (requestId, payload) =>
    invoke(IpcChannels.llmChatStart, requestId, payload),
  llmStop: (requestId) => invoke(IpcChannels.llmChatStop, requestId),
  onLlmEvent: (listener) => {
    const wrapped = (
      _event: Electron.IpcRendererEvent,
      envelope: Parameters<typeof listener>[0]
    ): void => {
      listener(envelope)
    }
    ipcRenderer.on(IpcChannels.llmEvent, wrapped)
    return () => {
      ipcRenderer.removeListener(IpcChannels.llmEvent, wrapped)
    }
  },
  llmTest: (config) => invoke(IpcChannels.llmTest, config),
  llmGenerateTitle: (config, conversation) =>
    invoke(IpcChannels.llmTitle, config, conversation),

  prefsGet: (key) => invoke(IpcChannels.prefsGet, key),
  prefsSet: (key, value) => invoke(IpcChannels.prefsSet, key, value),
  prefsRemove: (key) => invoke(IpcChannels.prefsRemove, key),
  prefsClear: () => invoke(IpcChannels.prefsClear),

  pickAttachments: () => invoke(IpcChannels.filesPickAttachments),
  resolveAttachments: (paths) =>
    invoke(IpcChannels.filesResolveAttachments, paths),
  readImageDataUrl: (path) => invoke(IpcChannels.filesReadImage, path),

  lanStart: () => invoke(IpcChannels.lanStart),
  lanStop: () => invoke(IpcChannels.lanStop),
  lanState: () => invoke(IpcChannels.lanState),

  windowSetTitle: (title) => invoke(IpcChannels.windowSetTitle, title),
  windowSetTheme: (mode) => invoke(IpcChannels.windowSetTheme, mode),

  exportConversation: (conversation) =>
    invoke(IpcChannels.conversationExport, conversation)
}

if (process.contextIsolated) {
  try {
    contextBridge.exposeInMainWorld('quoteBridge', bridge)
  } catch (error) {
    console.error(error)
  }
} else {
  ;(globalThis as unknown as { quoteBridge: QuoteBridge }).quoteBridge = bridge
}
