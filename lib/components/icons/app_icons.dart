/// 图标资源提供接口。
///
/// 所有页面只通过 [AppIcons] 获取图标名称，再由 [AppIcon] 渲染本地 SVG。
/// 后续要换成图标字体 / 图片时，实现该接口并替换 [AppIcons.provider] 即可，
/// 不需要改动任何页面代码。
abstract interface class AppIconProvider {
  /// 品牌图标（启动页使用）
  String get brand;

  /// 引用 / 语录
  String get quote;

  /// 深色模式
  String get darkMode;

  /// 浅色模式
  String get lightMode;

  /// 启动异步加载
  String get bolt;

  /// 页面跳转动画
  String get animation;

  /// 主题切换按钮
  String get themeToggle;

  /// 对话模式
  String get chatMode;

  /// 工作台模式
  String get workbenchMode;

  /// 设置
  String get settings;

  /// 发送消息
  String get send;

  /// 停止生成
  String get stop;

  /// 添加附件
  String get attach;

  /// 新建
  String get add;

  /// 搜索
  String get search;

  /// 刷新
  String get refresh;

  /// 右箭头
  String get chevronRight;

  /// AI 助手头像
  String get assistant;

  /// 导出
  String get export;

  /// 已完成
  String get done;

  /// 进行中
  String get pending;

  /// 空状态
  String get inbox;

  /// 模式设置
  String get mode;

  /// 图片占位
  String get picture;

  /// 关闭 / 删除
  String get close;

  /// 概览首页
  String get overview;

  /// 置顶
  String get pin;

  /// 编辑 / 重命名
  String get edit;

  /// 复制
  String get copy;

  /// 更多操作
  String get more;

  /// 统计
  String get chart;

  /// 筛选
  String get filter;

  /// 排序
  String get sort;

  /// 日历
  String get calendar;

  /// 命令面板
  String get command;

  /// 键盘快捷键
  String get keyboard;

  /// 下载 / 导出文件
  String get download;

  /// 删除
  String get trash;

  /// 收藏 / 星标
  String get star;

  /// 菜单
  String get menu;

  /// 向上箭头
  String get arrowUp;
}

/// 默认实现：使用 `resources/icons/` 下的本地 SVG 图标。
class LocalSvgIconProvider implements AppIconProvider {
  const LocalSvgIconProvider();

  @override
  String get brand => 'quote';

  @override
  String get quote => 'quote';

  @override
  String get darkMode => 'moon';

  @override
  String get lightMode => 'sun';

  @override
  String get bolt => 'lightning';

  @override
  String get animation => 'play';

  @override
  String get themeToggle => 'theme';

  @override
  String get chatMode => 'message';

  @override
  String get workbenchMode => 'workbench';

  @override
  String get settings => 'setting';

  @override
  String get send => 'send';

  @override
  String get stop => 'pause';

  @override
  String get attach => 'paperclip';

  @override
  String get add => 'add';

  @override
  String get search => 'search';

  @override
  String get refresh => 'refresh';

  @override
  String get chevronRight => 'right';

  @override
  String get assistant => 'robot';

  @override
  String get export => 'export';

  @override
  String get done => 'check';

  @override
  String get pending => 'time';

  @override
  String get inbox => 'inbox';

  @override
  String get mode => 'switch';

  @override
  String get picture => 'picture';

  @override
  String get close => 'close';

  @override
  String get overview => 'dashboard-one';

  @override
  String get pin => 'pin';

  @override
  String get edit => 'edit-one';

  @override
  String get copy => 'copy';

  @override
  String get more => 'more';

  @override
  String get chart => 'chart-pie';

  @override
  String get filter => 'filter';

  @override
  String get sort => 'sort';

  @override
  String get calendar => 'calendar';

  @override
  String get command => 'command';

  @override
  String get keyboard => 'keyboard';

  @override
  String get download => 'download';

  @override
  String get trash => 'delete';

  @override
  String get star => 'star';

  @override
  String get menu => 'hamburger';

  @override
  String get arrowUp => 'arrow-up';
}

/// 图标统一入口，返回 SVG 文件名（不含路径与后缀）。
///
/// ```dart
/// // 渲染：
/// AppIcon(AppIcons.chatMode, size: 20)
///
/// // 后续替换为自定义图标：
/// AppIcons.provider = const MyCustomIconProvider();
/// ```
class AppIcons {
  const AppIcons._();

  static AppIconProvider provider = const LocalSvgIconProvider();

  static String get brand => provider.brand;
  static String get quote => provider.quote;
  static String get darkMode => provider.darkMode;
  static String get lightMode => provider.lightMode;
  static String get bolt => provider.bolt;
  static String get animation => provider.animation;
  static String get themeToggle => provider.themeToggle;
  static String get chatMode => provider.chatMode;
  static String get workbenchMode => provider.workbenchMode;
  static String get settings => provider.settings;
  static String get send => provider.send;
  static String get stop => provider.stop;
  static String get attach => provider.attach;
  static String get add => provider.add;
  static String get search => provider.search;
  static String get refresh => provider.refresh;
  static String get chevronRight => provider.chevronRight;
  static String get assistant => provider.assistant;
  static String get export => provider.export;
  static String get done => provider.done;
  static String get pending => provider.pending;
  static String get inbox => provider.inbox;
  static String get mode => provider.mode;
  static String get picture => provider.picture;
  static String get close => provider.close;
  static String get overview => provider.overview;
  static String get pin => provider.pin;
  static String get edit => provider.edit;
  static String get copy => provider.copy;
  static String get more => provider.more;
  static String get chart => provider.chart;
  static String get filter => provider.filter;
  static String get sort => provider.sort;
  static String get calendar => provider.calendar;
  static String get command => provider.command;
  static String get keyboard => provider.keyboard;
  static String get download => provider.download;
  static String get trash => provider.trash;
  static String get star => provider.star;
  static String get menu => provider.menu;
  static String get arrowUp => provider.arrowUp;
}
