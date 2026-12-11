import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/manager/app_manager.dart';
import 'package:quote/manager/startup_manager.dart';
import 'package:quote/manager/window_chrome_manager.dart';
import 'package:quote/routes/app_routes.dart';
import 'package:quote/theme/design_system.dart';

/// 启动页：极简品牌居中，底部细进度线，加载完成后进入默认系统。
///
/// 所有装饰只绘制一次；入场动画结束即释放控制器，不会长期占用 ticker。
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  );

  Object? _loadError;
  bool _introStarted = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_introStarted) return;
    _introStarted = true;
    if (AnimationManager.reducedMotion(context)) {
      _intro.value = 1;
    } else {
      _intro.forward();
    }
  }

  Future<void> _load() async {
    try {
      await AppManager.instance.initialize();
      WindowChromeManager.instance.resync();
      if (!mounted) return;
      final entry = switch (StartupManager.instance.target) {
        StartupTarget.overview => AppRoutes.overview,
        StartupTarget.workbench => AppRoutes.work,
        StartupTarget.chat => AppRoutes.chat,
      };
      await Navigator.of(context).pushReplacementNamed(entry);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = error);
    }
  }

  void _retry() {
    setState(() => _loadError = null);
    _load();
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(color: AppPalette.background(isDark)),
        child: Stack(
          children: [
            SafeArea(
              child: Stack(
                children: [
                  Center(
                    child: AnimatedBuilder(
                      animation: _intro,
                      builder: (context, child) {
                        final value = Curves.easeOutCubic.transform(
                          _intro.value,
                        );
                        return Opacity(
                          opacity: value,
                          child: Transform.translate(
                            offset: Offset(0, 14 * (1 - value)),
                            child: child,
                          ),
                        );
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _BrandMark(color: scheme.primary),
                          const SizedBox(height: 22),
                          Text(
                            AppStrings.appName,
                            style: theme.textTheme.displayMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            AppStrings.splashSubtitle,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              letterSpacing: 0.4,
                            ),
                          ),
                          const SizedBox(height: 34),
                          if (_loadError == null)
                            const _SplashProgress()
                          else
                            _SplashError(error: _loadError!, onRetry: _retry),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 22,
                    child: Text(
                      '${AppStrings.appName} · ${AppStrings.version}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.55),
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单层品牌标记：实色圆角方块，无阴影、无高光。
class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Center(child: AppIcon(AppIcons.brand, size: 30, color: Colors.white)),
    );
  }
}

class _SplashProgress extends StatefulWidget {
  const _SplashProgress();

  @override
  State<_SplashProgress> createState() => _SplashProgressState();
}

class _SplashProgressState extends State<_SplashProgress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (AnimationManager.reducedMotion(context)) {
      _controller.value = 0.5;
    } else {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 132,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final value = _controller.value;
                return Stack(
                  children: [
                    Container(
                      height: 2,
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.12),
                    ),
                    Align(
                      alignment: Alignment((value * 2) - 1, 0),
                      child: FractionallySizedBox(
                        widthFactor: 0.38,
                        child: Container(
                          height: 2,
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Text(
            AppStrings.loadingMessage,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: scheme.onSurfaceVariant, letterSpacing: 0.2),
          ),
        ],
      ),
    );
  }
}

class _SplashError extends StatelessWidget {
  const _SplashError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Column(
        children: [
          Text(
            '${AppStrings.loadFailed}：$error',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: onRetry,
            child: const Text(AppStrings.retry),
          ),
        ],
      ),
    );
  }
}
