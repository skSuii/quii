/**
 * 局域网服务对手机端暴露的接口。
 *
 * 刻意保持为窄接口：HTTP 层只依赖这里，测试可用假实现替换，
 * 生产实现见 backendLanApi.ts。
 */

export interface LanApi {
  health(): Record<string, unknown>
  bootstrap(): Record<string, unknown>
  listInquiries(options?: { limit?: number }): Record<string, unknown>
  getInquiry(id: number): Record<string, unknown> | null
}
