# quote

报价复用与复核系统：Flutter（UI）+ Rust（底层逻辑 + axum 后端服务），使用 [flutter_rust_bridge](https://fjallrust.github.io/flutter_rust_bridge/) v2 做端内桥接，采用 **native assets** 集成，无需 Windows 开发者模式 / symlink 权限。同一 Rust crate 同时产出 `rust_lib_quote`（端内库）与 `pq-server.exe`（HTTP 服务）。

设计文档见 `文档/`（`README.md` 为索引；`详细设计01-总体架构` 与 `详细设计02-数据库` 是底层框架的依据）。

## 目录结构

```
.
├── lib/                       # Flutter/Dart UI 代码
│   ├── api/api_client.dart    # 底层能力统一入口，桥接错误 → ApiException
│   ├── main.dart              # 入口，按主题模式构建 MaterialApp
│   ├── components/            # 图标接口、加载指示器、主题按钮、信息卡片
│   ├── manager/               # AppManager / ThemeManager / PersistenceManager / ...
│   ├── pages/                 # splash（启动页）/ home（对话系统）/ work（工作台系统）/ settings（设置）
│   ├── routes/                # 路由表
│   ├── constants/             # 文案、时长、颜色等常量
│   └── src/rust/              # flutter_rust_bridge 自动生成的 Dart 桥接代码
├── rust/                      # Rust crate（底层逻辑）
│   ├── Cargo.toml
│   ├── migrations/
│   │   └── 001_init.sql       # 版本化建表 SQL（来自详细设计02 §3）
│   └── src/
│       ├── lib.rs             # crate 根；frb_generated.rs 由 codegen 生成
│       ├── main.rs            # pq-server 入口（axum）
│       ├── api/               # 桥接层 + HTTP 服务层
│       │   ├── bridge.rs      # 端内 FRB 入口
│       │   ├── handlers/      # auth/health/inquiry/search/catalog/task
│       │   ├── router.rs      # /api/v1 路由表
│       │   ├── server.rs      # 启动 / 优雅关闭
│       │   ├── state.rs       # 共享状态与限流器
│       │   ├── dto_validator.rs # JSON Schema 前置校验
│       │   └── middlewares.rs # trace_id / 访问日志 / 限流
│       ├── auth/              # Argon2id / HMAC 令牌 / 权限位
│       ├── config.rs          # 配置加载与校验（config/server.json）
│       ├── error.rs           # 错误码与统一错误模型
│       ├── domain/            # 领域值对象：Decimal / Money / Quantity / 属性三态
│       ├── util/              # 定点数 / 哈希 / 时间 / 日志 / 单位换算
│       ├── db/                # SQLite 连接、迁移框架、仓储
│       ├── services/          # 认证/询价/检索/任务队列编排
│       ├── model_adapters/    # OCR / 多模态适配器与降级
│       ├── platform.rs        # 原生窗口标题与标题栏配色（Win32 / DWM）
│       └── frb_generated.rs
├── hook/build.dart            # native assets 构建钩子
├── scripts/                   # 运维脚本：自签证书、备份、恢复演练
├── config/server.example.json # 配置样例（复制为 server.json 后生效）
├── 文档/                      # 需求 / 设计 / 详细设计文档
├── android/ windows/ ...      # Flutter 各平台工程
├── flutter_rust_bridge.yaml   # 桥接代码生成配置
└── pubspec.yaml
```

## 底层框架与后端服务（已落地部分）

按设计文档的分层红线实现；具体业务算法（三路召回/打分、成本测算、真实 OCR/模型调用、Excel/PDF 导入导出）仍为占位或最小实现。

| 层 | 位置 | 职责 |
| --- | --- | --- |
| 端内桥接层 | `rust/src/api/bridge.rs`, `lib/api/` | DTO 映射、错误码转换；客户端不接触 SQL |
| HTTP 接口层 | `rust/src/api/{router,server,handlers,dto_validator,middlewares,state}.rs` | axum 路由、Schema 校验、统一响应、鉴权/限流/trace/CORS |
| 认证鉴权 | `rust/src/auth/` | Argon2id 哈希、HMAC-SHA256 令牌签发/校验/撤销、角色权限位 |
| 服务层 | `rust/src/services/` | 认证/询价/检索编排，持久化任务队列（领取/重试/心跳/恢复） |
| 领域层 | `rust/src/domain/` | 定点金额（i64 分）、十进制/数量/属性三态，禁止浮点累加 |
| 工具层 | `rust/src/util/` | half-up 定点舍入、SHA-256、ISO 8601 + trace_id、单位换算、结构化日志 |
| 基础设施 | `rust/src/db/` | 单写连接 + WAL 读快照、外键、版本化迁移（含校验和）、各实体仓储 |
| 适配器 | `rust/src/model_adapters/` | OCR/多模态 trait 与降级实现，输出只进需求卡 |
| 平台集成 | `rust/src/platform.rs` | 原生窗口标题与标题栏配色（Win32 / DWM），由 Dart 经桥接驱动 |

端内启动链路：`main()` → `SplashPage` → `AppManager.initialize()` → `RustLib.init()` → Rust `bootstrap()`（配置校验 → 日志 → 目录准备 → DB 连接 → 迁移）→ `health()` → 进入独立的系统页面（按默认打开的系统进入「对话」或「工作台」）。

后端启动链路：`pq-server [config]` → 配置校验 → 日志/trace → DB 迁移（迁移前在线备份 → 单事务应用 → 完整性/外键/核心查询回归 → 失败整体回滚）→ 引导管理员 → 任务恢复 → 工作线程 + 维护线程 → HTTP 监听；Ctrl+C 后停止工作线程与维护线程、`wal_checkpoint(TRUNCATE)` 落盘。启动失败按设计文档 §6.1 返回退出码 2~6（配置/日志/数据库/版本超前/迁移失败）。

错误边界：Rust 侧内部异常统一映射为 `BridgeError { code, message, fields }`，Dart 侧转成 `ApiException`；SQL、文件路径与内部原因只进日志，不出 API。错误码表见 `文档/详细设计03-后端接口/01-1.-通用约定.md`。

## 开发环境

- Flutter 3.50.1 / Dart 3.14.0
- Rust 1.100.0
- flutter_rust_bridge_codegen 2.13.0
- Rust 依赖：`serde` / `serde_json` / `thiserror` / `rusqlite`（bundled SQLite，含 FTS5）/ `tokio` / `axum` / `axum-server`（rustls + ring，TLS 1.2+）/ `tower-http` / `argon2` / `hmac` / `sha2` / `base64` / `jsonschema` / `log`

`cargo` 与 Rust 依赖使用 rsproxy 镜像加速，配置见 `.cargo/config.toml`。

## 常用命令

```bash
flutter pub get

# 修改 rust/src/api/ 后重新生成桥接代码（Dart + Rust 两端）
flutter_rust_bridge_codegen generate

# Rust 编译与测试（53 单测含 HTTP 端到端 + 1 bridge_smoke）
cargo build --manifest-path rust/Cargo.toml
cargo test  --manifest-path rust/Cargo.toml

# 构建并启动独立后端服务（默认 127.0.0.1:8443，base /api/v1）
cargo build --manifest-path rust/Cargo.toml --bin pq-server
rust/target/debug/pq-server.exe config/server.json

# 开发/受控内网自签证书（输出到 config/certs，已 gitignore）
powershell -ExecutionPolicy Bypass -File scripts/generate_dev_cert.ps1

# 备份 / 恢复演练（需 sqlite3 CLI 在 PATH 中）
powershell -ExecutionPolicy Bypass -File scripts/backup.ps1
powershell -ExecutionPolicy Bypass -File scripts/restore.ps1 -BackupDir backup\backup_YYYYMMDD_HHMMSS

# Windows 桌面应用（native assets 自动编译 Rust）
flutter run -d windows
flutter build windows --debug

flutter analyze
flutter test
```

## 桥接开发流程

1. 在 `rust/src/api/bridge.rs` / `dto.rs` / `simple.rs` 中编写 `pub` 函数与 DTO；桥接输入已限定在这三个模块（见 `flutter_rust_bridge.yaml`），HTTP 服务端模块不参与生成。
2. 运行 `flutter_rust_bridge_codegen generate`，更新 `lib/src/rust/` 与 `rust/src/frb_generated.rs`。
3. Dart 侧统一从 `ApiClient.instance` 调用，避免页面直接依赖生成代码。
4. 启动时由 `AppManager.initialize()` 调用一次 `bootstrap()`；后续接口可先用 `health()` / `configInfo()` 探活。

## 后端 HTTP 接口

公开：`GET /health`。以下接口在 `/api/v1` 下，除登录外都要求 `Authorization: Bearer <token>`：

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| POST | `/auth/login`, `/auth/logout` | 登录 / 撤销令牌 |
| GET | `/auth/me` | 当前用户与角色 |
| GET/POST | `/customers` | 客户列表 / 新建 |
| GET/POST | `/inquiries` | 询价任务列表（分页）/ 创建（JSON Schema 校验） |
| GET | `/inquiries/{id}` | 任务详情（数据分级校验） |
| POST | `/inquiries/{id}/analyze` | 触发分析，`202` + `taskRunId` |
| GET | `/task-runs/{id}` | 轮询任务状态 |
| POST | `/search` | 检索候选（当前为最小精确召回） |
| GET | `/products/{id}` | 商品详情 |
| GET | `/admin/audit` | 审计日志（admin/owner；支持 user_id/action/object_type/result/from/to/page） |

统一响应：`{ok,data,warnings,traceId}`；失败：`{ok:false,error:{code,message,fields},traceId}`，HTTP 状态按错误码映射（401/403/409/422/429/500 等）。

环境变量：`PQ_TOKEN_SECRET`（令牌 HMAC 密钥）、`PQ_ADMIN_PASSWORD`（空库引导管理员口令）。生产环境必须设置；缺失时仅本地开发默认值并告警。

工作线程按 `worker.threads` 并发消费 `task_run` 队列（`analyze` / `ocr` / `import` / `export`），执行期每 `worker.heartbeat_ms` 更新心跳，失败按 `min(2^attempts, 8) × 30s` 指数退避重试，超过 `worker.max_attempts` 终止；启动与维护线程会回收心跳超时的 `running` 任务。当前执行器除 `analyze`（本地 LLM）外仍是占位实现，接入真实 OCR/模型/导入器时替换 `execute_task`。

> HTTPS：在 `config/server.json` 的 `server` 节点同时配置 `tls_cert` / `tls_key` 即启用 HTTPS（rustls + ring，TLS 1.2/1.3，ALPN `h2` + `http/1.1`）；只配其一会在配置校验阶段报错。私钥可加密，口令只从环境变量 `PQ_TLS_KEY_PASSWORD` 读取，不写进配置或仓库。两者都缺省时仍以明文 HTTP 启动并打印告警，仅限本机开发，禁止暴露到局域网/公网。开发证书用 `scripts/generate_dev_cert.ps1` 生成（自签，仅受控内网信任）。

审计：登录成功/失败/拒绝、退出、询价创建、触发分析、任务完成/失败均由服务层写入 `audit_log`（业务写与审计同事务）；`/admin/audit` 仅 admin/owner 可查询元数据，`before_json/after_json` 不对外返回。备份脚本按「详细设计08 §11」生成一致性副本、SHA256SUMS、manifest 与完整性校验；恢复脚本默认只演练校验，`-Force` 才覆盖。

## 配置与数据库

- 无 `config/server.json` 时使用内置默认值（监听 `127.0.0.1:8443`，库文件 `data/pricepair.db`）；样例见 `config/server.example.json`。
- 显式传入路径但文件不存在、或字段非法时，`bootstrap()` 返回 `VALIDATION_FAILED` 并携带字段列表；范围按设计规则表校验（`server.port` 1024~65535、`worker.threads` 1~16 等），`search.max_candidates` / `backup.keep` 越界则告警并取默认值。
- `server.request_timeout_ms` 作为首包超时应用于 HTTP/HTTPS 监听；`server.http_threads` 目前只做范围校验，尚未绑定 tokio runtime 线程数。
- 迁移按版本顺序在单事务内执行，记录 `schema_migrations.version/name/applied_at/checksum`；已应用版本的 SQL 被修改时会拒绝启动（`CONFLICT_VERSION`）。迁移前自动在线备份到 `backup/backup_YYYYMMDD_NNN.db`，迁移后执行 `integrity_check`、外键检查、核心查询回归与数据完整性清单，任一项失败整体回滚并保留备份。
- 日志同时输出到 stderr 与 `data/logs/quote-YYYY-MM-DD.log`（按日滚动）；日志目录不可写时启动失败（退出码 3）。
- 密钥、证书、数据库口令只放在后端配置 / 环境变量，不进入客户端与仓库。

## 对话模型接入（BYOK）

对话系统支持使用自己的大模型 API，入口在「设置 → 模型服务」：

- 填写服务商、接口协议、接口地址（Base URL）、API Key 与模型名；内置 OpenAI / Anthropic（Claude）/ Google Gemini / DeepSeek / 通义千问 / Kimi / 智谱 GLM / 讯飞星辰 / 字节豆包 / 腾讯混元 / 百度千帆 / MiniMax / 硅基流动 / OpenRouter / Groq / Mistral / xAI / 本机 Ollama / LM Studio 预设，也可完全自定义。本机模型（如 Ollama）可以不填 Key。
- 接口协议分三类：OpenAI 兼容（大多数服务商）、Anthropic Messages（Claude）与 Google Gemini；选择服务商会自动带出对应协议，也可手动切换。
- 各模型的字段差异自动处理：推理模型（o 系列、GPT-5 及以后）不接受自定义 temperature 并使用 `max_completion_tokens`；讯飞星辰固定采样参数；Claude 的 `max_tokens` 必填且思考模型不传 temperature；Gemini 的思考签名会在多轮工具调用中原样回传。
- 配置保存在本机偏好文件（`PersistenceManager`，Windows 为 `%APPDATA%/quote/preferences.json`），不进入仓库与数据库；请求只发往用户填写的接口地址。「测试连接」会真实发起一次极小的请求。
- 对话采用流式（SSE）回复，并启用函数调用：模型可调用 `create_inquiry` / `list_inquiries` / `get_inquiry` / `open_workbench` / `search_files` / `read_file` / `search_file_content` / `web_search`，帮你创建、查询询价任务、检索本地文件与联网搜索；金额计算、审核与导出不开放给模型。
- 输入框底部显示实时输出速度（token/s），点击可查看「对话详情」：耗时、输入/输出 token、缓存命中、上下文占用与总 token；思考强度（关闭 / 低 / 中 / 高）也在该弹窗中调整，按协议映射到 `reasoning_effort` / `thinking.budget_tokens` / `thinkingConfig.thinkingBudget`；推理模型的思考过程实时流式展示，可折叠查看，并随聊天历史保存。
- 每条助手回复下方展示工具调用详情：每个工具的具体调用参数与返回结果；失败回复可直接「重试回复」。宽窗口下对话页提供常驻侧边栏（新建、搜索、切换、删除会话）。
- 对话同时提供本地文件与联网工具：`search_files`（按文件名搜索）、`search_file_content`（按内容检索）、`read_file`（读取正文）与 `web_search`（联网搜索）。文件工具只能访问设置里的「文件工作目录」（`LlmConfig.fileRoot`，留空时为用户主目录），越界路径会被拒绝。
- 未配置模型时，对话会提示先完成配置；`/analyze`、`/export` 仍走既有命令逻辑。
- 代码入口：`lib/llm/`（类型与预设、配置管理、多协议客户端 `openai_client` / `anthropic_client` / `gemini_client`、对话代理与工具），设置表单见 `lib/pages/settings/model_settings_card.dart`。

## UI 说明

- **启动流程**：白底 `SplashPage`（居中黑色「Quote」）→ 异步完成 Rust 初始化与预热 → 带动画 `pushReplacement` 进入独立系统页面（按 `StartupManager` 持久化的默认进入系统进入「对话」或「工作台」）；失败显示错误与重试。
- **持久化管理器**：`PersistenceManager.instance` 提供 get/set/remove/clear，默认内存后端，可实现 `StorageBackend` 切换。
- **字体管理器**：`resources/sans` 下 9 个字重的 GlowSansSC 注册为 `GlowSans`，由 `FontManager.instance.applyToTheme()` 应用。
- **黑暗模式**：`ThemeManager.instance.toggle()` / `setMode()`，经 `PersistenceManager` 持久化，`ValueListenableBuilder` 重建 MaterialApp。
- **系统顶栏**：两个独立系统各自持有自己的 `Scaffold` + 顶栏（`HomePage` / `WorkPage`），通过共享组件 `SystemAppBar` 复用「设置 + 主题切换」；系统返回键按各自系统自身行为（对话 → 退出应用，工作台 → 返回来源）。
- **原生窗口标题栏**：`rust/src/platform.rs` 通过 Win32 / DWM 直接设置窗口标题与标题栏配色（深色模式下与内容融为一体），由 `WindowChromeManager` 经 FRB 桥接驱动：标题随页面切换（对话 / 工作台 / 设置），配色跟随应用主题；非 Windows 平台静默忽略。
- **对话系统**：`HomePage`（路由 `/chat`，独立页面）采用「消息流 + 常驻输入区」布局，支持快捷指令、`/analyze` 创建询价任务（系统消息 + 一键跳转「工作台」）、接入自配置大模型的流式回复（可停止生成）与多轮工具调用；输入区可添加本地附件（图片缩略图 / 文档卡片），随消息一起展示，附件名称写入 `/analyze` 的原始需求，并作为附件名带给对话模型。
- **工作台系统**：`WorkPage`（路由 `/work`，独立页面）采用「任务列表 + 任务详情 + 结果与报价」三栏布局，数据来自 `ApiClient.listInquiries` / `getInquiry`，窄屏时结果面板以弹窗呈现。
- **设置页**：`SettingsPage`（路由 `/settings`）提供主题模式（跟随系统 / 浅色 / 深色）、默认打开系统、版本与底层框架状态，以及恢复默认设置。
- **启动偏好**：`StartupManager` 保存「默认打开」的系统（默认对话），持久化经 `PersistenceKeys.startupTarget`；聊天 → 工作台的跳转通过 `Navigator.pushNamed(AppRoutes.work)` 跨系统压栈，返回时回到聊天；不再有运行时模式切换。
- **动画管理器**：`AnimationManager.instance` 提供 `pageTransition` / `entrance` / `switchIcon`。
- **本地图标**：不再使用 Material Icons，页面图标统一从 `AppIcons` 获取 SVG 文件名，由 `AppIcon` 渲染 `resources/icons/` 下的本地 SVG（按主题色染色），可替换 `AppIconProvider`；所需图标在 `pubspec.yaml` 中按需声明，不打包整个图标库。
- **附件选择**：`AttachmentPicker` 在 Windows 上通过系统原生「打开文件」对话框选取文件（纯 Dart `Process` 调用，不引入 Flutter 插件，保持无需开发者模式的构建方式），其他平台可手动输入文件路径。
