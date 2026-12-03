//! SpanPilot native Windows routing core.
//!
//! This DLL deliberately does not expose mouse injection. Windows owns one
//! real system pointer; fake dual-cursor claims cannot be made reliable merely
//! by switching Dart to Rust.
//!
//! The router touches only top-level windows of processes CREATED AFTER
//! sp_router_new(), and never repositions an external HWND a second time.

#[cfg(target_os = "windows")]
mod windows;

#[cfg(target_os = "windows")]
pub use windows::*;

#[cfg(target_os = "windows")]
mod frame;

#[cfg(target_os = "windows")]
pub use frame::*;

#[cfg(target_os = "windows")]
mod drag;

#[cfg(target_os = "windows")]
pub use drag::*;
