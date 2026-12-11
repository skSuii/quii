import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/accent_manager.dart';
import 'package:quote/manager/chat_history_manager.dart';
import 'package:quote/manager/file_storage_backend.dart';
import 'package:quote/manager/persistence_manager.dart';
import 'package:quote/manager/startup_manager.dart';
import 'package:quote/manager/theme_manager.dart';
import 'package:quote/theme/design_system.dart';

void main() {
  setUp(() {
    // 每个用例都用全新的内存后端模拟一次「重新启动」。
    PersistenceManager.instance.setBackend(InMemoryStorageBackend());
  });

  test('主题模式写入后可跨启动恢复', () async {
    await ThemeManager.instance.setMode(ThemeMode.dark);
    await ThemeManager.instance.init();
    expect(ThemeManager.instance.mode, ThemeMode.dark);

    await ThemeManager.instance.setMode(ThemeMode.light);
    await ThemeManager.instance.init();
    expect(ThemeManager.instance.mode, ThemeMode.light);
  });

  test('强调色写入后可跨启动恢复，重置回到蓝色', () async {
    await AccentManager.instance.setAccent(AppAccent.purple);
    await AccentManager.instance.init();
    expect(AccentManager.instance.value, AppAccent.purple);

    await AccentManager.instance.reset();
    await AccentManager.instance.init();
    expect(AccentManager.instance.value, AppAccent.blue);
  });

  test('启动入口写入后可跨启动恢复，默认进入概览', () async {
    await StartupManager.instance.init();
    expect(StartupManager.instance.target, StartupTarget.overview);

    StartupManager.instance.setTarget(StartupTarget.workbench);
    await Future<void>.delayed(Duration.zero);
    await StartupManager.instance.init();
    expect(StartupManager.instance.target, StartupTarget.workbench);
  });

  test('文件后端写入后可重新打开读取，损坏文件不阻断启动', () async {
    final directory = await Directory.systemTemp.createTemp('quote_storage_');
    addTearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });

    final first = await FileStorageBackend.open(directory: directory);
    await first.write('theme_mode', 'dark');
    await first.write('startup_target', 'workbench');

    final reopened = await FileStorageBackend.open(directory: directory);
    expect(await reopened.read('theme_mode'), 'dark');
    expect(await reopened.read('startup_target'), 'workbench');

    // 文件损坏时返回空数据而不是抛异常，应用仍可正常启动。
    final file = File(
      '${directory.path}${Platform.pathSeparator}preferences.json',
    );
    await file.writeAsString('{broken json');
    final recovered = await FileStorageBackend.open(directory: directory);
    expect(await recovered.read('theme_mode'), isNull);
  });

  test('对话历史、当前会话与置顶状态可从存储恢复', () async {
    final payload = jsonEncode(<Map<String, Object?>>[
      <String, Object?>{
        'id': 'c1',
        'title': '铝板询价',
        'createdAt': '2026-12-06T10:00:00',
        'updatedAt': '2026-12-06T10:05:00',
        'messages': <Object?>[],
        'modelTitled': true,
        'pinned': false,
      },
      <String, Object?>{
        'id': 'c2',
        'title': '包装报价',
        'createdAt': '2026-12-06T09:00:00',
        'updatedAt': '2026-12-06T09:30:00',
        'messages': <Object?>[],
        'modelTitled': false,
        'pinned': true,
      },
    ]);
    await PersistenceManager.instance.setString('chat_conversations', payload);
    await PersistenceManager.instance.setString(
      'chat_active_conversation',
      'c2',
    );

    await ChatHistoryManager.instance.init();

    expect(ChatHistoryManager.instance.value, hasLength(2));
    expect(ChatHistoryManager.instance.activeId, 'c2');
    expect(ChatHistoryManager.instance.active.title, '包装报价');
    // 置顶会话排在列表最前面，即使它不是最近更新的。
    expect(ChatHistoryManager.instance.sorted.first.id, 'c2');
    expect(ChatHistoryManager.instance.byId('c2')?.pinned, isTrue);
    expect(ChatHistoryManager.instance.byId('c1')?.modelTitled, isTrue);
  });
}
