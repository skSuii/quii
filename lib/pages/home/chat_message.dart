/// 聊天消息的发送方。
enum ChatRole {
  user,
  assistant,
  system,
}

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

  /// 只更新正文（流式回复时逐段替换）；其余字段保持不变。
  ChatMessage copyWith({String? content}) => ChatMessage(
        id: id,
        role: role,
        content: content ?? this.content,
        createdAt: createdAt,
        attachments: attachments,
        cardTitle: cardTitle,
        cardDetail: cardDetail,
        actionRoute: actionRoute,
        actionLabel: actionLabel,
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
          DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
      attachments: rawAttachments is List
          ? rawAttachments
              .whereType<Map>()
              .map((item) => ChatAttachment.fromJson(
                    Map<String, Object?>.from(item),
                  ))
              .toList()
          : const <ChatAttachment>[],
      cardTitle: json['cardTitle'] as String?,
      cardDetail: json['cardDetail'] as String?,
      actionRoute: json['actionRoute'] as String?,
      actionLabel: json['actionLabel'] as String?,
    );
  }
}
