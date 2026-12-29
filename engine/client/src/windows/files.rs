//! Файлы миров из Windows: брошенный на окно и выбранный в системном окне.
use super::{wide, Handle};
use std::{
    ffi::OsString,
    fs::File,
    io::{self, Read},
    mem::size_of,
    os::windows::ffi::OsStringExt,
    path::{Path, PathBuf},
    ptr::{null, null_mut},
};

/// Мир с восемью краями занимает около мегабайта. Больше этого — не наш файл.
const LARGEST: u64 = 64 << 20;
const PATH_MAX: usize = 32 * 1024;

#[link(name = "shell32")]
extern "system" {
    fn DragAcceptFiles(window: Handle, accept: i32);
    fn DragQueryFileW(drop: Handle, index: u32, path: *mut u16, size: u32) -> u32;
    fn DragFinish(drop: Handle);
}

#[link(name = "comdlg32")]
extern "system" {
    fn GetOpenFileNameW(ask: *mut OpenFile) -> i32;
}

/// OPENFILENAMEW.
#[repr(C)]
struct OpenFile {
    size: u32,
    owner: Handle,
    instance: Handle,
    filter: *const u16,
    custom_filter: *mut u16,
    custom_size: u32,
    filter_index: u32,
    file: *mut u16,
    file_size: u32,
    title_of_file: *mut u16,
    title_size: u32,
    folder: *const u16,
    title: *const u16,
    flags: u32,
    name_at: u16,
    extension_at: u16,
    extension: *const u16,
    data: isize,
    hook: Handle,
    template: *const u16,
    reserved: Handle,
    reserved_too: u32,
    more_flags: u32,
}

/// Окно готово принимать файлы: придёт WM_DROPFILES.
pub fn accept(window: Handle) {
    unsafe { DragAcceptFiles(window, 1) }
}

/// Первый из брошенных файлов.
pub fn dropped(drop: Handle) -> PathBuf {
    let mut path = vec![0; PATH_MAX];
    let len = unsafe {
        let len = DragQueryFileW(drop, 0, path.as_mut_ptr(), path.len() as u32);
        DragFinish(drop);
        len
    };
    path.truncate(len as usize);
    OsString::from_wide(&path).into()
}

/// Спросить у игрока файл мира. Слова окна — название, «Миры» и «Все файлы». `None` — передумал.
pub fn pick(window: Handle, [title, worlds, all]: [String; 3]) -> Option<PathBuf> {
    const FILE_MUST_EXIST: u32 = 0x1000;
    const PATH_MUST_EXIST: u32 = 0x800;
    const NO_CHANGE_DIR: u32 = 8;
    const HIDE_READ_ONLY: u32 = 4;
    let title = wide(&title);
    // Пары «слова — маски» разделены нулём, в конце ещё один.
    let filter = wide(&format!("{worlds}\0*.mgw;*.mursave;*.sav\0{all}\0*.*\0"));
    let mut path = vec![0; PATH_MAX];
    let mut ask = OpenFile {
        size: size_of::<OpenFile>() as u32,
        owner: window,
        instance: null_mut(),
        filter: filter.as_ptr(),
        custom_filter: null_mut(),
        custom_size: 0,
        filter_index: 1,
        file: path.as_mut_ptr(),
        file_size: path.len() as u32,
        title_of_file: null_mut(),
        title_size: 0,
        folder: null(),
        title: title.as_ptr(),
        flags: FILE_MUST_EXIST | PATH_MUST_EXIST | NO_CHANGE_DIR | HIDE_READ_ONLY,
        name_at: 0,
        extension_at: 0,
        extension: null(),
        data: 0,
        hook: null_mut(),
        template: null(),
        reserved: null_mut(),
        reserved_too: 0,
        more_flags: 0,
    };
    if unsafe { GetOpenFileNameW(&mut ask) } == 0 {
        return None;
    }
    let len = path.iter().position(|&letter| letter == 0)?;
    Some(OsString::from_wide(&path[..len]).into())
}

/// Байты файла и его имя. Из огромного берём столько, чтобы игра узнала в нём чужой.
pub fn read(path: &Path) -> io::Result<(Vec<u8>, String)> {
    let mut bytes = Vec::new();
    File::open(path)?
        .take(LARGEST + 1)
        .read_to_end(&mut bytes)?;
    let name = path.file_name().unwrap_or_default().to_string_lossy();
    Ok((bytes, name.into_owned()))
}

#[test]
fn the_structure_is_the_one_windows_expects() {
    let expected = if size_of::<usize>() == 8 { 152 } else { 88 };
    assert_eq!(size_of::<OpenFile>(), expected);
}

#[test]
fn a_file_is_read_with_its_name() {
    let path = std::env::temp_dir().join(format!("мир-{}.mgw", std::process::id()));
    std::fs::write(&path, b"MGRW").unwrap();
    let (bytes, name) = read(&path).unwrap();
    std::fs::remove_file(&path).unwrap();
    assert_eq!(bytes, b"MGRW");
    assert!(name.starts_with("мир-") && name.ends_with(".mgw"), "{name}");
    assert!(read(&path).is_err());
}
