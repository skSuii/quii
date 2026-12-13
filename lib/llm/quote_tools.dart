import 'package:quote/api/api_client.dart';
import 'package:quote/llm/llm_types.dart';
import 'package:quote/llm/local_files.dart';
import 'package:quote/llm/web_search.dart';
import 'package:quote/routes/app_routes.dart';

/// 工具执行结果：内容回传给模型，卡片字段用于在对话里展示可点击的结果。
class ToolOutcome {
  const ToolOutcome({
    required this.content,
    this.cardTitle,
    this.cardDetail,
    this.actionRoute,
    this.actionLabel,
  });

  /// 回传给模型的文本结果（模型据此继续回答）。
  final String content;

  /// 需要展示给用户的系统卡片；为空时只回填给模型。
  final String? cardTitle;
  final String? cardDetail;
  final String? actionRoute;
  final String? actionLabel;
}

/// 对话助手可用的业务工具。
///
/// 工具只做「读取 / 创建询价任务」这类业务动作，金额计算、审核、导出等
/// 高风险操作不开放给模型，仍须人工在工作台完成。
const List<LlmTool> quoteAgentTools = <LlmTool>[
  LlmTool(
    name: 'create_inquiry',
    description: '创建一个询价任务并放入对话内工作区。只有用户需求已包含明确的物料、规格和数量时才调用；'
        '信息不足时先向用户追问，不要凭空编造。',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'raw_request': <String, Object?>{
          'type': 'string',
          'description': '整理后的原始询价需求：物料、规格、数量、交期等已知信息。',
        },
      },
      'required': <String>['raw_request'],
    },
  ),
  LlmTool(
    name: 'list_inquiries',
    description: '列出最近的询价任务，用于回答「我有哪些任务」「刚才的任务进度」等问题。',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'limit': <String, Object?>{
          'type': 'integer',
          'description': '返回条数，1~50，默认 10。',
          'minimum': 1,
          'maximum': 50,
        },
      },
    },
  ),
  LlmTool(
    name: 'get_inquiry',
    description: '按任务编号查看单个询价任务的详情（状态、来源、原始需求等）。',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'id': <String, Object?>{
          'type': 'integer',
          'description': '询价任务编号。',
        },
      },
      'required': <String>['id'],
    },
  ),
  LlmTool(
    name: 'open_workbench',
    description: '在对话里展示「打开工作区」的入口，让用户查看当前询价任务与运行结果。',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{},
    },
  ),
  LlmTool(
    name: 'search_files',
    description: '在「文件工作目录」内按文件名搜索文件（支持 * / ? 通配符，不区分大小写）。',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'query': <String, Object?>{
          'type': 'string',
          'description': '文件名关键词或通配符，例如 *.dart、报价。',
        },
        'directory': <String, Object?>{
          'type': 'string',
          'description': '要搜索的子目录（相对工作目录）；省略时从工作目录根开始。',
        },
        'max_results': <String, Object?>{
          'type': 'integer',
          'description': '最多返回条数，1~50，默认 20。',
          'minimum': 1,
          'maximum': 50,
        },
      },
      'required': <String>['query'],
    },
  ),
  LlmTool(
    name: 'read_file',
    description: '读取「文件工作目录」内文本文件的内容（过长时自动截断）。',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'path': <String, Object?>{
          'type': 'string',
          'description': '文件路径：相对工作目录，或工作目录内的绝对路径。',
        },
        'max_chars': <String, Object?>{
          'type': 'integer',
          'description': '最多返回的字符数，1~30000，默认 12000。',
          'minimum': 1,
          'maximum': 30000,
        },
      },
      'required': <String>['path'],
    },
  ),
  LlmTool(
    name: 'search_file_content',
    description: '在「文件工作目录」内的文件内容中搜索文本（不区分大小写），返回文件、行号与预览。',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'query': <String, Object?>{
          'type': 'string',
          'description': '要搜索的文本。',
        },
        'directory': <String, Object?>{
          'type': 'string',
          'description': '要搜索的子目录（相对工作目录）；省略时从工作目录根开始。',
        },
        'file_extension': <String, Object?>{
          'type': 'string',
          'description': '只搜索该扩展名的文件，例如 dart、md（可省略）。',
        },
        'max_results': <String, Object?>{
          'type': 'integer',
          'description': '最多返回条数，1~50，默认 10。',
          'minimum': 1,
          'maximum': 50,
        },
      },
      'required': <String>['query'],
    },
  ),
  LlmTool(
    name: 'web_search',
    description: '联网搜索最新的公开信息（新闻、文档、价格等）。回答时请注明来源链接。',
    parameters: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'query': <String, Object?>{
          'type': 'string',
          'description': '搜索关键词。',
        },
        'max_results': <String, Object?>{
          'type': 'integer',
          'description': '最多返回条数，1~10，默认 5。',
          'minimum': 1,
          'maximum': 10,
        },
      },
      'required': <String>['query'],
    },
  ),
];

/// 工具执行器：桥接 ApiClient / 本地文件 / 联网搜索，把模型参数变成真实动作。
///
/// 文件工具只在 [fileRoot]（或注入的 [LocalFileTools]）范围内工作；
/// 联网搜索默认使用 [WebSearchService]，测试时可替换。
class QuoteToolExecutor {
  QuoteToolExecutor({
    String fileRoot = '',
    LocalFileTools? fileTools,
    this.webSearch = const WebSearchService(),
  }) : _fileTools = fileTools ?? LocalFileTools(root: fileRoot);

  final LocalFileTools _fileTools;
  final WebSearchService webSearch;

  Future<ToolOutcome> execute(LlmToolCall call) async {
    final arguments = call.argumentsMap;
    switch (call.name) {
      case 'create_inquiry':
        return _createInquiry(arguments);
      case 'list_inquiries':
        return _listInquiries(arguments);
      case 'get_inquiry':
        return _getInquiry(arguments);
      case 'open_workbench':
        return const ToolOutcome(
          content: '已向用户展示工作区入口。',
          cardTitle: '打开工作区',
          cardDetail: '查看当前询价任务与运行结果',
          actionRoute: AppRoutes.workspaceAction,
          actionLabel: '前往工作区',
        );
      case 'search_files':
        return _searchFiles(arguments);
      case 'read_file':
        return _readFile(arguments);
      case 'search_file_content':
        return _searchFileContent(arguments);
      case 'web_search':
        return _webSearchTool(arguments);
      default:
        return ToolOutcome(content: '未知工具：${call.name}');
    }
  }

  Future<ToolOutcome> _createInquiry(Map<String, Object?> arguments) async {
    final raw = (arguments['raw_request'] ?? arguments['rawRequest']);
    final rawRequest = raw is String ? raw.trim() : '';
    if (rawRequest.isEmpty) {
      return const ToolOutcome(content: '缺少参数 raw_request，任务未创建。');
    }
    final id = await ApiClient.instance.createInquiry(
      sourceChannel: 'chat_export',
      rawRequest: rawRequest,
      sourceTag: 'open',
    );
    return ToolOutcome(
      content: '已创建询价任务 #$id，状态为待分析。',
      cardTitle: '询价任务已创建',
      cardDetail: '任务编号 #$id · 来自对话',
      actionRoute: AppRoutes.workspaceAction,
      actionLabel: '前往工作区',
    );
  }

  Future<ToolOutcome> _listInquiries(Map<String, Object?> arguments) async {
    final rawLimit = arguments['limit'];
    final limit =
        (rawLimit is num ? rawLimit.toInt() : 10).clamp(1, 50).toInt();
    final items = await ApiClient.instance.listInquiries(limit: limit);
    if (items.isEmpty) {
      return const ToolOutcome(content: '当前还没有询价任务。');
    }
    final lines = <String>[
      for (final item in items)
        '#${item.id} · 状态 ${item.status} · 渠道 ${item.sourceChannel} · '
            '创建于 ${item.startedAt}',
    ];
    return ToolOutcome(
      content: '最近的询价任务（共 ${items.length} 条）：\n${lines.join('\n')}',
    );
  }

  Future<ToolOutcome> _getInquiry(Map<String, Object?> arguments) async {
    final rawId = arguments['id'];
    final id = rawId is num
        ? rawId.toInt()
        : int.tryParse(rawId?.toString() ?? '');
    if (id == null) {
      return const ToolOutcome(content: '缺少有效的任务编号 id。');
    }
    final detail = await ApiClient.instance.getInquiry(id);
    if (detail == null) {
      return ToolOutcome(content: '没有找到编号为 #$id 的询价任务。');
    }
    return ToolOutcome(
      content: '任务 #${detail.id}：状态 ${detail.status}，来源 '
          '${detail.sourceChannel}，数据分级 ${detail.sourceTag}。\n'
          '原始需求：${detail.rawRequest?.trim().isNotEmpty == true ? detail.rawRequest : '（未填写）'}',
    );
  }

  Future<ToolOutcome> _searchFiles(Map<String, Object?> arguments) async {
    final query = _stringArg(arguments, 'query');
    if (query == null) {
      return const ToolOutcome(content: '缺少参数 query，未执行文件搜索。');
    }
    try {
      final results = await _fileTools.searchFiles(
        query: query,
        directory: _stringArg(arguments, 'directory'),
        maxResults: _intArg(arguments, 'max_results', 20, 1, 50),
      );
      if (results.isEmpty) {
        return ToolOutcome(
          content: '在 ${_fileTools.root} 下没有找到匹配「$query」的文件。',
        );
      }
      return ToolOutcome(
        content: '文件工作目录：${_fileTools.root}\n'
            '匹配「$query」的文件（${results.length} 个）：\n'
            '${results.map((path) => '- $path').join('\n')}',
      );
    } on LocalToolException catch (error) {
      return ToolOutcome(content: '文件搜索失败：${error.message}');
    }
  }

  Future<ToolOutcome> _readFile(Map<String, Object?> arguments) async {
    final path = _stringArg(arguments, 'path');
    if (path == null) {
      return const ToolOutcome(content: '缺少参数 path，未读取文件。');
    }
    try {
      final result = await _fileTools.readFile(
        path,
        maxChars: _intArg(arguments, 'max_chars', 12000, 1, 30000),
      );
      final summary = '文件：$path（共 ${result.totalChars} 字符'
          '${result.truncated ? '，已截断' : ''}）';
      return ToolOutcome(content: '$summary\n\n${result.text}');
    } on LocalToolException catch (error) {
      return ToolOutcome(content: '读取文件失败：${error.message}');
    }
  }

  Future<ToolOutcome> _searchFileContent(
    Map<String, Object?> arguments,
  ) async {
    final query = _stringArg(arguments, 'query');
    if (query == null) {
      return const ToolOutcome(content: '缺少参数 query，未执行内容检索。');
    }
    try {
      final matches = await _fileTools.searchContent(
        query: query,
        directory: _stringArg(arguments, 'directory'),
        fileExtension: _stringArg(arguments, 'file_extension'),
        maxResults: _intArg(arguments, 'max_results', 10, 1, 50),
      );
      if (matches.isEmpty) {
        return ToolOutcome(content: '在文件内容中没有找到「$query」。');
      }
      final lines = <String>[
        for (final match in matches)
          '${match.path}:${match.line}: ${match.preview}',
      ];
      return ToolOutcome(
        content: '内容检索「$query」命中 ${matches.length} 处：\n'
            '${lines.join('\n')}',
      );
    } on LocalToolException catch (error) {
      return ToolOutcome(content: '内容检索失败：${error.message}');
    }
  }

  Future<ToolOutcome> _webSearchTool(Map<String, Object?> arguments) async {
    final query = _stringArg(arguments, 'query');
    if (query == null) {
      return const ToolOutcome(content: '缺少参数 query，未执行联网搜索。');
    }
    try {
      final results = await webSearch.search(
        query,
        maxResults: _intArg(arguments, 'max_results', 5, 1, 10),
      );
      if (results.isEmpty) {
        return ToolOutcome(content: '联网搜索「$query」没有返回结果。');
      }
      final lines = <String>[
        for (var index = 0; index < results.length; index++)
          '${index + 1}. ${results[index].title}\n'
              '   ${results[index].url}\n'
              '   ${results[index].snippet}',
      ];
      return ToolOutcome(
        content: '联网搜索「$query」的结果：\n${lines.join('\n')}',
      );
    } on WebSearchException catch (error) {
      return ToolOutcome(content: '联网搜索失败：${error.message}');
    }
  }

  static String? _stringArg(Map<String, Object?> arguments, String key) {
    final raw = arguments[key];
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static int _intArg(
    Map<String, Object?> arguments,
    String key,
    int fallback,
    int min,
    int max,
  ) {
    final raw = arguments[key];
    final value =
        raw is num ? raw.toInt() : int.tryParse(raw?.toString() ?? '');
    return (value ?? fallback).clamp(min, max).toInt();
  }
}
