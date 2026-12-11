import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/startup_manager.dart';
import 'package:quote/manager/theme_manager.dart';
import 'package:quote/pages/settings/settings_page.dart';

void main() {
  testWidgets('窄窗口下渲染各分组且无布局溢出', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.pumpAndSettle();

    expect(find.text('外观'), findsOneWidget);
    expect(find.text('启动'), findsOneWidget);
    expect(find.text('模型服务'), findsOneWidget);
    expect(find.text('关于'), findsOneWidget);
    expect(find.text('数据'), findsOneWidget);
    expect(find.text('恢复默认设置'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换主题与启动偏好会更新管理器', (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(ThemeManager.instance.mode, ThemeMode.dark);

    await tester.tap(find.text('工作'));
    await tester.pumpAndSettle();
    expect(StartupManager.instance.target, StartupTarget.workbench);

    // 还原，避免影响其他测试。
    await ThemeManager.instance.setMode(ThemeMode.system);
    StartupManager.instance.setTarget(StartupTarget.chat);
  });

  testWidgets('恢复默认设置需要确认，取消不生效', (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await ThemeManager.instance.setMode(ThemeMode.dark);
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('恢复默认设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认设置'));
    await tester.pumpAndSettle();
    expect(find.text('恢复默认设置？'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('恢复默认设置？'), findsNothing);
    expect(ThemeManager.instance.mode, ThemeMode.dark);

    // 再来一次并确认恢复。
    await tester.tap(find.text('恢复默认设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(ThemeManager.instance.mode, ThemeMode.system);
  });
}
