import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/persistence_manager.dart';
import 'package:quote/pages/home/chat_message.dart';

/// 一段完整的对话：标题、时间与消息列表。
class ChatConversation {
  ChatConversation({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    List<ChatMessage>? messages,
    this.modelTitled = false,
    this.pinned = false,
  }) : messages = messages ?? <ChatMessage>[];

  final String id;
  String title;
  final DateTime createdAt;
  DateTime updatedAt;
  final List<ChatMessage> messages;

  /// 标题是否已由模型生成；避免再被首条消息覆盖。
  bool modelTitled;

  /// 是否置顶到会话列表顶部。
  bool pinned;

  int get messageCount => messages.length;

  String get updatedLabel {
    final local = updatedAt.toLocal();
    final now = DateTime.now();
    final sameDay =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return sameDay ? '$hh:$mm' : '${local.month}-${local.day} $hh:$mm';
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'title': title,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'messages': messages.map((message) => message.toJson()).toList(),
    'modelTitled': modelTitled,
    'pinned': pinned,
  };

  factory ChatConversation.fromJson(Map<String, Object?> json) {
    final rawMessages = json['messages'];
    return ChatConversation(
      id:
          json['id'] as String? ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      title: json['title'] as String? ?? '新会话',
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
      messages: rawMessages is List
          ? rawMessages
                .whereType<Map>()
                .map(
                  (item) =>
                      ChatMessage.fromJson(Map<String, Object?>.from(item)),
                )
                .toList()
          : <ChatMessage>[],
      modelTitled: json['modelTitled'] == true,
      pinned: json['pinned'] == true,
    );
  }
}

/// 对话历史管理器：多会话的创建、切换、删除与持久化。
///
/// 通过 [PersistenceManager] 保存；默认内存后端，接入文件 / 数据库后端后
/// 可跨启动恢复。`HomePage` 在消息变化时调用 [saveConversation]。
class ChatHistoryManager extends ValueNotifier<List<ChatConversation>> {
  ChatHistoryManager._() : super(const <ChatConversation>[]);

  static final ChatHistoryManager instance = ChatHistoryManager._();

  static const String _conversationsKey = 'chat_conversations';
  static const String _activeKey = 'chat_active_conversation';
  static const int _titleMaxLength = 24;

  final List<ChatConversation> _items = <ChatConversation>[];
  String? _activeId;
  bool _initialized = false;

  bool get isInitialized => _initialized;

  String get activeId => _activeId ?? '';

  ChatConversation get active {
    if (_items.isEmpty) {
      _items.add(_createConversation());
      _activeId = _items.first.id;
      _publish();
    }
    return _items.firstWhere(
      (conversation) => conversation.id == _activeId,
      orElse: () => _items.first,
    );
  }

  /// 读取历史；可重复调用。
  Future<void> init() async {
    if (_initialized) return;
    final raw = await PersistenceManager.instance.getString(_conversationsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              _items.add(
                ChatConversation.fromJson(Map<String, Object?>.from(item)),
              );
            }
          }
        }
      } on FormatException {
        // 历史损坏时从空列表开始，不阻断启动。
      }
    }
    if (_items.isEmpty) {
      _items.add(_createConversation());
    }
    final storedActive = await PersistenceManager.instance.getString(
      _activeKey,
    );
    _activeId = _items.any((item) => item.id == storedActive)
        ? storedActive
        : _items.first.id;
    _initialized = true;
    _publish();
  }

  /// 新建会话并切换过去。
  ChatConversation newConversation() {
    final conversation = _createConversation();
    _items.insert(0, conversation);
    _activeId = conversation.id;
    _publish();
    _persist();
    return conversation;
  }

  /// 切换当前会话。
  void select(String id) {
    if (!_items.any((item) => item.id == id) || _activeId == id) return;
    _activeId = id;
    _publish();
    _persist();
  }

  /// 删除会话；删光时自动补一个空会话。
  void delete(String id) {
    _items.removeWhere((item) => item.id == id);
    if (_items.isEmpty) {
      _items.add(_createConversation());
    }
    if (_activeId == id) {
      _activeId = _items.first.id;
    }
    _publish();
    _persist();
  }

  /// 保存某段会话的消息；首条用户消息自动作为标题。
  void saveConversation(String id, List<ChatMessage> messages) {
    final conversation = _find(id);
    if (conversation == null) return;
    conversation.messages
      ..clear()
      ..addAll(messages);
    conversation.updatedAt = DateTime.now();
    // 模型生成过标题后，不再用首条消息覆盖。
    if (!conversation.modelTitled) {
      final title = _titleFrom(messages);
      if (title != null) conversation.title = title;
    }
    _publish();
    _persist();
  }

  void rename(String id, String title, {bool fromModel = false}) {
    final conversation = _find(id);
    final trimmed = title.trim();
    if (conversation == null || trimmed.isEmpty) return;
    conversation.title = trimmed;
    if (fromModel) conversation.modelTitled = true;
    conversation.updatedAt = DateTime.now();
    _publish();
    _persist();
  }

  /// 置顶 / 取消置顶；置顶会话排在列表最前面。
  void togglePin(String id) {
    final conversation = _find(id);
    if (conversation == null) return;
    conversation.pinned = !conversation.pinned;
    _publish();
    _persist();
  }

  /// 会话按「置顶优先、最近更新优先」排序后的只读视图。
  List<ChatConversation> get sorted {
    final items = List<ChatConversation>.from(_items);
    items.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return List<ChatConversation>.unmodifiable(items);
  }

  /// 按 id 查找会话；供标题生成等外部流程使用。
  ChatConversation? byId(String id) => _find(id);

  ChatConversation? _find(String id) {
    for (final conversation in _items) {
      if (conversation.id == id) return conversation;
    }
    return null;
  }

  ChatConversation _createConversation() {
    final now = DateTime.now();
    return ChatConversation(
      id: 'chat_${now.microsecondsSinceEpoch}',
      title: '新会话',
      createdAt: now,
      updatedAt: now,
    );
  }

  String? _titleFrom(List<ChatMessage> messages) {
    for (final message in messages) {
      if (message.role != ChatRole.user) continue;
      final text = message.content.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) continue;
      return text.length <= _titleMaxLength
          ? text
          : '${text.substring(0, _titleMaxLength)}…';
    }
    return null;
  }

  void _publish() {
    value = List<ChatConversation>.unmodifiable(_items);
  }

  void _persist() {
    final payload = jsonEncode(
      _items.map((conversation) => conversation.toJson()).toList(),
    );
    PersistenceManager.instance.setString(_conversationsKey, payload);
    PersistenceManager.instance.setString(_activeKey, _activeId ?? '');
  }
}
