fn main() {
    // cdylib нужен для JNI на Android. В Windows программа использует rlib.
    // Без явных экспортов MinGW пытается экспортировать все символы Rust
    // и в отладочной сборке выходит за пределы таблицы имён DLL.
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows")
        && std::env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("gnu")
    {
        println!("cargo:rustc-cdylib-link-arg=-Wl,--exclude-all-symbols");
    }
}
