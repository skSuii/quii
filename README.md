# quote

Flutter (UI) + Rust (底层逻辑) 项目，使用 [flutter_rust_bridge](https://fjallrust.github.io/flutter_rust_bridge/) v2 做桥接，采用 **native assets** 方式集成，不需要 Windows 开发者模式 / symlink 权限。

## 目录结构

```
.
├── lib/                    # Flutter/Dart UI 代码
│   ├── main.dart           # 入口，调用 RustLib.init()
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
4. 启动时先 `await RustLib.init();`（示例见 `lib/main.dart`）。
