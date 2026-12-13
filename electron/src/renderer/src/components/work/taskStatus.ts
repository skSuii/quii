/** 任务 / 运行状态的统一文案与语义色（概览与工作台共用）。 */

export function taskStatusLabel(status: string): string {
  switch (status.toLowerCase()) {
    case 'draft':
      return '草稿'
    case 'created':
    case 'new':
      return '已创建'
    case 'analyzing':
      return '分析中'
    case 'completed':
    case 'done':
      return '已完成'
    case 'failed':
      return '失败'
    default:
      return status
  }
}

export function isTaskCompleted(status: string): boolean {
  const value = status.toLowerCase()
  return value.includes('complet') || value.includes('done')
}

export function isTaskFailed(status: string): boolean {
  return status.toLowerCase().includes('fail')
}

export function taskStatusColor(status: string): string {
  if (isTaskFailed(status)) return 'var(--error)'
  if (isTaskCompleted(status)) return 'var(--success)'
  if (status.toLowerCase().includes('analy')) return 'var(--accent)'
  return 'var(--text-secondary)'
}

export function runStateLabel(state: string): string {
  switch (state.toLowerCase()) {
    case 'queued':
      return '排队中'
    case 'running':
      return '运行中'
    case 'succeeded':
      return '成功'
    case 'failed':
      return '失败'
    default:
      return state
  }
}

export function isRunTerminal(state: string): boolean {
  const value = state.toLowerCase()
  return value === 'succeeded' || value === 'failed'
}

export function runStateColor(state: string): string {
  switch (state.toLowerCase()) {
    case 'queued':
      return 'var(--text-secondary)'
    case 'running':
      return 'var(--accent)'
    case 'succeeded':
      return 'var(--success)'
    case 'failed':
      return 'var(--error)'
    default:
      return 'var(--text-secondary)'
  }
}
