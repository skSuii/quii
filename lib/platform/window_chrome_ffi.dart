import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _EnumWindowsCallbackNative = Int32 Function(IntPtr hwnd, IntPtr lParam);

typedef _EnumWindowsNative = Int32 Function(
  Pointer<NativeFunction<_EnumWindowsCallbackNative>> callback,
  IntPtr lParam,
);
typedef _EnumWindowsDart = int Function(
  Pointer<NativeFunction<_EnumWindowsCallbackNative>> callback,
  int lParam,
);

typedef _GetWindowThreadProcessIdNative = Uint32 Function(
  IntPtr hwnd,
  Pointer<Uint32> processId,
);
typedef _GetWindowThreadProcessIdDart = int Function(
  int hwnd,
  Pointer<Uint32> processId,
);

typedef _SetWindowTextNative = Int32 Function(IntPtr hwnd, Pointer<Utf16> text);
typedef _SetWindowTextDart = int Function(int hwnd, Pointer<Utf16> text);

typedef _DwmSetWindowAttributeNative = Int32 Function(
  IntPtr hwnd,
  Uint32 attribute,
  Pointer<Void> value,
  Uint32 size,
);
typedef _DwmSetWindowAttributeDart = int Function(
  int hwnd,
  int attribute,
  Pointer<Void> value,
  int size,
);

/// Windows 原生窗口标题与标题栏配色（Win32 / DWM）。
///
/// 纯 Dart FFI 实现，不引入 Flutter 插件，也不依赖 Rust。
class WindowChrome {
  WindowChrome._();

  static bool get _supported => Platform.isWindows;

  static final DynamicLibrary? _user32 =
      _supported ? DynamicLibrary.open('user32.dll') : null;
  static final DynamicLibrary? _kernel32 =
      _supported ? DynamicLibrary.open('kernel32.dll') : null;
  static final DynamicLibrary? _dwmapi =
      _supported ? DynamicLibrary.open('dwmapi.dll') : null;

  static final int _currentProcessId = _supported
      ? _kernel32!
            .lookupFunction<Uint32 Function(), int Function()>(
              'GetCurrentProcessId',
            )()
      : 0;

  static final _EnumWindowsDart? _enumWindows = _supported
      ? _user32!.lookupFunction<_EnumWindowsNative, _EnumWindowsDart>(
          'EnumWindows',
        )
      : null;

  static final _GetWindowThreadProcessIdDart? _getWindowThreadProcessId =
      _supported
      ? _user32!.lookupFunction<
          _GetWindowThreadProcessIdNative,
          _GetWindowThreadProcessIdDart
        >('GetWindowThreadProcessId')
      : null;

  static final _SetWindowTextDart? _setWindowTextW = _supported
      ? _user32!.lookupFunction<_SetWindowTextNative, _SetWindowTextDart>(
          'SetWindowTextW',
        )
      : null;

  static final _DwmSetWindowAttributeDart? _dwmSetWindowAttribute = _supported
      ? _dwmapi!.lookupFunction<
          _DwmSetWindowAttributeNative,
          _DwmSetWindowAttributeDart
        >('DwmSetWindowAttribute')
      : null;

  static int _foundHwnd = 0;

  /// 设置原生窗口标题。
  static bool setTitle(String title) {
    if (!_supported) return false;
    final hwnd = _topLevelWindow();
    if (hwnd == 0) return false;
    final text = title.toNativeUtf16();
    try {
      return _setWindowTextW!(hwnd, text) != 0;
    } finally {
      malloc.free(text);
    }
  }

  /// 同步标题栏深色模式与配色（0xAARRGGBB）。
  static bool setCaptionStyle({
    required bool darkMode,
    required int captionArgb,
    required int textArgb,
    required int borderArgb,
  }) {
    if (!_supported) return false;
    final hwnd = _topLevelWindow();
    if (hwnd == 0) return false;

    var applied = false;
    final dark = calloc<Int32>();
    final color = calloc<Uint32>();
    try {
      dark.value = darkMode ? 1 : 0;
      var result = _dwmSetWindowAttribute!(
        hwnd,
        20,
        dark.cast<Void>(),
        sizeOf<Int32>(),
      );
      if (result < 0) {
        // Windows 10 20H1 之前使用属性 19。
        result = _dwmSetWindowAttribute!(
          hwnd,
          19,
          dark.cast<Void>(),
          sizeOf<Int32>(),
        );
      }
      applied = applied || result >= 0;

      for (final entry in <(int, int)>[
        (35, captionArgb),
        (36, textArgb),
        (34, borderArgb),
      ]) {
        color.value = _colorRef(entry.$2);
        final value = _dwmSetWindowAttribute!(
          hwnd,
          entry.$1,
          color.cast<Void>(),
          sizeOf<Uint32>(),
        );
        applied = applied || value >= 0;
      }
      return applied;
    } finally {
      calloc.free(dark);
      calloc.free(color);
    }
  }

  static int _topLevelWindow() {
    _foundHwnd = 0;
    final callback = NativeCallable<_EnumWindowsCallbackNative>.isolateLocal(
      _enumWindowsCallback,
      exceptionalReturn: 1,
    );
    try {
      _enumWindows!(callback.nativeFunction, 0);
      return _foundHwnd;
    } finally {
      callback.close();
    }
  }

  static int _enumWindowsCallback(int hwnd, int lParam) {
    final pid = calloc<Uint32>();
    try {
      _getWindowThreadProcessId!(hwnd, pid);
      if (pid.value == _currentProcessId) {
        _foundHwnd = hwnd;
        return 0; // 找到后停止枚举
      }
      return 1;
    } finally {
      calloc.free(pid);
    }
  }

  static int _colorRef(int argb) {
    return ((argb >> 16) & 0xFF) | (argb & 0xFF00) | ((argb & 0xFF) << 16);
  }
}
