//! Альбом мастерской (scripts/core/sketches.gd).
//! В файле Godot три слоя клеток сжаты по отдельности. В памяти, как в Sketches,
//! остаются байты слоёв и состояния построек с координатами от угла рамки.

mod capture;
mod deflate;
mod mirror;
pub use mirror::mirror;
mod store;

use super::palette::Sketch;
use crate::{
    catalog::Tile,
    godot::{ConfigFile, Variant},
    worldgen::PlantKind,
};
use alloc::{string::String, vec, vec::Vec};

const VERSION: i64 = 1;
const MAX: usize = 40;
pub(super) const MAX_CELLS: usize = 12_000;
const TITLE_MAX: usize = 40;
const DROP_KEYS: &[&str] = &[
    "permanent",
    "kept",
    "turn_free",
    "worker",
    "carrier",
    "seller",
    "by",
    "raid_stopped",
    "bird_splash",
];

#[derive(Default, Debug, Clone)]
pub struct Album {
    entries: Vec<Variant>,
}

impl Album {
    /// Нечитаемый ConfigFile возвращает None, чтобы клиент мог взять sketches.cfg.tmp.
    /// Ошибка одного наброска не мешает загрузить соседние.
    pub fn read(bytes: &[u8]) -> Option<Self> {
        let config = ConfigFile::parse(bytes).ok()?;
        let mut album = Album::default();
        let list = config.get("sketches", "list").and_then(Variant::as_array);
        for raw in list.unwrap_or_default() {
            let id = number(raw, "id");
            if id <= 0 || album.find(id).is_some() {
                continue;
            }
            if let Some(entry) = unpack(raw, id) {
                album.entries.push(entry);
                if album.entries.len() == MAX {
                    break;
                }
            }
        }
        Some(album)
    }

    /// От старых к новым, как в файле. При повторе номера остаётся
    /// первый успешно прочитанный набросок.
    pub fn entries(&self) -> &[Variant] {
        &self.entries
    }

    pub fn find(&self, id: i64) -> Option<&Variant> {
        self.entries.iter().find(|s| s.int("id", 0) == id)
    }

    /// Для палитры не нужно копировать клетки и постройки.
    pub fn sketches(&self) -> Vec<Sketch> {
        self.entries
            .iter()
            .map(|s| Sketch {
                id: s.int("id", 0),
                title: s.text("title", "").into(),
            })
            .collect()
    }
}

/// В старых или правленных вручную файлах встречаются числа в кавычках.
/// int(String) берёт цифры до точки, знак меняется до первой значащей цифры.
fn integer(value: &Variant) -> Option<i64> {
    let Some(s) = value.as_str() else {
        return value.as_int();
    };
    let mut n = 0i64;
    let mut sign = 1;
    for b in s.bytes() {
        match b {
            b'.' => break,
            b'-' if n == 0 => sign = -sign,
            b'0'..=b'9' => {
                n = n
                    .saturating_mul(10)
                    .saturating_add(sign * i64::from(b - b'0'))
            }
            _ => {}
        }
    }
    Some(n)
}

fn number(raw: &Variant, key: &str) -> i64 {
    raw.get(key).and_then(integer).unwrap_or(0)
}

fn unpack(raw: &Variant, id: i64) -> Option<Variant> {
    let w = number(raw, "w");
    let h = number(raw, "h");
    if w <= 0 || h <= 0 || number(raw, "v") > VERSION {
        return None;
    }
    let size = usize::try_from(w.checked_mul(h)?).ok()?;
    if size > MAX_CELLS {
        return None;
    }
    let mut entry = Variant::Nil;
    entry.set("v", VERSION);
    entry.set("id", id);
    entry.set("w", w);
    entry.set("h", h);
    entry.set("made", number(raw, "made"));
    entry.set("title", Variant::String(clean_title(raw.text("title", ""))));
    for key in ["tiles", "fluid", "sheath"] {
        let Variant::String(encoded) = raw.get(key)? else {
            return None;
        };
        let mut cells = deflate::decompress(&base64(encoded)?, size)?;
        if key == "tiles" {
            for tile in &mut cells {
                if usize::from(*tile) >= Tile::COUNT {
                    *tile = Tile::AIR.0;
                }
            }
        }
        entry.set(key, cells);
    }
    let machines = raw.list("machines").iter().filter_map(|m| machine(m, w, h));
    entry.set("machines", machines.collect::<Variant>());
    for (key, len) in [("ropes", 4), ("cabins", 2)] {
        let rows = raw
            .list(key)
            .iter()
            .filter_map(|row| points(row, len, w, h));
        entry.set(key, rows.collect::<Variant>());
    }
    entry.set(
        "plants",
        raw.list("plants")
            .iter()
            .filter_map(plant)
            .collect::<Variant>(),
    );
    Some(entry)
}

/// Как strip_edges и left в игре. Лимит измеряется в символах.
fn clean_title(title: &str) -> String {
    let mut out = String::new();
    let mut n = 0;
    for mut ch in title.trim_matches(|c| c <= ' ').chars() {
        if matches!(ch, '\n' | '\r' | '\t') {
            ch = ' ';
        }
        if ch == ' ' && out.ends_with(' ') {
            continue;
        }
        out.push(ch);
        n += 1;
        if n == TITLE_MAX {
            break;
        }
    }
    out.truncate(out.trim_end_matches(|c| c <= ' ').len());
    if out.is_empty() {
        return "Набросок 1".into();
    }
    out
}

fn machine(st: &Variant, w: i64, h: i64) -> Option<Variant> {
    let &Variant::Vector2i([x, y]) = st.get("cell")? else {
        return None;
    };
    if !(0..w).contains(&i64::from(x))
        || !(0..h).contains(&i64::from(y))
        || st.text("kind", "").is_empty()
    {
        return None;
    }
    let Variant::Dictionary(mut fields) = st.clone() else {
        return None;
    };
    // Постоянство, хозяин и занятые работники принадлежат исходному миру.
    fields
        .0
        .retain(|(key, _)| !key.as_str().is_some_and(|k| DROP_KEYS.contains(&k)));
    Some(Variant::Dictionary(fields))
}

fn points(row: &Variant, len: usize, w: i64, h: i64) -> Option<Variant> {
    let row = row.as_array()?;
    if row.len() != len {
        return None;
    }
    let mut numbers = Vec::with_capacity(len);
    for (i, field) in row.iter().enumerate() {
        let value = integer(field)?;
        if !(0..[w, h][i % 2]).contains(&value) {
            return None;
        }
        numbers.push(value.into());
    }
    Some(Variant::Array(numbers))
}

fn plant(row: &Variant) -> Option<Variant> {
    let [x, y, kind, rest @ ..] = row.as_array()? else {
        return None;
    };
    let name = kind.as_str()?;
    if PlantKind::from_name(name)?.is_fixed() {
        return None;
    }
    let dna = rest.first().and_then(integer).unwrap_or(0);
    let by = rest.get(1).and_then(Variant::as_str).unwrap_or("");
    Some(Variant::Array(vec![
        integer(x)?.into(),
        integer(y)?.into(),
        name.into(),
        dna.into(),
        Variant::String(by.chars().take(24).collect()),
    ]))
}

/// Marshalls.raw_to_base64 пишет одну строку без пробелов. Ограничим размер
/// до выделения памяти. Даже несжимаемые 12 000 байт с обёрткой zlib
/// занимают после кодирования чуть больше 16 000 знаков.
fn base64(text: &str) -> Option<Vec<u8>> {
    fn digit(c: u8) -> Option<u8> {
        match c {
            b'A'..=b'Z' => Some(c - b'A'),
            b'a'..=b'z' => Some(c - b'a' + 26),
            b'0'..=b'9' => Some(c - b'0' + 52),
            b'+' => Some(62),
            b'/' => Some(63),
            _ => None,
        }
    }
    if text.is_empty() || text.len() > MAX_CELLS * 2 || !text.len().is_multiple_of(4) {
        return None;
    }
    let (groups, _) = text.as_bytes().as_chunks::<4>();
    let mut bytes = Vec::with_capacity(groups.len() * 3);
    for (i, &[a, b, c, d]) in groups.iter().enumerate() {
        let (a, b) = (digit(a)?, digit(b)?);
        bytes.push((a << 2) | (b >> 4));
        let last = i + 1 == groups.len();
        if last && c == b'=' && d == b'=' {
            break;
        }
        let c = digit(c)?;
        bytes.push((b << 4) | (c >> 2));
        if last && d == b'=' {
            break;
        }
        bytes.push((c << 6) | digit(d)?);
    }
    Some(bytes)
}
