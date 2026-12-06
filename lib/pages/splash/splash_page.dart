import 'package:material_ui/material_ui.dart';
import 'package:quote/components/icons/app_icons.dart';
import 'package:quote/components/icons/local_icon.dart';
import 'package:quote/components/loading_indicator.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/manager/app_manager.dart';
import 'package:quote/manager/startup_manager.dart';
import 'package:quote/manager/window_chrome_manager.dart';
import 'package:quote/routes/app_routes.dart';

/// 启动页：主题渐变背景 + 品牌标识，后台异步加载资源，完成后跳转首页。
///
/// 背景渐变只绘制一次；柔光与品牌区各自使用独立的 RepaintBoundary /
/// 合成层动画，避免动画期间重绘整页。
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: AnimationManager.entranceDuration,
  );

  /// 柔光缓慢放大，与品牌入场共用同一个控制器（不额外开 ticker）。
  late final Animation<double> _glow = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0, 0.85, curve: Curves.easeOut),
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
      // 桥接就绪后补发启动期间未能生效的标题栏设置。
      WindowChromeManager.instance.resync();
      if (!mounted) return;
      // 聊天 / 工作台是两个独立系统：冷启动时直接进入默认打开的那个系统。
      final entry = StartupManager.instance.isWorkbench
          ? AppRoutes.work
          : AppRoutes.chat;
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

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              scheme.surface,
              scheme.surfaceContainerLowest,
              scheme.surfaceContainerLow,
            ],
            stops: const [0, 0.55, 1],
          ),
        ),
        child: SafeArea(
          child: Stack(
            alignment: Alignment.center,
            children: [
              _GlowOrb(
                color: scheme.primary,
                size: 320,
                alignment: const Alignment(-1.15, -1.1),
                scale: Tween<double>(begin: 0.8, end: 1.1).animate(_glow),
              ),
              _GlowOrb(
                color: AppColors.primaryAlt,
                size: 360,
                alignment: const Alignment(1.2, 1.15),
                scale: Tween<double>(begin: 0.85, end: 1.05).animate(_glow),
              ),
              Center(
                child: AnimationManager.instance.entrance(
                  animation: _intro,
                  beginScale: 0.92,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [scheme.primary, AppColors.primaryAlt],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: scheme.primary.withValues(alpha: 0.28),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: AppIcon(
                          AppIcons.brand,
                          size: 34,
                          color: scheme.onPrimary,
                        ),
                      ),
                      const SizedBox(height: 24),
                      ShaderMask(
                        shaderCallback: (bounds) => LinearGradient(
                          colors: [scheme.primary, AppColors.primaryAlt],
                        ).createShader(bounds),
                        blendMode: BlendMode.srcIn,
                        child: Text(
                          AppStrings.appName,
                          style: theme.textTheme.displayLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        AppStrings.splashSubtitle,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          letterSpacing: 1.5,
                        ),
                      ),
                      const SizedBox(height: 32),
                      LoadingIndicator(
                        message: AppStrings.loadingMessage,
                        color: scheme.primary,
                      ),
                    ],
                  ),
                ),
              ),
              // 仅在加载失败时显示提示，正常启动过程保持简洁画面
              if (_loadError != null)
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: 32,
                  child: Column(
                    children: [
                      Text(
                        '${AppStrings.loadFailed}: $_loadError',
                        style: TextStyle(
                          color: scheme.error,
                          fontSize: 13,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      TextButton(
                        onPressed: _retry,
                        child: const Text(AppStrings.retry),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 柔光装饰：纯渐变绘制，缩放动画只影响自身合成层。
class _GlowOrb extends StatelessWidget {
  const _GlowOrb({
    required this.color,
    required this.size,
    required this.alignment,
    required this.scale,
  });

  final Color color;
  final double size;
  final Alignment alignment;
  final Animation<double> scale;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: RepaintBoundary(
        child: Align(
          alignment: alignment,
          child: ScaleTransition(
            scale: scale,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    color.withValues(alpha: 0.22),
                    color.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
