//! Named shared-memory BGRA frame transport between Flutter engines.
//!
//! No full-screen Uint8List is shipped through a Flutter method channel.
//! The isolated capture worker writes one latest frame; the child preview
//! copies that frame from a named Windows mapping under a bounded mutex.
//! This is an intermediate step towards a D3D shared GPU texture plugin.
//!
//! A per-run randomized channel name is supplied by Dart. Named mappings use
//! current-user/session Windows access control; never publish names to logs or
//! remote services. This module exports no screen image to the network.

use std::ffi::c_void;
use std::iter;
use std::mem::size_of;
use std::ptr;

type Handle = *mut c_void;
const FRAME_MAGIC: u32 = 0x53504631; // "SPF1"
pub const MAX_BGRA_BYTES: usize = 1920 * 1080 * 4;
const PAGE_READWRITE: u32 = 0x0004;
const FILE_MAP_READ: u32 = 0x0004;
const FILE_MAP_WRITE: u32 = 0x0002;
const MUTEX_MODIFY_STATE: u32 = 0x0001;
const SYNCHRONIZE: u32 = 0x00100000;
const WAIT_OBJECT_0: u32 = 0;
const WAIT_ABANDONED: u32 = 0x80;
const MUTEX_WAIT_MS: u32 = 80;

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct FrameHeader {
    magic: u32,
    width: u32,
    height: u32,
    bytes: u32,
    sequence: u64,
}

#[link(name = "kernel32")]
extern "system" {
    fn CreateFileMappingW(
        file: Handle, attrs: *mut c_void, protection: u32,
        size_high: u32, size_low: u32, name: *const u16,
    ) -> Handle;
    fn OpenFileMappingW(access: u32, inherit: i32, name: *const u16) -> Handle;
    fn MapViewOfFile(
        mapping: Handle, access: u32, offset_high: u32,
        offset_low: u32, bytes_to_map: usize,
    ) -> *mut c_void;
    fn UnmapViewOfFile(view: *const c_void) -> i32;
    fn CreateMutexW(attrs: *mut c_void, owner: i32, name: *const u16) -> Handle;
    fn OpenMutexW(access: u32, inherit: i32, name: *const u16) -> Handle;
    fn WaitForSingleObject(handle: Handle, milliseconds: u32) -> u32;
    fn ReleaseMutex(handle: Handle) -> i32;
    fn CloseHandle(handle: Handle) -> i32;
}

struct LockedMutex(Handle);

impl LockedMutex {
    fn acquire(handle: Handle) -> Option<Self> {
        let result = unsafe { WaitForSingleObject(handle, MUTEX_WAIT_MS) };
        if result == WAIT_OBJECT_0 || result == WAIT_ABANDONED {
            Some(Self(handle))
        } else {
            None
        }
    }
}

impl Drop for LockedMutex {
    fn drop(&mut self) {
        unsafe { ReleaseMutex(self.0) };
    }
}

pub struct FrameChannel {
    mapping: Handle,
    mutex: Handle,
    view: *mut u8,
    writable: bool,
    last_read: u64,
}

impl Drop for FrameChannel {
    fn drop(&mut self) {
        unsafe {
            if !self.view.is_null() {
                UnmapViewOfFile(self.view as *const c_void);
            }
            if !self.mutex.is_null() {
                CloseHandle(self.mutex);
            }
            if !self.mapping.is_null() {
                CloseHandle(self.mapping);
            }
        }
    }
}

fn decode_channel_name(pointer: *const u16, length: u32) -> Option<String> {
    if pointer.is_null() || length == 0 || length > 120 {
        return None;
    }
    let units = unsafe { std::slice::from_raw_parts(pointer, length as usize) };
    let text = String::from_utf16(units).ok()?;
    const PREFIX: &str = "Local\\SpanPilotFrame_";
    if !text.starts_with(PREFIX) || text.len() == PREFIX.len() {
        return None;
    }
    if !text[PREFIX.len()..].bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_') {
        return None;
    }
    Some(text)
}

fn wide(text: &str) -> Vec<u16> {
    text.encode_utf16().chain(iter::once(0)).collect()
}

fn open_channel(text: &str, writable: bool) -> Option<Box<FrameChannel>> {
    let name = wide(text);
    let lock_name = wide(&format!("{text}_mutex"));
    let bytes = size_of::<FrameHeader>() + MAX_BGRA_BYTES;
    let mapping = if writable {
        unsafe {
            CreateFileMappingW(
                usize::MAX as Handle, ptr::null_mut(), PAGE_READWRITE,
                0, bytes as u32, name.as_ptr(),
            )
        }
    } else {
        unsafe { OpenFileMappingW(FILE_MAP_READ, 0, name.as_ptr()) }
    };
    if mapping.is_null() {
        return None;
    }
    let view = unsafe {
        MapViewOfFile(
            mapping,
            if writable { FILE_MAP_READ | FILE_MAP_WRITE } else { FILE_MAP_READ },
            0, 0, bytes,
        )
    } as *mut u8;
    if view.is_null() {
        unsafe { CloseHandle(mapping) };
        return None;
    }
    let mutex = if writable {
        unsafe { CreateMutexW(ptr::null_mut(), 0, lock_name.as_ptr()) }
    } else {
        unsafe {
            OpenMutexW(MUTEX_MODIFY_STATE | SYNCHRONIZE, 0, lock_name.as_ptr())
        }
    };
    if mutex.is_null() {
        unsafe {
            UnmapViewOfFile(view as *const c_void);
            CloseHandle(mapping);
        }
        return None;
    }
    let mut channel = Box::new(FrameChannel {
        mapping, mutex, view, writable, last_read: 0,
    });
    if writable {
        if let Some(_lock) = LockedMutex::acquire(channel.mutex) {
            let header = unsafe { &mut *(channel.view as *mut FrameHeader) };
            *header = FrameHeader::default();
        } else {
            return None;
        }
    }
    Some(channel)
}

#[no_mangle]
pub extern "C" fn sp_frame_max_bytes() -> u32 {
    MAX_BGRA_BYTES as u32
}

/// # Safety
/// name must reference length valid initialized UTF-16 code units.
#[no_mangle]
pub unsafe extern "C" fn sp_frame_writer_new(
    name: *const u16, length: u32,
) -> *mut FrameChannel {
    let Some(name) = decode_channel_name(name, length) else {
        return ptr::null_mut();
    };
    open_channel(&name, true).map_or(ptr::null_mut(), Box::into_raw)
}

/// # Safety
/// name must reference length valid initialized UTF-16 code units.
#[no_mangle]
pub unsafe extern "C" fn sp_frame_reader_new(
    name: *const u16, length: u32,
) -> *mut FrameChannel {
    let Some(name) = decode_channel_name(name, length) else {
        return ptr::null_mut();
    };
    open_channel(&name, false).map_or(ptr::null_mut(), Box::into_raw)
}

/// # Safety
/// channel is an exclusive live writer; pixels points to width*height*4 bytes.
#[no_mangle]
pub unsafe extern "C" fn sp_frame_write(
    channel: *mut FrameChannel,
    pixels: *const u8,
    width: u32,
    height: u32,
) -> u64 {
    if channel.is_null() || pixels.is_null() {
        return 0;
    }
    let current = &mut *channel;
    if !current.writable {
        return 0;
    }
    let Some(count) = width.checked_mul(height).and_then(|n| n.checked_mul(4))
    else {
        return 0;
    };
    if count == 0 || count as usize > MAX_BGRA_BYTES {
        return 0;
    }
    let Some(_guard) = LockedMutex::acquire(current.mutex) else {
        return 0;
    };
    let header = &mut *(current.view as *mut FrameHeader);
    ptr::copy_nonoverlapping(
        pixels, current.view.add(size_of::<FrameHeader>()), count as usize,
    );
    header.width = width;
    header.height = height;
    header.bytes = count;
    header.sequence = header.sequence.wrapping_add(1).max(1);
    header.magic = FRAME_MAGIC;
    header.sequence
}

/// # Safety
/// channel is an exclusive live reader; output has at least capacity bytes,
/// width_out/height_out/sequence_out each point to a valid writable scalar.
/// Returns >0 bytes copied, 0 when no new frame, negative when invalid/busy.
#[no_mangle]
pub unsafe extern "C" fn sp_frame_read(
    channel: *mut FrameChannel,
    output: *mut u8,
    capacity: u32,
    width_out: *mut u32,
    height_out: *mut u32,
    sequence_out: *mut u64,
) -> i32 {
    if channel.is_null() || output.is_null() || width_out.is_null()
        || height_out.is_null() || sequence_out.is_null()
    {
        return -1;
    }
    let current = &mut *channel;
    if current.writable {
        return -1;
    }
    let Some(_guard) = LockedMutex::acquire(current.mutex) else {
        return -4;
    };
    let header = &*(current.view as *const FrameHeader);
    if header.magic != FRAME_MAGIC || header.sequence == 0
        || header.sequence == current.last_read
    {
        return 0;
    }
    let Some(expected) = header.width.checked_mul(header.height)
        .and_then(|n| n.checked_mul(4)) else {
        return -3;
    };
    if header.bytes != expected || expected == 0
        || expected as usize > MAX_BGRA_BYTES
    {
        return -3;
    }
    if capacity < expected {
        return -2;
    }
    ptr::copy_nonoverlapping(
        current.view.add(size_of::<FrameHeader>()), output,
        expected as usize,
    );
    *width_out = header.width;
    *height_out = header.height;
    *sequence_out = header.sequence;
    current.last_read = header.sequence;
    expected as i32
}

/// # Safety
/// channel is null or a live exclusive handle from writer_new/reader_new.
/// May only be released once.
#[no_mangle]
pub unsafe extern "C" fn sp_frame_free(channel: *mut FrameChannel) {
    if !channel.is_null() {
        drop(Box::from_raw(channel));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn bounded_1080p_bgra_frame() {
        assert_eq!(MAX_BGRA_BYTES, 8_294_400);
        assert!(1920u32.checked_mul(1080).unwrap() * 4 <= MAX_BGRA_BYTES as u32);
    }
    #[test]
    fn create_write_read_and_close_local_windows_mapping() {
        use std::time::{SystemTime, UNIX_EPOCH};
        let epoch = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
        let name = format!("Local\\\\SpanPilotFrame_test_{}_{}", std::process::id(), epoch);
        let utf16 = name.encode_utf16().collect::<Vec<u16>>();
        let writer = unsafe { sp_frame_writer_new(utf16.as_ptr(), utf16.len() as u32) };
        assert!(!writer.is_null(), "Windows mapping writer failed");
        let reader = unsafe { sp_frame_reader_new(utf16.as_ptr(), utf16.len() as u32) };
        assert!(!reader.is_null(), "Windows mapping reader failed");

        let pixels = [0x5au8; 16];
        let revision = unsafe { sp_frame_write(writer, pixels.as_ptr(), 2, 2) };
        assert!(revision > 0);
        let mut decoded = [0u8; 16];
        let (mut width, mut height, mut sequence) = (0u32, 0u32, 0u64);
        let result = unsafe {
            sp_frame_read(
                reader, decoded.as_mut_ptr(), decoded.len() as u32,
                &mut width, &mut height, &mut sequence,
            )
        };
        assert_eq!(result, 16);
        assert_eq!((width, height, sequence), (2, 2, revision));
        assert_eq!(decoded, pixels);
        assert_eq!(
            unsafe {
                sp_frame_read(
                    reader, decoded.as_mut_ptr(), decoded.len() as u32,
                    &mut width, &mut height, &mut sequence,
                )
            },
            0,
        );
        unsafe {
            sp_frame_free(reader);
            sp_frame_free(writer);
        }
    }

    #[test]
    fn channel_names_refuse_unrelated_kernel_objects() {
        let legitimate = "Local\\SpanPilotFrame_101_abc_HDMI";
        let wrong = "Global\\SpanPilotFrame_101_abc_HDMI";
        let invalid = "Local\\SpanPilotFrame_101_abc_HDMI\\other";
        assert!(decode_channel_name(
            legitimate.encode_utf16().collect::<Vec<_>>().as_ptr(),
            legitimate.encode_utf16().count() as u32
        ).is_some());
        assert!(decode_channel_name(
            wrong.encode_utf16().collect::<Vec<_>>().as_ptr(),
            wrong.encode_utf16().count() as u32
        ).is_none());
        assert!(decode_channel_name(
            invalid.encode_utf16().collect::<Vec<_>>().as_ptr(),
            invalid.encode_utf16().count() as u32
        ).is_none());
    }
}
