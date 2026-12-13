/** Vitest 全局环境补丁：jsdom 缺失的浏览器 API 用空实现补齐。 */

if (typeof window !== 'undefined') {
  if (typeof window.matchMedia !== 'function') {
    window.matchMedia = (query: string): MediaQueryList =>
      ({
        matches: false,
        media: query,
        onchange: null,
        addListener: () => undefined,
        removeListener: () => undefined,
        addEventListener: () => undefined,
        removeEventListener: () => undefined,
        dispatchEvent: () => false
      }) as unknown as MediaQueryList
  }

  // jsdom 没有实现滚动与剪贴板。
  ;(Element.prototype as unknown as { scrollTo: () => void }).scrollTo =
    () => undefined
  ;(Element.prototype as unknown as { scrollIntoView: () => void }).scrollIntoView =
    () => undefined
  if (navigator.clipboard === undefined) {
    Object.defineProperty(navigator, 'clipboard', {
      value: { writeText: async () => undefined },
      configurable: true
    })
  }
}
