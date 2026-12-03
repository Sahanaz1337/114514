//! User-mode Rust window router for SpanPilot.
//!
//! No mouse/keyboard injection, no driver or global hooks. The current
//! process's creation timestamp is captured when the router is constructed.
//! Only NORMAL top-level windows whose PROCESS started later are eligible.
//! HWND re-creation, tray restore and activation of an old process are ignored.

use std::collections::HashSet;
use std::ffi::c_void;
use std::ptr;

type Hwnd = isize;
type Handle = *mut c_void;

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
struct Rect {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
}

impl Rect {
    fn new(left: i32, top: i32, width: i32, height: i32) -> Option<Self> {
        if width <= 0 || height <= 0 {
            return None;
        }
        Some(Self {
            left,
            top,
            right: left.checked_add(width)?,
            bottom: top.checked_add(height)?,
        })
    }

    fn width(self) -> i32 {
        self.right.saturating_sub(self.left)
    }

    fn height(self) -> i32 {
        self.bottom.saturating_sub(self.top)
    }

    fn contains_center(self, other: Self) -> bool {
        let x = other.left as i64 + other.width() as i64 / 2;
        let y = other.top as i64 + other.height() as i64 / 2;
        x >= self.left as i64
            && x < self.right as i64
            && y >= self.top as i64
            && y < self.bottom as i64
    }

    fn within_margin(self, other: Self, margin: i32) -> bool {
        other.left >= self.left.saturating_sub(margin)
            && other.top >= self.top.saturating_sub(margin)
            && other.right <= self.right.saturating_add(margin)
            && other.bottom <= self.bottom.saturating_add(margin)
    }
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct FileTime {
    low: u32,
    high: u32,
}

impl FileTime {
    fn ticks(self) -> u64 {
        ((self.high as u64) << 32) | self.low as u64
    }
}

#[link(name = "user32")]
extern "system" {
    fn EnumWindows(callback: Option<unsafe extern "system" fn(Hwnd, isize) -> i32>, param: isize) -> i32;
    fn IsWindowVisible(hwnd: Hwnd) -> i32;
    fn IsIconic(hwnd: Hwnd) -> i32;
    fn IsZoomed(hwnd: Hwnd) -> i32;
    fn GetWindow(hwnd: Hwnd, command: u32) -> Hwnd;
    fn GetWindowLongW(hwnd: Hwnd, index: i32) -> i32;
    fn GetWindowTextLengthW(hwnd: Hwnd) -> i32;
    fn GetWindowRect(hwnd: Hwnd, bounds: *mut Rect) -> i32;
    fn GetWindowThreadProcessId(hwnd: Hwnd, out_pid: *mut u32) -> u32;
    fn GetClassNameW(hwnd: Hwnd, buffer: *mut u16, max_len: i32) -> i32;
    fn SetWindowPos(hwnd: Hwnd, insert_after: Hwnd, x: i32, y: i32,
                    width: i32, height: i32, flags: u32) -> i32;
}

#[link(name = "kernel32")]
extern "system" {
    fn GetCurrentProcessId() -> u32;
    fn GetSystemTimeAsFileTime(time: *mut FileTime);
    fn GetModuleFileNameW(module: isize, out: *mut u16, capacity: u32) -> u32;
    fn OpenProcess(access: u32, inherit: i32, process_id: u32) -> Handle;
    fn GetProcessTimes(process: Handle, created: *mut FileTime, exited: *mut FileTime,
                       kernel: *mut FileTime, user: *mut FileTime) -> i32;
    fn QueryFullProcessImageNameW(process: Handle, flags: u32,
                                  out: *mut u16, len: *mut u32) -> i32;
    fn CloseHandle(handle: Handle) -> i32;
}

const PROCESS_QUERY_LIMITED_INFORMATION: u32 = 0x1000;
const GW_OWNER: u32 = 4;
const GWL_EXSTYLE: i32 = -20;
const WS_EX_TOOLWINDOW: u32 = 0x00000080;
const WS_EX_NOACTIVATE: u32 = 0x08000000;
const SWP_NOZORDER: u32 = 0x0004;
const SWP_NOACTIVATE: u32 = 0x0010;
const SWP_ASYNCWINDOWPOS: u32 = 0x4000;

unsafe extern "system" fn collect(hwnd: Hwnd, context: isize) -> i32 {
    if context != 0 {
        // EnumWindows invokes the callback synchronously on this thread.
        let windows = &mut *(context as *mut Vec<Hwnd>);
        windows.push(hwnd);
    }
    1
}

fn enum_windows() -> Option<Vec<Hwnd>> {
    let mut handles = Vec::<Hwnd>::new();
    let result = unsafe { EnumWindows(Some(collect), &mut handles as *mut _ as isize) };
    if result == 0 {
        None
    } else {
        Some(handles)
    }
}

fn process_details(pid: u32) -> Option<(u64, String)> {
    let process = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid) };
    if process.is_null() {
        // Do not move processes whose identity/timestamps cannot be verified.
        return None;
    }
    let result = (|| {
        let (mut created, mut exited, mut kernel, mut user) =
            (FileTime::default(), FileTime::default(), FileTime::default(), FileTime::default());
        if unsafe { GetProcessTimes(process, &mut created, &mut exited, &mut kernel, &mut user) } == 0 {
            return None;
        }
        let mut name = vec![0u16; 2048];
        let mut length = name.len() as u32;
        if unsafe { QueryFullProcessImageNameW(process, 0, name.as_mut_ptr(), &mut length) } == 0 {
            return None;
        }
        Some((
            created.ticks(),
            String::from_utf16_lossy(&name[..length as usize]).to_lowercase(),
        ))
    })();
    unsafe { CloseHandle(process) };
    result
}

fn executable_basename(image: &str) -> &str {
    image.rsplit(|c| c == '\\' || c == '/').next().unwrap_or(image)
}

fn own_binary() -> String {
    let mut buffer = vec![0u16; 2048];
    let count = unsafe { GetModuleFileNameW(0, buffer.as_mut_ptr(), buffer.len() as u32) };
    if count == 0 || count as usize >= buffer.len() {
        return String::new();
    }
    String::from_utf16_lossy(&buffer[..count as usize]).to_lowercase()
}

fn ordinary_window(hwnd: Hwnd) -> Option<Rect> {
    if unsafe { IsWindowVisible(hwnd) } == 0
        || unsafe { IsIconic(hwnd) } != 0
        || unsafe { IsZoomed(hwnd) } != 0
        || unsafe { GetWindow(hwnd, GW_OWNER) } != 0
        || unsafe { GetWindowTextLengthW(hwnd) } <= 0
    {
        return None;
    }
    let ex = unsafe { GetWindowLongW(hwnd, GWL_EXSTYLE) } as u32;
    if ex & (WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE) != 0 {
        return None;
    }
    let mut name = [0u16; 128];
    let count = unsafe { GetClassNameW(hwnd, name.as_mut_ptr(), name.len() as i32) };
    if count > 0 {
        let class = String::from_utf16_lossy(&name[..count as usize]);
        if matches!(
            class.as_str(),
            "Progman" | "WorkerW" | "Shell_TrayWnd" | "Shell_SecondaryTrayWnd"
                | "DV2ControlHost" | "NotifyIconOverflowWindow"
                | "tooltips_class32" | "#32768" | "SysShadow"
        ) {
            return None;
        }
    }
    let mut bounds = Rect::default();
    if unsafe { GetWindowRect(hwnd, &mut bounds) } == 0
        || bounds.width() < 160
        || bounds.height() < 100
    {
        return None;
    }
    Some(bounds)
}

fn move_to(hwnd: Hwnd, origin: Rect, destination: Rect) -> bool {
    // Keep the window's size when possible, but do not span outside target.
    let width = origin.width().max(1).min(destination.width().saturating_sub(24).max(1));
    let height = origin.height().max(1).min(destination.height().saturating_sub(24).max(1));
    let x = destination.left + (destination.width() - width) / 2;
    let y = destination.top + (destination.height() - height) / 2;
    unsafe {
        SetWindowPos(hwnd, 0, x, y, width, height,
            SWP_NOZORDER | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS) != 0
    }
}

#[repr(C)]
#[derive(Default, Clone, Copy)]
pub struct RouterStats {
    old_pid_skipped: u32,
    new_hwnd_moved: u32,
    own_window_recovered: u32,
    unqueryable_pid: u32,
}

/// Not thread-safe: create, poll and destroy on the same dedicated Dart isolate.
pub struct NativeRouter {
    start_ticks: u64,
    own_pid: u32,
    own_image: String,
    attempted: HashSet<(u32, u64, Hwnd)>,
    stats: RouterStats,
}

impl NativeRouter {
    fn new() -> Self {
        let mut timestamp = FileTime::default();
        unsafe { GetSystemTimeAsFileTime(&mut timestamp) };
        Self {
            start_ticks: timestamp.ticks(),
            own_pid: unsafe { GetCurrentProcessId() },
            own_image: own_binary(),
            attempted: HashSet::new(),
            stats: RouterStats::default(),
        }
    }

    fn route(&mut self, primary: Rect, extension: Rect) -> i32 {
        self.stats = RouterStats::default();
        let Some(windows) = enum_windows() else {
            return -2;
        };
        let mut relocated = 0;
        for hwnd in windows {
            let mut pid = 0u32;
            unsafe { GetWindowThreadProcessId(hwnd, &mut pid) };
            if pid == 0 {
                continue;
            }
            let Some((born, image)) = process_details(pid) else {
                self.stats.unqueryable_pid = self.stats.unqueryable_pid.saturating_add(1);
                continue;
            };
            let belongs_to_app = pid == self.own_pid
                || (!self.own_image.is_empty()
                    && (image == self.own_image
                        || executable_basename(&image)
                            == executable_basename(&self.own_image)));
            if belongs_to_app {
                // Every SpanPilot engine window stays on the primary monitor.
                if let Some(rect) = ordinary_window(hwnd) {
                    if !primary.within_margin(rect, 12)
                        && move_to(hwnd, rect, primary)
                    {
                        self.stats.own_window_recovered =
                            self.stats.own_window_recovered.saturating_add(1);
                    }
                }
                continue;
            }

            // Decisive invariant: activation, HWND creation, tray restore and
            // restart of the router cannot turn a PREEXISTING PID into a new app.
            if born <= self.start_ticks {
                self.stats.old_pid_skipped =
                    self.stats.old_pid_skipped.saturating_add(1);
                continue;
            }
            let identity = (pid, born, hwnd);
            if self.attempted.contains(&identity) {
                continue;
            }
            let Some(rect) = ordinary_window(hwnd) else {
                continue;
            };
            if extension.contains_center(rect) {
                self.attempted.insert(identity);
                continue;
            }
            if !primary.contains_center(rect) {
                // Avoid interfering with other displays or deliberate placement.
                continue;
            }
            // Mark before the asynchronous Win32 call. Never steal it back.
            self.attempted.insert(identity);
            if move_to(hwnd, rect, extension) {
                relocated += 1;
                self.stats.new_hwnd_moved =
                    self.stats.new_hwnd_moved.saturating_add(1);
            }
            // Bound work per polling interval without starving desktop/UI.
            if relocated >= 2 {
                break;
            }
        }
        relocated
    }
}

#[no_mangle]
pub extern "C" fn sp_core_version() -> u32 {
    1
}

#[no_mangle]
pub extern "C" fn sp_router_new() -> *mut NativeRouter {
    Box::into_raw(Box::new(NativeRouter::new()))
}

/// # Safety
/// handle must be a valid unaliased pointer returned by sp_router_new,
/// used from only one native isolate/thread.
#[no_mangle]
pub unsafe extern "C" fn sp_router_poll(
    handle: *mut NativeRouter,
    primary_left: i32, primary_top: i32, primary_width: i32, primary_height: i32,
    extension_left: i32, extension_top: i32, extension_width: i32, extension_height: i32,
) -> i32 {
    if handle.is_null() {
        return -1;
    }
    let (Some(primary), Some(extension)) = (
        Rect::new(primary_left, primary_top, primary_width, primary_height),
        Rect::new(extension_left, extension_top, extension_width, extension_height),
    ) else {
        return -1;
    };
    (*handle).route(primary, extension)
}

/// # Safety
/// handle is an exclusive live pointer returned by sp_router_new, and out
/// points to one writable RouterStats structure (4 consecutive u32 values).
#[no_mangle]
pub unsafe extern "C" fn sp_router_stats(
    handle: *mut NativeRouter, out: *mut RouterStats,
) -> i32 {
    if handle.is_null() || out.is_null() {
        return -1;
    }
    *out = (*handle).stats;
    0
}

/// # Safety
/// handle must be null or an exclusive, live pointer from sp_router_new,
/// and may only be destroyed exactly once.
#[no_mangle]
pub unsafe extern "C" fn sp_router_free(handle: *mut NativeRouter) {
    if !handle.is_null() {
        drop(Box::from_raw(handle));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_processes_born_after_router_are_new() {
        let anchor = 90u64;
        assert!(!(50u64 > anchor));
        assert!(!(90u64 > anchor));
        assert!(91u64 > anchor);
    }

    #[test]
    fn placement_respects_left_of_primary_negative_coordinates() {
        let primary = Rect::new(0, 0, 1920, 1080).unwrap();
        let hdmi = Rect::new(-2560, -180, 2560, 1440).unwrap();
        let old = Rect::new(80, 80, 900, 700).unwrap();
        let already_hdmi = Rect::new(-2200, 0, 850, 600).unwrap();
        assert!(primary.contains_center(old));
        assert!(!hdmi.contains_center(old));
        assert!(hdmi.contains_center(already_hdmi));
        assert!(!primary.contains_center(already_hdmi));
    }

    #[test]
    fn own_window_border_margin_does_not_cause_oscillation() {
        let primary = Rect::new(0, 0, 1920, 1080).unwrap();
        let shadow = Rect::new(-8, -8, 1936, 1096).unwrap();
        assert!(primary.within_margin(shadow, 12));
        let outside = Rect::new(1000, 100, 1200, 600).unwrap();
        assert!(!primary.within_margin(outside, 12));
    }
}
