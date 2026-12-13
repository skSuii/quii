import '../core/backend.dart';
import 'lan_api.dart';

/// 把应用内后端 [QuoteBackend] 适配成局域网接口。
class BackendLanApi implements LanApi {
  BackendLanApi(this._backend);

  final QuoteBackend _backend;

  @override
  Map<String, Object?> health() => _backend.health();

  @override
  Map<String, Object?> bootstrap() => _backend.bootstrap();

  @override
  Map<String, Object?> listInquiries({int limit = 20}) =>
      _backend.listInquiries(limit: limit);

  @override
  Map<String, Object?>? getInquiry(int id) => _backend.getInquiry(id);
}
