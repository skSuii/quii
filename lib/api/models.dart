/// 前端使用的数据模型，对应 Python 后端 JSON（小驼峰）。
///
/// 不再依赖 flutter_rust_bridge 生成的 DTO；字段与旧桥接保持一致，
/// 页面代码可以无缝迁移。
class BootstrapResult {
  final String appVersion;
  final int schemaVersion;
  final String databasePath;
  final bool loadedFromDefault;
  final int migrationsApplied;
  final String traceId;

  const BootstrapResult({
    required this.appVersion,
    required this.schemaVersion,
    required this.databasePath,
    required this.loadedFromDefault,
    required this.migrationsApplied,
    required this.traceId,
  });

  factory BootstrapResult.fromJson(Map<String, dynamic> json) {
    return BootstrapResult(
      appVersion: json['appVersion'] as String? ?? '',
      schemaVersion: _asInt(json['schemaVersion']),
      databasePath: json['databasePath'] as String? ?? '',
      loadedFromDefault: json['loadedFromDefault'] as bool? ?? false,
      migrationsApplied: _asInt(json['migrationsApplied']),
      traceId: json['traceId'] as String? ?? '',
    );
  }
}

class HealthResult {
  final bool ok;
  final String appVersion;
  final int schemaVersion;
  final String traceId;

  const HealthResult({
    required this.ok,
    required this.appVersion,
    required this.schemaVersion,
    required this.traceId,
  });

  factory HealthResult.fromJson(Map<String, dynamic> json) {
    return HealthResult(
      ok: json['ok'] as bool? ?? false,
      appVersion: json['appVersion'] as String? ?? '',
      schemaVersion: _asInt(json['schemaVersion']),
      traceId: json['traceId'] as String? ?? '',
    );
  }
}

class ConfigInfo {
  final String host;
  final int port;
  final String databasePath;
  final String attachmentsDir;
  final int workerThreads;
  final bool modelEnabled;
  final bool loadedFromDefault;

  const ConfigInfo({
    required this.host,
    required this.port,
    required this.databasePath,
    required this.attachmentsDir,
    required this.workerThreads,
    required this.modelEnabled,
    required this.loadedFromDefault,
  });

  factory ConfigInfo.fromJson(Map<String, dynamic> json) {
    return ConfigInfo(
      host: json['host'] as String? ?? '',
      port: _asInt(json['port']),
      databasePath: json['databasePath'] as String? ?? '',
      attachmentsDir: json['attachmentsDir'] as String? ?? '',
      workerThreads: _asInt(json['workerThreads']),
      modelEnabled: json['modelEnabled'] as bool? ?? false,
      loadedFromDefault: json['loadedFromDefault'] as bool? ?? false,
    );
  }
}

class InquirySummary {
  final int id;
  final int? customerId;
  final String sourceChannel;
  final String status;
  final String startedAt;
  final int contentVersion;
  final String sourceTag;

  const InquirySummary({
    required this.id,
    this.customerId,
    required this.sourceChannel,
    required this.status,
    required this.startedAt,
    required this.contentVersion,
    required this.sourceTag,
  });

  factory InquirySummary.fromJson(Map<String, dynamic> json) {
    return InquirySummary(
      id: _asInt(json['id']),
      customerId: _asNullableInt(json['customerId']),
      sourceChannel: json['sourceChannel'] as String? ?? '',
      status: json['status'] as String? ?? '',
      startedAt: json['startedAt'] as String? ?? '',
      contentVersion: _asInt(json['contentVersion']),
      sourceTag: json['sourceTag'] as String? ?? '',
    );
  }
}

class InquiryDetail {
  final int id;
  final int? customerId;
  final String sourceChannel;
  final String status;
  final String startedAt;
  final int contentVersion;
  final String sourceTag;
  final String? rawRequest;
  final String createdAt;
  final String updatedAt;

  const InquiryDetail({
    required this.id,
    this.customerId,
    required this.sourceChannel,
    required this.status,
    required this.startedAt,
    required this.contentVersion,
    required this.sourceTag,
    this.rawRequest,
    required this.createdAt,
    required this.updatedAt,
  });

  factory InquiryDetail.fromJson(Map<String, dynamic> json) {
    return InquiryDetail(
      id: _asInt(json['id']),
      customerId: _asNullableInt(json['customerId']),
      sourceChannel: json['sourceChannel'] as String? ?? '',
      status: json['status'] as String? ?? '',
      startedAt: json['startedAt'] as String? ?? '',
      contentVersion: _asInt(json['contentVersion']),
      sourceTag: json['sourceTag'] as String? ?? '',
      rawRequest: json['rawRequest'] as String?,
      createdAt: json['createdAt'] as String? ?? '',
      updatedAt: json['updatedAt'] as String? ?? '',
    );
  }
}

class TaskRunInfo {
  final int id;
  final String traceId;
  final String kind;
  final String state;
  final int? inquiryId;
  final int attempts;
  final String? errorCode;
  final String? candidateJson;
  final String createdAt;

  const TaskRunInfo({
    required this.id,
    required this.traceId,
    required this.kind,
    required this.state,
    this.inquiryId,
    required this.attempts,
    this.errorCode,
    this.candidateJson,
    required this.createdAt,
  });

  factory TaskRunInfo.fromJson(Map<String, dynamic> json) {
    return TaskRunInfo(
      id: _asInt(json['id']),
      traceId: json['traceId'] as String? ?? '',
      kind: json['kind'] as String? ?? '',
      state: json['state'] as String? ?? '',
      inquiryId: _asNullableInt(json['inquiryId']),
      attempts: _asInt(json['attempts']),
      errorCode: json['errorCode'] as String?,
      candidateJson: json['candidateJson'] as String?,
      createdAt: json['createdAt'] as String? ?? '',
    );
  }
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

int? _asNullableInt(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString());
}
