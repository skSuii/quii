import 'package:material_ui/material_ui.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/manager/animation_manager.dart';
import 'package:quote/manager/app_manager.dart';
import 'package:quote/routes/app_routes.dart';

/// 启动页：白色背景，屏幕中央只展示黑色品牌文字「Quote」，
/// 同时在后台异步加载资源，完成后立即跳转到首页。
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

  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _intro.forward();
    _load();
  }

  Future<void> _load() async {
    try {
      await AppManager.instance.initialize();
      if (!mounted) return;
      // 主壳层会按已持久化的模式直接展示「对话」或「工作」分页。
      await Navigator.of(context).pushReplacementNamed(AppRoutes.shell);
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
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Center(
              child: AnimationManager.instance.entrance(
                animation: _intro,
                child: Text(
                  AppStrings.appName,
                  style: Theme.of(context).textTheme.displayLarge?.copyWith(
                        color: Colors.black,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 4,
                      ),
                ),
              ),
            ),
            // 仅在加载失败时显示提示，正常启动过程保持纯文字画面
            if (_loadError != null)
              Positioned(
                left: 24,
                right: 24,
                bottom: 32,
                child: Column(
                  children: [
                    Text(
                      '${AppStrings.loadFailed}: $_loadError',
                      style: const TextStyle(
                        color: Colors.black54,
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
    );
  }
}
