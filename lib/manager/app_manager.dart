import 'package:quote/constants/app_constants.dart';
import 'package:quote/src/rust/api/simple.dart';
import 'package:quote/src/rust/frb_generated.dart';

/// 应用启动管理器。
///
/// 在 Splash 页调用 [initialize] 异步加载启动所需内容，
/// 加载完成后再跳转首页，避免冷启动时的白屏 / 卡顿。
class AppManager {
  AppManager._();

  static final AppManager instance = AppManager._();

  bool _initialized = false;

  bool get isInitialized => _initialized;

  /// 初始化 Flutter Rust Bridge 并预热后续页面需要的资源。
  /// 通过 [_initialized] 保证整个过程只执行一次。
  Future<void> initialize() async {
    if (_initialized) return;

    await RustLib.init();
    await _loadResources();

    _initialized = true;
  }

  Future<void> _loadResources() async {
    // TODO: 在这里按需加载配置、数据库、缓存等资源。
    // 预热 Rust 侧逻辑，避免首页首次调用时卡顿。
    greet(name: AppStrings.appName);
    await Future<void>.delayed(AppDurations.simulatedLoad);
  }

  /// 供首页调用的 Rust 示例接口。
  String greetUser(String name) => greet(name: name);
}
