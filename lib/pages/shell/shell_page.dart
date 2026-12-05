import 'package:flutter/services.dart' show SystemNavigator;
import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/mode_switch_dock.dart';
import 'package:quote/components/theme_toggle_button.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/mode_manager.dart';
import 'package:quote/pages/home/home_page.dart';
import 'package:quote/pages/work/work_page.dart';
import 'package:quote/routes/app_routes.dart';

/// 应用主壳层：「对话」与「工作」是平级的两个分页。
///
/// 顶栏的 [ModeSwitchDock] 只切换当前分页，不再压栈 / 出栈；
/// 两个分页由 IndexedStack 常驻，来回切换不会丢失各自的滚动位置与表单状态。
class AppShell extends StatelessWidget {
  const AppShell({super.key});

  static const List<Widget> _pages = <Widget>[
    HomePage(),
    WorkPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<QuoteMode>(
      valueListenable: ModeManager.instance,
      builder: (context, mode, _) {
        final index = mode == QuoteMode.workbench ? 1 : 0;

        return PopScope<Object?>(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            // 系统返回键：工作 -> 对话；对话 -> 退出应用。
            if (index != 0) {
              ModeManager.instance.setMode(QuoteMode.chat);
            } else {
              SystemNavigator.pop();
            }
          },
          child: Scaffold(
            appBar: AppBar(
              centerTitle: true,
              title: const ModeSwitchDock(),
              actions: const [
                _SettingsButton(),
                ThemeToggleButton(),
                SizedBox(width: 8),
              ],
            ),
            body: SafeArea(
              child: IndexedStack(
                index: index,
                children: _pages,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SettingsButton extends StatelessWidget {
  const _SettingsButton();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: AppStrings.settings,
      icon: AppIcon(AppIcons.settings),
      onPressed: () => Navigator.of(context).pushNamed(AppRoutes.settings),
    );
  }
}
