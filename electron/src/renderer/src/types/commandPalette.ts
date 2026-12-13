/** 命令面板中的一条操作。 */
export interface CommandPaletteEntry {
  icon: string
  title: string
  subtitle?: string
  hint?: string
  group?: string
  keywords?: string[]
  onSelected: () => void
}
