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
│   ├── pages/                 # splash（启动页）/ shell（主壳层）/ home（对话）/ work（工作）/ settings（设置）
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
│       └── frb_generated.rs
├── hook/build.dart            # native assets 构建钩子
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

端内启动链路：`main()` → `SplashPage` → `AppManager.initialize()` → `RustLib.init()` → Rust `bootstrap()`（配置校验 → 日志 → 目录准备 → DB 连接 → 迁移）→ `health()` → 进入主壳层 `AppShell`，按默认模式展示「对话」或「工作」分页。

后端启动链路：`pq-server [config]` → 配置校验 → 日志/trace → DB 迁移 → 引导管理员 → 任务恢复 → 工作线程 → HTTP 监听；Ctrl+C 后停止工作线程、`wal_checkpoint(TRUNCATE)` 落盘。

错误边界：Rust 侧内部异常统一映射为 `BridgeError { code, message, fields }`，Dart 侧转成 `ApiException`；SQL、文件路径与内部原因只进日志，不出 API。错误码表见 `文档/详细设计03-后端接口/01-1.-通用约定.md`。

## 开发环境

- Flutter 3.50.1 / Dart 3.14.0
- Rust 1.100.0
- flutter_rust_bridge_codegen 2.13.0
- Rust 依赖：`serde` / `serde_json` / `thiserror` / `rusqlite`（bundled SQLite，含 FTS5）/ `tokio` / `axum` / `tower-http` / `argon2` / `hmac` / `sha2` / `base64` / `jsonschema` / `log`

`cargo` 与 Rust 依赖使用 rsproxy 镜像加速，配置见 `.cargo/config.toml`。

## 常用命令

```bash
flutter pub get

# 修改 rust/src/api/ 后重新生成桥接代码（Dart + Rust 两端）
flutter_rust_bridge_codegen generate

# Rust 编译与测试（34 单测含 HTTP 端到端 + bridge_smoke）
cargo build --manifest-path rust/Cargo.toml
cargo test  --manifest-path rust/Cargo.toml

# 构建并启动独立后端服务（默认 127.0.0.1:8443，base /api/v1）
cargo build --manifest-path rust/Cargo.toml --bin pq-server
rust/target/debug/pq-server.exe config/server.json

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

统一响应：`{ok,data,warnings,traceId}`；失败：`{ok:false,error:{code,message,fields},traceId}`，HTTP 状态按错误码映射（401/403/409/422/429/500 等）。

环境变量：`PQ_TOKEN_SECRET`（令牌 HMAC 密钥）、`PQ_ADMIN_PASSWORD`（空库引导管理员口令）。生产环境必须设置；缺失时仅本地开发默认值并告警。

工作线程处理 `task_run` 队列（`analyze` / `ocr` / `import` / `export`），失败按 `worker.max_attempts` 重试、心跳超时在启动时恢复。当前执行器是占位实现，接入真实 OCR/模型/导入器时替换 `execute_placeholder`。

> 已知偏差：默认监听的是明文 HTTP（端口沿用 8443）。设计文档要求 HTTPS/TLS 1.2+，证书加载与 `axum-server` rustls 接入尚未完成；不要把当前服务暴露到公网。

## 配置与数据库

- 无 `config/server.json` 时使用内置默认值（监听 `127.0.0.1:8443`，库文件 `data/pricepair.db`）；样例见 `config/server.example.json`。
- 显式传入路径但文件不存在、或字段非法时，`bootstrap()` 返回 `VALIDATION_FAILED` 并携带字段列表；范围按设计规则表校验（`server.port` 1024~65535、`worker.threads` 1~16 等），`search.max_candidates` / `backup.keep` 越界则告警并取默认值。
- 迁移按版本顺序在单事务内执行，记录 `schema_migrations.version/name/applied_at/checksum`；已应用版本的 SQL 被修改时会拒绝启动（`CONFLICT_VERSION`）。
- 密钥、证书、数据库口令只放在后端配置 / 环境变量，不进入客户端与仓库。

## UI 说明

- **启动流程**：白底 `SplashPage`（居中黑色「Quote」）→ 异步完成 Rust 初始化与预热 → 带动画 `pushReplacement` 进入主壳层 `AppShell`（路由 `/shell`），按 `ModeManager` 保存的默认模式展示「对话」或「工作」分页；失败显示错误与重试。
- **持久化管理器**：`PersistenceManager.instance` 提供 get/set/remove/clear，默认内存后端，可实现 `StorageBackend` 切换。
- **字体管理器**：`resources/sans` 下 9 个字重的 GlowSansSC 注册为 `GlowSans`，由 `FontManager.instance.applyToTheme()` 应用。
- **黑暗模式**：`ThemeManager.instance.toggle()` / `setMode()`，经 `PersistenceManager` 持久化，`ValueListenableBuilder` 重建 MaterialApp。
- **主壳层**：`AppShell`（路由 `/shell`）用 `IndexedStack` 承载 `HomePage` 与 `WorkPage`，两个分页平级常驻、切换不压栈，各自状态不丢失；顶栏由壳层统一提供（Dock + 设置 + 主题切换），系统返回键在「工作」时回到「对话」，在「对话」时退出应用。
- **对话分页**：`HomePage` 采用「消息流 + 常驻输入区」布局，支持快捷指令、`/analyze` 创建询价任务（系统消息 + 一键切到「工作」）、模拟流式回复与停止生成；输入区可添加本地附件（图片缩略图 / 文档卡片），随消息一起展示，附件名称写入 `/analyze` 的原始需求。
- **工作分页**：`WorkPage` 采用「任务列表 + 任务详情 + 结果与报价」三栏布局，数据来自 `ApiClient.listInquiries` / `getInquiry`，窄屏时结果面板以弹窗呈现。
- **设置页**：`SettingsPage`（路由 `/settings`）提供主题模式（跟随系统 / 浅色 / 深色）、默认打开模式、版本与底层框架状态，以及恢复默认设置。
- **模式切换**：`ModeSwitchDock`（胶囊形分段切换）接管顶栏标题位置，文案为「对话 / 工作」，只切换当前分页不再压栈；选中药丸为滑动指示器，图标与文字在切换时淡入 + 轻微上滑缩放；`ModeManager.instance` 管理当前模式（默认对话），持久化经 `PersistenceKeys.mode`。
- **动画管理器**：`AnimationManager.instance` 提供 `pageTransition` / `entrance` / `switchIcon`。
- **本地图标**：不再使用 Material Icons，页面图标统一从 `AppIcons` 获取 SVG 文件名，由 `AppIcon` 渲染 `resources/icons/` 下的本地 SVG（按主题色染色），可替换 `AppIconProvider`；所需图标在 `pubspec.yaml` 中按需声明，不打包整个图标库。
- **附件选择**：`AttachmentPicker` 在 Windows 上通过系统原生「打开文件」对话框选取文件（纯 Dart `Process` 调用，不引入 Flutter 插件，保持无需开发者模式的构建方式），其他平台可手动输入文件路径。
