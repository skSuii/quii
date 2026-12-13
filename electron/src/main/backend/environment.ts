/** 运行环境变量（Electron 主进程直接读取 process.env）。 */

export function environment(): Record<string, string | undefined> {
  return process.env
}
