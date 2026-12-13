/// 局域网服务对手机端暴露的接口。
///
/// 刻意保持为窄接口：HTTP 层只依赖这里，测试可用假实现替换，
/// 生产实现见 `backend_lan_api.dart`。
library;

abstract class LanApi {
  Map<String, Object?> health();

  Map<String, Object?> bootstrap();

  Map<String, Object?> listInquiries({int limit = 20});

  Map<String, Object?>? getInquiry(int id);
}
