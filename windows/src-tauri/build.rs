fn main() {
    // The target triple, for finding the helper sidecar under the name
    // `tauri dev` leaves it (ghostgrid-sessiond-<triple>).
    println!("cargo:rustc-env=GHOSTGRID_TARGET={}", std::env::var("TARGET").unwrap_or_default());
    tauri_build::build()
}
