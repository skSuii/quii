/** 轻量提示条：替代 Flutter 的 SnackBar，在窗口底部短暂出现。 */

import { ref } from 'vue'

export interface ToastItem {
  id: number
  message: string
}

class ToastManager {
  static readonly instance = new ToastManager()
  readonly items = ref<ToastItem[]>([])
  private sequence = 0

  private constructor() {}

  show(message: string): void {
    const id = ++this.sequence
    this.items.value = [...this.items.value, { id, message }]
    window.setTimeout(() => this.dismiss(id), 3200)
  }

  dismiss(id: number): void {
    this.items.value = this.items.value.filter((item) => item.id !== id)
  }
}

export { ToastManager }
