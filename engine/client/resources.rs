//! Значок и сведения о версии для программы Windows: их показывают проводник, панель задач и вопрос брандмауэра.
//!
//! Обычно ресурсы собирает `rc.exe` или `windres`, но второго у сборки GNU из rustup нет. Поэтому `build.rs` игры и
//! [сервера](../server/build.rs) сами пишут объектный файл COFF, такой же, как `cvtres.exe` из набора MSVC: папки ресурсов
//! в секции `.rsrc$01`, данные — в `.rsrc$02`. Его берут линкеры и MSVC, и GNU.

const ICON: u16 = 3;
const GROUP_ICON: u16 = 14;
const VERSION: u16 = 16;
/// Значок программы — группа с этим номером: его же просит окно игры.
const MAIN: u16 = 1;
/// Русский язык и Unicode.
const LANGUAGE: (u16, u16) = (0x0419, 1200);

struct Resource {
    kind: u16,
    id: u16,
    data: Vec<u8>,
}

/// Дать программе Windows значок и сведения о версии. `name` — как её назовут диспетчер задач и вопрос брандмауэра. Номера
/// у сборки нет — в сведениях нули: с пустой строкой вместо номера .NET не показывает и остальное.
pub fn appearance(name: &str, file: &str) {
    use std::{env, fs, path::Path};
    const ICON: &str = "../../assets/icon/icon.ico";
    println!("cargo:rerun-if-changed={ICON}");
    println!("cargo:rerun-if-env-changed=MUR_VERSION");
    let target = |name: &str| env::var(format!("CARGO_CFG_TARGET_{name}")).unwrap_or_default();
    let is_64 = match target("ARCH").as_str() {
        "x86_64" => true,
        "x86" => false,
        _ => return,
    };
    if target("OS") != "windows" {
        return;
    }
    let release = env::var("MUR_VERSION").unwrap_or_default();
    let release = if release.is_empty() {
        "0.0.0"
    } else {
        &release
    };
    let mut parts = release.split('.').map(|part| part.parse().unwrap_or(0));
    let version = [(); 3].map(|()| parts.next().unwrap_or(0));
    let words = [
        ("FileDescription", name),
        ("ProductName", "Мур-Глитч на Rust"),
        ("ProductVersion", release),
        ("FileVersion", release),
        ("OriginalFilename", file),
    ];
    let object = object(is_64, &fs::read(ICON).unwrap(), version, &words);
    let file = Path::new(&env::var("OUT_DIR").unwrap()).join("resources.obj");
    fs::write(&file, object).unwrap();
    println!("cargo:rustc-link-arg-bins={}", file.display());
}

/// Объектный файл для линкера. `icon` — файл ICO, `words` — строки сведений: «FileDescription» и прочие.
fn object(is_64: bool, icon: &[u8], version: [u16; 3], words: &[(&str, &str)]) -> Vec<u8> {
    let mut resources = icons(icon);
    resources.push(Resource {
        kind: VERSION,
        id: MAIN,
        data: about(version, words),
    });
    resources.sort_by_key(|resource| (resource.kind, resource.id));
    let (folders, places) = tree(&resources);
    let mut data = Vec::new();
    for resource in &resources {
        data.extend(&resource.data);
        align(&mut data, 8);
    }
    // Номер процессора и вид ссылки «адрес относительно начала программы».
    let (machine, relative): (u16, u16) = if is_64 { (0x8664, 3) } else { (0x014c, 7) };
    const NAMES: [&[u8; 8]; 2] = [b".rsrc$01", b".rsrc$02"];
    const HEADERS: usize = 20 + 40 * NAMES.len();
    let links = HEADERS + folders.len();
    let contents = links + places.len() * 10;
    let symbols = contents + data.len();
    let mut out = Vec::new();
    put(&mut out, &[machine, NAMES.len() as u16]);
    put32(&mut out, &[0, symbols as u32, 1]);
    put(&mut out, &[0, 0]);
    let sections = [
        (folders.len(), HEADERS, links, places.len()),
        (data.len(), contents, 0, 0),
    ];
    for (name, (size, at, links, count)) in NAMES.iter().zip(sections) {
        out.extend(*name);
        put32(&mut out, &[0, 0, size as u32, at as u32, links as u32, 0]);
        put(&mut out, &[count as u16, 0]);
        // Готовые данные, их только читают.
        put32(&mut out, &[0x4000_0040]);
    }
    out.extend(folders);
    for place in places {
        put32(&mut out, &[place, 0]);
        put(&mut out, &[relative]);
    }
    out.extend(data);
    // Один символ — секция с данными, от её начала и считаются ссылки. Таблица строк пустая.
    out.extend(NAMES[1]);
    put32(&mut out, &[0]);
    put(&mut out, &[2, 0]);
    out.extend([3, 0]);
    put32(&mut out, &[4]);
    out
}

fn put(out: &mut Vec<u8>, numbers: &[u16]) {
    out.extend(numbers.iter().flat_map(|n| n.to_le_bytes()));
}

fn put32(out: &mut Vec<u8>, numbers: &[u32]) {
    out.extend(numbers.iter().flat_map(|n| n.to_le_bytes()));
}

fn align(out: &mut Vec<u8>, to: usize) {
    out.resize(out.len().next_multiple_of(to), 0);
}

/// Папки ресурсов: вид → номер → язык → где данные. Второе — места этих адресов, их поправит линкер.
fn tree(resources: &[Resource]) -> (Vec<u8>, Vec<u32>) {
    let kinds: Vec<&[Resource]> = resources.chunk_by(|a, b| a.kind == b.kind).collect();
    let folder = |entries: usize| 16 + 8 * entries;
    let ids = folder(kinds.len());
    let languages = ids + kinds.iter().map(|kind| folder(kind.len())).sum::<usize>();
    let entries = languages + resources.len() * folder(1);
    // Старший бит отличает вложенную папку от данных.
    const INSIDE: u32 = 1 << 31;
    let mut out = Vec::new();
    let head = |out: &mut Vec<u8>, count: usize| {
        put32(out, &[0, 0, 0]);
        put(out, &[0, count as u16]);
    };
    head(&mut out, kinds.len());
    let mut at = ids;
    for kind in &kinds {
        put32(&mut out, &[kind[0].kind.into(), at as u32 | INSIDE]);
        at += folder(kind.len());
    }
    let mut number = 0;
    for kind in &kinds {
        head(&mut out, kind.len());
        for resource in *kind {
            let at = languages + number * folder(1);
            put32(&mut out, &[resource.id.into(), at as u32 | INSIDE]);
            number += 1;
        }
    }
    for number in 0..resources.len() {
        head(&mut out, 1);
        put32(
            &mut out,
            &[LANGUAGE.0.into(), (entries + number * 16) as u32],
        );
    }
    let mut at = 0;
    let mut places = Vec::new();
    for resource in resources {
        places.push(out.len() as u32);
        put32(&mut out, &[at as u32, resource.data.len() as u32, 0, 0]);
        at += resource.data.len().next_multiple_of(8);
    }
    (out, places)
}

/// Картинки из файла ICO и их список. В файле у картинки записано её место, а в программе — номер.
fn icons(file: &[u8]) -> Vec<Resource> {
    let half = |at: usize| u16::from_le_bytes([file[at], file[at + 1]]);
    let word = |at: usize| usize::from(half(at)) | usize::from(half(at + 2)) << 16;
    assert_eq!((half(0), half(2)), (0, 1), "Это не файл ICO");
    let mut list = Vec::new();
    put(&mut list, &[0, 1, half(4)]);
    let mut all = Vec::new();
    for i in 0..half(4) {
        let head = 6 + 16 * usize::from(i);
        let (size, place) = (word(head + 8), word(head + 12));
        list.extend(&file[head..head + 12]);
        put(&mut list, &[i + 1]);
        all.push(Resource {
            kind: ICON,
            id: i + 1,
            data: file[place..place + size].to_vec(),
        });
    }
    all.push(Resource {
        kind: GROUP_ICON,
        id: MAIN,
        data: list,
    });
    all
}

/// Узел сведений: длина, длина значения, вид, название, само значение и вложенные узлы.
fn node(name: &str, count: u16, is_text: bool, value: &[u8], inside: &[Vec<u8>]) -> Vec<u8> {
    let mut out = Vec::new();
    put(&mut out, &[0, count, is_text.into()]);
    put(&mut out, &letters(name));
    align(&mut out, 4);
    out.extend(value);
    for node in inside {
        align(&mut out, 4);
        out.extend(node);
    }
    let length = out.len() as u16;
    out[..2].copy_from_slice(&length.to_le_bytes());
    out
}

fn letters(text: &str) -> Vec<u16> {
    text.encode_utf16().chain([0]).collect()
}

/// VS_VERSIONINFO.
fn about([major, minor, patch]: [u16; 3], words: &[(&str, &str)]) -> Vec<u8> {
    let (high, low) = (
        u32::from(major) << 16 | u32::from(minor),
        u32::from(patch) << 16,
    );
    let mut fixed = Vec::new();
    // Подпись и версия самой записи, версии файла и игры, флаги; дальше — «для Windows» и «программа».
    put32(
        &mut fixed,
        &[0xfeef_04bd, 0x0001_0000, high, low, high, low, 0x3f, 0],
    );
    put32(&mut fixed, &[0x0004_0004, 1, 0, 0, 0]);
    let strings: Vec<_> = words
        .iter()
        .map(|(name, text)| {
            let text = letters(text);
            let mut value = Vec::new();
            put(&mut value, &text);
            node(name, text.len() as u16, true, &value, &[])
        })
        .collect();
    let table = format!("{:04x}{:04x}", LANGUAGE.0, LANGUAGE.1);
    let table = node(&table, 0, true, &[], &strings);
    let mut language = Vec::new();
    put(&mut language, &[LANGUAGE.0, LANGUAGE.1]);
    let language = node("Translation", 4, false, &language, &[]);
    let inside = [
        node("StringFileInfo", 0, true, &[], &[table]),
        node("VarFileInfo", 0, true, &[], &[language]),
    ];
    node(
        "VS_VERSION_INFO",
        fixed.len() as u16,
        false,
        &fixed,
        &inside,
    )
}
