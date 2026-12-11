/// 按平台选择窗口标题实现：原生端用 Win32/DWM FFI，Web 端为空实现。
library;

export 'window_chrome_stub.dart'
    if (dart.library.ffi) 'window_chrome_ffi.dart';
