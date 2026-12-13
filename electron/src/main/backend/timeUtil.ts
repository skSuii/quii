/** 时间与 trace_id 工具：统一 ISO 8601 UTC（毫秒精度）。 */

let sequence = 0

function formatInstant(instant: Date): string {
  return instant.toISOString().replace(/\.(\d{3})Z$/, '.$1Z')
}

export function nowIso8601(): string {
  return formatInstant(new Date())
}

export function iso8601AfterSeconds(seconds: number): string {
  return formatInstant(new Date(Date.now() + seconds * 1000))
}

export function iso8601MillisAgo(milliseconds: number): string {
  return formatInstant(new Date(Date.now() - milliseconds))
}

/** 生成 `run_20261211_0001` 形式的 trace_id。 */
export function newTraceId(prefix: string): string {
  const current = sequence % 10000
  sequence = (sequence + 1) % 10000
  const now = new Date()
  const day =
    `${now.getUTCFullYear()}`.padStart(4, '0') +
    `${now.getUTCMonth() + 1}`.padStart(2, '0') +
    `${now.getUTCDate()}`.padStart(2, '0')
  return `${prefix}_${day}_${`${current}`.padStart(4, '0')}`
}
