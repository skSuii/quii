# quote

Flutter (UI) + Rust (底层逻辑) 项目，使用 [flutter_rust_bridge](https://fjallrust.github.io/flutter_rust_bridge/) v2 做桥接，采用 **native assets** 方式集成，不需要 Windows 开发者模式 / symlink 权限。

## 目录结构

```
.
├── lib/                    # Flutter/Dart UI 代码
│   ├── main.dart           # 入口，按主题模式构建 MaterialApp
│   ├── components/
│   │   ├── icons/          # 图标接口（AppIconProvider / AppIcons，可替换）
│   │   └── ...             # 加载指示器、主题按钮、信息卡片
│   ├── manager/            # AppManager / ThemeManager / PersistenceManager /
│   │                       # FontManager / AnimationManager
│   ├── pages/
│   │   ├── splash/         # 启动页：白底 + 居中黑色 Quote 文字
│   │   └── home/           # 首页
│   ├── routes/             # 路由表（转场由 AnimationManager 提供）
│   ├── constants/          # 文案、时长、颜色等常量
│   └── src/rust/           # flutter_rust_bridge 自动生成的 Dart 桥接代码
├── rust/                   # Rust crate（底层逻辑）
│   ├── Cargo.toml
│   └── src/
│       ├── api/            # 暴露给 Dart 的 Rust API（在这里写业务函数）
│       ├── lib.rs
│       └── frb_generated.rs
├── hook/                   # native assets 构建钩子
│   └── build.dart          # 自动编译 rust/ 并链接到 Flutter 应用
├── android/ ios/ linux/ macos/ windows/ web/   # Flutter 各平台工程
├── test/ integration_test/                     # Flutter 测试
├── flutter_rust_bridge.yaml                    # 桥接代码生成配置
└── pubspec.yaml
```

## 开发环境

- Flutter 3.50.1 / Dart 3.14.0
- Rust 1.100.0
- flutter_rust_bridge_codegen 2.13.0（`cargo install flutter_rust_bridge_codegen --locked`）

`cargo` 与 Rust 依赖使用 rsproxy 镜像加速，配置见 `.cargo/config.toml`。

## 常用命令

```bash
# 安装 Dart 依赖
flutter pub get

# 修改 rust/src/api/ 下的 Rust 代码后，重新生成桥接代码（Dart + Rust 两端）
flutter_rust_bridge_codegen generate

# 单独编译 Rust crate
cargo build --manifest-path rust/Cargo.toml

# 运行 / 构建 Windows 桌面应用（native assets 会自动构建 Rust）
flutter run -d windows
flutter build windows --debug

# 静态检查
flutter analyze
flutter test
```

## 桥接开发流程

1. 在 `rust/src/api/` 中编写 Rust 函数，并按需加 `#[flutter_rust_bridge::frb]` 注解。
2. 运行 `flutter_rust_bridge_codegen generate`，生成 `lib/src/rust/` 与 `rust/src/frb_generated.rs`。
3. 在 Flutter 代码中 `import 'package:quote/src/rust/api/xxx.dart';` 调用。
4. 启动时先 `await RustLib.init();`（示例见 `lib/manager/app_manager.dart`，由 Splash 页异步调用）。

## UI 结构说明

- **启动流程**：`main()` 先读取持久化主题设置，再 `runApp(QuoteApp())` → 展示白底 `SplashPage`（屏幕居中只有黑色「Quote」文字，无加载条）→ `AppManager.initialize()` 异步执行 Rust 初始化与资源预加载 → 通过带动画的 `pushReplacement` 跳转到 `HomePage`，加载失败才显示错误与重试按钮。
- **持久化管理器**：`PersistenceManager.instance` 提供 `getString/setString/getBool/setBool/getInt/setInt/remove/clear`，键名集中在 `PersistenceKeys`。默认 `InMemoryStorageBackend`；实现 `StorageBackend` 后调用 `setBackend()` 即可切换到 SharedPreferences / Rust 存储。
- **字体管理器**：`resources/sans` 下 9 个字重的 GlowSansSC 已在 `pubspec.yaml` 注册为 `GlowSans`；`FontManager.instance.applyToTheme()` 把该字体应用到全局 `textTheme` 与 `primaryTextTheme`。更换字体实现 `FontProvider` 并 `FontManager.instance.setProvider()` 即可。
- **黑暗模式**：`ThemeManager.instance.toggle()` / `setMode(ThemeMode)` 即为切换接口；设置通过 `PersistenceManager` 持久化，`main()` 中 `await ThemeManager.instance.init()` 恢复。`QuoteApp` 用 `ValueListenableBuilder` 监听并重建 `MaterialApp`，所有页面自动跟随。
- **动画管理器**：`AnimationManager.instance` 集中管理时长与非线性曲线，并提供 `pageTransition`（淡入 + 上滑 + 回弹缩放）、`entrance`（淡入 + 回弹缩放）、`switchIcon`（旋转 + 缩放）三种效果。路由与 Splash / 主题按钮均调用它，调整动画只需改一处。
- **图标接口**：页面图标统一从 `AppIcons` 获取，默认由 `MaterialIconProvider` 提供。后续换成自定义图标时实现 `AppIconProvider`，赋值 `AppIcons.provider = MyProvider()` 即可，页面代码无需改动。
