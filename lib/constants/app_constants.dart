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
  static const String retryReply = '重试回复';

  // 通用操作
  static const String settings = '设置';
  static const String attach = '附件';
  static const String refresh = '刷新';
  static const String cancel = '取消';
  static const String confirm = '添加';
  static const String confirmAction = '确定';

  // 页面标题
  static const String chatTitle = '询价助手';
  static const String workTitle = '工作台';
  static const String settingsTitle = '设置';

  // 聊天模式
  static const String newChat = '新建会话';
  static const String newInquiryAction = '新建询价任务';
  static const String conversationInfo = '会话记录';
  static const String copyReply = '复制回复';
  static const String chatHistory = '对话历史';
  static const String chatHistoryEmpty = '暂无历史会话';
  static const String deleteChat = '删除会话';
  static const String switchToWorkbench = '打开工作台';
  static const String switchToChat = '打开对话';
  static const String inputHint = '描述你的询价需求，或输入 /analyze 创建任务...';
  static const String send = '发送';
  static const String stop = '停止生成';
  static const String thinking = '正在整理回复…';
  static const String thinkingNow = '正在思考…';
  static const String thinkingDone = '思考过程';
  static const String reasoningEffortLabel = '思考强度';
  static const String sidebarSubtitle = '询价助手 · 智能工作台';
  static const String searchChats = '搜索会话…';
  static const String noChatMatches = '没有匹配的会话';
  static const String toolDone = '已完成';
  static const String toolRunning = '执行中';
  static const String toolArguments = '调用参数';
  static const String toolResult = '返回结果';
  static const String runDetails = '运行详情（耗时 / Token / 工具）';
  static const String runDetailsTitle = '对话详情';
  static const String runDetailsEmpty = '发送消息后，这里会显示耗时、Token 与缓存命中。';
  static const String statDuration = '耗时';
  static const String statTokens = 'Token 用量';
  static const String statOutputSpeed = '输出速度';
  static const String statCacheHit = '缓存命中';
  static const String statCacheRate = '缓存命中率';
  static const String statInputTokens = '输入 Token';
  static const String statOutputTokens = '输出 Token';
  static const String statTotalTokens = '总 Token';
  static const String statContext = '上下文占用';
  static const String statTools = '调用工具';
  static const String statNoTools = '本轮未调用工具';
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
  static const String modelNotConfigured = '尚未配置模型服务';
  static const String modelNotConfiguredDetail =
      '在「设置 → 模型服务」里填入你的 API Key 与模型名后即可对话。';
  static const String openSettings = '去设置';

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
  static const String analysisSubmitted = '分析任务已提交';
  static const String evidenceChain = '证据链';
  static const String conclusion = '分析结论';
  static const String quoteCard = '报价单';
  static const String taskTimeline = '状态流转';
  static const String rawRequest = '原始需求';

  // 工作台（手动工作区）
  static const String workspaceTitle = '工作区';
  static const String workspaceOpen = '打开工作区';
  static const String workspaceClose = '收起工作区';
  static const String workspaceSelectHint = '选择一条任务';
  static const String workspaceEmptyTitle = '工作区是空的';
  static const String workspaceEmptyBody = '在对话里创建询价任务，或从上方选择一条任务；工作区不会自动打开任务。';
  static const String workbenchManualHint = '手动工作区 · 操作由你触发';
  static const String taskQueue = '任务队列';
  static const String taskWorkspace = '任务详情';
  static const String taskNotSelectedTitle = '尚未选择任务';
  static const String taskNotSelectedBody = '工作台不会自动打开任务。从左侧选择一个任务，或新建一条。';
  static const String taskNoRequest = '这条任务没有填写原始需求。';
  static const String taskCustomerLabel = '客户';
  static const String taskCreatedAt = '创建时间';
  static const String taskUpdatedAt = '更新时间';
  static const String taskVersionShort = '版本';
  static const String taskOpenRun = '运行记录';
  static const String refreshDetail = '刷新详情';
  static const String copyRequest = '复制需求';
  static const String copySuccess = '已复制到剪贴板';
  static const String exportNotReady = '导出接口尚未接入';
  static const String analyzeRunning = '分析中…';
  static const String analysisDone = '分析已完成';
  static const String analysisFailed = '分析失败';
  static const String runPanelTitle = '运行与结果';
  static const String runEmptyTitle = '尚未运行分析';
  static const String runEmptyBody = '选择任务后点击「触发分析」，运行状态会显示在这里。';
  static const String runRefresh = '刷新运行状态';
  static const String runIdLabel = '运行编号';
  static const String runTraceLabel = 'Trace ID';
  static const String runStateLabel = '运行状态';
  static const String runAttemptsLabel = '尝试次数';
  static const String runCreatedAtLabel = '创建时间';
  static const String runErrorLabel = '错误码';
  static const String runCandidateTitle = '模型输出';
  static const String runCandidateEmpty = '本次运行没有返回结构化结果。';
  static const String runPollTimeout = '等待运行结果超时，可稍后手动刷新。';
  static const String evidenceEmptyTitle = '暂无证据链';
  static const String evidenceEmptyBody = '当前运行没有可追溯的证据，结果仅作参考。';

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
  static const String settingsResetHint = '清除主题、启动偏好与模型配置';
  static const String settingsResetConfirmTitle = '恢复默认设置？';
  static const String settingsResetConfirmBody = '主题、启动偏好与模型服务配置都会被清除，此操作不可撤销。';
  static const String settingsResetConfirmAction = '恢复默认';

  // 模型服务
  static const String modelSection = '模型服务';
  static const String modelProviderLabel = '服务商';
  static const String modelProtocolLabel = '接口协议';
  static const String modelProtocolHint = '不确定时保持「OpenAI 兼容」。';
  static const String modelCardTitle = '对话模型';
  static const String modelCardHint = '用于对话与工具调用，API Key 只保存在本机。';
  static const String settingsAdvanced = '高级选项';
  static const String settingsAdvancedHide = '收起高级选项';
  static const String modelBaseUrlLabel = '接口地址';
  static const String modelApiKeyLabel = 'API Key';
  static const String modelNameLabel = '模型';
  static const String modelBaseUrlHint = 'https://api.deepseek.com/v1';
  static const String modelApiKeyHint = 'sk-...（本机 Ollama 可留空）';
  static const String modelNameHint = '例如 deepseek-chat';
  static const String modelSave = '保存';
  static const String modelSaved = '模型配置已保存';
  static const String modelTest = '测试连接';
  static const String modelTesting = '正在连接模型服务…';
  static const String modelTestSuccess = '连接成功，可以开始对话了';
  static const String modelTestFailed = '连接失败';
  static const String modelCheckHint = '请确认 API Key、接口地址与模型名；模型名可直接点选上方推荐项。';
  static const String modelQueueHint = '免费模型高峰期会排队或限流；若连接超时，可换用另一个免费模型或稍后再试。';
  static const String modelTimeout = '连接超时：模型服务在 60 秒内没有响应';
  static const String modelMissingFields = '请先填写接口地址与模型名称';
  static const String modelReady = '已就绪';
  static const String modelNotReady = '未配置';
  static const String modelFileRootLabel = '文件工作目录';
  static const String modelFileRootHint = r'例如 D:\报价资料（留空使用用户主目录）';
  static const String modelFileRootHelper = '对话中的文件搜索与读取只允许访问该目录及其子目录。';
  static const String modelLocalNote = 'API Key 仅保存在本机偏好文件中，不会上传到任何服务器。';

  // 全局导航 / 壳层
  static const String overviewTitle = '概览';
  static const String overviewSubtitle = '今天的工作，一目了然。';
  static const String workspaceSection = '工作区';
  static const String sidebarCollapse = '收起侧边栏';
  static const String sidebarExpand = '展开侧边栏';
  static const String recentChats = '最近会话';
  static const String quickActions = '快速操作';
  static const String commandPaletteHint = '搜索操作、会话或页面…';
  static const String commandPaletteTitle = '快速操作';
  static const String openOverview = '打开概览';
  static const String openChat = '打开对话';
  static const String openWorkbench = '打开工作台';
  static const String toggleTheme = '切换主题';
  static const String newTask = '新建任务';
  static const String exportConversation = '导出会话';
  static const String exportConversationSuccess = '会话已导出';
  static const String exportConversationFailed = '导出失败';
  static const String renameConversation = '重命名会话';
  static const String renameAction = '重命名';
  static const String pinConversation = '置顶会话';
  static const String unpinConversation = '取消置顶';
  static const String clearConversation = '清空当前对话';
  static const String deleteConversationTitle = '删除这个会话？';
  static const String deleteConversationBody = '删除后无法恢复，会话中的消息会一并移除。';
  static const String deleteAction = '删除';
  static const String moreActions = '更多操作';
  static const String commandTooltip = '快速操作（Ctrl K）';
  static const String keyboardShortcuts = '键盘快捷键';
  static const String shortcutPalette = '打开快速操作';
  static const String shortcutNewChat = '新建会话';
  static const String shortcutSettings = '打开设置';
  static const String shortcutSections = '切换概览 / 对话 / 工作台';
  static const String shortcutSend = '发送消息';

  // 概览
  static const String greetingMorning = '早上好';
  static const String greetingNoon = '中午好';
  static const String greetingAfternoon = '下午好';
  static const String greetingEvening = '晚上好';
  static const String overviewHeroTitle = '从一个问题开始';
  static const String overviewHeroBody = '描述采购需求，或把客户发来的消息交给助手，几秒钟内得到可执行的询价线索。';
  static const String overviewStartChat = '开始对话';
  static const String overviewCreateTask = '新建任务';
  static const String overviewStatsChats = '会话';
  static const String overviewStatsMessages = '消息';
  static const String overviewStatsTasks = '任务';
  static const String overviewStatsTokens = '累计 Token';
  static const String overviewRecentChats = '最近的对话';
  static const String overviewRecentTasks = '最近的询价';
  static const String overviewViewAll = '查看全部';
  static const String overviewNoChats = '还没有对话记录';
  static const String overviewNoTasks = '还没有询价任务';
  static const String overviewModelReady = '模型服务已就绪';
  static const String overviewModelMissing = '尚未配置模型服务';
  static const String overviewModelMissingBody = '前往设置填入 API Key 后即可开始对话。';
  static const String overviewRefresh = '刷新概览';
  static const String overviewUsage = '使用情况';
  static const String overviewContext = '上下文占用';
  static const String overviewOpenWorkbench = '进入工作台';
  static const String overviewTaskQueue = '任务队列';
  static const String overviewActiveTasks = '进行中任务';
  static const String overviewDoneTasks = '已完成任务';
  static const String overviewNoActiveTasks = '没有待处理任务';
  static const String overviewNoActiveTasksBody = '新建一条询价任务，或去工作台查看全部。';
  static const String overviewWorkbenchHint = '工作台是手动工作区：任务由你选择，分析由你触发。';
  static const String overviewModelSection = '模型服务';

  // 工作台
  static const String taskOverview = '任务概览';
  static const String filterAll = '全部';
  static const String filterActive = '进行中';
  static const String filterCompleted = '已完成';
  static const String filterFailed = '失败';
  static const String sortNewest = '最新优先';
  static const String sortOldest = '最早优先';
  static const String createTaskTitle = '新建询价任务';
  static const String createTaskBody = '把客户需求原样贴进来，稍后可在工作台继续分析。';
  static const String createTaskSourceLabel = '来源渠道';
  static const String createTaskSourceManual = '手动创建';
  static const String createTaskSourceChat = '聊天导入';
  static const String createTaskSourceApi = '接口';
  static const String createTaskRequestLabel = '需求内容';
  static const String createTaskRequestHint = '例如：304 不锈钢法兰，DN50，100 件，需要含税报价。';
  static const String createTaskTagLabel = '来源标签（可选）';
  static const String createTaskTagHint = '例如：重点客户 / 展会线索';
  static const String createTaskSuccess = '任务已创建';
  static const String createTaskEmpty = '请先填写需求内容';
  static const String taskEmptyTitle = '没有找到任务';
  static const String taskEmptyBody = '换个关键词或筛选条件试试。';
  static const String taskNoSelection = '选择一个任务查看详情';
  static const String taskNoSelectionBody = '左侧列表会展示所有询价任务及其当前状态。';
  static const String taskBasicInfo = '基础信息';
  static const String taskIdLabel = '任务编号';
  static const String taskSourceLabel = '来源渠道';
  static const String taskStatusLabel = '当前状态';
  static const String taskStartedAt = '开始时间';
  static const String taskVersionLabel = '内容版本';
  static const String taskTagLabel = '来源标签';
  static const String taskRefresh = '刷新任务';
  static const String taskResultOpen = '查看结果';
  static const String taskCount = '个任务';

  // 设置（新版）
  static const String generalSection = '通用';
  static const String accentColorLabel = '强调色';
  static const String accentColorHint = '用于按钮、选中态与关键信息。';
  static const String shortcutsSection = '快捷键';
  static const String shortcutsHint = '在任意页面都可以使用。';
  static const String settingsHeroTitle = '设置';
  static const String settingsHeroBody = '按你的习惯调整外观、模型与数据。';
  static const String dataLocalTitle = '数据保存在本机';
  static const String dataLocalBody = '对话与配置仅存储在这台电脑上，不会上传服务器。';
  static const String aboutAppName = 'Quote';
  static const String aboutAppBody = '报价复用与复核系统';

  // 手机访问（局域网）
  static const String lanSection = '手机访问';
  static const String lanTitle = '局域网手机访问';
  static const String lanBody = '同一 Wi-Fi 下，用手机扫码即可在浏览器中打开，无需安装 App。';
  static const String lanStart = '开启手机访问';
  static const String lanStop = '关闭手机访问';
  static const String lanFirewallHint = '首次开启时 Windows 防火墙可能弹窗，请选择「允许访问」。';
  static const String lanUrlHint = '扫码打不开时，可尝试下面的备用地址：';
  static const String lanWebUnsupported = 'Web 版本无需开启局域网访问。';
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
