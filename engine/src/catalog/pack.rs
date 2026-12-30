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
/// Как часто генератор рассыпает свой блок, если автор не сказал, и чаще не бывает.
const CHANCE: (f64, f64) = (0.02, 0.3);

/// Где генератор рассыпает свой блок (`WorldPack.WHERE_OK`).
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Spot {
    /// На траве, как кочки.
    Surface,
    /// Пятнами вместо самой травы.
    Ground,
    /// Жилами на средней глубине и у самой лавы.
    Cave,
    Deep,
}

impl Spot {
    fn named(name: &str) -> Option<Self> {
        Some(match name {
            "surface" => Self::Surface,
            "ground" => Self::Ground,
            "cave" => Self::Cave,
            "deep" => Self::Deep,
            _ => return None,
        })
    }
}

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
    /// Где его рассыпает генератор и как часто. `None` — нигде, его только ставят.
    pub spread: Option<(Spot, f64)>,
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
    /// Как блок зовут в файле. Пусто — ключа нет, или в нём ни одной латинской буквы.
    pub(crate) fn key_of(saved: &Variant) -> String {
        slug(saved.text("key", ""))
    }

    /// `None` — у блока нет ключа или цвета.
    pub(crate) fn read(saved: &Variant) -> Option<Self> {
        let key = Self::key_of(saved);
        if key.is_empty() {
            return None;
        }
        let spread = saved.get("gen").and_then(|spread| {
            let (usual, most) = CHANCE;
            let chance = spread.float("chance", usual).clamp(0., most);
            Some((Spot::named(spread.text("where", ""))?, chance))
        });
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
            spread,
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

    /// Как эту клетку зовут в файле мира (`KeeperHead.tile_key`).
    pub fn key(self, tile: Tile) -> String {
        let slot = tile.0.checked_sub(Tile::CUSTOM_0.0);
        match slot.and_then(|slot| self.0.get(usize::from(slot))) {
            Some(block) => alloc::format!("custom:{}", block.key),
            None => tile.key().into(),
        }
    }

    pub fn item(self, name: &str) -> Option<Item> {
        let own = self
            .slot(name)
            .map(|slot| Item(Item::CUSTOM_0.0 + u16::from(slot)));
        own.or_else(|| Item::from_key(name))
    }
}
