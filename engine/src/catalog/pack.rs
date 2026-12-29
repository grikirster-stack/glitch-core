//! Свои блоки мира сервера (docs/world-packs.md): раздел `blocks` файла мира. Их до восьми, и у каждого свои имя, вид,
//! твёрдость и свет.
use super::{Item, Rgba, State, Tile};
use crate::{
    art::{Pattern, Style},
    godot::Variant,
};
use alloc::{string::String, vec::Vec};

/// Ключ и имя блока не длиннее (`WorldPack._slug`, `_str`).
const LETTERS: usize = 32;
/// Где генератор может рассыпать такие блоки (`WorldPack.WHERE_OK`).
const SCATTERED: [&str; 4] = ["surface", "ground", "cave", "deep"];

/// Свой блок. Порядок в файле — номер слота.
#[derive(Clone, Debug, PartialEq, State)]
pub struct PackBlock {
    /// В самом файле его зовут `custom:<ключ>`.
    pub key: String,
    pub name: String,
    pub solid: bool,
    pub hard: f64,
    pub light: f64,
    pub bouncy: bool,
    pub slippery: bool,
    pub style: Style,
}

/// Ключ латиницей: пробел и дефис становятся подчёркиванием, остальное выпадает.
fn slug(text: &str) -> String {
    let letter = |sign| match sign {
        'a'..='z' | '0'..='9' | '_' => Some(sign),
        ' ' | '-' => Some('_'),
        _ => None,
    };
    let text = text.to_lowercase();
    text.chars().filter_map(letter).take(LETTERS).collect()
}

impl PackBlock {
    /// `None` — у блока нет ключа или цвета либо его рассыпает генератор, а он этого пока не умеет.
    fn read(saved: &Variant) -> Option<Self> {
        let key = slug(saved.text("key", ""));
        let place = saved
            .get("gen")
            .map_or("", |spread| spread.text("where", ""));
        if key.is_empty() || SCATTERED.contains(&place) {
            return None;
        }
        let colors = saved.list("colors").iter();
        let mut colors = colors.filter_map(|color| Rgba::named(color.as_str()?));
        let base = colors.next()?;
        let shade = colors.next().unwrap_or(base.darkened(0.3));
        let shine = colors.next().unwrap_or(base.lightened(0.3));
        let name = saved.text("name", &key).trim();
        Some(Self {
            name: name.chars().take(LETTERS).collect(),
            solid: saved.flag("solid", true),
            hard: saved.float("hard", 1.).clamp(0.2, 6.),
            light: saved.float("light", 0.).clamp(0., 1.),
            bouncy: saved.flag("bouncy", false),
            slippery: saved.flag("slippery", false),
            style: Style {
                pattern: Pattern::named(saved.text("pattern", "")),
                colors: [base, shade, shine],
            },
            key,
        })
    }

    /// Раздел `blocks`. `None` — такого блока здесь не сделать.
    pub(crate) fn read_all(file: &Variant) -> Option<Vec<Self>> {
        let blocks = file.list("blocks").iter();
        let blocks = blocks.filter(|block| block.as_dictionary().is_some());
        blocks
            .take(Tile::CUSTOM_SLOTS.into())
            .map(Self::read)
            .collect()
    }
}

/// Как в файле мира зовут клетки и вещи: по имени из игры или `custom:<ключ>` — свой блок этого мира.
#[derive(Clone, Copy)]
pub(crate) struct Names<'a>(pub &'a [PackBlock]);

impl Names<'_> {
    /// Слот своего блока. `None` — имя не его или такого блока нет.
    fn slot(self, name: &str) -> Option<u8> {
        let key = name.trim().strip_prefix("custom:")?;
        let slot = self.0.iter().rposition(|block| block.key == key)?;
        u8::try_from(slot).ok()
    }

    pub fn tile(self, name: &str) -> Option<Tile> {
        let own = self.slot(name).map(|slot| Tile(Tile::CUSTOM_0.0 + slot));
        own.or_else(|| Tile::from_key(name))
    }

    pub fn item(self, name: &str) -> Option<Item> {
        let own = self
            .slot(name)
            .map(|slot| Item(Item::CUSTOM_0.0 + u16::from(slot)));
        own.or_else(|| Item::from_key(name))
    }
}
