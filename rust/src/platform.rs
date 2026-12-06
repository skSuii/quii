//! 平台集成：原生窗口控制。
//!
//! Flutter runner 只负责创建窗口；窗口标题与标题栏配色由 Dart 通过桥接
//! 交给本模块，本模块直接调用 Win32 / DWM API 更新原生窗口。
//! 非 Windows 平台编译为空实现，调用返回 `false`。

#[cfg(target_os = "windows")]
mod windows_impl {
    use std::ffi::c_void;
    use std::mem::size_of;

    /// 原生窗口句柄。
    type Hwnd = *mut c_void;

    // DWM 窗口属性（数值同 dwmapi.h）。
    const DWMWA_USE_IMMERSIVE_DARK_MODE: u32 = 20;
    // 20H1 之前的 Windows 10 使用 19 表示同一设置。
    const DWMWA_USE_IMMERSIVE_DARK_MODE_BEFORE_20H1: u32 = 19;
    const DWMWA_BORDER_COLOR: u32 = 34;
    const DWMWA_CAPTION_COLOR: u32 = 35;
    const DWMWA_TEXT_COLOR: u32 = 36;

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetCurrentProcessId() -> u32;
    }

    #[link(name = "user32")]
    unsafe extern "system" {
        fn EnumWindows(
            callback: Option<unsafe extern "system" fn(Hwnd, isize) -> i32>,
            lparam: isize,
        ) -> i32;
        fn GetWindowThreadProcessId(hwnd: Hwnd, process_id: *mut u32) -> u32;
        fn SetWindowTextW(hwnd: Hwnd, text: *const u16) -> i32;
    }

    #[link(name = "dwmapi")]
    unsafe extern "system" {
        fn DwmSetWindowAttribute(
            hwnd: Hwnd,
            attribute: u32,
            value: *const c_void,
            size: u32,
        ) -> i32;
    }

    /// [EnumWindows] 回调使用的查找上下文。
    struct WindowSearch {
        process_id: u32,
        hwnd: Option<Hwnd>,
    }

    unsafe extern "system" fn find_process_window(hwnd: Hwnd, lparam: isize) -> i32 {
        let search = unsafe { &mut *(lparam as *mut WindowSearch) };
        let mut process_id = 0u32;
        unsafe { GetWindowThreadProcessId(hwnd, &mut process_id) };
        if process_id == search.process_id {
            search.hwnd = Some(hwnd);
            return 0; // 找到后停止枚举
        }
        1 // 继续枚举
    }

    /// 当前进程的顶层窗口句柄。
    fn top_level_window() -> Option<Hwnd> {
        let mut search = WindowSearch {
            process_id: unsafe { GetCurrentProcessId() },
            hwnd: None,
        };
        unsafe {
            EnumWindows(Some(find_process_window), &mut search as *mut _ as isize);
        }
        search.hwnd
    }

    fn to_wide(value: &str) -> Vec<u16> {
        value.encode_utf16().chain(std::iter::once(0)).collect()
    }

    /// 0xAARRGGBB -> COLORREF(0x00BBGGRR)。
    fn colorref(argb: u32) -> u32 {
        ((argb >> 16) & 0xFF) | (argb & 0xFF00) | ((argb & 0xFF) << 16)
    }

    /// 设置原生窗口标题。
    pub fn set_title(title: &str) -> bool {
        let Some(hwnd) = top_level_window() else {
            return false;
        };
        let wide = to_wide(title);
        unsafe { SetWindowTextW(hwnd, wide.as_ptr()) != 0 }
    }

    /// 设置标题栏深色模式与配色；任一属性被 DWM 接受即返回 true。
    pub fn set_caption_style(
        dark_mode: bool,
        caption_argb: u32,
        text_argb: u32,
        border_argb: u32,
    ) -> bool {
        let Some(hwnd) = top_level_window() else {
            return false;
        };
        let dark: i32 = if dark_mode { 1 } else { 0 };
        let mut applied = false;
        unsafe {
            let mut result = DwmSetWindowAttribute(
                hwnd,
                DWMWA_USE_IMMERSIVE_DARK_MODE,
                &dark as *const _ as *const c_void,
                size_of::<i32>() as u32,
            );
            if result < 0 {
                result = DwmSetWindowAttribute(
                    hwnd,
                    DWMWA_USE_IMMERSIVE_DARK_MODE_BEFORE_20H1,
                    &dark as *const _ as *const c_void,
                    size_of::<i32>() as u32,
                );
            }
            applied |= result >= 0;

            for (attribute, argb) in [
                (DWMWA_CAPTION_COLOR, caption_argb),
                (DWMWA_TEXT_COLOR, text_argb),
                (DWMWA_BORDER_COLOR, border_argb),
            ] {
                let color = colorref(argb);
                let result = DwmSetWindowAttribute(
                    hwnd,
                    attribute,
                    &color as *const _ as *const c_void,
                    size_of::<u32>() as u32,
                );
                applied |= result >= 0;
            }
        }
        applied
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        #[test]
        fn colorref_swaps_red_and_blue_channels() {
            assert_eq!(colorref(0xFF11_2233), 0x0033_2211);
        }

        #[test]
        fn wide_title_is_null_terminated() {
            let wide = to_wide("标题");
            assert_eq!(wide, vec![0x6807, 0x9898, 0]);
        }
    }
}

#[cfg(not(target_os = "windows"))]
mod windows_impl {
    pub fn set_title(_title: &str) -> bool {
        false
    }

    pub fn set_caption_style(
        _dark_mode: bool,
        _caption_argb: u32,
        _text_argb: u32,
        _border_argb: u32,
    ) -> bool {
        false
    }
}

pub use windows_impl::{set_caption_style, set_title};
