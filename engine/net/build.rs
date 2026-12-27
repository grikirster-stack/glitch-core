//! Номер сборки. Вместе играют только те, у кого ядро и сеть совпадают до буквы (ADR-041).

use std::{
    fs, io,
    path::{Path, PathBuf},
};

fn walk(folder: &Path, files: &mut Vec<PathBuf>) -> io::Result<()> {
    for entry in fs::read_dir(folder)? {
        let path = entry?.path();
        if path.is_dir() {
            walk(&path, files)?;
        } else {
            files.push(path);
        }
    }
    Ok(())
}

fn main() -> io::Result<()> {
    let mut files = Vec::new();
    for folder in ["../src", "../derive/src", "src"] {
        println!("cargo:rerun-if-changed={folder}");
        walk(Path::new(folder), &mut files)?;
    }
    files.sort();
    let mut sum = 0x811C_9DC5_u32;
    for file in files {
        // На Windows Git ставит в текст свои концы строк.
        for byte in fs::read(file)?.into_iter().filter(|&byte| byte != b'\r') {
            sum = (sum ^ u32::from(byte)).wrapping_mul(0x0100_0193);
        }
    }
    println!("cargo:rustc-env=MUR_BUILD={sum}");
    Ok(())
}
