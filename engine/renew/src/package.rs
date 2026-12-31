//! Пакет с новой версией: сверить его с файлом канала и достать из архива программу. Архив собирает
//! `engine/release/release.py`, и читаем мы только такие: ZIP без пароля, комментария и ZIP64, а у сервера для Linux —
//! `tar.gz`, где имена короткие.
use mur_glitch_core::{deflate, godot::Variant};

/// Что игра может скачать и поставить сама.
#[derive(Clone, Debug, PartialEq)]
pub struct Package {
    pub url: String,
    /// Сколько байт в архиве.
    pub size: usize,
    sha256: [u8; 32],
}

/// Архив больше не бывает: с таким числом в файле канала что-то не так.
const MOST: i64 = 100 << 20;

impl Package {
    /// Описание файла из канала. `None` — размера или суммы нет: такой файл сами не ставим.
    pub(crate) fn read(file: &Variant, url: &str) -> Option<Self> {
        let size = file.int("size", 0);
        if !(1..=MOST).contains(&size) {
            return None;
        }
        Some(Self {
            url: url.into(),
            size: size as usize,
            sha256: digest(file.text("sha256", ""))?,
        })
    }

    /// Сумма SHA-256 шестнадцатеричными цифрами: на телефоне файл сверяет Java, пока качает.
    pub fn sum(&self) -> String {
        self.sha256
            .iter()
            .map(|byte| format!("{byte:02x}"))
            .collect()
    }

    /// Программа из скачанного архива. `None` — архив не тот, о котором говорил канал.
    pub fn open(&self, archive: &[u8]) -> Option<Vec<u8>> {
        if archive.len() != self.size || sha256(archive) != self.sha256 {
            return None;
        }
        // Программа в архиве одна. Для Windows её узнают по концу имени, как бы её ни назвали, для Linux — по самому
        // имени. С этих букв начинаются все программы каждой из систем.
        let is_program = |name: &[u8]| {
            name.ends_with(b".exe") || [&b"mur-glitch"[..], b"mur-server"].contains(&name)
        };
        let is_ready =
            |program: &Vec<u8>| program.starts_with(b"MZ") || program.starts_with(b"\x7fELF");
        let program = if archive.starts_with(b"\x1f\x8b") {
            packed(&unzipped(archive)?, is_program)
        } else {
            entry(archive, is_program)
        };
        program.filter(is_ready)
    }
}

/// Сумма из 64 шестнадцатеричных цифр.
fn digest(text: &str) -> Option<[u8; 32]> {
    let digits = text.as_bytes();
    if digits.len() != 64 || !digits.iter().all(u8::is_ascii_hexdigit) {
        return None;
    }
    let mut sum = [0; 32];
    for (byte, pair) in sum.iter_mut().zip(text.as_bytes().chunks(2)) {
        *byte = u8::from_str_radix(std::str::from_utf8(pair).ok()?, 16).ok()?;
    }
    Some(sum)
}

/// Первый файл из архива ZIP с подходящим именем. Оглавление — в конце архива, у каждого файла там место и оба размера.
fn entry(archive: &[u8], is_wanted: impl Fn(&[u8]) -> bool) -> Option<Vec<u8>> {
    let half = |at: usize| {
        let bytes = archive.get(at..)?.first_chunk()?;
        Some(usize::from(u16::from_le_bytes(*bytes)))
    };
    let word = |at: usize| Some(half(at)? | half(at + 2)? << 16);
    let is_mark = |at: usize, mark: usize| (word(at)? == mark).then_some(());
    let end = archive.len().checked_sub(22)?;
    is_mark(end, 0x0605_4b50)?;
    let mut at = word(end + 16)?;
    for _ in 0..half(end + 10)? {
        is_mark(at, 0x0201_4b50)?;
        let (method, packed, size) = (half(at + 10)?, word(at + 20)?, word(at + 24)?);
        let (letters, extra, comment) = (half(at + 28)?, half(at + 30)?, half(at + 32)?);
        if !is_wanted(archive.get(at + 46..at + 46 + letters)?) {
            at += 46 + letters + extra + comment;
            continue;
        }
        let place = word(at + 42)?;
        is_mark(place, 0x0403_4b50)?;
        // Рядом с самим файлом имя и добавка бывают другой длины, чем в оглавлении.
        let start = place + 30 + half(place + 26)? + half(place + 28)?;
        let data = archive.get(start..start.checked_add(packed)?)?;
        return match method {
            0 => (packed == size).then(|| data.to_vec()),
            8 => deflate::unpack(data, size),
            _ => None,
        };
    }
    None
}

/// Содержимое файла `.gz`. Сколько в нём байт, сказано в самом конце.
fn unzipped(file: &[u8]) -> Option<Vec<u8>> {
    /// В заголовке может стоять имя файла, больше `release.py` туда ничего не кладёт.
    const NAMED: u8 = 8;
    let (&[_, _, method, flags, ..], body) = file.split_first_chunk::<10>()?;
    let (body, tail) = body.split_last_chunk::<8>()?;
    let name = if flags & NAMED != 0 {
        body.iter().position(|&byte| byte == 0)? + 1
    } else {
        0
    };
    let size = u32::from_le_bytes(*tail.last_chunk()?) as usize;
    let is_plain = method == 8 && flags & !NAMED == 0 && size <= MOST as usize;
    is_plain
        .then(|| deflate::unpack(&body[name..], size))
        .flatten()
}

/// Первый файл из архива TAR с подходящим именем. Перед каждым — блок в 512 байт: имя, а с 124-го байта длина восьмеричными
/// цифрами.
fn packed(archive: &[u8], is_wanted: impl Fn(&[u8]) -> bool) -> Option<Vec<u8>> {
    const BLOCK: usize = 512;
    let mut at = 0;
    loop {
        let head = archive.get(at..at + BLOCK)?;
        let field = |from: usize, to: usize| {
            let field = &head[from..to];
            let end = field.iter().position(|&byte| byte == 0 || byte == b' ');
            &field[..end.unwrap_or(field.len())]
        };
        let (name, digits) = (field(0, 100), field(124, 136));
        let size = std::str::from_utf8(digits).ok()?;
        let size = usize::from_str_radix(size, 8).ok()?;
        let start = at + BLOCK;
        let body = archive.get(start..start.checked_add(size)?)?;
        if is_wanted(name) {
            return Some(body.to_vec());
        }
        at = start + size.next_multiple_of(BLOCK);
    }
}

/// SHA-256 (FIPS 180-4).
fn sha256(data: &[u8]) -> [u8; 32] {
    /// Дробные части кубических корней первых 64 простых чисел.
    const K: [u32; 64] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
        0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
        0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
        0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
        0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
        0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
        0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
        0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
        0xc67178f2,
    ];
    let mut state: [u32; 8] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
        0x5be0cd19,
    ];
    let mut mix = |block: &[u8]| {
        let mut w = [0u32; 64];
        for (word, bytes) in w.iter_mut().zip(block.chunks_exact(4)) {
            *word = u32::from_be_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]);
        }
        for i in 16..64 {
            let (a, b) = (w[i - 15], w[i - 2]);
            let low = a.rotate_right(7) ^ a.rotate_right(18) ^ a >> 3;
            let high = b.rotate_right(17) ^ b.rotate_right(19) ^ b >> 10;
            w[i] = w[i - 16]
                .wrapping_add(low)
                .wrapping_add(w[i - 7])
                .wrapping_add(high);
        }
        let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut h] = state;
        for i in 0..64 {
            let turn = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
            let one = h
                .wrapping_add(turn)
                .wrapping_add(e & f ^ !e & g)
                .wrapping_add(K[i])
                .wrapping_add(w[i]);
            let turn = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
            let two = turn.wrapping_add(a & b ^ a & c ^ b & c);
            (h, g, f, e) = (g, f, e, d.wrapping_add(one));
            (d, c, b, a) = (c, b, a, one.wrapping_add(two));
        }
        for (sum, part) in state.iter_mut().zip([a, b, c, d, e, f, g, h]) {
            *sum = sum.wrapping_add(part);
        }
    };
    let (blocks, rest) = data.split_at(data.len() / 64 * 64);
    blocks.chunks_exact(64).for_each(&mut mix);
    // Последний блок: остаток, единица, нули и длина в битах.
    let mut tail = rest.to_vec();
    tail.push(0x80);
    tail.resize(tail.len().next_multiple_of(64), 0);
    if tail.len() - rest.len() < 9 {
        tail.resize(tail.len() + 64, 0);
    }
    let length = tail.len() - 8;
    tail[length..].copy_from_slice(&(data.len() as u64 * 8).to_be_bytes());
    tail.chunks_exact(64).for_each(&mut mix);
    let mut sum = [0; 32];
    for (bytes, word) in sum.chunks_exact_mut(4).zip(state) {
        bytes.copy_from_slice(&word.to_be_bytes());
    }
    sum
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sample::{ARCHIVE, SUM};

    /// Такой же для Linux: у программы там своё начало и нет `.exe`.
    const LINUX: &[u8] = b"PK\x03\x04\x14\x00\x00\x00\x08\x00\x00`\x9d]\xdf`\xbb\xac\x0c\x00\x00\x00\xa4\x00\x00\x00\x0a\x00\x00\x00mur-glitch\xabw\xf5q\xcbM\xcd/\x1f\xcc\x18\x00PK\x03\x04\x14\x00\x00\x00\x08\x00\x00`\x9d] \xa6\xbe\xca\x05\x00\x00\x00\x03\x00\x00\x00\x0f\x00\x00\x00THIRD_PARTY.txt\xf3\xf5\x0c\x01\x00PK\x01\x02\x14\x03\x14\x00\x00\x00\x08\x00\x00`\x9d]\xdf`\xbb\xac\x0c\x00\x00\x00\xa4\x00\x00\x00\x0a\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\xed\x81\x00\x00\x00\x00mur-glitchPK\x01\x02\x14\x03\x14\x00\x00\x00\x08\x00\x00`\x9d] \xa6\xbe\xca\x05\x00\x00\x00\x03\x00\x00\x00\x0f\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\xa4\x814\x00\x00\x00THIRD_PARTY.txtPK\x05\x06\x00\x00\x00\x00\x02\x00\x02\x00u\x00\x00\x00f\x00\x00\x00\x00\x00";

    /// А так собирают сервер для Linux. Программа в архиве не первая, и рядом лежит файл с русским именем.
    const SERVER: &[u8] = b"\x1f\x8b\x08\x08\xab\x9b5k\x02\xffmur-glitch-v0.94.15-server-linux-x86_64.tar\x00\xed\xd51\x0a\xc20\x00\x85\xe1\xcc\x9e\"\x17\xb0\xa6M['QAEAA\xa4\x8b\x93\x14,\xb8\x14\xa5V\xed\xa6\xe8\xe0\xe8\x11<\x85\xe0\xa0\x9e!\xb9\x91\xad\"\x82\xd21U\xf4}4i\xc9\x92!\xfc\x8dV\xd0\x0a\x95\xae\x1b5=w\xe8\x05D\x09v\x97\xf6f\xcc4\x9e\xdf\xc9\xba\xce\x0c]'4\"\x19\x98MC7\x88\xb7'\xff\x89\x9bt\xe2\x86\xa3\x92\xd8\xcb\x95\xb8\xc8\xad\\\x8b#\x15'q\x10g\xb9\xd3\xc2(\xcc\x11\xf8a\xe5\x1b\x9aL\xc9i+\xeb\xdf6\xcd\xf4\xfe\x99Mt\x8b\xdf\x1e\xdb\xe2I\xff\xcc\xb2\x08e\xe8_9q\x92\x1b\xb9B\x07\xff\xca\x9f\x05\xf9\xa9\x17\xccU\xdd\xfd\x8f\xfe\x8bq\xd0i\xfd\x1b\xf1\xbf\xe1\xad\x7f\x86\xfe\xb3\xb0\xac\xb7\x1b\xbe7^|\xf3@\xa5\xea8\xcdV\xaf6\xe8V{N\xff\x83\xf7?\x7f\xed\x9f\x17m\xf4\x9f\x85N\xcbA\x04\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00?\xe4\x0a\x194\xaa\xf5\x00(\x00\x00";

    fn package(size: usize, sum: &str) -> Option<Package> {
        let file = format!(r#"{{"size": {size}, "sha256": "{sum}"}}"#);
        let file = Variant::from_json(&file).unwrap();
        Package::read(&file, "https://github.com/a.zip")
    }

    /// Тот же архив, но файлы в нём зовутся иначе. Букв в имени остаётся столько же.
    fn renamed(names: &[(&str, &str)]) -> Vec<u8> {
        let mut archive = ARCHIVE.to_vec();
        for (old, new) in names {
            assert_eq!(old.len(), new.len());
            for at in 0..archive.len() {
                if archive[at..].starts_with(old.as_bytes()) {
                    archive[at..at + old.len()].copy_from_slice(new.as_bytes());
                }
            }
        }
        archive
    }

    #[test]
    fn the_program_comes_out_of_the_archive_whole() {
        let program = package(ARCHIVE.len(), SUM).unwrap().open(ARCHIVE).unwrap();
        assert_eq!(program, [b"MZ".as_slice(), &b"meow".repeat(40)].concat());
        assert_eq!(entry(ARCHIVE, |n| n == b"THIRD_PARTY.txt").unwrap(), b"MIT");
        assert_eq!(entry(ARCHIVE, |n| n == b"mur-server"), None);
        // Для старой игры ту же программу кладут под другим именем.
        let other = renamed(&[("mur-glitch.exe", "glitchcore.exe")]);
        let mut package = package(other.len(), SUM).unwrap();
        package.sha256 = sha256(&other);
        assert_eq!(package.open(&other).unwrap(), program);
        for archive in [LINUX, SERVER] {
            (package.size, package.sha256) = (archive.len(), sha256(archive));
            let program = package.open(archive).unwrap();
            assert_eq!(
                program,
                [b"\x7fELF".as_slice(), &b"meow".repeat(40)].concat()
            );
        }
    }

    #[test]
    fn a_wrong_archive_is_not_opened() {
        let good = package(ARCHIVE.len(), SUM).unwrap();
        // Оборванная, испорченная и подменённая загрузка.
        assert_eq!(good.open(&ARCHIVE[..ARCHIVE.len() - 1]), None);
        let mut other = ARCHIVE.to_vec();
        other[50] ^= 1;
        assert_eq!(good.open(&other), None);
        assert_eq!(good.open(&[]), None);
        // Сумма сошлась, но программы внутри нет или она только зовётся так.
        let hidden = ("mur-glitch.exe", "mur-glitch.bin");
        for names in [
            &[hidden][..],
            &[hidden, ("THIRD_PARTY.txt", "THIRD_PARTY.exe")],
        ] {
            let archive = renamed(names);
            let mut package = good.clone();
            package.sha256 = sha256(&archive);
            assert_eq!(package.open(&archive), None, "{names:?}");
        }
        // Любой обрывок архива читается без паники.
        for end in 0..ARCHIVE.len() {
            assert_eq!(entry(&ARCHIVE[..end], |_| true), None, "{end}");
        }
        for at in 0..ARCHIVE.len() {
            let mut broken = ARCHIVE.to_vec();
            broken[at] = !broken[at];
            let _ = entry(&broken, |name| name.ends_with(b".exe"));
        }
        let archive = unzipped(SERVER).unwrap();
        assert_eq!(packed(&archive, |name| name == b"mur-glitch"), None);
        for end in 0..SERVER.len() {
            assert_eq!(unzipped(&SERVER[..end]), None, "{end}");
        }
        for at in (0..archive.len()).step_by(7) {
            let _ = packed(&archive[..at], |_| false);
            let mut broken = archive.clone();
            broken[at] = !broken[at];
            let _ = packed(&broken, |_| false);
        }
    }

    #[test]
    fn a_package_without_its_size_or_sum_is_left_to_the_browser() {
        assert!(package(1, SUM).is_some());
        for (size, sum) in [
            (0, SUM),
            (200 << 20, SUM),
            (1, ""),
            (1, &SUM[1..]),
            (1, "zz"),
        ] {
            assert_eq!(package(size, sum), None, "{size} {sum}");
        }
        let cyrillic = "я".repeat(32);
        assert_eq!(package(1, &cyrillic), None);
    }

    /// Примеры из FIPS 180-4 и длины вокруг границы блока, посчитанные `hashlib`.
    #[test]
    fn sums_match_the_standard() {
        let hex = |data: &[u8]| {
            let sum = sha256(data).map(|byte| format!("{byte:02x}"));
            sum.concat()
        };
        let empty = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
        let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";
        assert_eq!((hex(b"").as_str(), hex(b"abc").as_str()), (empty, abc));
        for (length, sum) in [
            (
                55,
                "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318",
            ),
            (
                56,
                "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a",
            ),
            (
                63,
                "7d3e74a05d7db15bce4ad9ec0658ea98e3f06eeecf16b4c6fff2da457ddc2f34",
            ),
            (
                64,
                "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb",
            ),
            (
                65,
                "635361c48bb9eab14198e76ea8ab7f1a41685d6ad62aa9146d301d4f17eb0ae0",
            ),
            (
                119,
                "31eba51c313a5c08226adf18d4a359cfdfd8d2e816b13f4af952f7ea6584dcfb",
            ),
            (
                120,
                "2f3d335432c70b580af0e8e1b3674a7c020d683aa5f73aaaedfdc55af904c21c",
            ),
            (
                1000,
                "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3",
            ),
        ] {
            assert_eq!(hex(&vec![b'a'; length]), sum, "{length}");
        }
        assert_eq!(hex(ARCHIVE), SUM);
    }
}
