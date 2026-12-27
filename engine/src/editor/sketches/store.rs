//! Изменение альбома и запись sketches.cfg по Sketches.add и Sketches.pack.

use super::{clean_title, deflate, Album, ConfigFile, Variant, MAX, MAX_CELLS, VERSION};
use alloc::{format, string::String, vec::Vec};

const LAYERS: [&str; 3] = ["tiles", "fluid", "sheath"];
const PREFIX: &str = "Набросок ";

impl Album {
    pub fn encode(&self) -> Vec<u8> {
        let mut file = ConfigFile::default();
        file.set("sketches", "list", self.entries.iter().map(pack).collect());
        file.album_text().into_bytes()
    }

    /// Номер и время передаёт клиент. Битая рамка не вытесняет старый набросок.
    pub fn add(&mut self, mut sketch: Variant, id: i64, made: i64) -> bool {
        if id <= 0 || self.find(id).is_some() || !valid(&sketch) {
            return false;
        }
        let title = title_of(sketch.text("title", "")).unwrap_or_else(|| self.next_title());
        sketch.set("v", VERSION);
        sketch.set("id", id);
        sketch.set("made", made);
        sketch.set("title", Variant::String(title));
        if self.entries.len() == MAX {
            self.entries.remove(0);
        }
        self.entries.push(sketch);
        true
    }

    /// Число в конце учитываем только для точного имени «Набросок N».
    pub fn next_title(&self) -> String {
        let mut n = self.entries.len() as i64;
        for entry in &self.entries {
            let Some(suffix) = entry.text("title", "").strip_prefix(PREFIX) else {
                continue;
            };
            if !suffix.starts_with(['0', '+']) {
                n = n.max(suffix.parse().unwrap_or(0));
            }
        }
        format!("{PREFIX}{}", n.wrapping_add(1))
    }

    pub fn rename(&mut self, id: i64, title: &str) -> bool {
        let Some(entry) = self.entries.iter_mut().find(|s| s.int("id", 0) == id) else {
            return false;
        };
        let Some(title) = title_of(title) else {
            return false;
        };
        if entry.text("title", "") == title {
            return false;
        }
        entry.set("title", Variant::String(title));
        true
    }

    pub fn remove(&mut self, id: i64) -> bool {
        let Some(i) = self.entries.iter().position(|s| s.int("id", 0) == id) else {
            return false;
        };
        self.entries.remove(i);
        true
    }
}

fn title_of(text: &str) -> Option<String> {
    text.contains(|c| c > ' ').then(|| clean_title(text))
}

fn valid(sketch: &Variant) -> bool {
    let (w, h) = (sketch.int("w", 0), sketch.int("h", 0));
    let cells = w.saturating_mul(h);
    if w <= 0 || h <= 0 || cells > MAX_CELLS as i64 || sketch.int("v", 0) > VERSION {
        return false;
    }
    LAYERS.iter().all(|key| {
        sketch
            .get(key)
            .and_then(Variant::as_bytes)
            .is_some_and(|layer| layer.len() == cells as usize)
    })
}

fn pack(entry: &Variant) -> Variant {
    let mut out = Variant::Nil;
    out.set("v", VERSION);
    for key in ["id", "w", "h", "made"] {
        out.set(key, entry.int(key, 0));
    }
    out.set("title", entry.text("title", ""));
    for key in ["machines", "plants", "ropes", "cabins"] {
        let rows = entry.list(key);
        if !rows.is_empty() || matches!(key, "machines" | "plants") {
            out.set(key, rows.to_vec());
        }
    }
    for key in LAYERS {
        let bytes = entry.get(key).and_then(Variant::as_bytes).unwrap();
        out.set(key, Variant::String(pack_layer(bytes)));
    }
    out
}

/// Весь слой (до 12 000 байт) помещается в один несжатый блок DEFLATE.
/// Godot ждёт обёртку zlib и строку Marshalls.raw_to_base64.
fn pack_layer(data: &[u8]) -> String {
    let len = data.len() as u16;
    let mut z = Vec::with_capacity(data.len() + 11);
    z.extend_from_slice(&[0x78, 0x01, 0x01]);
    z.extend_from_slice(&len.to_le_bytes());
    z.extend_from_slice(&(!len).to_le_bytes());
    z.extend_from_slice(data);
    z.extend_from_slice(&deflate::adler32(data).to_be_bytes());

    const DIGITS: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut text = String::with_capacity(z.len().div_ceil(3) * 4);
    for chunk in z.chunks(3) {
        let mut group = [0; 4];
        group[1..=chunk.len()].copy_from_slice(chunk);
        let bits = u32::from_be_bytes(group);
        for i in 0..4 {
            let digit = ((bits >> (18 - 6 * i)) & 63) as usize;
            text.push(if i > chunk.len() {
                '='
            } else {
                DIGITS[digit] as char
            });
        }
    }
    text
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::vec;

    fn sketch(title: &str, w: i64, h: i64) -> Variant {
        let mut s = Variant::Nil;
        s.set("title", title);
        s.set("w", w);
        s.set("h", h);
        for (i, key) in LAYERS.iter().enumerate() {
            s.set(key, vec![i as u8; (w * h) as usize]);
        }
        s
    }

    #[test]
    fn titles_follow_the_album_and_only_exact_numbers_count() {
        let mut album = Album::default();
        assert!(album.add(sketch(" \r\n ", 1, 1), 75, 4));
        assert_eq!(album.find(75).unwrap().text("title", ""), "Набросок 1");
        assert!(!album.rename(75, "\t  "));
        assert!(!album.rename(75, "  Набросок\t  1 "));
        assert!(!album.rename(5, "Дача"));
        assert!(album.rename(75, "Набросок 19"));
        assert!(album.add(sketch("Набросок 021", 1, 1), 6, 8));
        assert!(album.add(sketch("Шахта 50", 1, 1), 7, 9));
        assert_eq!(album.next_title(), "Набросок 20");
        assert!(album.remove(75));
        assert!(!album.remove(75));
        assert_eq!(album.next_title(), "Набросок 3");
        assert!(album.rename(6, &"я".repeat(45)));
        assert_eq!(album.find(6).unwrap().text("title", ""), "я".repeat(40));
    }

    #[test]
    fn a_full_album_only_loses_the_oldest_on_success() {
        let mut album = Album::default();
        for id in 1..=40 {
            assert!(album.add(sketch("", 1, 1), id, 100));
        }
        assert!(!album.add(sketch("", 1, 1), 0, 101));
        assert!(!album.add(sketch("", 1, 1), 1, 101));
        let mut bad = sketch("", 1, 1);
        bad.set("w", i64::MAX);
        bad.set("h", 2);
        assert!(!album.add(bad, 41, 101));
        let mut short = sketch("", 1, 1);
        short.set("fluid", Vec::<u8>::new());
        assert!(!album.add(short, 41, 101));
        assert!(album.find(1).is_some());
        assert!(album.add(sketch("", 1, 1), 41, 101));
        let saved = Album::read(&album.encode()).unwrap();
        assert_eq!(saved.entries().len(), MAX);
        assert_eq!(saved.entries()[0].int("id", 0), 2);
        assert_eq!(saved.find(41).unwrap().text("title", ""), "Набросок 41");
        assert_eq!(saved.next_title(), "Набросок 42");
    }

    #[test]
    fn layers_and_nested_records_survive_config_file() {
        let mut album = Album::default();
        assert!(Album::read(&album.encode()).unwrap().entries().is_empty());
        for w in 1..=3 {
            assert!(album.add(sketch("", w, 1), w, 1));
        }
        let mut s = sketch(" Домик\t\"Лес\"  \n у реки ", 120, 100);
        let fluid: Vec<u8> = (0..MAX_CELLS).map(|i| i as u8).collect();
        s.set("fluid", fluid.clone());
        let mut chest = Variant::Nil;
        chest.set("kind", "Chest");
        chest.set("cell", Variant::Vector2i([1, 2]));
        chest.set("slots", vec![Variant::Array(vec![1.into(), 42.into()])]);
        s.set("machines", vec![chest]);
        s.set("ropes", vec![(0..4).collect::<Variant>()]);
        s.set("cabins", vec![(0..2).collect::<Variant>()]);
        let plant = vec![3.into(), 4.into(), "apple".into(), 5.into(), "Кот".into()];
        s.set("plants", vec![Variant::Array(plant)]);
        assert!(album.add(s, 42, 1_800_000_123));
        let bytes = album.encode();
        let cfg = ConfigFile::parse(&bytes).unwrap();
        let raw = &cfg.get("sketches", "list").unwrap().as_array().unwrap()[0];
        assert!(raw.get("ropes").is_none() && raw.get("cabins").is_none());
        let saved = Album::read(&bytes).unwrap();
        assert_eq!(saved.entries().len(), 4);
        let row = saved.find(42).unwrap();
        assert_eq!(row.text("title", ""), "Домик \"Лес\" у реки");
        assert_eq!(row.int("made", 0), 1_800_000_123);
        assert_eq!(row.get("fluid").unwrap().as_bytes().unwrap(), fluid);
        for key in ["tiles", "sheath", "ropes", "cabins", "plants"] {
            assert_eq!(row.get(key), album.find(42).unwrap().get(key), "{key}");
        }
        let chest = &row.list("machines")[0];
        assert_eq!(chest.get("cell"), Some(&Variant::Vector2i([1, 2])));
        assert_eq!(
            chest.list("slots")[0].as_array().unwrap()[1],
            Variant::Int(42)
        );
    }
}
