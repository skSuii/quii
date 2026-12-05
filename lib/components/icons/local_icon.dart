import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// 用本地 SVG 资源渲染的图标组件。
///
/// 图标文件位于 `resources/icons/`，颜色默认继承 [IconTheme]，
/// 与 `Icon` 的使用方式一致；通过 [colorFilter] 把 SVG 中的描边统一染成主题色。
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.name, {
    super.key,
    this.size = 24,
    this.color,
    this.semanticsLabel,
  });

  /// SVG 文件名（不含路径与 `.svg` 后缀）。
  final String name;
  final double size;
  final Color? color;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final resolvedColor =
        color ?? IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface;

    return SvgPicture.asset(
      'resources/icons/$name.svg',
      width: size,
      height: size,
      fit: BoxFit.contain,
      colorFilter: ColorFilter.mode(resolvedColor, BlendMode.srcIn),
      semanticsLabel: semanticsLabel,
    );
  }
}
