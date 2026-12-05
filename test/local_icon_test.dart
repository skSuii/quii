import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';

void main() {
  testWidgets('本地 SVG 图标可以从资源中加载', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppIcon(AppIcons.chatMode, size: 20),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(AppIcon), findsOneWidget);
  });
}
