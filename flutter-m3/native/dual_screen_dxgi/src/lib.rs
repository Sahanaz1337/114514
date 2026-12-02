//! Optional native DXGI Desktop Duplication backend for Flutter M3.
//!
//! Windows-only, user-mode; no injected code, virtual monitor drivers, service,
//! registry changes, or hidden overlay windows. Called only from a Dart worker.
//! It reads the physical desktop at its original resolution and copies BGRA8
//! pixels into a caller-owned buffer, with a reused D3D11 staging texture.
//!
//! Status: 0=new frame, 1=no new frame, 2=DXGI access lost,
//! -1=invalid argument, -2=small destination, -3=other capture failure.
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::{ptr, slice};
use windows_capture::d3d11::StagingTexture;
use windows_capture::dxgi_duplication_api::{
    DxgiDuplicationApi, DxgiDuplicationFormat, Error as DxgiError,
};
use windows_capture::monitor::Monitor;

pub struct CaptureSession {
    duplication: DxgiDuplicationApi,
    staging: Option<StagingTexture>,
    scratch: Vec<u8>,
    width: u32,
    height: u32,
    source_width: u32,
    source_height: u32,
}

#[unsafe(no_mangle)]
pub extern "C" fn ds_dxgi_version() -> u32 {
    1
}

/// # Safety
/// `name` must point to at least `length` initialized UTF-16 code units.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ds_dxgi_open(
    name: *const u16,
    length: u32,
) -> *mut CaptureSession {
    catch_unwind(AssertUnwindSafe(|| {
        if name.is_null() || length == 0 || length > 128 {
            return ptr::null_mut();
        }
        let utf16 = unsafe { slice::from_raw_parts(name, length as usize) };
        let target = String::from_utf16(utf16).ok();
        let Some(target) = target else {
            return ptr::null_mut();
        };
        let monitor = Monitor::enumerate().ok().and_then(|monitors| {
            monitors
                .into_iter()
                .find(|m| m.device_name().ok().is_some_and(|n| n.eq_ignore_ascii_case(&target)))
        });
        let Some(monitor) = monitor else {
            return ptr::null_mut();
        };
        let Ok(duplication) =
            DxgiDuplicationApi::new_options(monitor, &[DxgiDuplicationFormat::Bgra8])
        else {
            return ptr::null_mut();
        };
        let source_width = duplication.width();
        let source_height = duplication.height();
        if source_width == 0 || source_height == 0 ||
            source_width > 8192 || source_height > 8192 {
            return ptr::null_mut();
        }
        // Max preview transport is 1080p. DXGI reads the desktop at native
        // resolution and downsamples before crossing into the Flutter isolate.
        let scale = (1920.0 / source_width as f64)
            .min(1080.0 / source_height as f64)
            .min(1.0);
        let width = (source_width as f64 * scale).floor().max(1.0) as u32;
        let height = (source_height as f64 * scale).floor().max(1.0) as u32;
        Box::into_raw(Box::new(CaptureSession {
            duplication,
            staging: None,
            scratch: Vec::new(),
            width,
            height,
            source_width,
            source_height,
        }))
    }))
    .unwrap_or(ptr::null_mut())
}

/// # Safety
/// `session` must be a valid pointer previously returned by ds_dxgi_open;
/// width and height outputs must each point to at least one u32.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ds_dxgi_dimensions(
    session: *mut CaptureSession,
    width: *mut u32,
    height: *mut u32,
) -> i32 {
    if session.is_null() || width.is_null() || height.is_null() {
        return -1;
    }
    let context = unsafe { &*session };
    unsafe {
        *width = context.width;
        *height = context.height;
    }
    0
}

fn capture_next(
    context: &mut CaptureSession,
    destination: *mut u8,
    capacity: usize,
    timeout: u32,
) -> i32 {
    let required = context.width as usize * context.height as usize * 4;
    if capacity < required {
        return -2;
    }
    let mut frame = match context.duplication.acquire_next_frame(timeout) {
        Ok(frame) => frame,
        Err(DxgiError::Timeout) => return 1,
        Err(DxgiError::AccessLost) => return 2,
        Err(_) => return -3,
    };
    if frame.width() != context.source_width ||
        frame.height() != context.source_height {
        return 2;
    }
    if context.staging.is_none() {
        let Ok(staging) = StagingTexture::new(
            frame.device(), context.source_width, context.source_height,
            frame.texture_desc().Format,
        ) else {
            return -3;
        };
        context.staging = Some(staging);
    }
    let Some(staging) = context.staging.as_mut() else {
        return -3;
    };
    let mut buffer = match frame.buffer_with(staging) {
        Ok(frame) => frame,
        Err(_) => return -3,
    };
    let packed = buffer.as_nopadding_buffer(&mut context.scratch);
    let source_required =
        context.source_width as usize * context.source_height as usize * 4;
    if packed.len() < source_required {
        return -3;
    }
    if context.source_width == context.width &&
        context.source_height == context.height {
        unsafe {
            ptr::copy_nonoverlapping(packed.as_ptr(), destination, required);
        }
    } else {
        // Bounded nearest-neighbor downsample; no video compression or format
        // conversion. Output is packed BGRA8 for Flutter decodeImageFromPixels.
        for y in 0..context.height as usize {
            let sy = y * context.source_height as usize / context.height as usize;
            for x in 0..context.width as usize {
                let sx = x * context.source_width as usize / context.width as usize;
                let src = (sy * context.source_width as usize + sx) * 4;
                let dst = (y * context.width as usize + x) * 4;
                unsafe {
                    ptr::copy_nonoverlapping(
                        packed.as_ptr().add(src), destination.add(dst), 4,
                    );
                }
            }
        }
    }
    0
}

/// # Safety
/// `session` is an exclusive valid handle; `destination` must be valid for
/// `capacity` bytes. Concurrent calls using the same handle are forbidden.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ds_dxgi_next(
    session: *mut CaptureSession,
    destination: *mut u8,
    capacity: u32,
    timeout_ms: u32,
) -> i32 {
    if session.is_null() || destination.is_null() {
        return -1;
    }
    catch_unwind(AssertUnwindSafe(|| {
        let context = unsafe { &mut *session };
        capture_next(context, destination, capacity as usize, timeout_ms.min(33))
    }))
    .unwrap_or(-3)
}

/// # Safety
/// `session` must be a unique live handle returned by ds_dxgi_open.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ds_dxgi_close(session: *mut CaptureSession) {
    if session.is_null() {
        return;
    }
    let _ = catch_unwind(AssertUnwindSafe(|| {
        unsafe { drop(Box::from_raw(session)) };
    }));
}
