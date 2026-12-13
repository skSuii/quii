/**
 * 持久化任务队列 + 单进程异步执行器。
 *
 * 状态机：queued → running → succeeded / failed；失败按
 * `min(2^attempts, 8) × 30s` 退避重试，超过上限终止。
 */

import type { WorkerConfig } from './config'
import type { DbRow, QuoteDatabase } from './database'
import { AppError } from './errors'
import * as repo from './repositories'
import { AuditContext, AuditService } from './services'
import {
  iso8601AfterSeconds,
  iso8601MillisAgo,
  newTraceId,
  nowIso8601
} from './timeUtil'

export function retryDelaySeconds(attempts: number): number {
  const exponent = Math.min(3, Math.max(1, attempts))
  return Math.min(8, Math.max(0, 1 << exponent)) * 30
}

export class TaskQueue {
  readonly database: QuoteDatabase
  readonly config: WorkerConfig
  private running = false
  private draining = false

  constructor(database: QuoteDatabase, config: WorkerConfig) {
    this.database = database
    this.config = config
  }

  start(): void {
    if (this.running) return
    this.recoverStale()
    this.running = true
    this.schedule()
  }

  stop(): void {
    this.running = false
  }

  enqueue(
    kind: string,
    options: { inquiryId?: number | null; queryPlanJson?: string | null } = {}
  ): [number, string] {
    const traceId = newTraceId('run')
    const taskId = this.database.transaction(() =>
      repo.enqueueTask(this.database, {
        traceId,
        kind,
        inquiryId: options.inquiryId ?? null,
        queryPlanJson: options.queryPlanJson ?? null,
        now: nowIso8601()
      })
    )
    this.schedule()
    return [taskId, traceId]
  }

  recoverStale(): number {
    const cutoff = iso8601MillisAgo(
      this.config.heartbeatMs * 2 < 100 ? 100 : this.config.heartbeatMs * 2
    )
    return this.database.transaction(() =>
      repo.recoverStaleTasks(this.database, cutoff)
    )
  }

  private schedule(): void {
    if (!this.running || this.draining) return
    this.draining = true
    void Promise.resolve().then(() => this.drain())
  }

  private async drain(): Promise<void> {
    try {
      while (this.running) {
        const task = this.database.transaction(() =>
          repo.claimTask(this.database, {
            workerId: 'worker-inprocess',
            now: nowIso8601(),
            maxAttempts: this.config.maxAttempts < 1 ? 1 : this.config.maxAttempts
          })
        )
        if (task === null) break
        await this.runTask(task)
        // 让出事件循环，避免大量任务时饿死 UI。
        await new Promise<void>((resolve) => setImmediate(resolve))
      }
    } finally {
      this.draining = false
    }
  }

  /** 测试用：同步处理当前可领取的任务直到队列为空。 */
  async drainOnce(): Promise<void> {
    const wasRunning = this.running
    this.running = true
    await this.drain()
    this.running = wasRunning
  }

  private async runTask(task: DbRow): Promise<void> {
    const started = Date.now()
    let payload = ''
    let error: AppError | null = null
    try {
      payload = executeTask(task)
    } catch (caught) {
      error = caught instanceof AppError
        ? caught
        : AppError.internal('任务执行失败').withCause(String(caught))
    }

    const elapsedMs = Date.now() - started
    const now = nowIso8601()
    const audit = new AuditService(this.database)
    const auditContext = new AuditContext(null, task.trace_id as string)
    const taskId = task.id as number

    this.database.transaction(() => {
      if (error === null) {
        repo.finishTask(this.database, taskId, payload, now, elapsedMs)
        audit.append({
          context: auditContext,
          action: 'task.run',
          objectType: 'task_run',
          objectId: taskId,
          beforeJson: null,
          afterJson: payload,
          result: 'success',
          now
        })
        return
      }

      const attempts = task.attempts as number
      const retryAt =
        attempts < this.config.maxAttempts
          ? iso8601AfterSeconds(retryDelaySeconds(attempts))
          : null
      repo.failTask(this.database, taskId, {
        errorCode: error.code,
        errorMessage: error.message,
        retryAt,
        now
      })
      audit.append({
        context: auditContext,
        action: 'task.run',
        objectType: 'task_run',
        objectId: taskId,
        beforeJson: null,
        afterJson: error.message,
        result: 'failure',
        now
      })
    })
  }
}

/** 当前执行器：analyze 返回查询计划；其余任务为占位实现。 */
export function executeTask(task: DbRow): string {
  const kind = task.kind as string
  const queryPlan = task.query_plan_json
  if (kind === 'analyze') {
    return (queryPlan as string | null) ?? '{}'
  }
  if (kind === 'ocr' || kind === 'import' || kind === 'export') {
    return '{}'
  }
  throw AppError.validation(['kind'], '未知任务类型')
}
