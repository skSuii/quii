import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/ui/apple_controls.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/llm/llm_config_manager.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/manager/chat_history_manager.dart';
import 'package:quote/manager/theme_manager.dart';
import 'package:quote/pages/shell/shell_section.dart';
import 'package:quote/theme/design_system.dart';
import 'package:quote/util/conversation_exporter.dart';

enum _ConversationAction { pin, rename, export, delete }

/// 常驻侧边栏：全局导航 + 会话列表 + 状态与设置入口。
///
/// 设计参考 macOS App 的侧边栏：低对比底色、强调色选中态、分组标题与
/// 只在本行悬停时出现的操作按钮。
class ChatSidebar extends StatefulWidget {
  const ChatSidebar({
    super.key,
    required this.activeId,
    required this.onSelect,
    required this.onNew,
    required this.onDelete,
    required this.onWorkbench,
    required this.onSettings,
    this.section = ShellSection.chat,
    this.onSectionSelected,
    this.onOpenCommandPalette,
    this.inDrawer = false,
  });

  final String? activeId;
  final ValueChanged<ChatConversation> onSelect;
  final VoidCallback onNew;
  final ValueChanged<ChatConversation> onDelete;
  final VoidCallback onWorkbench;
  final VoidCallback onSettings;
  final ShellSection section;
  final ValueChanged<ShellSection>? onSectionSelected;
  final VoidCallback? onOpenCommandPalette;
  final bool inDrawer;

  @override
  State<ChatSidebar> createState() => _ChatSidebarState();
}

class _ChatSidebarState extends State<ChatSidebar> {
  final TextEditingController _search = TextEditingController();
  void _onSearchChanged() => setState(() {});

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _search
      ..removeListener(_onSearchChanged)
      ..dispose();
    super.dispose();
  }

  void _selectSection(ShellSection section) {
    final callback = widget.onSectionSelected;
    if (callback != null) {
      callback(section);
      return;
    }
    if (section == ShellSection.workbench) widget.onWorkbench();
  }

  Future<void> _rename(ChatConversation conversation) async {
    final controller = TextEditingController(text: conversation.title);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.renameConversation),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(hintText: '输入新的会话名称'),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text(AppStrings.confirmAction),
          ),
        ],
      ),
    );
    controller.dispose();
    final title = result?.trim();
    if (title == null || title.isEmpty) return;
    ChatHistoryManager.instance.rename(conversation.id, title);
  }

  Future<void> _export(ChatConversation conversation) async {
    try {
      final path = await exportConversationMarkdown(conversation);
      if (!mounted) return;
      _toast('${AppStrings.exportConversationSuccess} · $path');
    } catch (error) {
      if (!mounted) return;
      _toast('${AppStrings.exportConversationFailed}：$error');
    }
  }

  Future<void> _confirmDelete(ChatConversation conversation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.deleteConversationTitle),
        content: const Text(AppStrings.deleteConversationBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text(AppStrings.deleteAction),
          ),
        ],
      ),
    );
    if (confirmed == true) widget.onDelete(conversation);
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: widget.inDrawer ? double.infinity : 292,
      decoration: BoxDecoration(
        color: AppPalette.sidebar(isDark),
        border: Border(
          right: BorderSide(
            color: widget.inDrawer
                ? Colors.transparent
                : AppPalette.hairline(isDark),
            width: 0.8,
          ),
        ),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurface,
                        fontSize: 12,
                      ),
                      decoration: InputDecoration(
                        hintText: AppStrings.searchChats,
                        hintStyle: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                          fontSize: 12,
                        ),
                        prefixIcon: Padding(
                          padding: const EdgeInsets.only(left: 3, right: 1),
                          child: AppIcon(
                            AppIcons.search,
                            size: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 24,
                          minHeight: 24,
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        fillColor: isDark
                            ? const Color(0xFF202024)
                            : Colors.white.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                  if (!widget.inDrawer) ...[
                    const SizedBox(width: 6),
                    SoftIconButton(
                      icon: AppIcons.command,
                      tooltip: AppStrings.commandTooltip,
                      onTap: widget.onOpenCommandPalette,
                      size: 30,
                      iconSize: 15,
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
              child: Text(
                AppStrings.workspaceSection,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                  letterSpacing: 0.4,
                ),
              ),
            ),
            _NavRow(
              icon: ShellSection.overview.icon,
              label: ShellSection.overview.label,
              selected: widget.section == ShellSection.overview,
              onTap: () => _selectSection(ShellSection.overview),
            ),
            _NavRow(
              icon: ShellSection.chat.icon,
              label: ShellSection.chat.label,
              selected: widget.section == ShellSection.chat,
              onTap: () => _selectSection(ShellSection.chat),
            ),
            _NavRow(
              icon: ShellSection.workbench.icon,
              label: ShellSection.workbench.label,
              selected: widget.section == ShellSection.workbench,
              onTap: () => _selectSection(ShellSection.workbench),
              tooltip: AppStrings.switchToWorkbench,
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 10, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      AppStrings.recentChats,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  SoftIconButton(
                    icon: AppIcons.add,
                    tooltip: AppStrings.newChat,
                    onTap: widget.onNew,
                    size: 26,
                    iconSize: 14,
                  ),
                ],
              ),
            ),
            Expanded(child: _buildList()),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: _ModelStatus(onTap: widget.onSettings),
            ),
            const Hairline(indent: 12, endIndent: 12),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
              child: Column(
                children: [
                  _SideAction(
                    icon: AppIcons.settings,
                    label: AppStrings.settings,
                    onTap: widget.onSettings,
                  ),
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: ThemeManager.instance,
                    builder: (context, mode, _) {
                      final dark = ThemeManager.instance.isDarkModeOf(context);
                      return _SideAction(
                        icon: dark ? AppIcons.lightMode : AppIcons.darkMode,
                        label: dark
                            ? AppStrings.lightTheme
                            : AppStrings.darkTheme,
                        onTap: () => ThemeManager.instance.toggle(),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList() {
    final query = _search.text.trim().toLowerCase();
    return ValueListenableBuilder<List<ChatConversation>>(
      valueListenable: ChatHistoryManager.instance,
      builder: (context, _, _) {
        final conversations = ChatHistoryManager.instance.sorted.where((item) {
          if (query.isEmpty) return true;
          return item.title.toLowerCase().contains(query) ||
              item.messages.any(
                (message) => message.content.toLowerCase().contains(query),
              );
        }).toList();

        if (conversations.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Center(
              child: Text(
                query.isEmpty
                    ? AppStrings.chatHistoryEmpty
                    : AppStrings.noChatMatches,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
          itemCount: conversations.length,
          itemBuilder: (context, index) {
            final conversation = conversations[index];
            return _ConversationTile(
              conversation: conversation,
              selected: conversation.id == widget.activeId,
              onTap: () => widget.onSelect(conversation),
              onAction: (action) => switch (action) {
                _ConversationAction.pin =>
                  ChatHistoryManager.instance.togglePin(conversation.id),
                _ConversationAction.rename => _rename(conversation),
                _ConversationAction.export => _export(conversation),
                _ConversationAction.delete => _confirmDelete(conversation),
              },
            );
          },
        );
      },
    );
  }
}

class _NavRow extends StatefulWidget {
  const _NavRow({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.tooltip,
  });

  final String icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  State<_NavRow> createState() => _NavRowState();
}

class _NavRowState extends State<_NavRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final row = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          curve: AppMotion.standard,
          height: 34,
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: widget.selected
                ? scheme.primary.withValues(alpha: isDark ? 0.2 : 0.11)
                : _hovered
                ? (isDark
                      ? Colors.white.withValues(alpha: 0.05)
                      : Colors.black.withValues(alpha: 0.035))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.small),
          ),
          child: Row(
            children: [
              AppIcon(
                widget.icon,
                size: 16,
                color: widget.selected
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: widget.selected
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: widget.selected ? scheme.primary : scheme.onSurface,
                  ),
                ),
              ),
              if (widget.selected)
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return widget.tooltip == null
        ? row
        : Tooltip(message: widget.tooltip!, child: row);
  }
}

class _ConversationTile extends StatefulWidget {
  const _ConversationTile({
    required this.conversation,
    required this.selected,
    required this.onTap,
    required this.onAction,
  });

  final ChatConversation conversation;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<_ConversationAction> onAction;

  @override
  State<_ConversationTile> createState() => _ConversationTileState();
}

class _ConversationTileState extends State<_ConversationTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final selected = widget.selected;
    final foreground = selected ? Colors.white : scheme.onSurface;
    final secondary = selected
        ? Colors.white.withValues(alpha: 0.72)
        : scheme.onSurfaceVariant;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          curve: AppMotion.standard,
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primary
                : _hovered
                ? (isDark
                      ? Colors.white.withValues(alpha: 0.05)
                      : Colors.black.withValues(alpha: 0.035))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.small),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (widget.conversation.pinned) ...[
                          AppIcon(AppIcons.pin, size: 10, color: secondary),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            widget.conversation.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 12.5,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: foreground,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${widget.conversation.updatedLabel} · '
                      '${widget.conversation.messageCount} 条',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: secondary,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedOpacity(
                opacity: _hovered || selected ? 1 : 0,
                duration: AppMotion.fast,
                child: PopupMenuButton<_ConversationAction>(
                  tooltip: AppStrings.moreActions,
                  padding: EdgeInsets.zero,
                  iconSize: 15,
                  splashRadius: 14,
                  color: isDark ? const Color(0xFF232326) : Colors.white,
                  position: PopupMenuPosition.under,
                  icon: AppIcon(AppIcons.more, size: 14, color: secondary),
                  onSelected: widget.onAction,
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: _ConversationAction.pin,
                      height: 36,
                      child: _MenuRow(
                        icon: AppIcons.pin,
                        label: widget.conversation.pinned
                            ? AppStrings.unpinConversation
                            : AppStrings.pinConversation,
                      ),
                    ),
                    PopupMenuItem(
                      value: _ConversationAction.rename,
                      height: 36,
                      child: _MenuRow(
                        icon: AppIcons.edit,
                        label: AppStrings.renameAction,
                      ),
                    ),
                    PopupMenuItem(
                      value: _ConversationAction.export,
                      height: 36,
                      child: _MenuRow(
                        icon: AppIcons.download,
                        label: AppStrings.exportConversation,
                      ),
                    ),
                    const PopupMenuDivider(height: 1),
                    PopupMenuItem(
                      value: _ConversationAction.delete,
                      height: 36,
                      child: _MenuRow(
                        icon: AppIcons.trash,
                        label: AppStrings.deleteAction,
                        destructive: true,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    this.destructive = false,
  });

  final String icon;
  final String label;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = destructive ? scheme.error : scheme.onSurface;
    return Row(
      children: [
        AppIcon(icon, size: 14, color: color),
        const SizedBox(width: 9),
        Text(label, style: TextStyle(fontSize: 12.5, color: color)),
      ],
    );
  }
}

class _ModelStatus extends StatelessWidget {
  const _ModelStatus({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return ValueListenableBuilder<LlmConfig>(
      valueListenable: LlmConfigManager.instance,
      builder: (context, config, _) {
        final ready = config.isConfigured;
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : Colors.white.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(AppRadius.small),
                border: Border.all(
                  color: AppPalette.hairline(isDark),
                  width: 0.7,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ready ? scheme.primary : scheme.outline,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      ready ? config.displayName : AppStrings.modelNotReady,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  AppIcon(
                    AppIcons.chevronRight,
                    size: 10,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SideAction extends StatefulWidget {
  const _SideAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final String icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_SideAction> createState() => _SideActionState();
}

class _SideActionState extends State<_SideAction> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: AppMotion.fast,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: _hovered
                ? (isDark
                      ? Colors.white.withValues(alpha: 0.05)
                      : Colors.black.withValues(alpha: 0.035))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.small),
          ),
          child: Row(
            children: [
              AppIcon(widget.icon, size: 15, color: scheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
