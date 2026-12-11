import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/chat_history_manager.dart';
import 'package:quote/manager/theme_manager.dart';

/// 对话工作区的左侧导航栏。
///
/// 顶部一行是搜索 + 新建，中间是会话列表，底部是工作区动作入口。
/// 不再显示品牌、分组标题或模型状态。
class ChatSidebar extends StatefulWidget {
  const ChatSidebar({
    super.key,
    required this.activeId,
    required this.onSelect,
    required this.onNew,
    required this.onDelete,
    required this.onWorkbench,
    required this.onSettings,
  });

  final String? activeId;
  final ValueChanged<ChatConversation> onSelect;
  final VoidCallback onNew;
  final ValueChanged<ChatConversation> onDelete;
  final VoidCallback onWorkbench;
  final VoidCallback onSettings;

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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: 292,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(
          right: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SizedBox(height: 14),
            // 新建与搜索放在同一行，减少侧栏的纵向占用。
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _search,
                      decoration: InputDecoration(
                        hintText: AppStrings.searchChats,
                        prefixIcon: Padding(
                          padding: const EdgeInsets.only(left: 8, right: 4),
                          child: AppIcon(AppIcons.search, size: 14),
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: AppStrings.newChat,
                    icon: AppIcon(AppIcons.add, size: 18),
                    onPressed: widget.onNew,
                    style: IconButton.styleFrom(
                      backgroundColor: scheme.primaryContainer,
                      foregroundColor: scheme.onPrimaryContainer,
                      minimumSize: const Size(40, 40),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Expanded(child: _buildList()),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: _buildActions(),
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
      builder: (context, conversations, _) {
        final items = conversations.where((conversation) {
          if (query.isEmpty) return true;
          return conversation.title.toLowerCase().contains(query) ||
              conversation.messages.any(
                (message) => message.content.toLowerCase().contains(query),
              );
        }).toList();

        if (items.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                query.isEmpty
                    ? AppStrings.chatHistoryEmpty
                    : AppStrings.noChatMatches,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          itemCount: items.length,
          itemBuilder: (context, index) {
            final conversation = items[index];
            return _ConversationTile(
              conversation: conversation,
              selected: conversation.id == widget.activeId,
              onTap: () => widget.onSelect(conversation),
              onDelete: () => widget.onDelete(conversation),
            );
          },
        );
      },
    );
  }

  /// 侧边栏底部的动作入口，样式与参考图一致：图标 + 文字的一行。
  Widget _buildActions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SideAction(
          icon: AppIcons.workbenchMode,
          label: AppStrings.switchToWorkbench,
          onTap: widget.onWorkbench,
        ),
        _SideAction(
          icon: AppIcons.settings,
          label: AppStrings.settings,
          onTap: widget.onSettings,
        ),
        ValueListenableBuilder<ThemeMode>(
          valueListenable: ThemeManager.instance,
          builder: (context, mode, _) {
            final isDark = ThemeManager.instance.isDarkModeOf(context);
            return _SideAction(
              icon: isDark ? AppIcons.lightMode : AppIcons.darkMode,
              label: isDark ? AppStrings.lightTheme : AppStrings.darkTheme,
              onTap: () => ThemeManager.instance.toggle(),
            );
          },
        ),
      ],
    );
  }
}

class _SideAction extends StatelessWidget {
  const _SideAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final String icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: <Widget>[
            AppIcon(icon, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.conversation,
    required this.selected,
    required this.onTap,
    required this.onDelete,
  });

  final ChatConversation conversation;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    conversation.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? scheme.onPrimaryContainer
                          : scheme.onSurface,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: AppStrings.deleteChat,
                  icon: AppIcon(
                    AppIcons.close,
                    size: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                  onPressed: onDelete,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
