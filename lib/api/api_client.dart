import 'package:quote/src/rust/api/bridge.dart' as rust;
import 'package:quote/src/rust/api/bridge.dart' show BridgeError;
import 'package:quote/src/rust/api/dto.dart' as dto;

/// 桥接错误：与 Rust 侧错误码一一对应，UI 按 [code] / [fields] 处理。
class ApiException implements Exception {
  final String code;
  final String message;
  final List<String> fields;

  const ApiException({
    required this.code,
    required this.message,
    this.fields = const <String>[],
  });

  @override
  String toString() => '$code: $message';
}

/// 客户端访问底层能力的唯一入口。
///
/// 所有调用都经过 [_guard]，把 Rust 的 [BridgeError] 转成 [ApiException]；
/// 内部异常、SQL、文件路径不会穿透到 UI 层。
class ApiClient {
  ApiClient._();

  static final ApiClient instance = ApiClient._();

  /// 启动底层框架（配置 → 日志 → 数据库 → 迁移）。
  Future<dto.BootstrapResult> bootstrap({String? configPath}) =>
      _guard(() => rust.bootstrap(configPath: configPath));

  Future<dto.HealthResult> health() => _guard(rust.health);

  Future<dto.ConfigInfo> configInfo() => _guard(rust.configInfo);

  Future<int> createInquiry({
    int? customerId,
    required String sourceChannel,
    int? ownerId,
    String? rawRequest,
    String? sourceTag,
  }) =>
      _guard(() async {
        final id = await rust.createInquiry(
          request: dto.CreateInquiryRequest(
            customerId: customerId,
            sourceChannel: sourceChannel,
            ownerId: ownerId,
            rawRequest: rawRequest,
            sourceTag: sourceTag,
          ),
        );
        return id.toInt();
      });

  Future<List<dto.InquirySummary>> listInquiries({int limit = 20}) =>
      _guard(() => rust.listInquiries(limit: limit));

  Future<dto.InquiryDetail?> getInquiry(int id) =>
      _guard(() => rust.getInquiry(id: id));

  /// 设置原生窗口标题（Windows 标题栏）。
  Future<bool> setWindowTitle(String title) =>
      rust.setWindowTitle(title: title);

  /// 同步原生标题栏配色（Windows 标题栏）。
  Future<bool> setWindowCaptionStyle({
    required bool darkMode,
    required int captionArgb,
    required int textArgb,
    required int borderArgb,
  }) =>
      rust.setWindowCaptionStyle(
        darkMode: darkMode,
        captionArgb: captionArgb,
        textArgb: textArgb,
        borderArgb: borderArgb,
      );

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on BridgeError catch (error) {
      throw ApiException(
        code: error.code,
        message: error.message,
        fields: error.fields,
      );
    }
  }
}
