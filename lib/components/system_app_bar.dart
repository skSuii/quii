import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/theme_toggle_button.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/routes/app_routes.dart';

/// 两个独立系统各自持有的通用顶栏。
///
/// 只复用「设置 / 主题切换」这类系统级工具按钮，不承担任何系统间切换职责；
/// 聊天系统与工作台系统的标题、内容与状态都归各自页面所有。
///
/// [actions] 用于覆盖默认按钮组（如设置页只保留主题切换、不展示「打开设置」入口）。
class SystemAppBar extends StatelessWidget implements PreferredSizeWidget {
  const SystemAppBar({
    super.key,
    required this.title,
    this.actions,
    this.extraActions = const <Widget>[],
  });

  final String title;

  /// 自定义 actions；为空时使用默认（设置 + 主题切换）。
  final List<Widget>? actions;

  /// 追加在默认按钮之前的系统级操作（如聊天页的「新建会话」）。
  final List<Widget> extraActions;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      centerTitle: true,
      title: Text(title),
      actions: actions ??
          [
            ...extraActions,
            const _SettingsButton(),
            const ThemeToggleButton(),
            const SizedBox(width: 8),
          ],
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
