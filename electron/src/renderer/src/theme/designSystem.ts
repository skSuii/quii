/**
 * 设计系统的 TypeScript 侧：强调色与尺寸 / 动效令牌。
 *
 * 颜色令牌本身以 CSS 变量形式定义在 styles/tokens.css，组件不直接写十六进制。
 */

export interface AppAccentOption {
  id: AppAccentId
  label: string
  light: string
  dark: string
}

export const AppAccentIds = [
  'blue',
  'purple',
  'pink',
  'orange',
  'green',
  'graphite'
] as const
export type AppAccentId = (typeof AppAccentIds)[number]

/** 强调色：所有强调色都提供浅色 / 深色两档，保证两种外观下对比度一致。 */
export const AppAccents: AppAccentOption[] = [
  { id: 'blue', label: '蓝色', light: '#2F6FED', dark: '#7AA7FF' },
  { id: 'purple', label: '紫色', light: '#7A4DE0', dark: '#B395FF' },
  { id: 'pink', label: '粉色', light: '#D92D6B', dark: '#FF85AB' },
  { id: 'orange', label: '橙色', light: '#D75C00', dark: '#FFA657' },
  { id: 'green', label: '绿色', light: '#15854A', dark: '#63D69B' },
  { id: 'graphite', label: '石墨', light: '#43434B', dark: '#C2C2CA' }
]

export function accentById(id: string): AppAccentOption {
  return AppAccents.find((accent) => accent.id === id) ?? AppAccents[0]!
}

/** 圆角令牌：连续圆角的近似值。 */
export const AppRadius = {
  small: 6,
  control: 8,
  card: 10,
  panel: 12,
  sheet: 14,
  pill: 999
} as const

/** 间距令牌。 */
export const AppSpacing = {
  xxs: 4,
  xs: 8,
  sm: 12,
  md: 16,
  lg: 24,
  xl: 32,
  xxl: 44
} as const

/** 动效令牌。 */
export const AppMotion = {
  fastMs: 140,
  normalMs: 220,
  slowMs: 320,
  standard: 'cubic-bezier(0.2, 0, 0, 1)',
  decelerate: 'cubic-bezier(0.16, 1, 0.3, 1)',
  spring: 'cubic-bezier(0.34, 1.2, 0.64, 1)'
} as const
