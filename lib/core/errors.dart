/// 统一错误模型：错误码、面向用户消息与字段列表。
///
/// SQL、文件路径和内部异常只写日志，不进入 UI。
library;

enum ErrorCode {
  validationFailed('VALIDATION_FAILED', 400),
  invalidUnit('INVALID_UNIT', 400),
  invalidCostBasis('INVALID_COST_BASIS', 422),
  missingCostInput('MISSING_COST_INPUT', 422),
  missingRequiredAttribute('MISSING_REQUIRED_ATTRIBUTE', 422),
  priceExpired('PRICE_EXPIRED', 422),
  noReliableEvidence('NO_RELIABLE_EVIDENCE', 422),
  ruleNotApplicable('RULE_NOT_APPLICABLE', 422),
  modelOutputInvalid('MODEL_OUTPUT_INVALID', 502),
  modelUnavailable('MODEL_UNAVAILABLE', 503),
  permissionDenied('PERMISSION_DENIED', 403),
  unauthenticated('UNAUTHENTICATED', 401),
  conflictVersion('CONFLICT_VERSION', 409),
  duplicateImport('DUPLICATE_IMPORT', 409),
  rateLimited('RATE_LIMITED', 429),
  internalError('INTERNAL_ERROR', 500);

  const ErrorCode(this.wireName, this.httpStatus);

  final String wireName;
  final int httpStatus;
}

class AppError implements Exception {
  AppError(
    this.code,
    this.message, {
    List<String>? fields,
    this.cause,
  }) : fields = fields ?? const <String>[];

  final ErrorCode code;
  final String message;
  final List<String> fields;
  final String? cause;

  factory AppError.validation(List<String> fields, String message) =>
      AppError(ErrorCode.validationFailed, message, fields: fields);

  factory AppError.config(String message) =>
      AppError(ErrorCode.validationFailed, message);

  factory AppError.notFound(String message) =>
      AppError(ErrorCode.validationFailed, message);

  factory AppError.permissionDenied(String message) =>
      AppError(ErrorCode.permissionDenied, message);

  factory AppError.unauthenticated([String message = '未登录或令牌失效']) =>
      AppError(ErrorCode.unauthenticated, message);

  factory AppError.internal([String message = '内部服务错误']) =>
      AppError(ErrorCode.internalError, message);

  AppError withCause(String cause) => AppError(
        code,
        message,
        fields: fields,
        cause: cause,
      );

  String get diagnostic =>
      cause == null ? '${code.wireName}: $message' : '${code.wireName}: $message ($cause)';

  Map<String, Object?> toJson() => <String, Object?>{
        'code': code.wireName,
        'message': message,
        'fields': fields,
      };

  @override
  String toString() => diagnostic;
}
