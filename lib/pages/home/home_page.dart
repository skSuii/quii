import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:quote/api/api_client.dart';
import 'package:quote/components/animated_enter.dart';
import 'package:quote/components/attachment_picker.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/system_app_bar.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/pages/home/chat_message.dart';
import 'package:quote/routes/app_routes.dart';

String _iconFor(ChatAttachment attachment) => switch (attachment.extension) {
      'pdf' => 'file-pdf',
      'doc' || 'docx' => 'file-doc',
      'xls' || 'xlsx' || 'csv' => 'file-excel',
      _ => 'file-doc',
    };

/// 聊天系统：消息流 + 常驻输入区。
///
/// 与工作台系统相互独立，拥有自己的路由（[AppRoutes.chat]）、顶栏与状态；
/// 需要去工作台时通过 [Navigator] 压入 [AppRoutes.work]，返回即回到聊天。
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

  /// 触发自动滚动的距离阈值（像素）：超出视为用户已上滑阅读历史消息。
  static const double _scrollThreshold = 96;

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
      final position = _scrollController.position;
      // 仅在用户停留在底部附近时自动滚动，避免打扰阅读历史消息。
      if (position.pixels > position.maxScrollExtent - _scrollThreshold) return;
      _scrollController.animateTo(
        position.maxScrollExtent,
        duration: AnimationManager.toggleDuration,
        curve: AnimationManager.emphasizedCurve,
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
        ? (content == AppStrings.commandExport
            ? AppStrings.exportSoon
            : AppStrings.unsupportedCommand)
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
    return Scaffold(
      appBar: const SystemAppBar(title: AppStrings.chatTitle),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              itemCount: _messages.length + (_generating ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == _messages.length) {
                  return const AnimatedEnter(child: _TypingIndicator());
                }
                final message = _messages[index];
                return AnimatedEnter(
                  key: ValueKey<String>(message.id),
                  child: switch (message.role) {
                    ChatRole.system => _SystemCard(message: message),
                    _ => _ChatBubble(message: message),
                  },
                );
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

    // 有文本或待发送附件时方可发送；纯附件场景同样可直接发送。
    final canSend =
        _controller.text.trim().isNotEmpty || _pendingAttachments.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.shadow.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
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
                  decoration: const InputDecoration(
                    hintText: AppStrings.inputHint,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: _generating ? AppStrings.stop : AppStrings.send,
                onPressed: _generating
                    ? _stop
                    : (canSend ? () => _send() : null),
                style: IconButton.styleFrom(
                  backgroundColor: _generating
                      ? theme.colorScheme.secondaryContainer
                      : theme.colorScheme.primary,
                  foregroundColor: _generating
                      ? theme.colorScheme.onSecondaryContainer
                      : theme.colorScheme.onPrimary,
                  elevation: 2,
                  shadowColor:
                      theme.colorScheme.primary.withValues(alpha: 0.3),
                  minimumSize: const Size(48, 48),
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
                    // 用户气泡用双色渐变；助手气泡用低对比底色 + 细描边，
                    // 层级更清晰，也不再依赖大块纯色。
                    gradient: isUser
                        ? LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              theme.colorScheme.primary,
                              AppColors.primaryAlt,
                            ],
                          )
                        : null,
                    color: isUser
                        ? null
                        : theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(18),
                      topRight: const Radius.circular(18),
                      bottomLeft: Radius.circular(isUser ? 18 : 5),
                      bottomRight: Radius.circular(isUser ? 5 : 18),
                    ),
                    border: isUser
                        ? null
                        : Border.all(
                            color: theme.colorScheme.outlineVariant
                                .withValues(alpha: 0.5),
                          ),
                    boxShadow: [
                      BoxShadow(
                        color: isUser
                            ? theme.colorScheme.primary.withValues(alpha: 0.18)
                            : theme.colorScheme.shadow.withValues(alpha: 0.05),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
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
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [theme.colorScheme.primary, AppColors.primaryAlt],
        ),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.primary.withValues(alpha: 0.22),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: AppIcon(
        AppIcons.assistant,
        size: 18,
        color: theme.colorScheme.onPrimary,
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
                const _TypingDots(),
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

/// 三个错峰跳动的圆点：比无限旋转的进度条更轻盈，且只有 3 个合成层。
class _TypingDots extends StatefulWidget {
  const _TypingDots();

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  bool _started = false;

  late final List<Animation<double>> _pulses = List.generate(3, (index) {
    return TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.6, end: 1.0), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.6), weight: 1),
    ]).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Interval(index * 0.1, index * 0.1 + 0.6, curve: Curves.easeInOut),
      ),
    );
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!AnimationManager.reducedMotion(context)) _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return RepaintBoundary(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            ScaleTransition(
              scale: _pulses[i],
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ),
          ],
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
                        final route = message.actionRoute;
                        if (route != null) {
                          // 跨系统跳转：压入独立的工作台路由，返回时回到聊天。
                          Navigator.of(context).pushNamed(route);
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
