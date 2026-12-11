/// 聊天消息的发送方。
enum ChatRole { user, assistant, system }

/// 本地附件：记录文件路径、名称与大小，上传接口接入后可把 [path] 换成远端地址。
class ChatAttachment {
  const ChatAttachment({
    required this.name,
    required this.path,
    required this.size,
  });

  final String name;
  final String path;
  final int size;

  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'path': path,
    'size': size,
  };

  factory ChatAttachment.fromJson(Map<String, Object?> json) {
    return ChatAttachment(
      name: json['name'] as String? ?? '',
      path: json['path'] as String? ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
    );
  }

  String get extension {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  bool get isImage => const <String>{
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'bmp',
  }.contains(extension);

  String get sizeLabel {
    if (size >= 1024 * 1024) {
      return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(size / 1024).toStringAsFixed(0)} KB';
  }
}

/// 一次工具调用的记录：工具名、参数与返回结果。
class ChatToolRecord {
  const ChatToolRecord({
    required this.name,
    required this.arguments,
    this.result = '',
    this.finished = false,
  });

  final String name;

  /// 原始参数 JSON（展示时格式化）。
  final String arguments;

  /// 工具返回结果；调用中为空。
  final String result;
  final bool finished;

  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'arguments': arguments,
    'result': result,
    'finished': finished,
  };

  factory ChatToolRecord.fromJson(Map<String, Object?> json) => ChatToolRecord(
    name: json['name'] as String? ?? '',
    arguments: json['arguments'] as String? ?? '',
    result: json['result'] as String? ?? '',
    finished: json['finished'] == true,
  );
}

/// 一次助手回复的运行统计：token、耗时与调用过的工具。
class ChatStats {
  const ChatStats({
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.cachedTokens = 0,
    this.contextTokens = 0,
    this.durationMs = 0,
    this.tools = const <String>[],
  });

  /// 各轮请求的输入 token 之和。
  final int promptTokens;

  /// 各轮请求的输出 token 之和。
  final int completionTokens;

  /// 输入中命中缓存的部分。
  final int cachedTokens;

  /// 最后一轮请求的输入规模（当前上下文）。
  final int contextTokens;

  /// 从发起到结束的耗时。
  final int durationMs;

  /// 本轮调用过的工具名（按调用顺序）。
  final List<String> tools;

  int get totalTokens => promptTokens + completionTokens;

  Map<String, Object?> toJson() => <String, Object?>{
    'promptTokens': promptTokens,
    'completionTokens': completionTokens,
    'cachedTokens': cachedTokens,
    'contextTokens': contextTokens,
    'durationMs': durationMs,
    'tools': tools,
  };

  factory ChatStats.fromJson(Map<String, Object?> json) {
    final rawTools = json['tools'];
    return ChatStats(
      promptTokens: (json['promptTokens'] as num?)?.toInt() ?? 0,
      completionTokens: (json['completionTokens'] as num?)?.toInt() ?? 0,
      cachedTokens: (json['cachedTokens'] as num?)?.toInt() ?? 0,
      contextTokens: (json['contextTokens'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      tools: rawTools is List
          ? rawTools.whereType<String>().toList(growable: false)
          : const <String>[],
    );
  }
}

/// 一条聊天消息。
///
/// [cardTitle] / [cardDetail] 用于在消息下方挂载业务卡片（结论、任务、报价等），
/// [actionRoute] 是卡片可选的跳转目标（如工作台）。
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
    this.attachments = const <ChatAttachment>[],
    this.cardTitle,
    this.cardDetail,
    this.actionRoute,
    this.actionLabel,
    this.stats,
    this.failed = false,
    this.reasoning = '',
    this.toolRecords = const <ChatToolRecord>[],
  });

  final String id;
  final ChatRole role;
  final String content;
  final DateTime createdAt;
  final List<ChatAttachment> attachments;
  final String? cardTitle;
  final String? cardDetail;
  final String? actionRoute;

  /// 卡片按钮文案；为空时由界面使用默认文案。
  final String? actionLabel;

  /// 生成统计；流式过程中为空，结束时写入。
  final ChatStats? stats;

  /// 生成是否失败（界面据此提供重试入口）。
  final bool failed;

  /// 思考过程（可折叠展示）。
  final String reasoning;

  /// 本轮工具调用记录（含参数与结果）。
  final List<ChatToolRecord> toolRecords;

  /// 更新正文 / 统计 / 失败标记 / 思考过程；其余字段保持不变。
  ChatMessage copyWith({
    String? content,
    ChatStats? stats,
    bool? failed,
    String? reasoning,
    List<ChatToolRecord>? toolRecords,
  }) => ChatMessage(
    id: id,
    role: role,
    content: content ?? this.content,
    createdAt: createdAt,
    attachments: attachments,
    cardTitle: cardTitle,
    cardDetail: cardDetail,
    actionRoute: actionRoute,
    actionLabel: actionLabel,
    stats: stats ?? this.stats,
    failed: failed ?? this.failed,
    reasoning: reasoning ?? this.reasoning,
    toolRecords: toolRecords ?? this.toolRecords,
  );

  String get timeLabel =>
      '${createdAt.hour.toString().padLeft(2, '0')}:'
      '${createdAt.minute.toString().padLeft(2, '0')}';

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'role': role.name,
    'content': content,
    'createdAt': createdAt.toIso8601String(),
    'attachments': attachments.map((item) => item.toJson()).toList(),
    'cardTitle': cardTitle,
    'cardDetail': cardDetail,
    'actionRoute': actionRoute,
    'actionLabel': actionLabel,
    'stats': stats?.toJson(),
    'failed': failed,
    'reasoning': reasoning,
    'toolRecords': toolRecords.map((record) => record.toJson()).toList(),
  };

  factory ChatMessage.fromJson(Map<String, Object?> json) {
    final rawAttachments = json['attachments'];
    return ChatMessage(
      id: json['id'] as String? ?? '',
      role: ChatRole.values.firstWhere(
        (role) => role.name == json['role'],
        orElse: () => ChatRole.system,
      ),
      content: json['content'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      attachments: rawAttachments is List
          ? rawAttachments
                .whereType<Map>()
                .map(
                  (item) =>
                      ChatAttachment.fromJson(Map<String, Object?>.from(item)),
                )
                .toList()
          : const <ChatAttachment>[],
      cardTitle: json['cardTitle'] as String?,
      cardDetail: json['cardDetail'] as String?,
      actionRoute: json['actionRoute'] as String?,
      actionLabel: json['actionLabel'] as String?,
      stats: json['stats'] is Map
          ? ChatStats.fromJson(Map<String, Object?>.from(json['stats'] as Map))
          : null,
      failed: json['failed'] == true,
      reasoning: json['reasoning'] as String? ?? '',
      toolRecords: json['toolRecords'] is List
          ? (json['toolRecords'] as List)
                .whereType<Map>()
                .map(
                  (item) =>
                      ChatToolRecord.fromJson(Map<String, Object?>.from(item)),
                )
                .toList()
          : const <ChatToolRecord>[],
    );
  }
}
