/// 配置模型与校验（对应详细设计 01 §5.2）。
///
/// 文件读取在 [config_loader] 的条件实现里；本文件保持纯 Dart，
/// 保证 Web 也能编译。
library;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'errors.dart';

const String defaultConfigPath = 'config/server.json';

class ServerConfig {
  ServerConfig({
    this.host = '127.0.0.1',
    this.port = 8443,
    this.tlsCert,
    this.tlsKey,
    this.httpThreads = 8,
    this.requestTimeoutMs = 30000,
    this.localTrust = true,
  });

  String host;
  int port;
  String? tlsCert;
  String? tlsKey;
  int httpThreads;
  int requestTimeoutMs;

  /// 桌面端默认信任本机回环请求，免登录直接使用本机管理员身份。
  bool localTrust;
}

class WorkerConfig {
  WorkerConfig({
    this.threads = 4,
    this.maxAttempts = 3,
    this.heartbeatMs = 5000,
  });

  int threads;
  int maxAttempts;
  int heartbeatMs;
}

class DatabaseConfig {
  DatabaseConfig({
    this.path = 'data/pricepair.db',
    this.readConnections = 4,
    this.busyTimeoutMs = 5000,
  });

  String path;
  int readConnections;
  int busyTimeoutMs;
}

class StorageConfig {
  StorageConfig({
    this.attachmentsDir = 'data/attachments',
    this.thumbDir = 'data/thumbs',
    this.maxUploadMb = 20,
    List<String>? allowedExt,
  }) : allowedExt = allowedExt ?? <String>['.png', '.jpg', '.jpeg', '.webp'];

  String attachmentsDir;
  String thumbDir;
  int maxUploadMb;
  List<String> allowedExt;
}

class ModelConfig {
  ModelConfig({
    this.enabled = true,
    this.primary = 'qwen-vl',
    this.backup = 'minicpm-v',
    this.timeoutMs = 15000,
    this.dailyLimit = 300,
    this.monthlyLimit = 6000,
    this.uploadMaskedOnly = true,
    this.localPrimaryPath,
    this.localBackupPath,
  });

  bool enabled;
  String primary;
  String? backup;
  int timeoutMs;
  int dailyLimit;
  int monthlyLimit;
  bool uploadMaskedOnly;
  String? localPrimaryPath;
  String? localBackupPath;
}

class OcrConfig {
  OcrConfig({
    this.engine = 'tesseract',
    this.lang = 'chi_sim+eng',
    this.maxImageSide = 1600,
  });

  String engine;
  String lang;
  int maxImageSide;
}

class SearchConfig {
  SearchConfig({
    this.maxCandidates = 20,
    this.weightsFile = 'config/rank_weights.json',
  });

  int maxCandidates;
  String weightsFile;
}

class SecurityConfig {
  SecurityConfig({
    this.argon2MemKib = 65536,
    this.argon2Ops = 3,
    this.tokenTtlMin = 480,
    this.maxLoginAttempts = 5,
    this.lockMinutes = 15,
  });

  int argon2MemKib;
  int argon2Ops;
  int tokenTtlMin;
  int maxLoginAttempts;
  int lockMinutes;
}

class BackupConfig {
  BackupConfig({
    this.dir = 'backup',
    this.intervalHours = 24,
    this.keep = 14,
  });

  String dir;
  int intervalHours;
  int keep;
}

class Config {
  Config({
    required this.server,
    required this.worker,
    required this.database,
    required this.storage,
    required this.model,
    required this.ocr,
    required this.search,
    required this.security,
    required this.backup,
    required this.baseDir,
    this.loadedFromDefault = true,
  });

  factory Config.defaults({String baseDir = '.'}) => Config(
        server: ServerConfig(),
        worker: WorkerConfig(),
        database: DatabaseConfig(),
        storage: StorageConfig(),
        model: ModelConfig(),
        ocr: OcrConfig(),
        search: SearchConfig(),
        security: SecurityConfig(),
        backup: BackupConfig(),
        baseDir: baseDir,
      );

  ServerConfig server;
  WorkerConfig worker;
  DatabaseConfig database;
  StorageConfig storage;
  ModelConfig model;
  OcrConfig ocr;
  SearchConfig search;
  SecurityConfig security;
  BackupConfig backup;

  /// 相对路径的基准目录（桌面端为项目/可执行文件目录）。
  String baseDir;
  bool loadedFromDefault;

  String resolvePath(String raw) => p.isAbsolute(raw) ? raw : p.join(baseDir, raw);

  String get databasePath => resolvePath(database.path);

  String get attachmentsDir => resolvePath(storage.attachmentsDir);

  String get logDir => resolvePath('data/logs');

  String get backupDir => resolvePath(backup.dir);

  void validate() {
    final fields = <String>[];
    final problems = <String>[];

    void fail(String field, String problem) {
      if (!fields.contains(field)) fields.add(field);
      problems.add(problem);
    }

    if (server.port < 1024 || server.port > 65535) {
      fail('server.port', '端口必须在 1024..=65535');
    }
    if (server.httpThreads < 2 || server.httpThreads > 64) {
      fail('server.http_threads', 'http_threads 必须在 2..=64');
    }
    if (server.requestTimeoutMs <= 0) {
      fail('server.request_timeout_ms', 'request_timeout_ms 必须大于 0');
    }

    final tlsCert = (server.tlsCert ?? '').trim();
    final tlsKey = (server.tlsKey ?? '').trim();
    if (tlsCert.isNotEmpty != tlsKey.isNotEmpty) {
      fail('server.tls_cert', '证书与私钥必须同时配置');
      fail('server.tls_key', '证书与私钥必须同时配置');
    }

    if (worker.threads < 1 ||
        worker.threads > 16 ||
        worker.maxAttempts < 1 ||
        worker.maxAttempts > 5) {
      fail('worker.threads', '工作线程数 1..=16、最大重试次数 1..=5');
      fail('worker.max_attempts', '工作线程数 1..=16、最大重试次数 1..=5');
    }
    if (database.path.trim().isEmpty ||
        database.readConnections < 1 ||
        database.readConnections > 16) {
      fail('database.path', '数据库路径不能为空且读连接数必须在 1..=16');
      fail('database.read_connections', '数据库路径不能为空且读连接数必须在 1..=16');
    }
    if (storage.maxUploadMb < 1 ||
        storage.maxUploadMb > 100 ||
        storage.allowedExt.isEmpty) {
      fail('storage.max_upload_mb', '上传大小 1..=100MB，允许扩展名不能为空');
      fail('storage.allowed_ext', '上传大小 1..=100MB，允许扩展名不能为空');
    }
    if (model.timeoutMs < 1000 ||
        model.timeoutMs > 60000 ||
        model.dailyLimit > model.monthlyLimit) {
      fail('model.timeout_ms', '模型超时 1000..=60000ms，日限额不能高于月限额');
      fail('model.daily_limit', '模型超时 1000..=60000ms，日限额不能高于月限额');
    }
    if (ocr.maxImageSide <= 0) {
      fail('ocr.max_image_side', 'max_image_side 必须大于 0');
    }
    if (security.argon2MemKib <= 0 ||
        security.argon2Ops <= 0 ||
        security.tokenTtlMin < 30 ||
        security.tokenTtlMin > 1440 ||
        security.maxLoginAttempts <= 0) {
      fail('security', '安全参数必须大于 0');
    }
    if (backup.keep <= 0 || backup.intervalHours <= 0) {
      fail('backup', '备份周期与保留份数必须大于 0');
    }

    if (fields.isNotEmpty) {
      throw AppError.validation(fields, '配置校验失败: ${problems.join('；')}');
    }
  }

  factory Config.fromJson(Map<String, Object?> data, {String baseDir = '.'}) {
    Map<String, Object?> section(String name) {
      final value = data[name];
      return value is Map<String, Object?> ? value : const <String, Object?>{};
    }

    int asInt(Object? value, int fallback) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      final parsed = int.tryParse(value?.toString() ?? '');
      if (parsed == null) {
        throw AppError.config('配置项必须是整数: $value');
      }
      return parsed;
    }

    String? optionalString(Object? value) {
      final text = value?.toString().trim();
      return (text == null || text.isEmpty) ? null : text;
    }

    final serverRaw = section('server');
    final workerRaw = section('worker');
    final databaseRaw = section('database');
    final storageRaw = section('storage');
    final modelRaw = section('model');
    final ocrRaw = section('ocr');
    final searchRaw = section('search');
    final securityRaw = section('security');
    final backupRaw = section('backup');

    final serverDefaults = ServerConfig();
    final workerDefaults = WorkerConfig();
    final databaseDefaults = DatabaseConfig();
    final storageDefaults = StorageConfig();
    final modelDefaults = ModelConfig();
    final ocrDefaults = OcrConfig();
    final searchDefaults = SearchConfig();
    final securityDefaults = SecurityConfig();
    final backupDefaults = BackupConfig();

    final allowedExtRaw = storageRaw['allowed_ext'];
    final config = Config(
      server: ServerConfig(
        host: serverRaw['host']?.toString() ?? serverDefaults.host,
        port: asInt(serverRaw['port'], serverDefaults.port),
        tlsCert: optionalString(serverRaw['tls_cert']),
        tlsKey: optionalString(serverRaw['tls_key']),
        httpThreads: asInt(serverRaw['http_threads'], serverDefaults.httpThreads),
        requestTimeoutMs:
            asInt(serverRaw['request_timeout_ms'], serverDefaults.requestTimeoutMs),
        localTrust: serverRaw['local_trust'] is bool
            ? serverRaw['local_trust']! as bool
            : serverDefaults.localTrust,
      ),
      worker: WorkerConfig(
        threads: asInt(workerRaw['threads'], workerDefaults.threads),
        maxAttempts: asInt(workerRaw['max_attempts'], workerDefaults.maxAttempts),
        heartbeatMs: asInt(workerRaw['heartbeat_ms'], workerDefaults.heartbeatMs),
      ),
      database: DatabaseConfig(
        path: databaseRaw['path']?.toString() ?? databaseDefaults.path,
        readConnections:
            asInt(databaseRaw['read_connections'], databaseDefaults.readConnections),
        busyTimeoutMs:
            asInt(databaseRaw['busy_timeout_ms'], databaseDefaults.busyTimeoutMs),
      ),
      storage: StorageConfig(
        attachmentsDir:
            storageRaw['attachments_dir']?.toString() ?? storageDefaults.attachmentsDir,
        thumbDir: storageRaw['thumb_dir']?.toString() ?? storageDefaults.thumbDir,
        maxUploadMb: asInt(storageRaw['max_upload_mb'], storageDefaults.maxUploadMb),
        allowedExt: allowedExtRaw is List
            ? allowedExtRaw.map((item) => item.toString()).toList()
            : storageDefaults.allowedExt,
      ),
      model: ModelConfig(
        enabled: modelRaw['enabled'] is bool
            ? modelRaw['enabled']! as bool
            : modelDefaults.enabled,
        primary: modelRaw['primary']?.toString() ?? modelDefaults.primary,
        backup: optionalString(modelRaw['backup']) ?? modelDefaults.backup,
        timeoutMs: asInt(modelRaw['timeout_ms'], modelDefaults.timeoutMs),
        dailyLimit: asInt(modelRaw['daily_limit'], modelDefaults.dailyLimit),
        monthlyLimit: asInt(modelRaw['monthly_limit'], modelDefaults.monthlyLimit),
        uploadMaskedOnly: modelRaw['upload_masked_only'] is bool
            ? modelRaw['upload_masked_only']! as bool
            : modelDefaults.uploadMaskedOnly,
        localPrimaryPath: optionalString(modelRaw['local_primary_path']),
        localBackupPath: optionalString(modelRaw['local_backup_path']),
      ),
      ocr: OcrConfig(
        engine: ocrRaw['engine']?.toString() ?? ocrDefaults.engine,
        lang: ocrRaw['lang']?.toString() ?? ocrDefaults.lang,
        maxImageSide: asInt(ocrRaw['max_image_side'], ocrDefaults.maxImageSide),
      ),
      search: SearchConfig(
        maxCandidates: asInt(searchRaw['max_candidates'], searchDefaults.maxCandidates),
        weightsFile: searchRaw['weights_file']?.toString() ?? searchDefaults.weightsFile,
      ),
      security: SecurityConfig(
        argon2MemKib: asInt(securityRaw['argon2_mem_kib'], securityDefaults.argon2MemKib),
        argon2Ops: asInt(securityRaw['argon2_ops'], securityDefaults.argon2Ops),
        tokenTtlMin: asInt(securityRaw['token_ttl_min'], securityDefaults.tokenTtlMin),
        maxLoginAttempts:
            asInt(securityRaw['max_login_attempts'], securityDefaults.maxLoginAttempts),
        lockMinutes: asInt(securityRaw['lock_minutes'], securityDefaults.lockMinutes),
      ),
      backup: BackupConfig(
        dir: backupRaw['dir']?.toString() ?? backupDefaults.dir,
        intervalHours: asInt(backupRaw['interval_hours'], backupDefaults.intervalHours),
        keep: asInt(backupRaw['keep'], backupDefaults.keep),
      ),
      baseDir: baseDir,
      loadedFromDefault: false,
    );

    _normalizeWithWarnings(config);
    config.validate();
    return config;
  }

  static void _normalizeWithWarnings(Config config) {
    final defaults = Config.defaults(baseDir: config.baseDir);
    if (config.search.maxCandidates < 1 || config.search.maxCandidates > 100) {
      debugPrint('[WARN] search.max_candidates=${config.search.maxCandidates} 超出 1..=100，取默认 20');
      config.search.maxCandidates = defaults.search.maxCandidates;
    }
    if (config.backup.keep < 3 || config.backup.keep > 90) {
      debugPrint('[WARN] backup.keep=${config.backup.keep} 超出 3..=90，取默认 14');
      config.backup.keep = defaults.backup.keep;
    }
  }
}
