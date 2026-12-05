import 'package:material_ui/material_ui.dart';
import 'package:quote/constants/app_constants.dart';

/// 动画管理器：集中管理曲线、时长与常用转场效果。
///
/// 页面只需调用这里的方法，调整动画节奏或曲线时不用逐个页面改。
class AnimationManager {
  const AnimationManager._();

  static const AnimationManager instance = AnimationManager._();

  // ── 曲线（均为非线性） ──────────────────────────────────────────
  static const Cubic pageCurve = Cubic(0.16, 1, 0.3, 1);
  static const Cubic slideCurve = Cubic(0.22, 1, 0.36, 1);
  static const Cubic popCurve = Cubic(0.34, 1.56, 0.64, 1);

  // ── 时长 ────────────────────────────────────────────────────────
  static const Duration pageDuration = AppDurations.pageTransition;
  static const Duration entranceDuration = AppDurations.splashIntro;
  static const Duration toggleDuration = AppDurations.toggleAnimation;
  static const Duration dockDuration = AppDurations.dockTransition;

  /// 页面跳转：淡入 + 上滑 + 轻微回弹缩放，三条曲线各自非线性。
  Widget pageTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final fade = CurvedAnimation(
      parent: animation,
      curve: pageCurve,
      reverseCurve: pageCurve.flipped,
    );
    final slide = CurvedAnimation(
      parent: animation,
      curve: slideCurve,
      reverseCurve: slideCurve.flipped,
    );
    final pop = CurvedAnimation(
      parent: animation,
      curve: popCurve,
      reverseCurve: popCurve.flipped,
    );
    return FadeTransition(
      opacity: fade,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.08),
          end: Offset.zero,
        ).animate(slide),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1).animate(pop),
          child: child,
        ),
      ),
    );
  }

  /// 入场动画：淡入 + 回弹缩放（启动页品牌文字使用）。
  Widget entrance({
    required Animation<double> animation,
    required Widget child,
    double beginScale = 0.82,
  }) {
    final fade = CurvedAnimation(parent: animation, curve: slideCurve);
    final pop = CurvedAnimation(parent: animation, curve: popCurve);
    return FadeTransition(
      opacity: fade,
      child: ScaleTransition(
        scale: Tween<double>(begin: beginScale, end: 1).animate(pop),
        child: child,
      ),
    );
  }

  /// 图标切换：旋转 + 缩放。
  Widget switchIcon({required Widget child}) => AnimatedSwitcher(
        duration: toggleDuration,
        transitionBuilder: (child, animation) => RotationTransition(
          turns: animation,
          child: ScaleTransition(scale: animation, child: child),
        ),
        child: child,
      );
}
