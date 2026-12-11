import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quote/api/api_client.dart';
import 'package:quote/components/animated_enter.dart';
import 'package:quote/components/attachment_picker.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/llm/chat_agent.dart';
import 'package:quote/llm/chat_title_generator.dart';
import 'package:quote/llm/llm_client.dart';
import 'package:quote/llm/llm_config_manager.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/llm/quote_tools.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/manager/chat_history_manager.dart';
import 'package:quote/pages/home/chat_details.dart';
import 'package:quote/pages/home/chat_message.dart';
import 'package:quote/pages/home/chat_sidebar.dart';
import 'package:quote/routes/app_routes.dart';

String _compactTokens(int value) {
  if (value < 1000) return '$value';
  final k = value / 1000;
  return k >= 100 ? '${k.toStringAsFixed(0)}k' : '${k.toStringAsFixed(1)}k';
}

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

  /// 当前对话的持久化 id；为空表示历史尚未恢复完成。
  String? _conversationId;

  /// 已完成的消息；为空时展示引导页而不是一条欢迎气泡。
  final List<ChatMessage> _messages = <ChatMessage>[];

  /// 尚未发送的本地附件。
  final List<ChatAttachment> _pendingAttachments = <ChatAttachment>[];

  bool _generating = false;
  bool _inputFocused = false;

  /// 正在等待模型的首个输出（思考或正文）。
  bool _awaitingFirstToken = false;

  /// 正在流式增长的助手消息 id；首个文本增量到达时才创建消息。
  String? _streamingAssistantId;

  /// 当前模型请求的订阅；停止生成 / 切换会话时取消。
  StreamSubscription<ChatAgentEvent>? _replySubscription;

  /// 用户是否停留在列表底部：决定新消息是否自动跟随滚动。
  bool _pinnedToBottom = true;

  /// 递增令牌：新建会话 / 停止生成时丢弃旧的异步回复。
  int _generationToken = 0;

  /// 本次生成的计时与累计统计（token、上下文、工具）。
  final Stopwatch _generationWatch = Stopwatch();

  /// 流式期间每秒刷新一次耗时，让运行详情保持实时。
  Timer? _generationTicker;
  LlmUsage _pendingUsage = const LlmUsage();
  int _pendingContextTokens = 0;
  final List<String> _pendingTools = <String>[];
  final StringBuffer _pendingReasoning = StringBuffer();
  final List<ChatToolRecord> _pendingToolRecords = <ChatToolRecord>[];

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
    _generationTicker?.cancel();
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
    _beginGenerationStats();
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

  /// 重置本次生成的计时与统计。
  void _beginGenerationStats() {
    _generationTicker?.cancel();
    _generationWatch
      ..reset()
      ..start();
    _generationTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _generating) setState(() {});
    });
    _pendingUsage = const LlmUsage();
    _pendingContextTokens = 0;
    _pendingTools.clear();
    _pendingReasoning.clear();
    _pendingToolRecords.clear();
  }

  /// 生成结束 / 中断时停止计时刷新。
  void _stopGenerationTicker() {
    _generationTicker?.cancel();
    _generationTicker = null;
    _generationWatch.stop();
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
          if (message.content.trim().isNotEmpty ||
              message.reasoning.trim().isNotEmpty) {
            result.add(
              LlmMessage(
                role: LlmRole.assistant,
                content: message.content,
                // 思考块只回传给需要它的协议（Anthropic / Gemini），
                // OpenAI 兼容的 toJson 不会带上这个字段。
                reasoning: message.reasoning,
              ),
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
      case AgentReasoningDelta(:final text):
        _pendingReasoning.write(text);
        _updateStreamingMessage(token, reasoning: _pendingReasoning.toString());
        _scrollToBottom();
      case AgentTextDelta(:final text):
        _updateStreamingMessage(token, text: text);
        _scrollToBottom();
      case AgentUsage(:final usage, :final contextTokens):
        // 本地估算随文本增长、服务商真实用量到达时覆盖：两种情况下都实时刷新界面。
        _pendingUsage = usage;
        _pendingContextTokens = contextTokens;
        setState(() {});
      case AgentToolStarted(:final call):
        _pendingTools.add(call.name);
        _pendingToolRecords.add(
          ChatToolRecord(name: call.name, arguments: call.arguments),
        );
        _updateStreamingMessage(
          token,
          toolRecords: List<ChatToolRecord>.from(_pendingToolRecords),
        );
        _scrollToBottom();
      case AgentToolFinished(:final call, :final outcome):
        final index = _pendingToolRecords.lastIndexWhere(
          (record) => record.name == call.name && !record.finished,
        );
        if (index >= 0) {
          _pendingToolRecords[index] = ChatToolRecord(
            name: call.name,
            arguments: call.arguments,
            result: outcome.content,
            finished: true,
          );
        }
        _updateStreamingMessage(
          token,
          toolRecords: List<ChatToolRecord>.from(_pendingToolRecords),
        );
        // 有业务卡片的结果单独展示（任务创建、工作台入口等）。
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
        _persistConversation();
        _scrollToBottom();
      case AgentFinished():
        _finishGeneration(token);
    }
  }

  /// 当前这一轮的统计快照；流式期间也挂在助手消息上实时展示。
  ChatStats _currentGenerationStats() => ChatStats(
    promptTokens: _pendingUsage.promptTokens,
    completionTokens: _pendingUsage.completionTokens,
    cachedTokens: _pendingUsage.cachedTokens,
    contextTokens: _pendingContextTokens,
    durationMs: _generationWatch.elapsedMilliseconds,
    tools: List<String>.unmodifiable(_pendingTools),
  );

  /// 更新（或首次创建）正在流式增长的助手消息。
  void _updateStreamingMessage(
    int token, {
    String? text,
    String? reasoning,
    List<ChatToolRecord>? toolRecords,
  }) {
    setState(() {
      _awaitingFirstToken = false;
      final stats = _currentGenerationStats();
      final id = _streamingAssistantId;
      if (id == null) {
        final newId = 'assistant-$token';
        _streamingAssistantId = newId;
        _messages.add(
          ChatMessage(
            id: newId,
            role: ChatRole.assistant,
            content: text ?? '',
            createdAt: DateTime.now(),
            reasoning: reasoning ?? '',
            toolRecords: toolRecords ?? const <ChatToolRecord>[],
            stats: stats,
          ),
        );
        return;
      }
      final index = _messages.indexWhere((message) => message.id == id);
      if (index >= 0) {
        final current = _messages[index];
        _messages[index] = current.copyWith(
          content: text == null ? null : '${current.content}$text',
          reasoning: reasoning,
          toolRecords: toolRecords,
          stats: stats,
        );
      }
    });
  }

  void _finishGeneration(int token) {
    if (!mounted || token != _generationToken || !_generating) return;
    _replySubscription?.cancel();
    _replySubscription = null;
    _stopGenerationTicker();
    setState(() {
      final id = _streamingAssistantId;
      if (id != null) {
        final index = _messages.indexWhere((item) => item.id == id);
        if (index >= 0) {
          _messages[index] = _messages[index].copyWith(
            stats: ChatStats(
              promptTokens: _pendingUsage.promptTokens,
              completionTokens: _pendingUsage.completionTokens,
              cachedTokens: _pendingUsage.cachedTokens,
              contextTokens: _pendingContextTokens,
              durationMs: _generationWatch.elapsedMilliseconds,
              tools: List<String>.unmodifiable(_pendingTools),
            ),
            reasoning: _pendingReasoning.toString(),
            toolRecords: List<ChatToolRecord>.from(_pendingToolRecords),
          );
        }
      }
      _generating = false;
      _awaitingFirstToken = false;
      _streamingAssistantId = null;
    });
    _persistConversation();
    _maybeGenerateTitle(token);
  }

  /// 首次回复完成时，让模型根据对话内容生成会话标题。
  Future<void> _maybeGenerateTitle(int token) async {
    final id = _conversationId;
    if (id == null) return;
    final conversation = ChatHistoryManager.instance.byId(id);
    if (conversation == null || conversation.modelTitled) return;

    final config = LlmConfigManager.instance.value;
    final messages = _toLlmConversation();
    final title = await generateChatTitle(
      config: config,
      conversation: messages.length > 8
          ? messages.sublist(messages.length - 8)
          : messages,
    );
    if (title == null || !mounted || token != _generationToken) return;
    ChatHistoryManager.instance.rename(id, title, fromModel: true);
  }

  void _failGeneration(int token, Object error) {
    if (!mounted || token != _generationToken) return;
    _replySubscription?.cancel();
    _replySubscription = null;
    _stopGenerationTicker();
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
            failed: true,
            reasoning: _pendingReasoning.toString(),
            toolRecords: List<ChatToolRecord>.from(_pendingToolRecords),
          );
        }
      } else {
        _messages.add(
          ChatMessage(
            id: 'error-$token',
            role: ChatRole.assistant,
            content: '回复失败：$message',
            createdAt: DateTime.now(),
            failed: true,
            reasoning: _pendingReasoning.toString(),
            toolRecords: List<ChatToolRecord>.from(_pendingToolRecords),
          ),
        );
      }
    });
    _persistConversation();
  }

  /// 重试：删除最后一条用户消息之后的失败内容，重新请求模型。
  void _retryLast() {
    if (_generating) return;
    final lastUser = _messages.lastIndexWhere(
      (message) => message.role == ChatRole.user,
    );
    if (lastUser < 0) return;
    final token = ++_generationToken;
    _beginGenerationStats();
    setState(() {
      _messages.removeRange(lastUser + 1, _messages.length);
      _generating = true;
    });
    _persistConversation();
    _replyLater(token);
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
    _stopGenerationTicker();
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
    _stopGenerationTicker();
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
    _stopGenerationTicker();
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
      _stopGenerationTicker();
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 宽窗口下放宽内容区，避免左右留白过多；窄窗口保持可读行宽。
    final windowWidth = MediaQuery.sizeOf(context).width;
    final contentMaxWidth = windowWidth >= 1400
        ? 1080.0
        : windowWidth >= 1000
        ? 960.0
        : 820.0;

    final chatBody = Column(
      children: [
        _buildChatHeader(),
        const Divider(height: 1),
        Expanded(
          child: Stack(
            children: [
              if (_messages.isEmpty)
                _EmptyState(
                  onSuggestion: _fillInput,
                  maxWidth: contentMaxWidth >= 960 ? 620 : 520,
                )
              else
                Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: contentMaxWidth),
                    child: ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                      itemCount:
                          _messages.length +
                          (_generating && _awaitingFirstToken ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == _messages.length) {
                          return const AnimatedEnter(child: _TypingIndicator());
                        }
                        final message = _messages[index];
                        return AnimatedEnter(
                          key: ValueKey<String>(message.id),
                          child: _MessageView(
                            message: message,
                            onRetry: message.failed ? _retryLast : null,
                          ),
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
                        shadowColor: theme.colorScheme.shadow.withValues(
                          alpha: 0.2,
                        ),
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
        _buildComposer(contentMaxWidth),
      ],
    );

    final sidebar = ChatSidebar(
      activeId: _conversationId,
      onSelect: _switchConversation,
      onNew: _newChat,
      onDelete: _deleteConversation,
      onWorkbench: _openWorkbench,
      onSettings: () => Navigator.of(context).pushNamed(AppRoutes.settings),
    );

    return Scaffold(
      // 侧栏常驻，不再提供抽屉入口。
      body: SafeArea(
        child: Row(
          children: <Widget>[
            sidebar,
            Expanded(child: chatBody),
          ],
        ),
      ),
    );
  }

  /// 会话标题栏：显示模型生成的标题，随历史变化自动刷新。
  Widget _buildChatHeader() {
    final theme = Theme.of(context);
    return ValueListenableBuilder<List<ChatConversation>>(
      valueListenable: ChatHistoryManager.instance,
      builder: (context, conversations, _) {
        final conversation = conversations.firstWhere(
          (item) => item.id == _conversationId,
          orElse: () => ChatHistoryManager.instance.active,
        );
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 10),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      conversation.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${conversation.messageCount} 条记录 · '
                      '${AppStrings.statContext} ${_compactTokens(_totalContextTokens)}',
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
      },
    );
  }

  /// 切换思考强度并立即持久化。
  Future<void> _setReasoningEffort(LlmReasoningEffort effort) async {
    final config = LlmConfigManager.instance.value;
    await LlmConfigManager.instance.save(
      config.copyWith(reasoningEffort: effort),
    );
    if (!mounted) return;
    setState(() {});
  }

  /// 当前会话累计的上下文占用（各轮最后一轮输入之和）。
  int get _totalContextTokens => _messages.fold<int>(
    0,
    (sum, message) => sum + (message.stats?.contextTokens ?? 0),
  );

  /// 输入框里展示的运行详情：生成中用实时统计，否则用最近一次完成的统计。
  ChatStats? get _composerStats {
    if (_generating) return _currentGenerationStats();
    for (var index = _messages.length - 1; index >= 0; index--) {
      final stats = _messages[index].stats;
      if (stats != null) return stats;
    }
    return null;
  }

  Widget _buildComposer(double contentMaxWidth) {
    final theme = Theme.of(context);
    final composerStats = _composerStats;

    // 有文本或待发送附件时方可发送；纯附件场景同样可直接发送。
    final canSend =
        _controller.text.trim().isNotEmpty || _pendingAttachments.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: contentMaxWidth),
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
                              constraints: const BoxConstraints(maxWidth: 180),
                              child: Text(
                                attachment.name,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium,
                              ),
                            ),
                            onDeleted: () {
                              setState(
                                () => _pendingAttachments.remove(attachment),
                              );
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
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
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
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // 速度按钮与发送按钮位于输入框右侧、靠右下角。
                    RunDetailsPanel(
                      stats: composerStats ?? const ChatStats(),
                      statsProvider: () =>
                          _composerStats ?? composerStats ?? const ChatStats(),
                      reasoningEffort:
                          LlmConfigManager.instance.value.reasoningEffort,
                      onReasoningEffortChanged: _setReasoningEffort,
                      reasoningEnabled: !_generating,
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 1),
                      child: SizedBox(
                        width: 38,
                        height: 38,
                        child: IconButton(
                          tooltip: _generating
                              ? AppStrings.stop
                              : AppStrings.send,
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
                            disabledForegroundColor: theme
                                .colorScheme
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
                    ),
                  ],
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
                    const Spacer(),
                    Flexible(
                      child: _ModelChip(
                        config: LlmConfigManager.instance.value,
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
  const _EmptyState({required this.onSuggestion, this.maxWidth = 520});

  final ValueChanged<String> onSuggestion;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 64)
                  .clamp(0.0, double.infinity)
                  .toDouble(),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      AppStrings.emptyTitle,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      AppStrings.welcomeMessage,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.7,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      alignment: WrapAlignment.start,
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        _CapabilityChip(
                          icon: AppIcons.bolt,
                          label: AppStrings.capabilityReasoning,
                        ),
                        _CapabilityChip(
                          icon: AppIcons.workbenchMode,
                          label: AppStrings.capabilityTools,
                        ),
                        _CapabilityChip(
                          icon: AppIcons.search,
                          label: AppStrings.capabilitySearch,
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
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

class _CapabilityChip extends StatelessWidget {
  const _CapabilityChip({required this.icon, required this.label});

  final String icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AppIcon(icon, size: 13, color: scheme.onSecondaryContainer),
          const SizedBox(width: 6),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSecondaryContainer,
            ),
          ),
        ],
      ),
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

/// 消息下方的轻量操作（复制 / 重试）。
class _MessageAction extends StatelessWidget {
  const _MessageAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final String icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextButton.icon(
      onPressed: onTap,
      icon: AppIcon(icon, size: 13),
      label: Text(label),
      style: TextButton.styleFrom(
        foregroundColor: theme.colorScheme.onSurfaceVariant,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        textStyle: theme.textTheme.labelSmall,
      ),
    );
  }
}

/// 当前模型信息条：点击进设置页更换。
class _ModelChip extends StatelessWidget {
  const _ModelChip({required this.config});

  final LlmConfig config;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => Navigator.of(context).pushNamed(AppRoutes.settings),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.circle,
              size: 7,
              color: config.isConfigured ? scheme.primary : scheme.outline,
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                config.isConfigured
                    ? config.displayName
                    : AppStrings.modelNotReady,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 4),
            AppIcon(
              AppIcons.settings,
              size: 12,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// 按角色分发消息：用户 / 助手 / 系统卡片。
class _MessageView extends StatelessWidget {
  const _MessageView({required this.message, this.onRetry});

  final ChatMessage message;

  /// 生成失败时的重试入口。
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return switch (message.role) {
      ChatRole.system => _SystemCard(message: message),
      ChatRole.user => _UserMessage(message: message),
      ChatRole.assistant => _AssistantMessage(
        message: message,
        onRetry: onRetry,
      ),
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
  const _AssistantMessage({required this.message, this.onRetry});

  final ChatMessage message;
  final VoidCallback? onRetry;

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
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.7,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (message.reasoning.trim().isNotEmpty) ...[
            ReasoningBlock(text: message.reasoning),
            const SizedBox(height: 2),
          ],
          if (message.content.trim().isNotEmpty)
            MarkdownText(text: message.content),
          if (message.toolRecords.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final record in message.toolRecords)
              ToolCallTile(record: record),
          ],
          if (message.stats != null && message.stats!.contextTokens > 0) ...[
            const SizedBox(height: 8),
            ContextBadge(tokens: message.stats!.contextTokens),
          ],
          if (message.content.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                _MessageAction(
                  icon: AppIcons.add,
                  label: AppStrings.copyReply,
                  onTap: () =>
                      Clipboard.setData(ClipboardData(text: message.content)),
                ),
                if (message.failed)
                  _MessageAction(
                    icon: AppIcons.refresh,
                    label: AppStrings.retryReply,
                    onTap: onRetry,
                  ),
              ],
            ),
          ],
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
            AppStrings.thinkingNow,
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
        curve: Interval(
          index * 0.1,
          index * 0.1 + 0.6,
          curve: Curves.easeInOut,
        ),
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
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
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
