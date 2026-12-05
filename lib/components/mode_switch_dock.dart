import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/manager/mode_manager.dart';

/// 「对话 / 工作」平级模式切换 Dock。
///
/// 两段是平级入口：选中药丸为滑动指示器，图标与文字在切换时淡入 + 轻微上滑缩放。
/// Dock 不再负责路由跳转，只把目标模式写入 [ModeManager]（或 [onChanged]），
/// 由主壳层根据模式切换到对应分页。
class ModeSwitchDock extends StatelessWidget {
  const ModeSwitchDock({super.key, this.onChanged});

  /// 自定义切换回调；为空时直接写入 [ModeManager]。
  final ValueChanged<QuoteMode>? onChanged;

  /// 切换模式。已经是目标模式时不重复通知。
  static void switchTo(
    QuoteMode target, {
    ValueChanged<QuoteMode>? onChanged,
  }) {
    if (ModeManager.instance.mode == target) return;
    if (onChanged != null) {
      onChanged(target);
    } else {
      ModeManager.instance.setMode(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ValueListenableBuilder<QuoteMode>(
      valueListenable: ModeManager.instance,
      builder: (context, mode, _) {
        final isWork = mode == QuoteMode.workbench;

        return Semantics(
          label: AppStrings.modeSwitch,
          child: Container(
            height: 44,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Stack(
              children: [
                // 滑动指示器：在两段之间平滑移动，是切换时的主要视觉反馈。
                AnimatedAlign(
                  alignment:
                      isWork ? Alignment.centerRight : Alignment.centerLeft,
                  duration: AnimationManager.dockDuration,
                  curve: AnimationManager.slideCurve,
                  child: FractionallySizedBox(
                    widthFactor: 0.5,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: [
                          BoxShadow(
                            color:
                                theme.colorScheme.primary.withValues(alpha: 0.3),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: _ModeSegment(
                        icon: AppIcons.chatMode,
                        label: AppStrings.chatMode,
                        selected: !isWork,
                        onTap: () =>
                            switchTo(QuoteMode.chat, onChanged: onChanged),
                      ),
                    ),
                    Expanded(
                      child: _ModeSegment(
                        icon: AppIcons.workbenchMode,
                        label: AppStrings.workbenchMode,
                        selected: isWork,
                        onTap: () =>
                            switchTo(QuoteMode.workbench, onChanged: onChanged),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ModeSegment extends StatelessWidget {
  const _ModeSegment({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = selected
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkResponse(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedSwitcher(
          duration: AnimationManager.dockDuration,
          switchInCurve: AnimationManager.popCurve,
          switchOutCurve: AnimationManager.slideCurve,
          transitionBuilder: (child, animation) {
            final slide = CurvedAnimation(
              parent: animation,
              curve: AnimationManager.slideCurve,
            );
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.16),
                  end: Offset.zero,
                ).animate(slide),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.78, end: 1).animate(animation),
                  child: child,
                ),
              ),
            );
          },
          // key 随选中态变化，切换时触发图标 + 文字的进出动画。
          child: Row(
            key: ValueKey<bool>(selected),
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(icon, size: 16, color: foreground),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
