import 'package:quote/api/models.dart';
import 'package:quote/core/backend.dart';
import 'package:quote/core/errors.dart';
import 'package:quote/platform/window_chrome.dart';

/// 后端返回的稳定错误码，UI 按 [code] / [fields] 处理。
class ApiException implements Exception {
  final String code;
  final String message;
  final List<String> fields;
  final int? statusCode;

  const ApiException({
    required this.code,
    required this.message,
    this.fields = const <String>[],
    this.statusCode,
  });

  @override
  String toString() => '$code: $message';
}

/// 客户端访问应用内后端的唯一入口。
///
/// 后端在 Flutter 进程内运行（Dart），这里把 [AppError] 转成 [ApiException]；
/// SQL、文件路径和内部异常不会穿透到 UI 层。
class ApiClient {
  ApiClient._();

  static final ApiClient instance = ApiClient._();

  QuoteBackend? _backend;

  /// 启动应用内后端（配置 → 迁移 → 管理员 → 任务队列）。
  Future<QuoteBackend> ensureBackend({String? configPath}) async {
    final existing = _backend;
    if (existing != null) return existing;
    final backend = await QuoteBackend.open(configPath: configPath);
    _backend = backend;
    return backend;
  }

  /// 关闭后端（测试或应用退出时使用）。
  void close() {
    _backend?.close();
    _backend = null;
  }

  Future<BootstrapResult> bootstrap({String? configPath}) async {
    final backend = await ensureBackend(configPath: configPath);
    return _guard(() => BootstrapResult.fromJson(_jsonMap(backend.bootstrap())));
  }

  Future<HealthResult> health() async {
    final backend = await ensureBackend();
    return _guard(() => HealthResult.fromJson(_jsonMap(backend.health())));
  }

  Future<ConfigInfo> configInfo() async {
    final backend = await ensureBackend();
    return _guard(() => ConfigInfo.fromJson(_jsonMap(backend.configInfo())));
  }

  Future<int> createInquiry({
    int? customerId,
    required String sourceChannel,
    int? ownerId,
    String? rawRequest,
    String? sourceTag,
  }) async {
    final backend = await ensureBackend();
    return _guard(() {
      final data = backend.createInquiry(
        customerId: customerId,
        sourceChannel: sourceChannel,
        ownerId: ownerId,
        rawRequest: rawRequest,
        sourceTag: sourceTag,
      );
      return (data['id'] as num?)?.toInt() ?? 0;
    });
  }

  Future<List<InquirySummary>> listInquiries({int limit = 20}) async {
    final backend = await ensureBackend();
    return _guard(() {
      final data = backend.listInquiries(limit: limit);
      final items = data['items'];
      if (items is! List) return <InquirySummary>[];
      return items
          .whereType<Map<String, Object?>>()
          .map((item) => InquirySummary.fromJson(_jsonMap(item)))
          .toList(growable: false);
    });
  }

  Future<InquiryDetail?> getInquiry(int id) async {
    final backend = await ensureBackend();
    return _guard(() {
      final data = backend.getInquiry(id);
      return data == null ? null : InquiryDetail.fromJson(_jsonMap(data));
    });
  }

  /// 触发分析任务，返回任务运行编号；供后续工作台接入。
  Future<TaskRunInfo> analyzeInquiry(int id) async {
    final backend = await ensureBackend();
    return _guard(() {
      final data = backend.analyze(id);
      return TaskRunInfo(
        id: (data['taskRunId'] as num?)?.toInt() ?? 0,
        traceId: data['traceId'] as String? ?? '',
        kind: 'analyze',
        state: 'queued',
        inquiryId: id,
        attempts: 0,
        createdAt: '',
      );
    });
  }

  Future<TaskRunInfo> getTaskRun(int id) async {
    final backend = await ensureBackend();
    return _guard(() => TaskRunInfo.fromJson(_jsonMap(backend.taskRun(id))));
  }

  /// 设置原生窗口标题（Windows 标题栏）。
  Future<bool> setWindowTitle(String title) async => WindowChrome.setTitle(title);

  /// 同步原生标题栏配色（Windows 标题栏）。
  Future<bool> setWindowCaptionStyle({
    required bool darkMode,
    required int captionArgb,
    required int textArgb,
    required int borderArgb,
  }) async =>
      WindowChrome.setCaptionStyle(
        darkMode: darkMode,
        captionArgb: captionArgb,
        textArgb: textArgb,
        borderArgb: borderArgb,
      );

  T _guard<T>(T Function() action) {
    try {
      return action();
    } on AppError catch (error) {
      throw ApiException(
        code: error.code.wireName,
        message: error.message,
        fields: error.fields,
        statusCode: error.code.httpStatus,
      );
    } catch (error) {
      throw ApiException(code: 'INTERNAL_ERROR', message: '$error');
    }
  }

  Map<String, dynamic> _jsonMap(Map<String, Object?> data) =>
      Map<String, dynamic>.from(data);
}
