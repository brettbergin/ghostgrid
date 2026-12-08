//! What ghostgrid asks of the operating system directly: the clipboard,
//! opening links and files, `gg` on PATH, and the Windows build number.

#[cfg(windows)]
mod windows;
#[cfg(windows)]
pub use self::windows::*;

#[cfg(not(windows))]
mod linux;
#[cfg(not(windows))]
pub use self::linux::*;
