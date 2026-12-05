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
  });

  final String id;
  final ChatRole role;
  final String content;
  final DateTime createdAt;
  final List<ChatAttachment> attachments;
  final String? cardTitle;
  final String? cardDetail;
  final String? actionRoute;

  String get timeLabel =>
      '${createdAt.hour.toString().padLeft(2, '0')}:'
      '${createdAt.minute.toString().padLeft(2, '0')}';
}
