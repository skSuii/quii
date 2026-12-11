# quote

报价复用与复核系统：Flutter（UI）+ Dart（进程内后端）。后端逻辑与界面同在 Flutter 进程内运行，用标准 Dart 实现；SQLite 通过 `package:sqlite3`（dart:ffi）访问，不需要 Rust、Python 或额外服务进程。

设计文档见 `文档/`（`README.md` 为索引；`详细设计01-总体架构` 与 `详细设计02-数据库` 是底层框架的依据）。

## 目录结构

```
.
├── lib/                       # Flutter/Dart 代码（UI + 后端）
│   ├── api/
│   │   ├── api_client.dart    # 后端统一入口，AppError → ApiException
│   │   └── models.dart        # 前端数据模型（对应后端 camelCase 数据）
│   ├── core/                  # 进程内后端（Dart）
│   │   ├── backend.dart       # 门面：配置 → 迁移 → 管理员 → 任务队列 → 业务接口
│   │   ├── config*.dart       # 配置模型/校验 + 平台加载
│   │   ├── database*.dart     # 数据库接口 + 原生 SQLite / Web 占位
│   │   ├── migrations.dart    # 版本化迁移（校验和、备份、完整性回归）
│   │   ├── repositories.dart  # 只放 SQL 的仓储层
│   │   ├── services.dart      # 业务服务：权限、审计、认证、询价、检索
│   │   ├── security.dart      # Argon2id 密码哈希 + HMAC-SHA256 令牌
│   │   └── task_queue.dart    # 持久化任务队列（失败退避重试）
│   ├── main.dart              # 入口，按主题模式构建 MaterialApp
│   ├── components/            # 图标接口、加载指示器、主题按钮、信息卡片
│   ├── manager/               # AppManager / ThemeManager / PersistenceManager / ...
│   ├── pages/                 # splash / home（对话）/ work（工作台）/ settings
│   ├── platform/              # 原生窗口标题（Win32/DWM FFI，Web 为空实现）
│   └── routes/ constants/ theme/ util/
├── assets/migrations/001_init.sql  # 版本化建表 SQL（与旧库校验和兼容）
├── third_party/sqlite3/sqlite3.dll # Windows 运行时 SQLite（构建时复制到产物目录）
├── config/server.example.json # 配置样例（复制为 server.json 后生效）
├── scripts/                   # 运维脚本：自签证书、备份、恢复演练
└── 文档/                      # 需求 / 设计 / 详细设计文档
```

## 后端分层（已落地部分）

按设计文档的分层红线实现；具体业务算法（三路召回/打分、成本测算、真实 OCR/模型调用、Excel/PDF 导入导出）仍为占位或最小实现。

| 层 | 位置 | 职责 |
| --- | --- | --- |
| 端内入口 | `lib/core/backend.dart` | 配置校验、启动摘要、统一业务方法；失败抛 `AppError` |
| 数据访问 | `lib/core/database*.dart` | 原生 SQLite（WAL、外键、busy_timeout）；Web 端预留 WASM 适配 |
| 迁移 | `lib/core/migrations.dart` | 校验和、迁移前在线备份、单事务应用、完整性/外键/核心查询回归 |
| 认证鉴权 | `lib/core/security.dart`、`services.dart` | Argon2id 哈希、HMAC 令牌、角色权限位、数据分级 |
| 服务层 | `lib/core/services.dart` | 认证/询价/检索编排，审计与业务写同事务 |
| 任务队列 | `lib/core/task_queue.dart` | 领取/心跳/退避重试/恢复，持久化在 `task_run` |
| 平台集成 | `lib/platform/window_chrome*.dart` | 原生窗口标题与标题栏配色（Win32 / DWM），Web 空实现 |

启动链路：`main()` → `SplashPage` → `AppManager.initialize()` → `ApiClient.ensureBackend()` → `QuoteBackend.open()`（配置校验 → SQLite 连接 → 迁移 → 引导管理员 → 任务队列）→ `bootstrap()` / `health()` → 进入独立系统页面。

错误边界：后端内部异常统一映射为 `AppError { code, message, fields }`，`ApiClient` 转成 `ApiException`；SQL、文件路径与内部原因只进日志，不出 UI。错误码表见 `文档/详细设计03-后端接口/01-1.-通用约定.md`。

## 开发环境

- Flutter 3.50.1 / Dart 3.14.0
- Dart 依赖：`sqlite3`（FFI）、`crypto`、`cryptography`（Argon2id）、`path`、`ffi`、`http`（LLM 客户端）

## 常用命令

```bash
flutter pub get

# Windows 桌面应用（后端在进程内启动，无子进程）
flutter run -d windows
flutter build windows --debug

# 测试与静态检查
flutter test
flutter analyze

# 开发证书（受控内网 HTTPS 预留）
powershell -ExecutionPolicy Bypass -File scripts/generate_dev_cert.ps1
```

## 配置与数据库

- 无 `config/server.json` 时使用内置默认值（库文件 `data/pricepair.db`）；样例见 `config/server.example.json`。
- 显式传入路径但文件不存在、或字段非法时启动报错；范围按设计规则表校验（`server.port` 1024~65535、`worker.threads` 1~16 等），`search.max_candidates` / `backup.keep` 越界则告警并取默认值。
- 迁移按版本顺序在单事务内执行，记录 `schema_migrations.version/name/applied_at/checksum`；已应用版本的 SQL 被修改时拒绝启动（`CONFLICT_VERSION`）。迁移前自动在线备份到 `backup/backup_YYYYMMDD_NNN.db`，迁移后执行 `integrity_check`、外键检查与核心查询回归，任一项失败整体回滚并保留备份。
- Windows 上 SQLite 动态库优先使用可执行文件旁的 `sqlite3.dll`（构建自动复制），其次项目内 `third_party/sqlite3/sqlite3.dll`，最后回退系统 `winsqlite3.dll`。
- 密钥、证书、数据库口令只放在本机配置 / 环境变量，不进入仓库。

环境变量（原生端）：`PQ_TOKEN_SECRET`（令牌 HMAC 密钥）、`PQ_ADMIN_PASSWORD`（空库引导管理员口令）、`PQ_SERVER_CONFIG`（默认配置文件路径）。

## 平台支持

| 平台 | 状态 |
| --- | --- |
| Windows | ✅ 完整（SQLite 文件库 + 原生窗口标题） |
| Android | 🟡 业务逻辑可复用；数据库路径与后台服务待接入平台通道 |
| Web | 🟡 可编译；本地数据库需要 SQLite WASM + OPFS 适配器（未配置时明确报错） |

## 对话模型接入（BYOK）

- 填写服务商、接口协议、接口地址（Base URL）、API Key 与模型名；内置 OpenAI / Anthropic（Claude）/ Google Gemini / DeepSeek / 通义千问 / Kimi / 智谱 GLM / 讯飞星辰 / 字节豆包 / 腾讯混元 / 百度千帆 / MiniMax / 硅基流动 / OpenRouter / Groq / Mistral / xAI / 本机 Ollama / LM Studio 预设，也可完全自定义。本机模型（如 Ollama）可以不填 Key。
- 接口协议分三类：OpenAI 兼容（大多数服务商）、Anthropic Messages（Claude）与 Google Gemini；选择服务商会自动带出对应协议，也可手动切换。
- 各模型的字段差异自动处理：推理模型（o 系列、GPT-5 及以后）不接受自定义 temperature 并使用 `max_completion_tokens`；讯飞星辰固定采样参数；Claude 使用 `max_tokens` 必填，思考模型不传 temperature；Gemini 的思考签名会在多轮工具调用中原样回传。
- 配置保存在本机偏好文件（`PersistenceManager`，Windows 为 `%APPDATA%/quote/preferences.json`），不进入仓库或数据库；请求只发往用户填写的接口地址。「测试连接」会真实发起一次极小的请求。
- 本地模型可以按 OpenAI 兼容端点接入（llama.cpp `llama-server` / Ollama / LM Studio），与远程 API 共用同一套客户端。
- 对话采用流式（SSE）回复，并启用函数调用：模型可调用 `create_inquiry` / `list_inquiries` / `getInquiry` / `open_workbench` / `search_files` / `read_file` / `search_file_content` / `web_search`；金额计算、审核与导出不开放给模型。
- 代码入口：`lib/llm/`（类型与预设、配置管理、多协议客户端、对话代理与工具），设置表单见 `lib/pages/settings/model_settings_card.dart`。

## UI 说明

- **启动流程**：白底 `SplashPage`（居中黑色「Quote」）→ 异步完成后端初始化与预热 → 带动画跳转进入独立系统页面（按 `StartupManager` 的默认进入系统进入「对话」或「工作台」）；失败显示错误与重试。
- **持久化管理器**：`PersistenceManager.instance` 提供 get/set/remove/clear，默认内存后端，可实现 `StorageBackend` 切换。
- **字体管理器**：`resources/sans` 下 9 个字重的 GlowSansSC 注册为 `GlowSans`，由 `FontManager.instance.applyToTheme()` 应用。
- **系统顶栏**：两个独立系统各自持有 `Scaffold` + 顶栏（HomePage / WorkPage），复用 `SystemAppBar` 的「设置 + 主题切换」；系统返回键按各自行为（对话 → 退出应用，工作台 → 返回来源）。
- **原生窗口标题栏**：`WindowChrome`（Win32 / DWM Dart FFI）设置窗口标题与标题栏配色；`WindowChromeManager` 驱动标题随页面切换、配色跟随主题；非 Windows 平台静默忽略。
- **对话系统**：`HomePage`（路由 `/chat`）采用「消息流 + 常驻输入区」，支持快捷指令、`/analyze` 创建询价任务、流式回复、多轮工具调用与附件展示。
- **工作台系统**：`WorkPage`（路由 `/work`）采用「任务列表 + 任务详情 + 结果与报价」三栏布局，数据来自 `ApiClient.listInquiries` / `getInquiry`，窄屏时结果面板以弹窗呈现。
- **设置页**：`SettingsPage`（路由 `/settings`）提供主题模式、强调色、默认打开系统、模型服务、版本与底层框架状态，以及恢复默认设置。
- **本地图标**：页面图标统一从 `AppIcons` 获取 SVG 文件名，由 `AppIcon` 渲染 `resources/icons/` 下的本地 SVG（按主题色染色）。
- **附件选择**：Windows 上通过系统原生「打开文件」对话框选取文件（纯 Dart `Process` 调用，不引入 Flutter 插件）。
