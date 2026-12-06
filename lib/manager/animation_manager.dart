import 'package:material_ui/material_ui.dart';
import 'package:quote/constants/app_constants.dart';

/// 动画管理器：集中管理曲线、时长与常用转场效果。
///
/// 优化原则：
/// 1. 页面级转场只做「淡入 + 位移」，两者都是合成层动画，不触发整页重排 / 重绘；
/// 2. 回弹曲线只用于小控件，避免整页缩放导致文字每帧重新栅格化；
/// 3. 尊重系统「减少动画」设置。
class AnimationManager {
  const AnimationManager._();

  static const AnimationManager instance = AnimationManager._();

  // ── 曲线 ──────────────────────────────────────────────────────────
  /// 转场主曲线：先快后慢、无过冲。
  static const Cubic emphasizedCurve = Cubic(0.2, 0, 0, 1);

  /// 元素滑入曲线。
  static const Cubic slideCurve = Cubic(0.22, 1, 0.36, 1);

  /// 轻微回弹，仅用于图标、品牌字等小范围控件。
  static const Cubic popCurve = Cubic(0.34, 1.32, 0.64, 1);

  // ── 时长 ──────────────────────────────────────────────────────────
  static const Duration pageDuration = AppDurations.pageTransition;
  static const Duration entranceDuration = AppDurations.splashIntro;
  static const Duration toggleDuration = AppDurations.toggleAnimation;
  static const Duration progressLineDuration = AppDurations.progressLineDuration;
  static const Duration itemDuration = AppDurations.itemEntrance;

  /// 系统开启了「减少动画」时跳过动画。
  static bool reducedMotion(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// 页面跳转：淡入 + 轻微上滑。
  ///
  /// 只驱动两个合成层，不再叠整页 ScaleTransition（缩放会让整页文字
  /// 在每一帧重新栅格化，是转场卡顿的主要来源）。
  Widget pageTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (reducedMotion(context)) return child;
    final eased = CurvedAnimation(
      parent: animation,
      curve: emphasizedCurve,
      reverseCurve: emphasizedCurve.flipped,
    );
    return FadeTransition(
      opacity: eased,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.035),
          end: Offset.zero,
        ).animate(eased),
        child: child,
      ),
    );
  }

  /// 入场动画：淡入 + 轻回弹缩放（启动页品牌区使用）。
  Widget entrance({
    required Animation<double> animation,
    required Widget child,
    double beginScale = 0.88,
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

  /// 图标切换：交叉淡入 + 轻微缩放。
  ///
  /// 去掉了原来的整圈旋转：一方面观感更克制，另一方面少一层
  /// RotationTransition，切换时不会让 SVG 图标反复重绘。
  Widget switchIcon({
    required BuildContext context,
    required Widget child,
  }) {
    final duration = reducedMotion(context) ? Duration.zero : toggleDuration;
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: emphasizedCurve,
      switchOutCurve: slideCurve.flipped,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.72, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: child,
    );
  }

  /// 列表项一次性入场：淡入 + 上滑（由 [AnimatedEnter] 驱动）。
  Widget itemEntrance({
    required Animation<double> animation,
    required Widget child,
    double beginOffset = 0.02,
  }) {
    final eased = CurvedAnimation(parent: animation, curve: slideCurve);
    return FadeTransition(
      opacity: eased,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset(0, beginOffset),
          end: Offset.zero,
        ).animate(eased),
        child: child,
      ),
    );
  }
}
