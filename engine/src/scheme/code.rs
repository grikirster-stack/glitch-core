//! Код схемы (scripts/world/scheme_code.gd, docs/schemes/README.md): схема одной строкой текста. Её копируют из игры
//! или из сообщения друга и вставляют в тетрадь.
//!
//! Внутри — сжатый JSON: `t` название, `l` что схема делает, `c` клетки, `b` лучи, `s` шаги, `a` автор. Блок записан
//! словом, а не номером, и код переживёт новые версии игры. Незнакомый блок пропускаем.

use super::{Part, Ray, Scheme};
use crate::{
    catalog::{Item, Machine},
    deflate,
    godot::{quoted, Variant},
};
use alloc::{format, string::String, vec::Vec};

/// С чего начинается код.
pub const PREFIX: &str = "murschema1:";
/// Длиннее или короче — уже не код схемы.
const LONGEST: usize = 12_000;
const SHORTEST: usize = 8;
const LETTERS: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
/// Слово двери на луче: она не постройка.
const DOOR: &str = "door";
const DAMAGED: &str = "код повреждён — скопируй его целиком";

/// Постройки логики и рабочие места, которые слушают луч (`GhostPlan.LOGIC_KINDS`). Из них схемы и собирают.
pub(crate) fn is_logic(kind: Machine) -> bool {
    use Machine::*;
    matches!(
        kind,
        Ember
            | Lever
            | Button
            | Shutter
            | ColorGlass
            | Plate
            | Sensor
            | SignalLamp
            | Piano
            | Launcher
            | Latch
            | Delay
            | Blinker
            | Dispenser
            | Mirror
            | Mixer
            | Prism
            | Chest
            | Burner
            | Collector
            | Neuron
            | Counter
            | Dynamite
            | AtomBomb
            | Screen
            | Accumulator
            | OrderBox
            | Rod
            | Basket
            | Bench
            | Cart
            | Lumber
            | Stall
            | Clockwork
            | WormFeeder
            | Oven
    )
}

/// Слово блока в коде.
fn word(item: Item) -> String {
    match item.machine() {
        _ if item == Item::LIGHT_DOOR => DOOR.into(),
        Some(kind) => kind.key().into(),
        None => format!("#{}", item.0),
    }
}

/// Блок по слову. `None` — эта версия игры такого не знает.
fn item(word: &Variant) -> Option<Item> {
    let word = word.as_str()?;
    if word == DOOR {
        return Some(Item::LIGHT_DOOR);
    }
    if let Some(number) = word.strip_prefix('#') {
        return number.parse().ok().map(Item);
    }
    let kind = Machine::from_key(word).filter(|&kind| is_logic(kind));
    kind?.item()
}

fn list(values: impl Iterator<Item = String>) -> String {
    format!("[{}]", values.collect::<Vec<_>>().join(","))
}

impl Scheme {
    /// Схема одной строкой: такую не портят ни мессенджеры, ни ссылки.
    pub fn code(&self) -> String {
        let cells = self.parts.iter().map(|part| {
            let Part {
                x,
                y,
                item,
                tag,
                dir,
                mode,
            } = part;
            let (word, tag) = (quoted(&word(*item)), quoted(tag));
            format!("[{x},{y},{word},{tag},{dir},{mode}]")
        });
        let rays = self.beams.iter().map(|ray| {
            let Ray { from, to, color } = ray;
            format!("[{},{},{},{},{color}]", from.0, from.1, to.0, to.1)
        });
        let steps = self.steps.iter().map(|step| quoted(step));
        let json = format!(
            r#"{{"a":{},"b":{},"c":{},"l":{},"s":{},"t":{}}}"#,
            quoted(&self.by),
            list(rays),
            list(cells),
            quoted(&self.line),
            list(steps),
            quoted(&self.title)
        );
        let mut code = String::from(PREFIX);
        for part in deflate::gzip(json.as_bytes()).chunks(3) {
            let word = part
                .iter()
                .fold(0, |word, &byte| word << 8 | u32::from(byte));
            let word = word << (8 * (3 - part.len()));
            for i in 0..=part.len() {
                code.push(LETTERS[(word >> (18 - 6 * i) & 63) as usize].into());
            }
        }
        code
    }

    /// Схема из текста, в котором есть её код. Слова в ней уже прошли фильтр чата.
    pub fn decode(text: &str) -> Result<Self, String> {
        Self::raw(text).map(|scheme| scheme.tamed(true))
    }

    /// Она же, как записана. Слова в ней ещё чужие.
    fn raw(text: &str) -> Result<Self, String> {
        let start = text
            .find(PREFIX)
            .ok_or_else(|| format!("это не код схемы — он начинается с «{PREFIX}»"))?;
        let place = |letter: u8| LETTERS.iter().position(|&known| known == letter);
        let letters = text[start + PREFIX.len()..].bytes();
        let body: Vec<u32> = letters
            .map_while(|letter| place(letter).map(|place| place as u32))
            .take(LONGEST + 1)
            .collect();
        if body.len() > LONGEST {
            return Err("код слишком длинный".into());
        } else if body.len() < SHORTEST {
            return Err("код оборван".into());
        }
        let bytes = body.chunks(4).flat_map(|part| {
            let word = part.iter().fold(0, |word, &six| word << 6 | six);
            let word = word << (6 * (4 - part.len()));
            (1..part.len()).map(move |i| (word >> (24 - 8 * i)) as u8)
        });
        let packed: Vec<u8> = bytes.collect();
        let json = deflate::gunzip(&packed).and_then(|json| String::from_utf8(json).ok());
        let saved = json.and_then(|json| Variant::from_json(&json));
        let saved = saved.filter(|saved| saved.as_dictionary().is_some());
        let saved = saved.ok_or(DAMAGED)?;
        let words = |key: &str| saved.text(key, "").into();
        let steps = saved.list("s").iter().filter_map(Variant::as_str);
        let cells = saved.list("c").iter();
        let scheme = Self {
            title: words("t"),
            line: words("l"),
            parts: cells.filter_map(|row| Part::read(row, item)).collect(),
            beams: saved.list("b").iter().filter_map(Ray::read).collect(),
            steps: steps.map(String::from).collect(),
            by: words("a"),
        };
        let scheme = scheme.within();
        scheme.ok_or_else(|| "в коде нет блоков, которые знает эта версия игры".into())
    }
}
