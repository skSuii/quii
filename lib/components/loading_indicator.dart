import 'package:material_ui/material_ui.dart';

/// 可复用的加载指示器，支持不确定进度与确定进度两种模式。
class LoadingIndicator extends StatelessWidget {
  const LoadingIndicator({
    super.key,
    this.message = '正在加载...',
    this.progress,
    this.color = Colors.white,
  });

  final String message;
  final double? progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final indicator = SizedBox(
      width: 22,
      height: 22,
      child: CircularProgressIndicator(
        value: progress,
        strokeWidth: 2.5,
        color: color,
        backgroundColor:
            progress == null ? null : color.withValues(alpha: 0.2),
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        indicator,
        const SizedBox(width: 12),
        Text(
          message,
          style: TextStyle(
            color: color,
            fontSize: 14,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.5,
          ),
        ),
      ],
    );
  }
}
