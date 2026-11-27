# Qt 项目结构说明

## 目录结构

```
quote/
├── src/                    # 源代码目录
│   └── qt/
│       ├── main/          # Qt 主程序源码
│       │   └── main.cpp   # C++ 主入口文件
│       ├── components/    # UI 组件
│       ├── managers/      # 全局管理器（网络、数据、状态等）
│       ├── models/        # 数据模型
│       ├── utils/         # 工具类
│       ├── widgets/       # 自定义控件
│       ├── viewmodels/    # Qt Quick ViewModels
│       ├── screens/       # 页面/屏幕
│       ├── services/      # 服务层
│       ├── networking/    # 网络请求模块
│       ├── databases/     # 数据库相关
│       └── qml/           # QML 文件
│           └── Main.qml   # QML 界面文件
├── include/               # 头文件目录
│   └── qt/                # Qt 头文件
├── resources/             # 资源目录
│   ├── qml/              # QML 资源文件
│   └── images/           # 图片资源
├── tests/                 # 测试目录
├── importedcontent/       # 导入的内容（文档、参考等）
├── build/                 # 构建输出目录
├── .qtcreator/            # Qt Creator 配置
├── CMakeLists.txt        # CMake 构建配置
└── .gitignore            # Git 忽略文件
```

## 详细目录说明

### src/qt/main/
- **main.cpp** - C++ 应用程序主入口文件

### src/qt/components/
- UI 组件的 QML/Cpp 代码
- 可复用的 UI 组件

### src/qt/managers/
- 全局管理器类
- 网络管理器、数据管理器、状态管理器等

### src/qt/models/
- 数据模型定义
- Qt 数据模型（QAbstractItemModel等）

### src/qt/utils/
- 工具函数和工具类
- 通用功能的封装

### src/qt/widgets/
- 自定义 Qt Widgets 控件
- 常规 Qt 控件的封装

### src/qt/viewmodels/
- Qt Quick 的 ViewModel 层
- QML 与业务逻辑的中间层

### src/qt/screens/
- 页面/屏幕
- 应用程序的各个界面

### src/qt/services/
- 服务层
- 独立的功能服务（日志、加密、支付等）

### src/qt/networking/
- 网络请求模块
- API 请求、HTTP 客户端封装

### src/qt/databases/
- 数据库相关代码
- SQLite、ORM 封装等

### src/qt/data/
- 数据存储
- 配置文件、数据文件等

### resources/
- 资源文件存放目录
- `qml/` - 所有 QML 界面文件
- `images/` - 图片、图标等资源文件

### include/
- 头文件存放目录
- `qt/` - Qt 头文件

### tests/
- 测试代码目录
- 单元测试、集成测试

## 开发建议

1. **QML 文件**：放在 `resources/qml/` 目录
2. **C++ 组件**：放在 `src/qt/components/` 或 `src/qt/widgets/`
3. **全局管理器**：放在 `src/qt/managers/`
4. **数据模型**：放在 `src/qt/models/`
5. **工具类**：放在 `src/qt/utils/`
6. **页面/屏幕**：放在 `src/qt/screens/`
7. **网络请求**：放在 `src/qt/networking/`
8. **数据库**：放在 `src/qt/databases/`
9. **服务层**：放在 `src/qt/services/`
10. **测试代码**：放在 `tests/`

## 构建系统

本项目使用 CMake 作为构建系统，通过 `CMakeLists.txt` 配置构建过程。
