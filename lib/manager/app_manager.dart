import 'package:quote/api/api_client.dart';
import 'package:quote/constants/app_constants.dart';
import 'package:quote/src/rust/api/dto.dart' show BootstrapResult, HealthResult;
import 'package:quote/src/rust/api/simple.dart';
import 'package:quote/src/rust/frb_generated.dart';

/// 应用启动管理器。
///
/// 在 Splash 页调用 [initialize]：先初始化桥接，再启动 Rust 底层框架
/// （配置校验 → 数据库迁移 → 健康检查），完成后才跳转首页。
class AppManager {
  AppManager._();

  static final AppManager instance = AppManager._();

  bool _initialized = false;
  BootstrapResult? _bootstrapResult;
  HealthResult? _healthResult;

  bool get isInitialized => _initialized;
  BootstrapResult? get bootstrapResult => _bootstrapResult;
  HealthResult? get healthResult => _healthResult;

  Future<void> initialize() async {
    if (_initialized) return;

    await RustLib.init();
    final bootstrap = await ApiClient.instance.bootstrap();
    final health = await ApiClient.instance.health();
    if (!health.ok) {
      throw StateError('底层框架健康检查失败，请查看日志');
    }

    await _loadResources();
    _bootstrapResult = bootstrap;
    _healthResult = health;
    _initialized = true;
  }

  Future<void> _loadResources() async {
    await Future<void>.delayed(AppDurations.simulatedLoad);
  }

  /// 供首页调用的 Rust 桥接示例接口。
  String greetUser(String name) => greet(name: name);
}
