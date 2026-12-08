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

  test('ChatConversation JSON 往返保留消息与时间', () {
    final conversation = ChatConversation(
      id: 'c1',
      title: '铝板询价',
      createdAt: DateTime.parse('2026-12-06T10:00:00'),
      updatedAt: DateTime.parse('2026-12-06T10:05:00'),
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
    expect(restored.messages.single.role, ChatRole.assistant);
    expect(restored.messages.single.content, '请补充数量');
  });
}
