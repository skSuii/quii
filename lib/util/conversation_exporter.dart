import 'dart:io';

import 'package:quote/manager/chat_history_manager.dart';
import 'package:quote/pages/home/chat_message.dart';

/// 把一段会话导出为 Markdown 文件，返回保存路径。
///
/// 保存到用户文档目录下的 `Quote` 文件夹（Windows 为
/// `C:\Users\<用户>\Documents\Quote`）；不使用任何插件，保持桌面端
/// 「无需开发者模式」的构建方式。
Future<String> exportConversationMarkdown(ChatConversation conversation) async {
  final home =
      Platform.environment['USERPROFILE'] ??
      Platform.environment['HOME'] ??
      Directory.current.path;
  final separator = Platform.pathSeparator;
  final directory = Directory('$home${separator}Documents${separator}Quote');
  await directory.create(recursive: true);

  final fileName = '${_safeFileName(conversation.title)}.md';
  final file = File('${directory.path}$separator$fileName');
  await file.writeAsString(_markdown(conversation), flush: true);
  return file.path;
}

String _markdown(ChatConversation conversation) {
  final buffer = StringBuffer()
    ..writeln('# ${conversation.title}')
    ..writeln()
    ..writeln('> 由 Quote 导出 · ${_formatDateTime(DateTime.now())}')
    ..writeln()
    ..writeln('---')
    ..writeln();

  for (final message in conversation.messages) {
    switch (message.role) {
      case ChatRole.user:
        buffer
          ..writeln('## 我 · ${_formatDateTime(message.createdAt)}')
          ..writeln()
          ..writeln(message.content);
        for (final attachment in message.attachments) {
          buffer
            ..writeln()
            ..writeln('> 附件：${attachment.name}（${attachment.sizeLabel}）');
        }
      case ChatRole.assistant:
        buffer
          ..writeln('## Quote 助手 · ${_formatDateTime(message.createdAt)}')
          ..writeln();
        if (message.reasoning.trim().isNotEmpty) {
          buffer
            ..writeln('### 思考过程')
            ..writeln()
            ..writeln(message.reasoning)
            ..writeln();
        }
        buffer.writeln(message.content);
        for (final tool in message.toolRecords) {
          buffer
            ..writeln()
            ..writeln('### 工具：${tool.name}')
            ..writeln()
            ..writeln('```json')
            ..writeln(tool.arguments)
            ..writeln('```');
          if (tool.result.trim().isNotEmpty) {
            buffer
              ..writeln()
              ..writeln('```')
              ..writeln(tool.result)
              ..writeln('```');
          }
        }
      case ChatRole.system:
        buffer
          ..writeln('## 系统 · ${_formatDateTime(message.createdAt)}')
          ..writeln()
          ..writeln(message.content);
    }
    buffer
      ..writeln()
      ..writeln('---')
      ..writeln();
  }
  return buffer.toString();
}

String _formatDateTime(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

String _safeFileName(String title) {
  final normalized = title
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final base = normalized.isEmpty ? '会话' : normalized;
  return base.length <= 40 ? base : base.substring(0, 40);
}
