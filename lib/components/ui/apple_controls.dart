import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/theme/design_system.dart';

/// 实色浮层面板：用于侧边栏、输入区与浮层。
///
/// 不做背景模糊或半透明叠加，只用实色与极细描边表达层级。
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.radius = AppRadius.panel,
    this.tint,
    this.borderColor,
    this.padding,
    this.margin,
  });

  final Widget child;
  final double radius;
  final Color? tint;
  final Color? borderColor;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = tint ?? AppPalette.surface(isDark);
    final border = borderColor ?? AppPalette.hairline(isDark);

    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: border, width: 0.8),
        ),
        child: child,
      ),
    );
  }
}

/// 轻量图标按钮：统一 32×32 点击区与圆角悬停底色。
class SoftIconButton extends StatefulWidget {
  const SoftIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onTap,
    this.size = 32,
    this.iconSize = 16,
    this.selected = false,
    this.color,
    this.background,
    this.quarterTurns = 0,
  });

  final String icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;
  final bool selected;
  final Color? color;
  final Color? background;

  /// 图标旋转的 90° 次数，用于复用已有图标（如把右箭头当返回箭头）。
  final int quarterTurns;

  @override
  State<SoftIconButton> createState() => _SoftIconButtonState();
}

class _SoftIconButtonState extends State<SoftIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.onTap != null;
    final foreground =
        widget.color ??
        (widget.selected ? scheme.primary : scheme.onSurfaceVariant);
    final bg =
        widget.background ??
        (widget.selected
            ? scheme.primary.withValues(alpha: isDark ? 0.2 : 0.1)
            : _hovered
            ? AppPalette.fill(isDark)
            : Colors.transparent);

    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.tooltip,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: AppMotion.fast,
              curve: AppMotion.standard,
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(AppRadius.small),
              ),
              child: Center(
                child: RotatedBox(
                  quarterTurns: widget.quarterTurns,
                  child: AppIcon(
                    widget.icon,
                    size: widget.iconSize,
                    color: enabled
                        ? foreground
                        : foreground.withValues(alpha: 0.35),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 一段可选中的分段控件（Apple Segmented Control 的近似实现）。
class AppleSegment<T> {
  const AppleSegment({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final String? icon;
}

class AppleSegmentedControl<T> extends StatelessWidget {
  const AppleSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.height = 30,
    this.expanded = false,
  });

  final List<AppleSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final double height;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final children = <Widget>[];
    for (final segment in segments) {
      final active = segment.value == selected;
      children.add(
        Flexible(
          flex: expanded ? 1 : 0,
          fit: expanded ? FlexFit.tight : FlexFit.loose,
          child: GestureDetector(
            onTap: () => onChanged(segment.value),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: AnimatedContainer(
                duration: AppMotion.fast,
                curve: AppMotion.standard,
                height: height,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: active
                      ? (isDark ? const Color(0xFF3A3A3E) : Colors.white)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadius.small - 1),
                  border: Border.all(
                    color: active
                        ? (isDark
                              ? const Color(0xFF48484D)
                              : const Color(0xFFE1E1E6))
                        : Colors.transparent,
                    width: 0.7,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (segment.icon != null) ...[
                      AppIcon(
                        segment.icon!,
                        size: 13,
                        color: active
                            ? theme.colorScheme.onSurface
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        segment.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: active
                              ? theme.colorScheme.onSurface
                              : theme.colorScheme.onSurfaceVariant,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w500,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      height: height + 4,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppPalette.fill(isDark),
        borderRadius: BorderRadius.circular(AppRadius.small),
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// 带语义色的状态胶囊。
class AppBadge extends StatelessWidget {
  const AppBadge({
    super.key,
    required this.label,
    this.color,
    this.icon,
    this.dense = false,
  });

  final String label;
  final Color? color;
  final String? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = color ?? scheme.primary;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 7 : 9,
        vertical: dense ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            AppIcon(icon!, size: dense ? 10 : 11, color: accent),
            const SizedBox(width: 4),
          ] else ...[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: dense ? 10.5 : 11,
              fontWeight: FontWeight.w600,
              color: accent,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// 键帽提示，例如 ⌘K / Ctrl K。
class KeyCap extends StatelessWidget {
  const KeyCap({super.key, required this.label, this.compact = false});

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 4 : 5,
        vertical: compact ? 1.5 : 2,
      ),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF26262A) : Colors.white,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: isDark ? const Color(0xFF3A3A3F) : const Color(0xFFD9D9DE),
          width: 0.7,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: compact ? 9.5 : 10,
          fontWeight: FontWeight.w600,
          height: 1.1,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 带图标的彩色方块，设置页 / 概览卡片共用。
class AppIconTile extends StatelessWidget {
  const AppIconTile({
    super.key,
    required this.icon,
    this.color,
    this.size = 30,
    this.radius = 8,
    this.filled = true,
  });

  final String icon;
  final Color? color;
  final double size;
  final double radius;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: filled ? accent.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Center(
        child: AppIcon(icon, size: size * 0.52, color: accent),
      ),
    );
  }
}

/// 可点击的卡片表面：统一悬停、选中与按压反馈。
class AppSurface extends StatefulWidget {
  const AppSurface({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.radius = AppRadius.card,
    this.selected = false,
    this.color,
    this.borderColor,
    this.hoverable = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool selected;
  final Color? color;
  final Color? borderColor;
  final bool hoverable;

  @override
  State<AppSurface> createState() => _AppSurfaceState();
}

class _AppSurfaceState extends State<AppSurface> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final scheme = theme.colorScheme;
    final hover = widget.hoverable && widget.onTap != null && _hovered;

    final baseColor = widget.color ?? AppPalette.surface(isDark);
    final color = widget.selected
        ? scheme.primary.withValues(alpha: isDark ? 0.16 : 0.07)
        : hover
        ? (isDark ? const Color(0xFF1B1B1E) : const Color(0xFFFBFBFD))
        : baseColor;

    return Semantics(
      button: widget.onTap != null,
      child: MouseRegion(
        cursor: widget.onTap != null
            ? SystemMouseCursors.click
            : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: AppMotion.fast,
            curve: AppMotion.standard,
            padding: widget.padding,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(widget.radius),
              border: Border.all(
                color: widget.selected
                    ? scheme.primary.withValues(alpha: 0.45)
                    : (widget.borderColor ?? AppPalette.hairline(isDark)),
                width: 0.8,
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// 页面级标题：大标题 + 说明，右侧可放操作。
class AppPageHeader extends StatelessWidget {
  const AppPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions = const <Widget>[],
    this.compact = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> actions;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 12)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: compact
                    ? theme.textTheme.headlineSmall
                    : theme.textTheme.headlineMedium,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        if (actions.isNotEmpty) ...[
          const SizedBox(width: 16),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          ),
        ],
      ],
    );
  }
}

/// 空状态：图标 + 标题 + 说明 + 可选操作，居中排版。
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.action,
    this.compact = false,
  });

  final String icon;
  final String title;
  final String? description;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(compact ? 20 : 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: compact ? 44 : 54,
              height: compact ? 44 : 54,
              decoration: BoxDecoration(
                color: AppPalette.fill(isDark),
                borderRadius: BorderRadius.circular(compact ? 12 : 16),
              ),
              child: Center(
                child: AppIcon(
                  icon,
                  size: compact ? 20 : 24,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (description != null) ...[
              const SizedBox(height: 5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Text(
                  description!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// 极细分割线，避免 Divider 的默认高度占位。
class Hairline extends StatelessWidget {
  const Hairline({super.key, this.indent = 0, this.endIndent = 0});

  final double indent;
  final double endIndent;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: EdgeInsets.only(left: indent, right: endIndent),
      height: 0.8,
      color: AppPalette.hairline(isDark),
    );
  }
}

/// 细线加载圈，贴近系统原生样式。
class AppSpinner extends StatelessWidget {
  const AppSpinner({super.key, this.size = 16, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CircularProgressIndicator(
        strokeWidth: 1.8,
        color: color ?? Theme.of(context).colorScheme.primary,
      ),
    );
  }
}
