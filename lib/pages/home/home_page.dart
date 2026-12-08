import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:quote/api/api_client.dart';
import 'package:quote/components/animated_enter.dart';
import 'package:quote/components/attachment_picker.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/system_app_bar.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/llm/chat_agent.dart';
import 'package:quote/llm/llm_config_manager.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/llm/openai_client.dart';
import 'package:quote/llm/quote_tools.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/manager/chat_history_manager.dart';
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
  final FocusNode _inputFocus = FocusNode();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  /// 当前对话的持久化 id；为空表示历史尚未恢复完成。
  String? _conversationId;

  /// 已完成的消息；为空时展示引导页而不是一条欢迎气泡。
  final List<ChatMessage> _messages = <ChatMessage>[];

  /// 尚未发送的本地附件。
  final List<ChatAttachment> _pendingAttachments = <ChatAttachment>[];

  bool _generating = false;
  bool _inputFocused = false;

  /// 正在等待模型的首个输出（用于展示「正在整理回复」指示器）。
  bool _awaitingFirstToken = false;

  /// 正在流式增长的助手消息 id；首个文本增量到达时才创建消息。
  String? _streamingAssistantId;

  /// 当前模型请求的订阅；停止生成 / 切换会话时取消。
  StreamSubscription<ChatAgentEvent>? _replySubscription;

  /// 用户是否停留在列表底部：决定新消息是否自动跟随滚动。
  bool _pinnedToBottom = true;

  /// 递增令牌：新建会话 / 停止生成时丢弃旧的异步回复。
  int _generationToken = 0;

  /// 触发自动滚动的距离阈值（像素）：超出视为用户已上滑阅读历史消息。
  static const double _scrollThreshold = 96;

  @override
  void initState() {
    super.initState();
    _inputFocus.addListener(_handleFocusChange);
    _scrollController.addListener(_handleScroll);
    _restoreConversation();
  }

  @override
  void dispose() {
    _replySubscription?.cancel();
    _controller.dispose();
    _inputFocus
      ..removeListener(_handleFocusChange)
      ..dispose();
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (_inputFocused == _inputFocus.hasFocus) return;
    setState(() => _inputFocused = _inputFocus.hasFocus);
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final pinned =
        position.pixels >= position.maxScrollExtent - _scrollThreshold;
    if (pinned == _pinnedToBottom) return;
    setState(() => _pinnedToBottom = pinned);
  }

  /// 滚动到底部；[force] 用于用户主动发送等必须跟随的场景。
  void _scrollToBottom({bool force = false}) {
    if (!force && !_pinnedToBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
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

  /// 引导卡片：把示例填进输入框并把焦点交给用户，而不是直接替用户发送。
  void _fillInput(String text) {
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
    _inputFocus.requestFocus();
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
    _persistConversation();
    _scrollToBottom(force: true);

    if (content == AppStrings.commandAnalyze) {
      _createTask(token, attachments);
    } else if (content == AppStrings.commandExport) {
      _respondCanned(token, AppStrings.exportSoon);
    } else {
      _replyLater(token);
    }
  }

  /// 真实对话：把当前会话发给用户配置的大模型，并流式更新回复。
  ///
  /// 模型可以通过工具创建 / 查询询价任务；工具结果以系统卡片展示。
  Future<void> _replyLater(int token) async {
    final config = LlmConfigManager.instance.value;
    if (!config.isConfigured) {
      if (!mounted || token != _generationToken) return;
      setState(() {
        _messages.add(
          ChatMessage(
            id: 'config-$token',
            role: ChatRole.system,
            content: AppStrings.modelNotConfigured,
            createdAt: DateTime.now(),
            cardTitle: AppStrings.modelNotConfigured,
            cardDetail: AppStrings.modelNotConfiguredDetail,
            actionRoute: AppRoutes.settings,
            actionLabel: AppStrings.openSettings,
          ),
        );
        _generating = false;
      });
      _persistConversation();
      _scrollToBottom();
      return;
    }

    final conversation = _toLlmConversation();
    setState(() {
      _streamingAssistantId = null;
      _awaitingFirstToken = true;
    });

    final agent = ChatAgent();
    _replySubscription = agent
        .run(
          config: config,
          conversation: conversation,
          tools: quoteAgentTools,
          executeTool: QuoteToolExecutor(fileRoot: config.fileRoot).execute,
        )
        .listen(
          (event) => _handleAgentEvent(event, token),
          onError: (Object error) => _failGeneration(token, error),
          onDone: () => _finishGeneration(token),
        );
  }

  /// 把聊天记录转成模型消息；系统卡片不进入上下文，附件只带文件名。
  List<LlmMessage> _toLlmConversation() {
    final result = <LlmMessage>[];
    for (final message in _messages) {
      switch (message.role) {
        case ChatRole.user:
          final names = message.attachments.map((file) => file.name).toList();
          final suffix = names.isEmpty ? '' : '\n[附件：${names.join('、')}]';
          result.add(
            LlmMessage(
              role: LlmRole.user,
              content: '${message.content}$suffix',
            ),
          );
        case ChatRole.assistant:
          if (message.content.trim().isNotEmpty) {
            result.add(
              LlmMessage(role: LlmRole.assistant, content: message.content),
            );
          }
        case ChatRole.system:
          break;
      }
    }
    // 只带最近 30 条，避免上下文无限增长。
    if (result.length > 30) {
      return result.sublist(result.length - 30);
    }
    return result;
  }

  void _handleAgentEvent(ChatAgentEvent event, int token) {
    if (!mounted || token != _generationToken) return;
    switch (event) {
      case AgentTextDelta(:final text):
        setState(() {
          _awaitingFirstToken = false;
          final id = _streamingAssistantId;
          if (id == null) {
            final newId = 'assistant-$token';
            _streamingAssistantId = newId;
            _messages.add(
              ChatMessage(
                id: newId,
                role: ChatRole.assistant,
                content: text,
                createdAt: DateTime.now(),
              ),
            );
          } else {
            final index = _messages.indexWhere((message) => message.id == id);
            if (index >= 0) {
              _messages[index] = _messages[index].copyWith(
                content: '${_messages[index].content}$text',
              );
            }
          }
        });
        _scrollToBottom();
      case AgentToolStarted(:final call):
        setState(() {
          _awaitingFirstToken = false;
          _messages.add(
            ChatMessage(
              id: _runningToolId(token, call),
              role: ChatRole.system,
              content: '正在执行：${call.name}',
              createdAt: DateTime.now(),
            ),
          );
        });
        _scrollToBottom();
      case AgentToolFinished(:final call, :final outcome):
        setState(() {
          _awaitingFirstToken = true;
          _messages.removeWhere(
            (message) => message.id == _runningToolId(token, call),
          );
          if (outcome.cardTitle != null || outcome.actionRoute != null) {
            _messages.add(
              ChatMessage(
                id: 'tool-result-$token-${call.id}',
                role: ChatRole.system,
                content: outcome.cardTitle ?? outcome.content,
                createdAt: DateTime.now(),
                cardTitle: outcome.cardTitle,
                cardDetail: outcome.cardDetail,
                actionRoute: outcome.actionRoute,
                actionLabel: outcome.actionLabel,
              ),
            );
          }
        });
        _persistConversation();
        _scrollToBottom();
      case AgentFinished():
        _finishGeneration(token);
    }
  }

  String _runningToolId(int token, LlmToolCall call) =>
      'tool-running-$token-${call.id}';

  void _finishGeneration(int token) {
    if (!mounted || token != _generationToken || !_generating) return;
    _replySubscription?.cancel();
    _replySubscription = null;
    setState(() {
      _generating = false;
      _awaitingFirstToken = false;
      _streamingAssistantId = null;
    });
    _persistConversation();
  }

  void _failGeneration(int token, Object error) {
    if (!mounted || token != _generationToken) return;
    _replySubscription?.cancel();
    _replySubscription = null;
    final message = error is LlmException ? error.message : '$error';
    setState(() {
      _generating = false;
      _awaitingFirstToken = false;
      final id = _streamingAssistantId;
      _streamingAssistantId = null;
      if (id != null) {
        final index = _messages.indexWhere((item) => item.id == id);
        if (index >= 0) {
          _messages[index] = _messages[index].copyWith(
            content: '${_messages[index].content}\n\n（生成中断：$message）',
          );
        }
      } else {
        _messages.add(
          ChatMessage(
            id: 'error-$token',
            role: ChatRole.system,
            content: '回复失败：$message',
            createdAt: DateTime.now(),
          ),
        );
      }
    });
    _persistConversation();
  }

  /// 不需要模型参与的固定回复（如尚未上线的导出）。
  void _respondCanned(int token, String reply) {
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
      _awaitingFirstToken = false;
    });
    _persistConversation();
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
        sourceChannel: 'chat_export',
        rawRequest: request,
        sourceTag: 'open',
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
      _persistConversation();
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
      _persistConversation();
    }
    _scrollToBottom();
  }

  void _stop() {
    _generationToken++;
    _replySubscription?.cancel();
    _replySubscription = null;
    setState(() {
      _generating = false;
      _awaitingFirstToken = false;
      _streamingAssistantId = null;
    });
    _persistConversation();
  }

  /// 从历史管理器恢复当前会话（应用启动时已完成初始化，此处兜底）。
  Future<void> _restoreConversation() async {
    final manager = ChatHistoryManager.instance;
    await manager.init();
    if (!mounted) return;
    final conversation = manager.active;
    setState(() {
      _conversationId = conversation.id;
      _messages
        ..clear()
        ..addAll(conversation.messages);
    });
    _scrollToBottom(force: true);
  }

  /// 把当前消息写回历史；标题由首条用户消息自动生成。
  void _persistConversation() {
    final id = _conversationId;
    if (id == null) return;
    ChatHistoryManager.instance.saveConversation(id, _messages);
  }

  Future<void> _newChat() async {
    _generationToken++;
    _replySubscription?.cancel();
    _replySubscription = null;
    final conversation = ChatHistoryManager.instance.newConversation();
    setState(() {
      _conversationId = conversation.id;
      _messages.clear();
      _pendingAttachments.clear();
      _generating = false;
      _awaitingFirstToken = false;
      _streamingAssistantId = null;
      _controller.clear();
    });
    _inputFocus.requestFocus();
  }

  Future<void> _switchConversation(ChatConversation conversation) async {
    _generationToken++;
    _replySubscription?.cancel();
    _replySubscription = null;
    ChatHistoryManager.instance.select(conversation.id);
    setState(() {
      _conversationId = conversation.id;
      _messages
        ..clear()
        ..addAll(conversation.messages);
      _pendingAttachments.clear();
      _generating = false;
      _awaitingFirstToken = false;
      _streamingAssistantId = null;
      _controller.clear();
    });
    _scrollToBottom(force: true);
  }

  Future<void> _deleteConversation(ChatConversation conversation) async {
    ChatHistoryManager.instance.delete(conversation.id);
    if (!mounted) return;
    if (_conversationId == conversation.id) {
      final active = ChatHistoryManager.instance.active;
      _generationToken++;
      _replySubscription?.cancel();
      _replySubscription = null;
      setState(() {
        _conversationId = active.id;
        _messages
          ..clear()
          ..addAll(active.messages);
        _pendingAttachments.clear();
        _generating = false;
        _awaitingFirstToken = false;
        _streamingAssistantId = null;
      });
    } else {
      setState(() {});
    }
  }

  void _openWorkbench() {
    Navigator.of(context).pushNamed(AppRoutes.work);
  }

  void _openHistory() {
    _scaffoldKey.currentState?.openEndDrawer();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      key: _scaffoldKey,
      appBar: SystemAppBar(
        title: AppStrings.chatTitle,
        extraActions: [
          IconButton(
            tooltip: AppStrings.chatHistory,
            icon: AppIcon(AppIcons.inbox),
            onPressed: _openHistory,
          ),
          IconButton(
            tooltip: AppStrings.switchToWorkbench,
            icon: AppIcon(AppIcons.workbenchMode),
            onPressed: _openWorkbench,
          ),
        ],
      ),
      endDrawer: _buildHistoryDrawer(),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                if (_messages.isEmpty)
                  _EmptyState(onSuggestion: _fillInput)
                else
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: ListView.builder(
                        controller: _scrollController,
                        padding:
                            const EdgeInsets.fromLTRB(24, 24, 24, 20),
                        itemCount: _messages.length +
                            (_generating && _awaitingFirstToken ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == _messages.length) {
                            return const AnimatedEnter(
                              child: _TypingIndicator(),
                            );
                          }
                          final message = _messages[index];
                          return AnimatedEnter(
                            key: ValueKey<String>(message.id),
                            child: _MessageView(message: message),
                          );
                        },
                      ),
                    ),
                  ),
                // 上滑阅读历史时，提供一键回到底部（不打断阅读，只在需要时出现）。
                Positioned(
                  right: 20,
                  bottom: 12,
                  child: IgnorePointer(
                    ignoring: _pinnedToBottom,
                    child: AnimatedOpacity(
                      opacity: _pinnedToBottom ? 0 : 1,
                      duration: AnimationManager.toggleDuration,
                      child: IconButton(
                        tooltip: AppStrings.scrollToBottom,
                        onPressed: () => _scrollToBottom(force: true),
                        style: IconButton.styleFrom(
                          backgroundColor: theme.colorScheme.surfaceContainerHigh,
                          foregroundColor: theme.colorScheme.onSurfaceVariant,
                          elevation: 1,
                          shadowColor:
                              theme.colorScheme.shadow.withValues(alpha: 0.2),
                        ),
                        icon: RotatedBox(
                          quarterTurns: 1,
                          child: AppIcon(AppIcons.chevronRight, size: 18),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          _buildComposer(),
        ],
      ),
    );
  }

  Widget _buildHistoryDrawer() {
    final theme = Theme.of(context);
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      AppStrings.chatHistory,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: AppStrings.newChat,
                    icon: AppIcon(AppIcons.add),
                    onPressed: () {
                      Navigator.of(context).pop();
                      _newChat();
                    },
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ValueListenableBuilder<List<ChatConversation>>(
                valueListenable: ChatHistoryManager.instance,
                builder: (context, conversations, _) {
                  if (conversations.isEmpty) {
                    return Center(
                      child: Text(
                        AppStrings.chatHistoryEmpty,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: conversations.length,
                    itemBuilder: (context, index) {
                      final conversation = conversations[index];
                      final selected = conversation.id == _conversationId;
                      return ListTile(
                        selected: selected,
                        leading: AppIcon(AppIcons.chatMode, size: 18),
                        title: Text(
                          conversation.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${conversation.messageCount} 条消息 · ${conversation.updatedLabel}',
                        ),
                        trailing: IconButton(
                          tooltip: AppStrings.deleteChat,
                          icon: AppIcon(AppIcons.close, size: 16),
                          onPressed: () => _deleteConversation(conversation),
                        ),
                        onTap: () {
                          Navigator.of(context).pop();
                          _switchConversation(conversation);
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildComposer() {
    final theme = Theme.of(context);

    // 有文本或待发送附件时方可发送；纯附件场景同样可直接发送。
    final canSend =
        _controller.text.trim().isNotEmpty || _pendingAttachments.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: AnimatedContainer(
            duration: AnimationManager.toggleDuration,
            curve: AnimationManager.emphasizedCurve,
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _inputFocused
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
                width: _inputFocused ? 1.4 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: theme.colorScheme.shadow.withValues(alpha: 0.05),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_pendingAttachments.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final attachment in _pendingAttachments)
                          Chip(
                            avatar: AppIcon(_iconFor(attachment), size: 16),
                            label: ConstrainedBox(
                              constraints:
                                  const BoxConstraints(maxWidth: 180),
                              child: Text(
                                attachment.name,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium,
                              ),
                            ),
                            onDeleted: () {
                              setState(() =>
                                  _pendingAttachments.remove(attachment));
                            },
                            deleteButtonTooltipMessage:
                                AppStrings.removeAttachment,
                            backgroundColor:
                                theme.colorScheme.surfaceContainerHigh,
                            side: BorderSide.none,
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ),
                // 输入框上方的新建会话入口：随时开一段干净对话。
                Padding(
                  padding: const EdgeInsets.only(left: 2, top: 2),
                  child: _QuickCommand(
                    icon: AppIcons.add,
                    label: AppStrings.newChat,
                    onPressed: _newChat,
                  ),
                ),
                TextField(
                  focusNode: _inputFocus,
                  controller: _controller,
                  minLines: 1,
                  maxLines: 6,
                  textInputAction: TextInputAction.send,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _send(),
                  style: theme.textTheme.bodyMedium,
                  decoration: InputDecoration(
                    hintText: AppStrings.inputHint,
                    filled: false,
                    isDense: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  ),
                ),
                Row(
                  children: [
                    IconButton(
                      tooltip: AppStrings.addAttachment,
                      icon: AppIcon(AppIcons.attach, size: 20),
                      onPressed: _pickAttachments,
                      visualDensity: VisualDensity.compact,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    _QuickCommand(
                      icon: AppIcons.bolt,
                      label: AppStrings.commandAnalyze,
                      onPressed: _generating
                          ? null
                          : () => _send(AppStrings.commandAnalyze),
                    ),
                    const SizedBox(width: 4),
                    _QuickCommand(
                      icon: AppIcons.export,
                      label: AppStrings.commandExport,
                      onPressed: _generating
                          ? null
                          : () => _send(AppStrings.commandExport),
                    ),
                    const Spacer(),
                    SizedBox(
                      width: 38,
                      height: 38,
                      child: IconButton(
                        tooltip:
                            _generating ? AppStrings.stop : AppStrings.send,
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
                          disabledBackgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                          disabledForegroundColor: theme.colorScheme
                              .onSurfaceVariant
                              .withValues(alpha: 0.5),
                          padding: EdgeInsets.zero,
                        ),
                        icon: AppIcon(
                          _generating ? AppIcons.stop : AppIcons.send,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 空会话引导：品牌标记 + 一句说明 + 可点的示例，比一条「AI 自我介绍」气泡更像产品。
class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onSuggestion});

  final ValueChanged<String> onSuggestion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight:
                  (constraints.maxHeight - 64).clamp(0.0, double.infinity).toDouble(),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.center,
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: AppIcon(
                          AppIcons.brand,
                          size: 26,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      AppStrings.emptyTitle,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      AppStrings.welcomeMessage,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.7,
                      ),
                    ),
                    const SizedBox(height: 28),
                    _SuggestionTile(
                      icon: AppIcons.chatMode,
                      title: AppStrings.suggestionDescribeTitle,
                      subtitle: AppStrings.suggestionDescribeBody,
                      onTap: () =>
                          onSuggestion(AppStrings.suggestionDescribePrompt),
                    ),
                    const SizedBox(height: 8),
                    _SuggestionTile(
                      icon: AppIcons.bolt,
                      title: AppStrings.suggestionAnalyzeTitle,
                      subtitle: AppStrings.suggestionAnalyzeBody,
                      onTap: () => onSuggestion(AppStrings.commandAnalyze),
                    ),
                    const SizedBox(height: 8),
                    _SuggestionTile(
                      icon: AppIcons.export,
                      title: AppStrings.suggestionExportTitle,
                      subtitle: AppStrings.suggestionExportBody,
                      onTap: () => onSuggestion(AppStrings.commandExport),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: AppIcon(
                  icon,
                  size: 16,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              AppIcon(
                AppIcons.chevronRight,
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 输入框下方的小指令入口：保持低对比，不抢输入区的注意力。
class _QuickCommand extends StatelessWidget {
  const _QuickCommand({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final String icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return TextButton.icon(
      onPressed: onPressed,
      icon: AppIcon(icon, size: 14),
      label: Text(label),
      style: TextButton.styleFrom(
        foregroundColor: theme.colorScheme.onSurfaceVariant,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        textStyle: theme.textTheme.labelMedium,
      ),
    );
  }
}

/// 按角色分发消息：用户 / 助手 / 系统卡片。
class _MessageView extends StatelessWidget {
  const _MessageView({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    return switch (message.role) {
      ChatRole.system => _SystemCard(message: message),
      ChatRole.user => _UserMessage(message: message),
      ChatRole.assistant => _AssistantMessage(message: message),
    };
  }
}

/// 用户消息：右对齐的实色气泡，不加渐变与光晕。
class _UserMessage extends StatelessWidget {
  const _UserMessage({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 520),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(4),
              ),
            ),
            child: Text(
              message.content,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onPrimary,
                height: 1.55,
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
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

/// 助手消息：平铺正文 + 轻量署名，不再套「机器人头像 + 气泡」的聊天模板。
class _AssistantMessage extends StatelessWidget {
  const _AssistantMessage({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                AppStrings.assistantName,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                message.timeLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  color:
                      theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            message.content,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.7),
          ),
          for (final attachment in message.attachments) ...[
            const SizedBox(height: 8),
            _AttachmentTile(attachment: attachment),
          ],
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
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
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
                    errorBuilder: (_, _, _) =>
                        AppIcon(AppIcons.picture, size: 24),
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

class _TypingIndicator extends StatelessWidget {
  const _TypingIndicator();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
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

/// 系统消息：任务创建结果等业务反馈，用带图标的窄卡片承载。
class _SystemCard extends StatelessWidget {
  const _SystemCard({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final success = message.cardTitle != null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Align(
        alignment: Alignment.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: success
                        ? theme.colorScheme.primaryContainer
                        : theme.colorScheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: AppIcon(
                    success ? AppIcons.done : AppIcons.pending,
                    size: 16,
                    color: success
                        ? theme.colorScheme.onPrimaryContainer
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        message.content,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (message.cardDetail != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          message.cardDetail!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (message.actionRoute != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: TextButton.icon(
                              onPressed: () {
                                final route = message.actionRoute;
                                if (route != null) {
                                  // 跨系统跳转：压入独立的工作台路由，返回时回到聊天。
                                  Navigator.of(context).pushNamed(route);
                                }
                              },
                              icon: AppIcon(AppIcons.chevronRight, size: 16),
                              label: Text(
                                message.actionLabel ?? AppStrings.goToWorkbench,
                              ),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                minimumSize: const Size(0, 32),
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ),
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
