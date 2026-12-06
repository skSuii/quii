import 'package:material_ui/material_ui.dart';
import 'package:quote/manager/animation_manager.dart';

/// 一次性入场动画容器：列表项 / 卡片首次出现时淡入 + 轻微上滑。
///
/// 只在挂载时跑一次控制器，结束后不再占用 ticker；
/// 动画只驱动 Fade / Slide 两个合成层，不触发父级布局。
class AnimatedEnter extends StatefulWidget {
  const AnimatedEnter({
    super.key,
    required this.child,
    this.duration = AnimationManager.itemDuration,
    this.beginOffset = 0.02,
  });

  final Widget child;
  final Duration duration;
  final double beginOffset;

  @override
  State<AnimatedEnter> createState() => _AnimatedEnterState();
}

class _AnimatedEnterState extends State<AnimatedEnter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (AnimationManager.reducedMotion(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedEnter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimationManager.instance.itemEntrance(
        animation: _controller,
        child: widget.child,
        beginOffset: widget.beginOffset,
      );
}
