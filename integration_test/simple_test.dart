import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/main.dart';
import 'package:quote/pages/home/home_page.dart';
import 'package:quote/pages/splash/splash_page.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Splash 异步加载完成后跳转到 Home', (tester) async {
    await tester.pumpWidget(const QuoteApp());
    expect(find.byType(SplashPage), findsOneWidget);

    // Rust 初始化 + 资源加载 + 跳转动画全部完成后应停留在首页
    await tester.pumpAndSettle(const Duration(seconds: 5));

    expect(find.byType(HomePage), findsOneWidget);
    // 首页现在是聊天模式：欢迎消息 + 常驻输入区。
    expect(find.textContaining(AppStrings.welcomeMessage.substring(0, 10)),
        findsOneWidget);
    expect(find.text(AppStrings.inputHint), findsOneWidget);
  });
}
