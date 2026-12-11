# 开发交接说明：报价复用与复核系统

> 交接时间：2026-12-06  
> 代码基线：`7dad193`（工作区干净）  
> 技术栈：Flutter 3.50.1 / Dart 3.14 / Rust 1.100（已迁移到 Dart 进程内后端，见 `README.md`）/ flutter_rust_bridge 2.13 / axum  
> 交接目标：把当前「底层框架」推进到可演示、可验收的成品（P0 闭环），而不是继续堆基础设施。  
> 注意：本交接文档描述的是迁移前基线；后端已整体迁移到 Dart（进程内运行），见 `README.md`。

---

## 0. 交接结论（先看这段）

当前仓库不是「快做完了」，而是 **基础设施已完成、业务功能刚起步**：

- **Rust 侧已具备**：数据库与版本化迁移、配置校验、结构化日志、备份/完整性检查、Argon2id 鉴权、HMAC 令牌、角色权限、审计日志、持久化任务队列（领取/心跳/重试/恢复）、axum HTTP 框架、统一错误模型、定点数/单位换算。
- **基线验证结果（交接时实测）**：
  - `cargo test --manifest-path rust/Cargo.toml`：**53 个单测 + 1 个 bridge smoke 全部通过**。
  - `flutter analyze`：**No issues found**。
  - `flutter test`：**5 个 Dart 测试通过**。
- **业务侧基本未做**：检索只是 `LIKE` 精确匹配；FTS 表没有写入逻辑；OCR/图片流水线是占位；成本测算、报价草稿、审核、导入/导出、证据链、字段抽取都还没有；任务执行器里只有 `analyze` 接了本地 LLM，`ocr/import/export` 直接返回 `"{}"`。
- **Flutter 侧只有**：启动页、对话页、工作台（任务列表 + 详情）、设置页。没有登录、需求卡、候选、证据、成本、审核、导出、导入、别名、价格快照、审计等页面。
- **Android**：未开始。

因此下一阶段的重点不是修 bug，而是按设计文档把 P0 业务闭环完整实现出来：

> 询价 → 分析 → 需求卡/缺字段 → 商品与历史报价候选 → 规格补全 → 成本测算 → 报价草稿 → 人工覆盖 → 审核 → Excel/PDF 导出

`文档/详细设计00~09` 是需求与验收的唯一依据，代码实现与文档冲突时以文档为准，先记录冲突再改。

---

## 1. 产品目标与范围

**一句话**：报价员把客户发来的文字、图片、聊天记录丢进系统，系统识别需求、检索商品和历史报价、提示缺失字段、按规则算成本、生成报价草稿，审核后导出 Excel/PDF。

范围按 `文档/详细设计09-追踪矩阵与开放问题/01-功能需求追踪矩阵.md`：

- **P0（成品底线，必须做）**：F-01 ~ F-22，Windows 完整工作台 + 后端闭环。
- **P1（P0 完成后再做）**：F-23 Android 拍照上传与查看、F-24 别名审核、F-25 对话导出文件导入、F-27 模型服务切换、F-28 图片感知哈希、F-29 反馈记录。
- **P2（不做）**：F-30 多企业隔离。

**「成品」的验收定义（P0）**：

1. Windows 应用可以从「一张图 / 一段文字 / 一个聊天记录文件」开始，在一个任务里走完到「报价草稿导出」的全过程。
2. 15 条必测场景（`详细设计07-测试/07-必测场景.md`）全部有可重复的测试记录。
3. 同一输入 + 同一规则版本重复计算，金额完全一致。
4. 无证据的建议显示空状态，不生成看似确定的结论。
5. 能用文档从零安装、启动、备份、恢复，并跑通同一演示任务（工作包 I 的完成条件）。
6. Android 为 P1，不阻塞 P0 验收。

---

## 2. 当前状态盘点

| 模块 | 状态 | 位置 / 说明 |
| --- | --- | --- |
| 数据库与迁移 | ✅ 完成 | `rust/migrations/001_init.sql` 已按详细设计 02 建全表；迁移含校验和、迁移前备份、完整性/外键检查 |
| 配置 / 日志 / 备份 | ✅ 完成 | `rust/src/config.rs`、`rust/src/util/logging.rs`、`rust/src/db/backup.rs`、`scripts/` |
| 鉴权 / 权限 / 审计 | ✅ 完成 | `rust/src/auth/`、`rust/src/services/auth_service.rs`、`api/handlers/audit.rs` |
| HTTP 框架与路由 | 🟡 框架完成，接口少 | `api/router.rs` 只有 auth / customers / inquiries / search / products / task-runs / audit |
| 任务队列 | 🟡 框架完成 | `services/task_queue.rs`；`analyze` 调本地 LLM，`ocr/import/export` 是占位 |
| 检索 | 🟡 最小实现 | `services/search_service.rs` 仅商品 `LIKE`；`search_document` FTS 表无人写入 |
| 领域对象 | 🟡 部分 | `Decimal/Money/Quantity/单位换算` 已有；需求卡、候选、成本明细、草稿等领域对象未建 |
| OCR / 图片流水线 | 🔴 占位 | `model_adapters/*` 只有 trait 与降级实现 |
| 成本测算 / 规则解释器 | 🔴 未开始 | 表 `pricing_rule/cost_calculation` 已在，服务与接口未建 |
| 报价草稿 / 审核 / 导出 | 🔴 未开始 | 表 `draft/draft_line/override_record` 已在 |
| 导入（Excel/CSV） | 🔴 未开始 | 表 `import_batch/import_row` 已在，服务与接口未建 |
| 价格快照接口 | 🔴 未开始 | 表 `inventory_snapshot/supplier_quote/material_price` 已在 |
| Flutter 页面 | 🟡 骨架 | `lib/pages/` 只有 splash / home(chat) / work / settings |
| 登录 / 会话 | 🔴 未开始 | 桌面端目前直接经 FRB 访问本地库，无登录态 |
| Android | 🔴 未开始 | 只有 Flutter 默认工程 |
| 测试 | 🟡 偏少 | Rust 53+1；Dart 5；没有业务集成测试，没有 15 条验收场景 |

**关键判断**：表格里 🟡/🔴 的部分就是接下来的全部工作量，约占成品工作量的 70% 以上。

---

## 3. 环境与运行

### 3.1 必需环境

- Windows 10/11 x64
- Flutter 3.50.1（Dart 3.14）
- Rust 1.100（rustup，`cargo` 在 PATH）
- Visual Studio 2022 Build Tools（C++ 桌面开发）
- flutter_rust_bridge_codegen 2.13.0：`cargo install flutter_rust_bridge_codegen --version 2.13.0`
- Android 端另需 JDK 17 + Android SDK（P1 再做）

### 3.2 首次运行

```powershell
flutter pub get

# 基线验证
cargo test --manifest-path rust/Cargo.toml
flutter analyze
flutter test

# Windows 桌面
flutter run -d windows
```

后端服务：

```powershell
Copy-Item config/server.example.json config/server.json
$env:PQ_TOKEN_SECRET = "<至少 32 字节的随机串>"
$env:PQ_ADMIN_PASSWORD = "<首次引导管理员口令>"
cargo build --manifest-path rust/Cargo.toml --bin pq-server
rust/target/debug/pq-server.exe config/server.json
```

- `config/server.json`、`data/`、`models/`、证书均不入库。
- 本地 LLM 需要 GGUF 模型，路径配置在 `model.local_primary_path`；没有模型时 `analyze` 会降级为原样返回查询计划。
- 无 `config/server.json` 时使用内置默认值（`127.0.0.1:8443`，库 `data/pricepair.db`）。

### 3.3 修改桥接代码后

```powershell
flutter_rust_bridge_codegen generate
```

生成文件（`lib/src/rust/`、`rust/src/frb_generated.rs`）**不要手改**。

---

## 4. 必须遵守的工程约定

1. **文档优先**：动手前读对应章节（`文档/详细设计XX-.../` 已按章节拆好）。实现与文档不一致时，先停下确认，不悄悄改口径。
2. **分层红线**（详细设计 01 §3.2）：
   - `api/` 只做参数解析、鉴权、DTO 校验、调服务、错误映射；**不写 SQL、不做定价/OCR**。
   - `services/` 编排业务、写审计、管理事务；**不拼 SQL、不信客户端未校验值**。
   - `domain/ rules/ util/` 纯计算；**不依赖 HTTP/DB/模型/文件系统**。
3. **金额与数量一律定点**：`i64` 最小单位 + `scale`，禁止用 `f64` 参与金额累加或舍入；统一 half-up。
4. **所有业务写操作带审计**：业务写与 `audit_log` 同一事务。
5. **迁移只增不改**：修改已应用的 `001_init.sql` 会导致校验和不一致、服务拒绝启动。新结构写 `002_xxx.sql`。
6. **错误边界**：跨 API/桥接只返回稳定 `code/message/fields`；SQL、路径、内部原因只进日志。
7. **模型不参与金额计算**：模型只产出结构化候选与说明；推测值必须人工确认才能进入成本测算。
8. **每完成一个功能**：补单元/集成测试，并保证 `cargo test`、`flutter analyze`、`flutter test` 全绿再提交。
9. **数据分级**：企业数据必须带 `approval_id`，且只在 `data/enterprise_authorized/<approval_id>/` 下；合成数据标 `synthetic`。
10. **不引入需要 Windows 开发者模式/symlink 的 Flutter 插件**：当前 native assets 方案是刻意设计，保持。

---

## 5. 开发路线图（按顺序执行）

> 下面是建议顺序，不是日期表。每个阶段完成后才进入下一阶段；每阶段都要有可运行的验收结果。

### 阶段 1：样例数据 + 导入底座 + FTS 写入（最优先）

**为什么先做**：没有数据，后面的检索、候选、成本、UI 都无法验证；现在仓库里没有任何 CSV/Excel 样例数据。

**要做的事**：

1. **合成演示数据**（固定种子、可重复生成）
   - 新增 `rust/src/bin/seed_demo.rs`（或 `scripts/seed_demo.sql` + PowerShell 包装）。
   - 内容建议：2 个客户、3 个商品品类、20 个商品（含型号/ERP/别名/属性）、3 个供应商、10 张历史报价（约 30 行，含部分「无成本明细」）、库存快照、供应商报价、材料价格、3 条定价规则。
   - 所有行 `source_tag='synthetic'`；同一命令重复执行不产生重复数据（按自然键 upsert 或先清后插）。
2. **FTS 索引维护**
   - 新增 `rust/src/db/fts_index.rs`：`upsert_product`、`upsert_quote_line`、`upsert_message`、`rebuild_all`。
   - 中文处理：写入时做「原文 + 字符 bigram（或分词结果）」到 `search_document`，查询时同样预处理。不要指望 FTS5 的 `unicode61` 直接分中文。
3. **导入服务与接口**
   - `rust/src/services/import_service.rs`、`rust/src/db/repositories/import_repository.rs`、`rust/src/api/handlers/admin.rs`（或 `imports.rs`）。
   - 接口：`POST /admin/imports`、`GET /admin/imports/{id}/report`、`POST /admin/imports/{id}/commit`、`POST /admin/imports/{id}/rollback`。
   - 文件格式先支持 CSV 与 Excel（建议加 `calamine` 读 Excel），字段映射 JSON 入库；按文件 `sha256` 去重；校验单位、必填、外键、重复行；`staged → validated → committed/rolled_back`。
   - 导入成功后重建相关 FTS。
4. **Dart 侧**：暂时只需 `ApiClient` 能调用导入接口（管理员页在阶段 5 做）。

**完成标准（可验证）**：

- 同一个导入文件执行两次，不产生重复记录。
- 导入后 `/search` 能命中商品与历史报价。
- 错误行能在报告中看到行号、错误码、原因；回滚后数据恢复。
- 新增导入测试（成功、重复导入、错误行、回滚）。

**参考**：`详细设计02-数据库 §7`、`详细设计03-后端接口 §2`、`详细设计04-核心算法 §I`、F-19/F-21。

---

### 阶段 2：检索（三路召回 + 融合 + 打分 + 理由）

**要做的事**：

1. `rust/src/util/chinese_tokenizer.rs`：全半角/大小写归一、单位别名、型号拆解（如 `M8*20`）、中文 bigram/分词（可加 `jieba-rs`，但先以可测试的规则为主）。
2. `rust/src/domain/query_plan.rs`：白名单字段（品类、型号、材料、规格、数量单位、客户、时间范围），禁止任意 SQL/操作符。
3. `rust/src/services/search_service.rs` 重写：
   - 三路召回：
     - ① 精确：型号 / ERP / 商品别名 / 客户别名；
     - ② FTS：`search_document`；
     - ③ 上下文：同客户历史询价、历史报价、时间过滤。
   - 融合：RRF 或文档规定的加权；再按详细设计 04 §D 打分。
   - 硬过滤：数据分级、状态、有效期。
   - 每条候选输出：`sourceType/sourceId/score/matched/different/unknown/reason/evidenceIds/warnings`。
4. `/search` handler 返回结构化候选；无结果时明确空状态（不能静默返回空数组）。
5. 给 `EvidenceLink` 生成最小证据（来源类型、来源 ID、locator、时间）。

**完成标准**：

- 用冻结的测试询价能找到相关历史记录，并解释命中原因。
- 同一查询重复执行结果稳定。
- 不得用 `LIKE` 冒充 FTS 结果；FTS 为��时应显示「索引未建立」而不是假装没找到。

**参考**：`详细设计04 §A~D、§K、§L`、F-04 ~ F-09、必测场景 4/5/8/9。

---

### 阶段 3：附件、OCR、字段抽取、需求卡

**要做的事**：

1. **附件**
   - `attachment_repository.rs`；`POST /inquiries/{id}/attachments`（multipart）。
   - 存 `storage.attachments_dir`；`sha256` 去重；图片记录宽高、尺寸、phash（可后置）。
2. **图片流水线**（`model_adapters/image_pipeline.rs`）
   - 用 `image` crate 做解码、缩放（`ocr.max_image_side`）、缩略图、可选矩形脱敏。
3. **OCR**（`model_adapters/ocr_adapter.rs`）
   - 通过 `std::process::Command` 调用本机 `tesseract`（`chi_sim+eng`），避免 native 链接问题。
   - 保存 `ocr_text`、`ocr_blocks_json`、`parse_status`；失败降级为 `manual`，不丢原文。
4. **analyze 任务**
   - 输入：`inquiry.raw_request` + 附件 OCR 文本。
   - 调 LLM 输出结构化 JSON（品类/型号/材料/数量/规格/缺失项），再用 JSON Schema 校验。
   - 失败：任务标 failed，保留原始模型输出到日志/`candidate_json`，允许人工重跑。
   - 成功：写 `inquiry_line`、`requirement_field`（`recognized/inferred/needs_confirmation/missing`），并生成 `query_plan_json`。
   - **推断值不得直接进入成本计算**，必须人工确认。
5. `PATCH /inquiries/{id}/fields`：确认/修改字段，写审计。
6. 状态机按 `详细设计06 §3` 推进（DRAFT → ANALYZING → NEEDS_INPUT/SEARCHED ...）。

**完成标准**：必测场景 1/2/3/9/10 通过；非法 JSON 转人工且原始输出可查；缺失字段明确提示。

**参考**：`详细设计04 §E/F/I/M`、`详细设计06 §3/§8/§9`、F-02/F-03/F-08/F-13。

---

### 阶段 4：成本测算、报价草稿、审核、导出

**要做的事**：

1. **仓储**：quote / quote_line / inventory_snapshot / supplier_quote / material_price / evidence_link / cost_calculation / draft / draft_line / override_record。
2. **接口**（按详细设计 03）：
   - `GET /inventory-snapshots`、`GET /supplier-quotes`、`GET /material-prices`
   - `GET /quotes/{id}`
   - `POST /quotes/draft`
   - `PATCH /quotes/{id}/lines/{line_id}`（人工覆盖，必填原因）
   - `POST /quotes/{id}/submit`、`POST /quotes/{id}/confirm`
   - `GET /quotes/{id}/export`
   - `GET /drafts/{id}/versions`
3. **规则解释器**：`rust/src/rules/rule_model.rs` + `interpreter.rs`
   - 规则 JSON 是受控操作（加/乘/百分比/阶梯/最低价等），**禁止 eval / 任意代码执行**。
   - 每一步输出 `components/steps/result`，可解释、可复现。
   - 版本已被使用后不可修改（数据库触发器已有，服务层要给出友好错误）。
4. **草稿**
   - 每条 `draft_line` 绑定 `cost_calculation`；总额用定点汇总。
   - 覆盖必须记录 `override_record`（原因码、原值、新值、操作人）。
   - 重新计算必须确定性：同输入同规则版本 → 完全一致。
5. **导出**
   - Excel：`rust_xlsxwriter`；PDF：`printpdf`（需嵌入中文字体，可用 `resources/sans` 的 GlowSans 子集）。
   - 导出前校验：草稿已审批、金额一致、无缺失证据；导出写审计。
6. **权限**：`quoter` 可建草稿/提交，`reviewer` 才可确认，`owner/admin` 可导出。

**完成标准**：必测场景 6/7/8/11/12/13/14 通过；缺必需输入拒绝出价；同输入两次结果完全一致；越权调用被后端拒绝。

**参考**：`详细设计04 §G/H`、`详细设计06 §2/§4/§5`、F-10 ~ F-16、F-26。

---

### 阶段 5：Windows 完整工作台 UI

**先做一个架构决策（必须在写页面前定）**：

- 方案 A（保持现状）：Windows 走 FRB 直接访问本地库；需要把登录/会话/权限也通过桥接暴露，Android 走 HTTP。优点是离线、快；缺点是要维护两套入口的权限一致性。
- 方案 B（推荐给成品）：Windows 也连本机 `pq-server`（127.0.0.1，进程内或子进程），Flutter 统一走 HTTP `ApiClient`；FRB 只保留窗口标题、平台能力、启动/迁移。优点：登录、权限、审计只有一套实现，Android/Windows 行为一致；缺点是本地多一层 HTTP。

无论选哪个，`ApiClient` 都应该是可替换 transport 的抽象，页面只依赖它。

**页面清单**（详细设计 05 §3）：

1. 登录页 + `SessionManager`（token、角色、退出清理）
2. 任务收件箱（列表、筛选、新建、转交、取消、失败重跑）
3. 询价详情（原消息、附件、需求卡字段/来源/状态、缺失字段、冲突、重跑分析）
4. 商品候选（图片、型号、品类、规格、命中原因、分数、证据、接受/排除/新建商品）
5. 历史报价 + 库存/供应商/材料价格快照
6. 成本测算工作区（选基准、补规格、每步结果、人工覆盖、重算）
7. 审核页（草稿版本、金额、证据、风险、修改记录、退回/确认）
8. 报价单预览与导出（Excel/PDF、对客字段、内部信息隐藏）
9. 商品与别名（审核）
10. 规则页（版本、公式、使用记录）
11. 导入页（字段映射、校验结果、错误行、回滚）
12. 审计页（现有 `/admin/audit` 接口）
13. 设置页（主题、默认系统、服务地址/离线模式）

**实现方式**：

- 每个页面配一个 `ChangeNotifier` ViewModel（详细设计 05 §5/§11），页面不写业务判断。
- 统一 8 种状态映射（详细设计 05 §6）：加载、空、错误、权限不足、离线、部分成功、冲突、就绪。
- 三栏布局（05 §2），窄屏弹窗；固定列、分页表格（05 §13）。
- 证据角标统一调 `openEvidence(id)`；无证据显示固定文案。
- 复用现有 `AppIcon` / `SystemAppBar` / 主题；不要为每个页面造轮子。

**完成标准**：工作包 F 的完成条件——操作者能在 UI 里从一个任务完成「收图 → 报价草稿」全过程；不再需要靠命令行/数据库。

**参考**：`详细设计05` 全部、`前端模式设计/`（若有冲突，以 05 为准）。

---

### 阶段 6：验收测试、打包与文档

1. 按 `详细设计07 §10` 的 15 条验收用例卡，写 Flutter 集成测试 / Rust 集成测试，逐条记录结果。
2. 性能测试：按 `详细设计07 §8` 的指标（大表格、检索、迁移、导出）跑一遍并留报告。
3. 发布：`flutter build windows --release`，`pq-server` release 构建，配置样例，TLS 证书脚本。
4. 备份/恢复演练：用 `scripts/backup.ps1` / `scripts/restore.ps1` 实际恢复一次。
5. 文档：部署说明、用户手册、数据库说明、演示脚本（3 分钟演示流程）。
6. 清理：删除临时日志、调试代码、未使用的依���。

**完成标准**：另一台干净电脑按文档能安装并跑通演示任务。

---

### 阶段 7（P1）：Android 现场端

- 登录、任务列表、拍照/选图、补充文字与数量、分析状态、候选查看与选择、转交 Windows。
- 走 `pq-server` 的 HTTPS + token；离线队列按 `sha256` 去重；局域网地址配置。
- 参考：`详细设计05 §8`、F-23、工作包 G。

---

## 6. 建议的第一个两周迭代（可直接照做）

1. **读文档**（1 天）：`文档/README.md` → `00-导读` → `01-总体架构 §2/§3` → `02-数据库 §3` → `04-核心算法 §A~D` → `05-前端界面 §1~3`。
2. **跑基线**（0.5 天）：按 §3 命令跑通 `cargo test` / `flutter analyze` / `flutter test` / `flutter run -d windows`，记录问题。
3. **样例数据**（2 天）：`seed_demo` + 固定种子 + 可重复执行。
4. **FTS 写入与重建**（1 天）：`fts_index.rs` + seed 后重建 + 测试。
5. **检索服务 v1**（3 天）：精确 + FTS 两路召回、理由、空状态；三路里的「客户上下文」可放 v2。
6. **`/search` 接口与测试**（1 天）：HTTP 端到端测试 + 无结果测试。
7. **工作台候选区域最小 UI**（2 天）：在详情页展示候选、命中原因、证据角标（先不做接受/排除）。
8. **收尾**（0.5 天）：更新 README，提交 PR，确保全绿。

**第一个 PR 的验收**：在 UI 里输入「2.0mm 铝板」，能看到来自 seed 数据的商品/历史报价候选及命中原因。

---

## 7. 待确认的问题（需要项目负责人/企业回答）

1. 最终验收时间点与验收形式（演示？文档？测试报告？）。
2. 首期是否必须包含 Android，还是 Windows P0 优先？
3. 是否已有可用的企业脱敏数据、成本/加价规则、审核人？没有就继续用开放/合成数据，并在报告中注明。
4. Windows 端采用 FRB 直连还是本机 HTTP（影响登录/权限实现，见阶段 5）。
5. 报价单对客模板（Excel/PDF 字段、公司抬头、税率、有效期）。
6. 是否需要多用户同时使用（决定是否必须做完整登录/角色体系）。
7. 本地 LLM 模型文件是否已确定（MiniCPM-V GGUF？路径？显存/内存预算？）。

---

## 8. 常见坑与红线

- **不要改 `001_init.sql`**：迁移校验和会拒绝启动。新增 `002_*.sql`。
- **不要用 `f64` 算钱**：用 `Money/Decimal/fixed_point`。
- **不要把模型输出直接写正式字段或直接算价**：必须 schema 校验 + 人工确认。
- **不要用 `LIKE` 冒充检索**：FTS 未建立就明确报「索引未建立」。
- **不要在页面里写 SQL 或业务判断**：页面只绑 ViewModel。
- **不要先做聊天皮肤、动画、统计图表**：先把 P0 闭环打通。
- **不要在未审核状态下导出报价**。
- **不要把企业数据、密钥、证书、模型提交进仓库**。
- **不要手改生成代码**（`lib/src/rust/**`、`rust/src/frb_generated.rs`）。
- **不要引入需要开发者模式的插件**；native assets 方案要保留。
- **不要相信「任务跑成功了」**：`task_run.candidate_json` 可能只是模型原文，必须校验落库才算业务成功。

---

## 9. 参考资料索引

- 需求与总体设计：`文档/设计文档V1.2/`
- 详细设计（实现依据）：`文档/详细设计00-导读` ~ `详细设计09-追踪矩阵与开放问题`
- 前端模式设计：`文档/前端模式设计/`
- 环境配置：`文档/环境配置.md`
- 项目说明与命令：`README.md`
