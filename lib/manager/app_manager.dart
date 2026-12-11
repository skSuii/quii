import 'package:quote/api/api_client.dart';
import 'package:quote/api/models.dart';
import 'package:quote/constants/app_constants.dart';

/// 应用启动管理器。
///
/// 在 Splash 页调用 [initialize]：启动 Python 后端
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
}
