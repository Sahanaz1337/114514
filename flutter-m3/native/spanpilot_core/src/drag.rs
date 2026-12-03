//! Move normal Windows top-level windows by their title bars in real time,
//! without moving the ONE Windows hardware cursor or injecting mouse events.
//!
//! This is deliberately narrow. Dragging files, selecting text, or interacting
//! inside another app requires real OS input (one shared cursor) or a cooperating
//! target app. It is not possible to promise an independent second HID pointer
//! without lower-level support.

use std::ptr;

type Hwnd = isize;

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct Point {
    x: i32,
    y: i32,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct Rect {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
}

#[link(name = "user32")]
extern "system" {
    fn WindowFromPoint(point: Point) -> Hwnd;
    fn GetAncestor(hwnd: Hwnd, flags: u32) -> Hwnd;
    fn GetWindowRect(hwnd: Hwnd, rect: *mut Rect) -> i32;
    fn IsWindow(hwnd: Hwnd) -> i32;
    fn IsWindowVisible(hwnd: Hwnd) -> i32;
    fn GetWindowThreadProcessId(hwnd: Hwnd, out: *mut u32) -> u32;
    fn SendMessageTimeoutW(
        hwnd: Hwnd, message: u32, wparam: usize, lparam: isize,
        flags: u32, timeout_ms: u32, result: *mut usize,
    ) -> isize;
    fn SetWindowPos(
        hwnd: Hwnd, insert_after: Hwnd, x: i32, y: i32,
        width: i32, height: i32, flags: u32,
    ) -> i32;
}

#[link(name = "kernel32")]
extern "system" {
    fn GetCurrentProcessId() -> u32;
}

const GA_ROOT: u32 = 2;
const WM_NCHITTEST: u32 = 0x0084;
const HTCAPTION: usize = 2;
const SMTO_ABORTIFHUNG: u32 = 0x0002;
const SWP_NOSIZE: u32 = 0x0001;
const SWP_NOZORDER: u32 = 0x0004;
const SWP_NOACTIVATE: u32 = 0x0010;
const SWP_ASYNCWINDOWPOS: u32 = 0x4000;

fn lparam_for_screen(x: i32, y: i32) -> isize {
    (((y as u32 & 0xffff) << 16) | (x as u32 & 0xffff)) as isize
}

struct ActiveDrag {
    hwnd: Hwnd,
    initial: Point,
    left: i32,
    top: i32,
}

pub struct NativeDrag {
    active: Option<ActiveDrag>,
}

#[no_mangle]
pub extern "C" fn sp_drag_new() -> *mut NativeDrag {
    Box::into_raw(Box::new(NativeDrag { active: None }))
}

/// # Safety
/// handle must be valid and only used from a single worker isolate.
#[no_mangle]
pub unsafe extern "C" fn sp_drag_begin(
    handle: *mut NativeDrag,
    screen_x: i32,
    screen_y: i32,
) -> i32 {
    if handle.is_null() {
        return -1;
    }
    (*handle).active = None;
    let hovered = WindowFromPoint(Point { x: screen_x, y: screen_y });
    if hovered == 0 {
        return 0;
    }
    let hwnd = GetAncestor(hovered, GA_ROOT);
    if hwnd == 0 || IsWindowVisible(hwnd) == 0 {
        return 0;
    }
    let mut pid = 0u32;
    GetWindowThreadProcessId(hwnd, &mut pid);
    if pid == 0 || pid == GetCurrentProcessId() {
        return 0;
    }
    let mut response = 0usize;
    // Query caption hit-test on the target's HWND with a strict timeout.
    // This avoids dragging arbitrary client-area buttons or text.
    let handled = SendMessageTimeoutW(
        hwnd, WM_NCHITTEST, 0, lparam_for_screen(screen_x, screen_y),
        SMTO_ABORTIFHUNG, 60, &mut response,
    );
    if handled == 0 || response != HTCAPTION {
        return 0;
    }
    let mut rect = Rect::default();
    if GetWindowRect(hwnd, &mut rect) == 0 {
        return 0;
    }
    (*handle).active = Some(ActiveDrag {
        hwnd,
        initial: Point { x: screen_x, y: screen_y },
        left: rect.left,
        top: rect.top,
    });
    1
}

/// # Safety
/// handle is an exclusive live NativeDrag pointer.
#[no_mangle]
pub unsafe extern "C" fn sp_drag_move(
    handle: *mut NativeDrag,
    screen_x: i32,
    screen_y: i32,
) -> i32 {
    if handle.is_null() {
        return -1;
    }
    let Some(active) = &(*handle).active else {
        return 0;
    };
    if IsWindow(active.hwnd) == 0 {
        (*handle).active = None;
        return 0;
    }
    let dx = screen_x.saturating_sub(active.initial.x);
    let dy = screen_y.saturating_sub(active.initial.y);
    let x = active.left.saturating_add(dx);
    let y = active.top.saturating_add(dy);
    if SetWindowPos(
        active.hwnd, 0, x, y, 0, 0,
        SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS,
    ) == 0 {
        return -2;
    }
    1
}

/// # Safety
/// handle is a valid exclusive NativeDrag pointer.
#[no_mangle]
pub unsafe extern "C" fn sp_drag_end(handle: *mut NativeDrag) {
    if !handle.is_null() {
        (*handle).active = None;
    }
}

/// # Safety
/// handle is a valid pointer from sp_drag_new or null, destroyed once.
#[no_mangle]
pub unsafe extern "C" fn sp_drag_free(handle: *mut NativeDrag) {
    if !handle.is_null() {
        sp_drag_end(handle);
        drop(Box::from_raw(handle));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn signed_virtual_desktop_coordinates_pack_correctly() {
        assert_eq!(lparam_for_screen(-1, -2) as u32, 0xfffe_ffff);
        assert_eq!(lparam_for_screen(300, 400) as u32, 0x0190_012c);
    }

    #[test]
    fn start_with_no_native_drag_state() {
        let drag = NativeDrag { active: None };
        assert!(drag.active.is_none());
    }
}
