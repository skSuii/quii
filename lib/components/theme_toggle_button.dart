import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/manager/theme_manager.dart';

/// 黑暗模式切换按钮，放到 AppBar 的 actions 中即可。
class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeManager.instance,
      builder: (context, mode, _) {
        final isDark = ThemeManager.instance.isDarkModeOf(context);
        return IconButton(
          tooltip: isDark ? '切换到浅色模式' : '切换到深色模式',
          onPressed: () => ThemeManager.instance.toggle(),
          icon: AnimationManager.instance.switchIcon(
            context: context,
            child: AppIcon(
              isDark ? AppIcons.lightMode : AppIcons.darkMode,
              key: ValueKey<bool>(isDark),
            ),
          ),
        );
      },
    );
  }
}
