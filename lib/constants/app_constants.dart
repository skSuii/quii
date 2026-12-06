import 'package:material_ui/material_ui.dart';

/// 应用内通用文案。
class AppStrings {
  const AppStrings._();

  static const String appName = 'Quote';
  static const String version = 'v1.0.0';
  static const String splashSubtitle = '让每一句都值得被记录';
  static const String loadingMessage = '正在准备，请稍候...';
  // 两个独立系统（聊天 / 工作台）的短名称，仅用于设置页的默认打开分段控件。
  static const String chatMode = '对话';
  static const String workbenchMode = '工作';
  static const String homeSubtitle = '一切就绪，开始记录今天的灵感吧。';
  static const String loadFailed = '加载失败';
  static const String retry = '重试';

  // 通用操作
  static const String settings = '设置';
  static const String attach = '附件';
  static const String refresh = '刷新';
  static const String cancel = '取消';
  static const String confirm = '添加';

  // 页面标题
  static const String chatTitle = '询价助手';
  static const String workTitle = '工作台';
  static const String settingsTitle = '设置';

  // 聊天模式
  static const String newChat = '新建会话';
  static const String chatHistory = '对话历史';
  static const String chatHistoryEmpty = '暂无历史会话';
  static const String deleteChat = '删除会话';
  static const String switchToWorkbench = '打开工作台';
  static const String switchToChat = '打开对话';
  static const String inputHint = '描述你的询价需求，或输入 /analyze 创建任务...';
  static const String send = '发送';
  static const String stop = '停止生成';
  static const String thinking = '正在整理回复…';
  static const String assistantName = 'Quote 助手';
  static const String emptyTitle = '开始新的询价';
  static const String scrollToBottom = '回到底部';
  static const String suggestionDescribeTitle = '描述采购需求';
  static const String suggestionDescribeBody = '写清物料、规格与数量，我来帮你整理。';
  static const String suggestionDescribePrompt =
      '帮我询价：304 不锈钢法兰，DN50，100 件，需要含税报价。';
  static const String suggestionAnalyzeTitle = '创建询价任务';
  static const String suggestionAnalyzeBody = '发送 /analyze，把需求转成可跟踪任务。';
  static const String suggestionExportTitle = '导出报价单';
  static const String suggestionExportBody = '发送 /export，生成可交付的报价文件。';
  static const String commandAnalyze = '/analyze';
  static const String commandExport = '/export';
  static const String addAttachment = '添加附件';
  static const String attachmentDialogTitle = '添加附件';
  static const String attachmentPathHint = '输入文件路径，多个路径用分号分隔';
  static const String browseFiles = '浏览本地文件';
  static const String manualPathNote = '当前平台请直接输入文件路径';
  static const String noValidFiles = '未找到有效文件';
  static const String removeAttachment = '移除附件';
  static const String welcomeMessage =
      '把采购需求发给我：物料、规格、数量，越具体越好。\n我会先帮你梳理条件，再生成可跟踪的询价任务。';
  static const String analyzeHint =
      '已收到你的需求。可以输入 /analyze 创建询价任务，然后前往工作台查看分析进度。';
  static const String unsupportedCommand = '暂不支持该指令，试试 /analyze 创建询价任务。';
  static const String taskCreated = '询价任务已创建';
  static const String goToWorkbench = '前往工作台';
  static const String taskFailed = '任务创建失败';

  // 工作台模式
  static const String taskList = '任务列表';
  static const String taskDetail = '任务详情';
  static const String taskResult = '结果与报价';
  static const String searchTask = '搜索任务编号 / 渠道';
  static const String noTasks = '还没有询价任务，去「对话」里创建一条吧';
  static const String selectTask = '从左侧选择一条任务查看详情';
  static const String analyzeTask = '触发分析';
  static const String exportQuote = '导出报价单';
  static const String exportSoon = '导出功能即将上线';
  static const String analysisSubmitted = '分析任务已提交（演示）';
  static const String evidenceChain = '证据链';
  static const String conclusion = '分析结论';
  static const String quoteCard = '报价单';
  static const String taskTimeline = '状态流转';
  static const String rawRequest = '原始需求';

  // 设置
  static const String appearanceSection = '外观';
  static const String themeModeLabel = '主题模式';
  static const String startupSection = '启动';
  static const String startupModeLabel = '默认打开';
  static const String systemTheme = '跟随系统';
  static const String lightTheme = '浅色';
  static const String darkTheme = '深色';
  static const String aboutSection = '关于';
  static const String versionLabel = '版本';
  static const String frameworkLabel = '底层框架';
  static const String notInitialized = '未初始化';
  static const String dataSection = '数据';
  static const String resetSettings = '恢复默认设置';
  static const String settingsReset = '设置已恢复默认';
}

/// 动画 / 加载相关时长，集中配置便于统一调整节奏。
///
/// 2026 更新：整体收紧时长，避免转场拖沓；所有动画都控制在 300ms 左右。
class AppDurations {
  const AppDurations._();

  static const Duration splashIntro = Duration(milliseconds: 600);
  static const Duration pageTransition = Duration(milliseconds: 300);
  static const Duration toggleAnimation = Duration(milliseconds: 200);

  /// 任务状态时间线推进线的时长。
  static const Duration progressLineDuration = Duration(milliseconds: 240);

  /// 聊天消息 / 卡片的一次性入场时长。
  static const Duration itemEntrance = Duration(milliseconds: 220);

  /// 模拟启动阶段的数据加载，真实项目中替换为资源初始化耗时。
  static const Duration simulatedLoad = Duration(milliseconds: 600);
}

/// 品牌色。
class AppColors {
  const AppColors._();

  static const Color primary = Color(0xFF5B6BF5);
  static const Color primaryAlt = Color(0xFF8A5BF5);
}
