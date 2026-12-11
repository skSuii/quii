import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/ui/apple_controls.dart';
import 'package:quote/theme/design_system.dart';

/// 命令面板中的一条操作。
class CommandPaletteEntry {
  const CommandPaletteEntry({
    required this.icon,
    required this.title,
    required this.onSelected,
    this.subtitle,
    this.hint,
    this.group = '操作',
    this.keywords = const <String>[],
  });

  final String icon;
  final String title;
  final String? subtitle;
  final String? hint;
  final String group;
  final List<String> keywords;
  final VoidCallback onSelected;
}

/// 打开 Spotlight 风格的命令面板（Ctrl/⌘ + K）。
Future<void> showCommandPalette(
  BuildContext context, {
  required List<CommandPaletteEntry> entries,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.24),
    builder: (context) => CommandPalette(entries: entries),
  );
}

class CommandPalette extends StatefulWidget {
  const CommandPalette({super.key, required this.entries});

  final List<CommandPaletteEntry> entries;

  @override
  State<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<CommandPalette> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  int _selected = 0;

  @override
  void dispose() {
    _controller.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  List<CommandPaletteEntry> get _filtered {
    final query = _controller.text.trim().toLowerCase();
    if (query.isEmpty) return widget.entries;
    final scored = <({CommandPaletteEntry entry, int score})>[];
    for (final entry in widget.entries) {
      final title = entry.title.toLowerCase();
      final subtitle = (entry.subtitle ?? '').toLowerCase();
      final keywords = entry.keywords.join(' ').toLowerCase();
      var score = 0;
      if (title == query) {
        score = 100;
      } else if (title.startsWith(query)) {
        score = 80;
      } else if (title.contains(query)) {
        score = 60;
      } else if (subtitle.contains(query) || keywords.contains(query)) {
        score = 30;
      }
      if (score > 0) scored.add((entry: entry, score: score));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.map((item) => item.entry).toList();
  }

  void _run(CommandPaletteEntry entry) {
    Navigator.of(context).pop();
    // 等浮层关闭后再执行，避免连续打开两层路由时动画互相打断。
    WidgetsBinding.instance.addPostFrameCallback((_) => entry.onSelected());
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final items = _filtered;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (items.isEmpty) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      setState(() => _selected = (_selected + 1) % items.length);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      setState(() => _selected = (_selected - 1 + items.length) % items.length);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _run(items[_selected.clamp(0, items.length - 1)]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final items = _filtered;
    if (_selected >= items.length) {
      _selected = items.isEmpty ? 0 : items.length - 1;
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      child: Focus(
        onKeyEvent: _onKey,
        child: Container(
          width: 620,
          constraints: const BoxConstraints(maxHeight: 520),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1B1B1E) : Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.sheet),
            border: Border.all(color: AppPalette.hairline(isDark), width: 0.8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.1),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.sheet),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 12, 8),
                  child: Row(
                    children: [
                      AppIcon(
                        AppIcons.search,
                        size: 17,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _searchFocus,
                          autofocus: true,
                          onChanged: (_) => setState(() => _selected = 0),
                          onSubmitted: (_) {
                            if (items.isNotEmpty) _run(items[_selected]);
                          },
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontSize: 15,
                          ),
                          decoration: InputDecoration(
                            hintText: '搜索操作、会话或页面…',
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 12,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const KeyCap(label: 'esc'),
                    ],
                  ),
                ),
                Hairline(),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: AppEmptyState(
                      icon: AppIcons.search,
                      title: '没有匹配的操作',
                      description: '换个关键词试试，或按 esc 关闭。',
                      compact: true,
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final entry = items[index];
                        return _PaletteRow(
                          entry: entry,
                          selected: index == _selected,
                          onHover: () => setState(() => _selected = index),
                          onTap: () => _run(entry),
                        );
                      },
                    ),
                  ),
                Hairline(),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      const KeyCap(label: '↑', compact: true),
                      const SizedBox(width: 3),
                      const KeyCap(label: '↓', compact: true),
                      const SizedBox(width: 6),
                      Text('选择', style: theme.textTheme.labelSmall),
                      const SizedBox(width: 14),
                      const KeyCap(label: '↵', compact: true),
                      const SizedBox(width: 6),
                      Text('打开', style: theme.textTheme.labelSmall),
                      const Spacer(),
                      Text(
                        '${items.length} 个操作',
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PaletteRow extends StatefulWidget {
  const _PaletteRow({
    required this.entry,
    required this.selected,
    required this.onHover,
    required this.onTap,
  });

  final CommandPaletteEntry entry;
  final bool selected;
  final VoidCallback onHover;
  final VoidCallback onTap;

  @override
  State<_PaletteRow> createState() => _PaletteRowState();
}

class _PaletteRowState extends State<_PaletteRow> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return MouseRegion(
      onEnter: (_) => widget.onHover(),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: widget.selected
                ? scheme.primary.withValues(alpha: isDark ? 0.22 : 0.09)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.small),
          ),
          child: Row(
            children: [
              AppIconTile(
                icon: widget.entry.icon,
                size: 28,
                color: widget.selected
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (widget.entry.subtitle != null) ...[
                      const SizedBox(height: 1),
                      Text(
                        widget.entry.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.entry.hint != null) ...[
                const SizedBox(width: 12),
                KeyCap(label: widget.entry.hint!),
              ],
              const SizedBox(width: 4),
              AppIcon(
                AppIcons.chevronRight,
                size: 13,
                color: widget.selected
                    ? scheme.primary
                    : scheme.onSurfaceVariant.withValues(alpha: 0.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
