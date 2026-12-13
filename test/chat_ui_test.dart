import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/chat_history_manager.dart';
import 'package:quote/pages/home/chat_details.dart';
import 'package:quote/pages/home/chat_message.dart';
import 'package:quote/pages/home/chat_sidebar.dart';

void main() {
  testWidgets('侧边栏展示会话列表并响应新建 / 选择', (tester) async {
    final history = ChatHistoryManager.instance;
    await history.init();
    history.newConversation();

    var newCount = 0;
    ChatConversation? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatSidebar(
            activeId: history.activeId,
            onNew: () => newCount++,
            onSelect: (conversation) => selected = conversation,
            onDelete: (_) {},
            onSettings: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip(AppStrings.newChat), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    await tester.tap(find.byTooltip(AppStrings.newChat));
    await tester.pumpAndSettle();
    expect(newCount, 1);

    final tile = find.text(history.active.title);
    expect(tile, findsWidgets);
    await tester.tap(tile.first);
    await tester.pumpAndSettle();
    expect(selected, isNotNull);
  });

  testWidgets('侧边栏可以收起为窄栏并重新展开', (tester) async {
    final history = ChatHistoryManager.instance;
    await history.init();
    var collapsed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return ChatSidebar(
                activeId: history.activeId,
                onSelect: (_) {},
                onNew: () {},
                onDelete: (_) {},
                onSettings: () {},
                collapsed: collapsed,
                onToggleCollapsed: () => setState(() => collapsed = !collapsed),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.byTooltip(AppStrings.sidebarCollapse));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip(AppStrings.sidebarExpand), findsOneWidget);

    await tester.tap(find.byTooltip(AppStrings.sidebarExpand));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('思考过程可折叠，展开后显示内容', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ReasoningBlock(text: '先确认规格与数量')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.thinkingDone), findsOneWidget);
    expect(find.text('先确认规格与数量'), findsNothing);

    await tester.tap(find.text(AppStrings.thinkingDone));
    await tester.pumpAndSettle();
    expect(find.text('先确认规格与数量'), findsOneWidget);

    await tester.tap(find.text(AppStrings.thinkingDone));
    await tester.pumpAndSettle();
    expect(find.text('先确认规格与数量'), findsNothing);
  });

  testWidgets('Markdown 内容渲染加粗与列表，不显示原始标记', (tester) async {
    const text = '**4. 外部信息查询**\n- 联网搜索最新行情、产品参数、价格参考，并注明来源';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: MarkdownText(text: text)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('4. 外部信息查询'), findsOneWidget);
    expect(find.textContaining('联网搜索最新行情'), findsOneWidget);
    expect(find.textContaining('**'), findsNothing);
  });

  test('缓存命中率按输入 token 计算', () {
    const stats = ChatStats(promptTokens: 200, cachedTokens: 50);
    expect(cacheHitRate(stats), 25);
    expect(cacheHitRate(const ChatStats(promptTokens: 0)), 0);
  });

  test('输出速度按输出 token / 秒计算', () {
    const stats = ChatStats(completionTokens: 50, durationMs: 2000);
    expect(tokensPerSecond(stats), 25);
    expect(formatTokenRate(stats), '25.0');
    expect(tokensPerSecond(const ChatStats()), 0);
  });

  testWidgets('点击 token/s 按钮在弹窗中查看明细，输入框内不展开', (tester) async {
    const stats = ChatStats(
      promptTokens: 200,
      completionTokens: 80,
      cachedTokens: 50,
      durationMs: 2000,
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: RunDetailsPanel(stats: stats)),
      ),
    );
    await tester.pumpAndSettle();

    // 按钮只显示速度，不显示总 token，也不在输入框内展开明细。
    expect(find.text('40.0 t/s'), findsOneWidget);
    expect(find.textContaining('280 tokens'), findsNothing);
    expect(find.text(AppStrings.statInputTokens), findsNothing);

    await tester.tap(find.text('40.0 t/s'));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.runDetailsTitle), findsOneWidget);
    expect(find.text(AppStrings.statInputTokens), findsOneWidget);
    expect(find.text(AppStrings.statOutputTokens), findsOneWidget);
    expect(find.text(AppStrings.statCacheHit), findsOneWidget);
    expect(find.text(AppStrings.statCacheRate), findsOneWidget);
    expect(find.text(AppStrings.statTotalTokens), findsOneWidget);
    expect(find.text('280'), findsOneWidget);
  });

  testWidgets('工具记录展示具体工具、参数与返回结果', (tester) async {
    const record = ChatToolRecord(
      name: 'web_search',
      arguments: '{"query":"铝板价格"}',
      result: '找到 3 条结果',
      finished: true,
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ToolCallTile(record: record)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('web_search'), findsOneWidget);
    expect(find.text(AppStrings.toolDone), findsOneWidget);
    expect(find.text('{"query":"铝板价格"}'), findsNothing);

    await tester.tap(find.textContaining('web_search'));
    await tester.pumpAndSettle();
    expect(find.textContaining('"query"'), findsOneWidget);
    expect(find.text('找到 3 条结果'), findsOneWidget);
  });
}
