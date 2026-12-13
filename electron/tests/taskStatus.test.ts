import { describe, expect, test } from 'vitest'
import {
  isRunTerminal,
  isTaskCompleted,
  isTaskFailed,
  runStateLabel,
  taskStatusLabel
} from '@renderer/components/work/taskStatus'

describe('任务状态', () => {
  test('任务状态文案与完成 / 失败判定', () => {
    expect(taskStatusLabel('DRAFT')).toBe('草稿')
    expect(taskStatusLabel('analyzing')).toBe('分析中')
    expect(taskStatusLabel('completed')).toBe('已完成')
    expect(taskStatusLabel('failed')).toBe('失败')
    expect(taskStatusLabel('custom')).toBe('custom')

    expect(isTaskCompleted('COMPLETED')).toBe(true)
    expect(isTaskCompleted('done')).toBe(true)
    expect(isTaskCompleted('draft')).toBe(false)
    expect(isTaskFailed('FAILED')).toBe(true)
    expect(isTaskFailed('analyzing')).toBe(false)
  })

  test('运行状态文案与终态判定', () => {
    expect(runStateLabel('queued')).toBe('排队中')
    expect(runStateLabel('running')).toBe('运行中')
    expect(runStateLabel('succeeded')).toBe('成功')
    expect(runStateLabel('failed')).toBe('失败')

    expect(isRunTerminal('succeeded')).toBe(true)
    expect(isRunTerminal('failed')).toBe(true)
    expect(isRunTerminal('running')).toBe(false)
    expect(isRunTerminal('queued')).toBe(false)
  })
})
