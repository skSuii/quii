# Quote · Electron 重写版

报价复用与复核系统：**Electron 主进程（TypeScript 后端） + Preload 安全桥 + Vue 3（TypeScript 前端）**。

这是仓库根目录 Flutter 客户端（`lib/`）的完整 Electron 重写：后端分层、SQLite 迁移、认证与权限、检索、任务队列、三类大模型协议客户端、对话代理与工具、局域网手机访问、对话 / 工作区 / 设置全部页面都按原实现逐文件迁移，设计文档仍见仓库根目录的 `文档/`。

## 技术栈

| 层 | 技术 |
| --- | --- |
| 应用壳 | Electron 45 |
| 后端（main 进程） | TypeScript + better-sqlite3（内置 SQLite / FTS5） |
| 前端（renderer） | Vue 3 + Vue Router + TypeScript |
| 构建 | electron-vite（Vite 8） |
| 测试 | Vitest（后端 / LLM / 组件） |

## 目录结构

```
electron/
├── src/
│   ├── shared/                  # 前后端共享：数据模型、IPC 契约、LLM 类型、聊天模型
│   ├── main/                    # TypeScript 后端（Electron 主进程）
│   │   ├── index.ts             # 应用入口：窗口、后端宿主、IPC 注册
│   │   ├── backendHost.ts       # 懒启动 / 失败重试的后端宿主
│   │   ├── ipc.ts               # 所有 IPC 通道（统一 ApiResult 错误封装）
│   │   ├── resources.ts         # 迁移 SQL / 手机页面 / 默认配置的只读资源
│   │   ├── backend/             # 与 lib/core 对应
│   │   │   ├── backend.ts       #   门面：配置 → 迁移 → 管理员 → 任务队列 → 业务接口
│   │   │   ├── config.ts        #   配置模型与校验
│   │   │   ├── configLoader.ts  #   配置文件加载
│   │   │   ├── database.ts      #   SQLite 接口 + better-sqlite3 实现
│   │   │   ├── migrations.ts    #   版本化迁移（校验和、备份、完整性回归）
│   │   │   ├── repositories.ts  #   只放 SQL 的仓储层
│   │   │   ├── services.ts      #   权限、审计、认证、询价、检索
│   │   │   ├── security.ts      #   Argon2id 密码哈希 + HMAC-SHA256 令牌
│   │   │   ├── taskQueue.ts     #   持久化任务队列（失败退避重试）
│   │   │   ├── ftsIndex.ts      #   FTS5 索引维护
│   │   │   ├── searchText.ts    #   中文 bigram 切分与查询表达式
│   │   │   ├── errors.ts        #   统一错误码 / AppError
│   │   │   ├── timeUtil.ts      #   ISO 8601 时间与 trace_id
│   │   │   └── appPaths.ts      #   目录解析
│   │   ├── llm/                 # 与 lib/llm 对应（三种协议客户端、代理、工具）
│   │   ├── server/              # 与 lib/server 对应（局域网 HTTP 服务 + 手机页）
│   │   └── managers/            # 文件偏好存储、对话服务、会话导出
│   ├── preload/index.ts         # contextBridge 暴露 window.quoteBridge
│   └── renderer/                # Vue 前端
│       ├── index.html
│       └── src/
│           ├── pages/           # Splash / Home（对话 + 工作区）/ Settings
│           ├── components/      # UI 基础件、对话、工作区、命令面板、设置卡片
│           ├── composables/     # useChat：对话主页的全部状态与流程
│           ├── managers/        # 主题、强调色、持久化、会话历史、模型配置、局域网
│           ├── api/client.ts    # 解包 ApiResult → ApiException 的唯一入口
│           ├── theme/           # 设计系统令牌（TS 侧）
│           ├── styles/          # CSS 设计令牌 + 基础样式 + 字体
│           └── constants/       # 全部中文文案、时长、品牌色
├── assets/
│   ├── migrations/              # 与旧项目逐字节相同的迁移 SQL（校验和兼容）
│   └── phone_web/index.html     # 手机端局域网页面
├── config/server.example.json   # 配置样例（复制为 server.json 后生效）
├── resources/sans/              # GlowSansSC 9 个字重
├── scripts/                     # 备份 / 恢复演练 / 开发证书
└── tests/                       # 旧项目全部测试的 Vitest 迁移
```

## 进程架构

- **main**：唯一能访问数据库、文件系统与网络的进程。`QuoteBackend` 直接提供与旧 HTTP 接口一致的 camelCase 数据；失败抛 `AppError { code, message, fields }`。
- **preload**：只暴露 `window.quoteBridge`，每个调用返回 `ApiResult<T>`（成功值或结构化错误），不暴露任何 Node 能力。
- **renderer**：Vue 页面；`api/client.ts` 解包 `ApiResult`，失败转成 `ApiException`。SQL、文件路径与内部异常不会穿透到 UI。
- **流式对话**：renderer 生成 `requestId` 并先订阅事件，再通过 `llmChat` 启动 main 里的 `ChatAgent`；文本 / 思考 / 用量 / 工具事件逐条推送，`llmStop` 通过 `AbortController` 关闭底层连接。

## 数据与配置

- **开发**：基准目录为 `electron/`，数据库 `data/pricepair.db`，配置 `config/server.json`（不存在时使用内置默认值）。
- **打包后**：基准目录为 `app.getPath('userData')`（Windows 为 `%APPDATA%/quote`），首次启动会把 `config/server.example.json` 复制为 `config/server.json`。
- **偏好文件**：`%APPDATA%/quote/preferences.json`，与旧 Flutter 客户端同一路径、同一键名，已有主题 / 模型配置 / 对话历史可直接沿用。
- **数据库兼容**：迁移 SQL 与旧项目逐字节相同，`schema_migrations` 的校验和校验会拒绝被修改过的版本；旧库可直接打开。旧版本把库放在可执行文件旁的 `data/` 下，需要时手动复制到新位置。
- 环境变量：`PQ_TOKEN_SECRET`（令牌 HMAC 密钥）、`PQ_ADMIN_PASSWORD`（空库引导管理员口令）、`PQ_SERVER_CONFIG`（配置文件路径）。
- 空库首次启动会引导管理员 `admin`（口令来自 `PQ_ADMIN_PASSWORD`，默认 `admin123`）；桌面端默认信任本机回环请求。

## 开发命令

```bash
cd electron
npm install          # 安装依赖并按 Electron ABI 重建 better-sqlite3
npm run dev          # 开发模式（Vite + Electron）
npm run build        # 构建 main / preload / renderer
npm start            # 预览构建产物
npm run typecheck    # tsc + vue-tsc（main / renderer / tests 三套配置）
npm test             # Vitest：后端、LLM、组件测试
npm run dist         # 打包 Windows 安装包（electron-builder）
```

## 功能对照

- **启动链路**：Splash → 后端初始化（配置校验 → SQLite → 迁移 → 引导管理员 → 任务队列）→ 健康检查 → 对话主页；失败显示错误并可重试。
- **对话系统**：消息流 + 常驻输入框，Markdown / 思考过程 / 工具记录折叠展示，流式 token 统计、缓存命中率、上下文占用，附件选择，命令面板（Ctrl K），会话搜索 / 置顶 / 重命名 / 导出 / 删除，`/analyze` 与 `/export` 指令。
- **工作区**：对话内右侧面板（窄屏弹窗），任务选择、详情、触发分析并轮询运行记录、证据链空状态。
- **模型服务**：OpenAI 兼容 / Anthropic Messages / Google Gemini 三种协议，20 个服务商预设，按模型能力自动省略采样参数、切换 `max_tokens` 字段、处理 MiMo 鉴权头与讯飞星辰 MaaS、Gemini 思考签名。
- **局域网手机访问**：桌面端 HTTP 服务 + 一次性令牌 + 二维码，手机页面见 `assets/phone_web/index.html`。
- **设置**：主题三态、6 种强调色、快捷键列表、模型配置、关于、恢复默认设置、局域网访问。
- **原生窗口**：页面切换更新窗口标题；`nativeTheme` 跟随主题模式（含「跟随系统」）。

## 与旧实现的差异

- SQLite 由 better-sqlite3 内置，不再需要 `third_party/sqlite3/sqlite3.dll`。
- 原生窗口标题栏由 Electron `BrowserWindow.setTitle` / `nativeTheme` 实现，替代 Win32 / DWM FFI。
- 文件选择使用 Electron 原生对话框，替代 PowerShell 脚本。
- Flutter Web / Android 的条件实现不再需要；手机端仍是原来的静态局域网页面。
- 字体与动画改为 CSS 实现；界面按 ZCode 风格重新设计：近黑画布、发丝描边、高密度的小字号信息层级，浅色 / 深色两套主题同步适配。
