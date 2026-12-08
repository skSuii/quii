import 'dart:convert';
import 'dart:io';

/// 文件工具的可读错误：越界路径、文件不存在、二进制文件等。
class LocalToolException implements Exception {
  const LocalToolException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 读取文件的结果：正文 + 是否被截断。
class FileReadResult {
  const FileReadResult({
    required this.text,
    required this.truncated,
    required this.totalChars,
  });

  final String text;
  final bool truncated;
  final int totalChars;
}

/// 内容检索命中的一行。
class ContentMatch {
  const ContentMatch({
    required this.path,
    required this.line,
    required this.preview,
  });

  final String path;
  final int line;
  final String preview;
}

/// 本地文件工具：只在受限的「文件工作目录」内搜索文件名、读取内容、按内容检索。
///
/// 该目录来自模型设置（[LlmConfig.fileRoot]），未配置时使用用户主目录。
/// 所有路径都会先规范化再校验是否在目录内，防止 `..` 穿越到其他位置。
class LocalFileTools {
  LocalFileTools({String? root})
      : _root = _normalize(
          (root == null || root.trim().isEmpty) ? _defaultRoot() : root.trim(),
        );

  final String _root;

  /// 允许访问的根目录（绝对路径）。
  String get root => _root;

  static String _defaultRoot() {
    final environment = Platform.environment;
    return environment['USERPROFILE'] ??
        environment['HOME'] ??
        Directory.current.path;
  }

  static String _normalize(String path) {
    final uri = Uri.file(path, windows: Platform.isWindows);
    return uri.normalizePath().toFilePath(windows: Platform.isWindows);
  }

  static bool _contains(String root, String candidate) {
    final normalizedRoot = Platform.isWindows ? root.toLowerCase() : root;
    final normalizedCandidate =
        Platform.isWindows ? candidate.toLowerCase() : candidate;
    return normalizedCandidate == normalizedRoot ||
        normalizedCandidate
            .startsWith('$normalizedRoot${Platform.pathSeparator}');
  }

  static bool _isAbsolute(String path) {
    if (Platform.isWindows) {
      return RegExp(r'^([a-zA-Z]:[\\/]|\\\\|/)').hasMatch(path);
    }
    return path.startsWith('/');
  }

  /// 把路径解析为工作目录内的绝对路径；越界返回 `null`。
  String? resolve(String path) {
    final raw = path.trim();
    if (raw.isEmpty) return null;
    final combined =
        _isAbsolute(raw) ? raw : '$_root${Platform.pathSeparator}$raw';
    final normalized = _normalize(combined);
    return _contains(_root, normalized) ? normalized : null;
  }

  /// 最多扫描的文件数，避免在超大目录里长时间阻塞。
  static const int _maxScanEntries = 20000;

  /// 单个文件读取上限：5 MB。
  static const int _maxReadBytes = 5 * 1024 * 1024;

  /// 内容检索时单个文件上限：1 MB。
  static const int _maxSearchFileBytes = 1024 * 1024;

  static const Set<String> _skippedDirectories = <String>{
    '.git',
    '.svn',
    '.hg',
    'node_modules',
    'build',
    'target',
    '.dart_tool',
    '.idea',
    '.vscode',
    '__pycache__',
    '.venv',
    'venv',
    'AppData',
    'Windows',
    'Program Files',
    'Program Files (x86)',
    'ProgramData',
    'System Volume Information',
    r'$Recycle.Bin',
  };

  /// 广度优先遍历文件；跳过隐藏目录与常见的依赖 / 系统目录。
  Stream<File> _walkFiles(Directory root, {int maxDepth = 8}) async* {
    final queue = <MapEntry<Directory, int>>[MapEntry(root, 0)];
    var visited = 0;
    while (queue.isNotEmpty) {
      final entry = queue.removeAt(0);
      final List<FileSystemEntity> children;
      try {
        children = await entry.key.list(followLinks: false).toList();
      } on FileSystemException {
        continue;
      }
      for (final child in children) {
        if (++visited > _maxScanEntries) return;
        final segments = child.uri.pathSegments
            .where((segment) => segment.isNotEmpty)
            .toList();
        final name = segments.isEmpty ? child.path : segments.last;
        if (child is Directory) {
          if (entry.value >= maxDepth) continue;
          if (name.startsWith('.') || _skippedDirectories.contains(name)) {
            continue;
          }
          queue.add(MapEntry(child, entry.value + 1));
        } else if (child is File) {
          yield child;
        }
      }
    }
  }

  Directory _requireDirectory(String? path) {
    final resolved =
        (path == null || path.trim().isEmpty) ? _root : resolve(path.trim());
    if (resolved == null) {
      throw LocalToolException('目录不在文件工作目录内：${path ?? _root}');
    }
    final directory = Directory(resolved);
    if (!directory.existsSync()) {
      throw LocalToolException('目录不存在：$resolved');
    }
    return directory;
  }

  /// 按文件名搜索（支持 `*` / `?` 通配符，不区分大小写）。
  Future<List<String>> searchFiles({
    required String query,
    String? directory,
    int maxResults = 20,
  }) async {
    final root = _requireDirectory(directory);
    final matcher = _nameMatcher(query);
    if (matcher == null) {
      throw const LocalToolException('搜索关键词不能为空');
    }
    final results = <String>[];
    await for (final file in _walkFiles(root)) {
      final name = file.uri.pathSegments.last;
      if (!matcher(name)) continue;
      results.add(file.path);
      if (results.length >= maxResults) break;
    }
    return results;
  }

  /// 读取文本文件内容（按字符截断）。
  Future<FileReadResult> readFile(
    String path, {
    int maxChars = 12000,
  }) async {
    final resolved = resolve(path);
    if (resolved == null) {
      throw LocalToolException('路径不在文件工作目录内：$path');
    }
    final file = File(resolved);
    if (!await file.exists()) {
      throw LocalToolException('文件不存在：$resolved');
    }
    final length = await file.length();
    if (length > _maxReadBytes) {
      throw LocalToolException(
        '文件过大（${(length / 1024 / 1024).toStringAsFixed(1)} MB），请读取更小的文件',
      );
    }
    final bytes = await file.readAsBytes();
    if (bytes.contains(0)) {
      throw const LocalToolException('这是二进制文件，暂不支持读取');
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    final limit = maxChars.clamp(1, 30000);
    return FileReadResult(
      text: text.length > limit ? text.substring(0, limit) : text,
      truncated: text.length > limit,
      totalChars: text.length,
    );
  }

  /// 在文件内容中搜索普通文本（不区分大小写），返回文件、行号与预览。
  Future<List<ContentMatch>> searchContent({
    required String query,
    String? directory,
    String? fileExtension,
    int maxResults = 10,
  }) async {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) {
      throw const LocalToolException('搜索关键词不能为空');
    }
    final root = _requireDirectory(directory);
    final extension = _normalizeExtension(fileExtension);
    final matches = <ContentMatch>[];

    await for (final file in _walkFiles(root)) {
      if (extension != null &&
          !file.path.toLowerCase().endsWith('.$extension')) {
        continue;
      }
      final length = await file.length();
      if (length == 0 || length > _maxSearchFileBytes) continue;
      final bytes = await file.readAsBytes();
      if (bytes.contains(0)) continue;
      final text = utf8.decode(bytes, allowMalformed: true);
      final lines = const LineSplitter().convert(text);
      for (var index = 0; index < lines.length; index++) {
        final line = lines[index];
        if (!line.toLowerCase().contains(needle)) continue;
        final preview = line.trim();
        matches.add(
          ContentMatch(
            path: file.path,
            line: index + 1,
            preview: preview.length > 200 ? '${preview.substring(0, 200)}…' : preview,
          ),
        );
        if (matches.length >= maxResults) return matches;
      }
    }
    return matches;
  }

  static String? _normalizeExtension(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim().toLowerCase().replaceAll(RegExp(r'^\.'), '');
    return trimmed.isEmpty ? null : trimmed;
  }

  static bool Function(String name)? _nameMatcher(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.contains('*') && !trimmed.contains('?')) {
      final needle = trimmed.toLowerCase();
      return (name) => name.toLowerCase().contains(needle);
    }
    final pattern = trimmed
        .split('')
        .map(
          (char) => switch (char) {
            '*' => '.*',
            '?' => '.',
            _ => RegExp.escape(char),
          },
        )
        .join();
    final regex = RegExp('^$pattern\$', caseSensitive: false);
    return (name) => regex.hasMatch(name);
  }
}
