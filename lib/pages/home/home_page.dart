import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:quote/api/api_client.dart';
import 'package:quote/components/attachment_picker.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/manager/mode_manager.dart';
import 'package:quote/pages/home/chat_message.dart';
import 'package:quote/routes/app_routes.dart';

String _iconFor(ChatAttachment attachment) => switch (attachment.extension) {
      'pdf' => 'file-pdf',
      'doc' || 'docx' => 'file-doc',
      'xls' || 'xlsx' || 'csv' => 'file-excel',
      _ => 'file-doc',
    };

/// 「对话」分页：消息流 + 常驻输入区。
///
/// 作为平级分页由主壳层承载，顶栏 Dock 负责与「工作」分页互相切换。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  late final List<ChatMessage> _messages = <ChatMessage>[_welcomeMessage()];

  /// 尚未发送的本地附件。
  final List<ChatAttachment> _pendingAttachments = <ChatAttachment>[];

  bool _generating = false;

  /// 递增令牌：新建会话 / 停止生成时丢弃旧的异步回复。
  int _generationToken = 0;

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  ChatMessage _welcomeMessage() => ChatMessage(
        id: 'welcome',
        role: ChatRole.assistant,
        content: AppStrings.welcomeMessage,
        createdAt: DateTime.now(),
      );

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: AnimationManager.toggleDuration,
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _pickAttachments() async {
    final files = await pickAttachments(context);
    if (files == null || files.isEmpty || !mounted) return;
    setState(() => _pendingAttachments.addAll(files));
  }

  void _send([String? text]) {
    final content = (text ?? _controller.text).trim();
    if (_generating) return;
    if (content.isEmpty && _pendingAttachments.isEmpty) return;

    final attachments = List<ChatAttachment>.from(_pendingAttachments);
    _controller.clear();
    final token = ++_generationToken;
    setState(() {
      _messages.add(
        ChatMessage(
          id: 'user-$token',
          role: ChatRole.user,
          content: content,
          createdAt: DateTime.now(),
          attachments: attachments,
        ),
      );
      _pendingAttachments.clear();
      _generating = true;
    });
    _scrollToBottom();

    if (content == AppStrings.commandAnalyze) {
      _createTask(token, attachments);
    } else {
      _replyLater(content, attachments, token);
    }
  }

  /// 演示用：模拟流式回复。接入真实对话接口后替换此方法即可。
  Future<void> _replyLater(
    String content,
    List<ChatAttachment> attachments,
    int token,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 850));
    if (!mounted || token != _generationToken) return;

    final prefix = attachments.isEmpty
        ? ''
        : '已收到 ${attachments.length} 个附件。';
    final reply = content.startsWith('/')
        ? AppStrings.unsupportedCommand
        : '$prefix${AppStrings.analyzeHint}';
    setState(() {
      _messages.add(
        ChatMessage(
          id: 'assistant-$token',
          role: ChatRole.assistant,
          content: reply,
          createdAt: DateTime.now(),
        ),
      );
      _generating = false;
    });
    _scrollToBottom();
  }

  /// `/analyze`：调用既有桥接接口创建询价任务，并以系统消息反馈结果。
  Future<void> _createTask(int token, List<ChatAttachment> attachments) async {
    final request = <String>[
      '来自聊天模式的询价请求',
      if (attachments.isNotEmpty)
        '附件：${attachments.map((file) => file.name).join(', ')}',
    ].join('\n');

    try {
      final id = await ApiClient.instance.createInquiry(
        sourceChannel: 'chat',
        rawRequest: request,
        sourceTag: AppStrings.commandAnalyze,
      );
      if (!mounted || token != _generationToken) return;
      setState(() {
        _messages.add(
          ChatMessage(
            id: 'task-$token',
            role: ChatRole.system,
            content: '${AppStrings.taskCreated} #$id',
            createdAt: DateTime.now(),
            cardTitle: AppStrings.taskCreated,
            cardDetail: '任务编号 #$id · ${AppStrings.workbenchMode}',
            actionRoute: AppRoutes.work,
          ),
        );
        _generating = false;
      });
    } catch (error) {
      if (!mounted || token != _generationToken) return;
      setState(() {
        _messages.add(
          ChatMessage(
            id: 'task-error-$token',
            role: ChatRole.system,
            content: '${AppStrings.taskFailed}: $error',
            createdAt: DateTime.now(),
          ),
        );
        _generating = false;
      });
    }
    _scrollToBottom();
  }

  void _stop() {
    _generationToken++;
    setState(() => _generating = false);
  }

  void _newChat() {
    _generationToken++;
    setState(() {
      _messages
        ..clear()
        ..add(_welcomeMessage());
      _pendingAttachments.clear();
      _generating = false;
      _controller.clear();
    });
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    // 顶栏由主壳层提供，这里只负责「对话」分页自身的内容。
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              itemCount: _messages.length + (_generating ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == _messages.length) {
                  return const _TypingIndicator();
                }
                final message = _messages[index];
                return switch (message.role) {
                  ChatRole.system => _SystemCard(message: message),
                  _ => _ChatBubble(message: message),
                };
              },
            ),
          ),
          _buildInputArea(),
        ],
      ),
    );
  }

  Widget _buildInputArea() {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ActionChip(
                label: const Text(AppStrings.commandAnalyze),
                onPressed: _generating ? null : () => _send(AppStrings.commandAnalyze),
              ),
              const SizedBox(width: 8),
              ActionChip(
                label: const Text(AppStrings.commandExport),
                onPressed: _generating ? null : () => _send(AppStrings.commandExport),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _newChat,
                icon: AppIcon(AppIcons.add, size: 18),
                label: const Text(AppStrings.newChat),
              ),
            ],
          ),
          if (_pendingAttachments.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final attachment in _pendingAttachments)
                  Chip(
                    avatar: AppIcon(_iconFor(attachment), size: 16),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 180),
                      child: Text(
                        attachment.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    onDeleted: () {
                      setState(() => _pendingAttachments.remove(attachment));
                    },
                    deleteButtonTooltipMessage: AppStrings.removeAttachment,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: AppStrings.addAttachment,
                icon: AppIcon(AppIcons.attach),
                onPressed: _pickAttachments,
              ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: AppStrings.inputHint,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: _generating ? AppStrings.stop : AppStrings.send,
                onPressed: _generating ? _stop : () => _send(),
                style: IconButton.styleFrom(
                  backgroundColor: _generating
                      ? theme.colorScheme.secondaryContainer
                      : theme.colorScheme.primary,
                  foregroundColor: _generating
                      ? theme.colorScheme.onSecondaryContainer
                      : theme.colorScheme.onPrimary,
                ),
                icon: AppIcon(_generating ? AppIcons.stop : AppIcons.send),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isUser = message.role == ChatRole.user;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment:
            isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) _AssistantAvatar(theme: theme),
          if (!isUser) const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment:
                  isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isUser
                        ? theme.colorScheme.primary
                        : theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(16),
                      topRight: const Radius.circular(16),
                      bottomLeft: Radius.circular(isUser ? 16 : 4),
                      bottomRight: Radius.circular(isUser ? 4 : 16),
                    ),
                  ),
                  child: Text(
                    message.content,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: isUser
                          ? theme.colorScheme.onPrimary
                          : theme.colorScheme.onSurface,
                      height: 1.5,
                    ),
                  ),
                ),
                for (final attachment in message.attachments) ...[
                  const SizedBox(height: 6),
                  _AttachmentTile(attachment: attachment),
                ],
                const SizedBox(height: 4),
                Text(
                  message.timeLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({required this.attachment});

  final ChatAttachment attachment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: attachment.isImage
                ? Image.file(
                    File(attachment.path),
                    width: 36,
                    height: 36,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => AppIcon(AppIcons.picture, size: 24),
                  )
                : AppIcon(_iconFor(attachment), size: 28),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 200),
                child: Text(
                  attachment.name,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium,
                ),
              ),
              Text(
                attachment.sizeLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AssistantAvatar extends StatelessWidget {
  const _AssistantAvatar({required this.theme});

  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: 18,
      backgroundColor: theme.colorScheme.primaryContainer,
      child: AppIcon(
        AppIcons.assistant,
        size: 18,
        color: theme.colorScheme.onPrimaryContainer,
      ),
    );
  }
}

class _TypingIndicator extends StatelessWidget {
  const _TypingIndicator();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          _AssistantAvatar(theme: theme),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  AppStrings.thinking,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SystemCard extends StatelessWidget {
  const _SystemCard({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Align(
      alignment: Alignment.center,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Card(
          color: theme.colorScheme.tertiaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AppIcon(
                      message.cardTitle == null
                          ? AppIcons.pending
                          : AppIcons.done,
                      size: 18,
                      color: theme.colorScheme.onTertiaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        message.content,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
                if (message.cardDetail != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    message.cardDetail!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onTertiaryContainer
                          .withValues(alpha: 0.8),
                    ),
                  ),
                ],
                if (message.actionRoute != null) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () {
                        if (message.actionRoute == AppRoutes.work) {
                          // 两个模式现在是平级分页：直接切换，不再压栈。
                          ModeManager.instance.setMode(QuoteMode.workbench);
                        } else if (message.actionRoute != null) {
                          Navigator.of(context).pushNamed(message.actionRoute!);
                        }
                      },
                      icon: AppIcon(AppIcons.chevronRight, size: 18),
                      label: const Text(AppStrings.goToWorkbench),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
