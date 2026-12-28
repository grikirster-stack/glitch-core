//! Встроенная ровная площадка — один конкретный текст Creative.canvas_text.
//! Файл хранит JSON.stringify с сортировкой ключей. Могут отличаться три
//! переводные строки и край, в котором начинали. Чужие правила не применяем.
use super::{Biome, Error, GameWorld, Player, Variant, World};
use alloc::{format, string::String};

const AUTHOR: &str = r#"{"author":"#;
const DESCRIPTION: &str = r#","description":"#;
const TITLE: &str = r#","format":"glitch-world/1","id":"canvas_flat","title":"#;
const BIOME: &str = r#","world":{"biome":""#;
const RULES: &str = concat!(
    r#"","caves":0.0,"height":44,"hills":0.0,"lakes":0.0,"lava":0.0,"#,
    r#""ores":{"coal":0.0,"copper":0.0,"crystal":0.0,"iron":0.0,"scrap":0.0,"sulfur":0.0},"#,
    r#""plants":{"density":0.0},"trees":0.0,"tunnels":0}}"#,
);

/// Пропустить ровно одну строку JSON. Кавычки внутри перевода не заканчивают поле.
fn after_string(text: &str) -> Option<&str> {
    let mut chars = text.strip_prefix('"')?.chars();
    loop {
        match chars.next()? {
            '"' => return Some(chars.as_str()),
            '\\' => match chars.next()? {
                '"' | '\\' | '/' | 'b' | 'f' | 'n' | 'r' | 't' => (),
                'u' if (0..4).all(|_| chars.next().is_some_and(|c| c.is_ascii_hexdigit())) => (),
                _ => return None,
            },
            '\0'..='\u{1f}' => return None,
            _ => (),
        }
    }
}

fn origin(text: &str) -> Option<Biome> {
    let text = after_string(text.strip_prefix(AUTHOR)?)?;
    let text = after_string(text.strip_prefix(DESCRIPTION)?)?;
    let text = after_string(text.strip_prefix(TITLE)?)?;
    let name = text.strip_prefix(BIOME)?.strip_suffix(RULES)?;
    Biome::ALL.into_iter().find(|biome| biome.id() == name)
}

/// Признак холста не зависит от режима игры. При перелёте исходный текст
/// остаётся прежним, а текущий край приходит из корня сохранения.
pub(super) fn profile(data: &Variant) -> Result<Option<Biome>, Error> {
    match data.get("world_pack") {
        None => Ok(None),
        Some(Variant::String(s)) if s.is_empty() => Ok(None),
        Some(Variant::String(s)) => origin(s).map(Some).ok_or(Error::Pack),
        _ => Err(Error::Pack),
    }
}

impl GameWorld {
    /// Ровная площадка, а не настоящий край: гор, секретов и событий на ней нет.
    pub(super) fn is_flat(&self) -> bool {
        !self.rest.text("world_pack", "").is_empty()
    }

    /// Припаркованный край должен быть с того же холста. Язык надписей не важен.
    pub(super) fn same_canvas(&self, data: &Variant) -> bool {
        matches!((profile(&self.rest), profile(data)), (Ok(a), Ok(b)) if a == b)
    }

    /// Текст встроенного холста в сохранении. Его же сверяем с Godot.
    pub fn flat_text(biome: Biome) -> String {
        let about = "Холст мастерской: ровная земля без холмов, пещер и руды.";
        let biome = biome.id();
        format!(
            r#"{AUTHOR}"Мастерская"{DESCRIPTION}"{about}"{TITLE}"Ровная площадка"{BIOME}{biome}{RULES}"#
        )
    }

    pub fn new_flat_workshop(seed: i64, biome: Biome, player: Player, number: usize) -> Self {
        let mut world = Self::start(World::flat(seed, biome), player);
        world
            .rest
            .set("world_pack", Variant::String(Self::flat_text(biome)));
        world.settle_beams();
        world.workshop(number)
    }
}
