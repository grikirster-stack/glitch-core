//! Файл мира в сохранении (scripts/world/world_pack.gd). Их два вида.
//!
//! Ровная площадка мастерской — один конкретный текст Creative.canvas_text. Файл хранит JSON.stringify с сортировкой
//! ключей. Могут отличаться три переводные строки и край, в котором начинали.
//!
//! Мир сервера (docs/world-packs.md) — обычный край, а в файле рассказ о нём, постройки и сосед. Постройки уже стоят в
//! сохранении, сосед в Rust пока не живёт. Мир со своими правилами, блоками или рельефом не открываем: без них он был
//! бы другим.
use super::{Biome, Error, GameWorld, Player, Variant, World};
use alloc::{format, string::String};

/// Имя соседа не длиннее (`Net.NICK_MAX`).
const NICK: usize = 16;

/// Что за файл мира лежит в сохранении.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Pack {
    /// Ровная площадка и край, в котором её начинали.
    Canvas(Biome),
    /// Мир сервера.
    Town,
}

/// Разделы файла мира, которых здесь ещё нет.
const FOREIGN: [&str; 5] = ["world", "rules", "blocks", "recipes", "npcs"];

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

/// Мир сервера, в котором всё можно оставить как у обычного края.
fn is_town(text: &str) -> bool {
    let is_blank = |part: &Variant| match part {
        Variant::Nil => true,
        Variant::Array(rows) => rows.is_empty(),
        part => part.as_dictionary().is_some_and(|rows| rows.0.is_empty()),
    };
    let file = Variant::from_json(text);
    let file = file.filter(|file| file.text("format", "") == "glitch-world/1");
    file.is_some_and(|file| {
        let mut foreign = FOREIGN.iter().filter_map(|part| file.get(part));
        foreign.all(is_blank)
    })
}

/// Признак холста не зависит от режима игры. При перелёте исходный текст
/// остаётся прежним, а текущий край приходит из корня сохранения.
pub(super) fn profile(data: &Variant) -> Result<Option<Pack>, Error> {
    match data.get("world_pack") {
        None => Ok(None),
        Some(Variant::String(text)) if text.is_empty() => Ok(None),
        Some(Variant::String(text)) => match origin(text) {
            Some(biome) => Ok(Some(Pack::Canvas(biome))),
            None if is_town(text) => Ok(Some(Pack::Town)),
            None => Err(Error::Pack),
        },
        _ => Err(Error::Pack),
    }
}

impl GameWorld {
    /// У мира свой файл (`WorldPack.active`): писем, котят на крышах и событий края в нём нет.
    pub(super) fn has_pack(&self) -> bool {
        !self.rest.text("world_pack", "").is_empty()
    }

    /// Ровная площадка, а не настоящий край.
    pub(super) fn is_flat(&self) -> bool {
        origin(self.rest.text("world_pack", "")).is_some()
    }

    /// Как зовут соседа, который держит этот мир. Сам он в Rust ещё не переехал: стоят его табличка и сундук.
    pub fn keeper(&self) -> Option<String> {
        let file = Variant::from_json(self.rest.text("world_pack", ""))?;
        let name = file.get("keeper")?.text("name", "").trim();
        (!name.is_empty()).then(|| name.chars().take(NICK).collect())
    }

    /// Что сказать у его таблички.
    pub(super) fn keeper_words(&self) -> String {
        match self.keeper() {
            Some(name) => format!("Тут живёт сосед {name}. Сейчас он в отъезде — загляни позже"),
            None => "Тут живёт сосед. Сейчас он в отъезде — загляни позже".into(),
        }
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
