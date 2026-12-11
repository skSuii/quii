import 'package:flutter_test/flutter_test.dart';
import 'package:quote/manager/chat_history_manager.dart';
import 'package:quote/pages/home/chat_message.dart';

void main() {
  test('ChatMessage JSON 往返保留附件与卡片信息', () {
    final message = ChatMessage(
      id: 'm1',
      role: ChatRole.user,
      content: '需要 2.0mm 铝板',
      createdAt: DateTime.parse('2026-12-06T10:30:00'),
      attachments: const <ChatAttachment>[
        ChatAttachment(name: '需求.pdf', path: 'C:/tmp/需求.pdf', size: 1024),
      ],
      cardTitle: '询价任务已创建',
      cardDetail: '任务编号 #1',
      actionRoute: '/work',
      actionLabel: '前往工作台',
    );

    final restored = ChatMessage.fromJson(message.toJson());

    expect(restored.id, 'm1');
    expect(restored.role, ChatRole.user);
    expect(restored.content, '需要 2.0mm 铝板');
    expect(restored.createdAt, DateTime.parse('2026-12-06T10:30:00'));
    expect(restored.attachments.single.name, '需求.pdf');
    expect(restored.attachments.single.size, 1024);
    expect(restored.cardTitle, '询价任务已创建');
    expect(restored.cardDetail, '任务编号 #1');
    expect(restored.actionRoute, '/work');
    expect(restored.actionLabel, '前往工作台');
  });

  test('ChatMessage JSON 往返保留运行统计与失败标记', () {
    final message = ChatMessage(
      id: 'm2',
      role: ChatRole.assistant,
      content: '已创建任务',
      createdAt: DateTime.parse('2026-12-06T10:31:00'),
      stats: const ChatStats(
        promptTokens: 1200,
        completionTokens: 300,
        cachedTokens: 800,
        contextTokens: 1000,
        durationMs: 4200,
        tools: <String>['web_search', 'read_file'],
      ),
      failed: true,
    );

    final restored = ChatMessage.fromJson(message.toJson());

    expect(restored.failed, isTrue);
    final stats = restored.stats!;
    expect(stats.promptTokens, 1200);
    expect(stats.completionTokens, 300);
    expect(stats.cachedTokens, 800);
    expect(stats.contextTokens, 1000);
    expect(stats.durationMs, 4200);
    expect(stats.tools, <String>['web_search', 'read_file']);
  });

  test('ChatMessage JSON 往返保留思考过程与工具记录', () {
    final message = ChatMessage(
      id: 'm3',
      role: ChatRole.assistant,
      content: '已查询',
      createdAt: DateTime.parse('2026-12-06T10:32:00'),
      reasoning: '先列出任务再确认',
      toolRecords: const <ChatToolRecord>[
        ChatToolRecord(
          name: 'list_inquiries',
          arguments: '{"limit":5}',
          result: '最近的询价任务（共 2 条）',
          finished: true,
        ),
        ChatToolRecord(name: 'read_file', arguments: '{"path":"a.txt"}'),
      ],
    );

    final restored = ChatMessage.fromJson(message.toJson());

    expect(restored.reasoning, '先列出任务再确认');
    expect(restored.toolRecords, hasLength(2));
    expect(restored.toolRecords.first.finished, isTrue);
    expect(restored.toolRecords.first.result, contains('2 条'));
    expect(restored.toolRecords.last.finished, isFalse);
    expect(restored.toolRecords.last.arguments, '{"path":"a.txt"}');
  });

  test('ChatConversation JSON 往返保留消息与时间', () {
    final conversation = ChatConversation(
      id: 'c1',
      title: '铝板询价',
      createdAt: DateTime.parse('2026-12-06T10:00:00'),
      updatedAt: DateTime.parse('2026-12-06T10:05:00'),
      pinned: true,
      messages: <ChatMessage>[
        ChatMessage(
          id: 'm1',
          role: ChatRole.assistant,
          content: '请补充数量',
          createdAt: DateTime.parse('2026-12-06T10:01:00'),
        ),
      ],
    );

    final restored = ChatConversation.fromJson(conversation.toJson());

    expect(restored.id, 'c1');
    expect(restored.title, '铝板询价');
    expect(restored.createdAt, DateTime.parse('2026-12-06T10:00:00'));
    expect(restored.updatedAt, DateTime.parse('2026-12-06T10:05:00'));
    expect(restored.pinned, isTrue);
    expect(restored.messages.single.role, ChatRole.assistant);
    expect(restored.messages.single.content, '请补充数量');
  });
}
