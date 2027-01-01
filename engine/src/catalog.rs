//! Каталог игры: клетки, предметы, рецепты и числа баланса.
//! Таблицы выгружает из Godot tools/catalog_reference.gd, правила над ними
//! (scripts/autoload/db.gd) написаны здесь.

#[allow(clippy::approx_constant)]
#[rustfmt::skip]
pub mod balance;
mod guide;
#[rustfmt::skip]
mod ids;
#[rustfmt::skip]
mod notes;
mod pack;
#[allow(clippy::excessive_precision)]
#[rustfmt::skip]
mod tables;

pub use ids::Machine;
pub(crate) use pack::Names;
pub use pack::{PackBlock, Spot};

use crate::{art::Style, state::State, terrain::Biome};
use alloc::vec::Vec;

/// Клетка мира. Номер из IDs.T лежит в массиве мира и в сохранении.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq, State)]
pub struct Tile(pub u8);

/// Предмет. Номер из IDs.I лежит в рюкзаках, сундуках и сохранении.
#[derive(Clone, Copy, Debug, Default, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct Item(pub u16);

impl State for Item {
    fn write(&self, out: &mut Vec<u8>) {
        self.0.write(out);
    }

    /// Байты приходят и по сети, а в каталоге ищут прямо по номеру.
    fn read(input: &mut &[u8]) -> Option<Self> {
        let item = u16::read(input)?;
        (usize::from(item) < Self::COUNT).then_some(Self(item))
    }
}

/// Цвет с точностью Color из Godot.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Rgba {
    pub r: f32,
    pub g: f32,
    pub b: f32,
    pub a: f32,
}

impl Rgba {
    pub const fn hex(rgba: u32) -> Self {
        let [r, g, b, a] = rgba.to_be_bytes();
        Self {
            r: r as f32 / 255.,
            g: g as f32 / 255.,
            b: b as f32 / 255.,
            a: a as f32 / 255.,
        }
    }

    /// `#RRGGBB` или `#RRGGBBAA`: так цвет пишут в файле мира.
    pub(crate) fn named(text: &str) -> Option<Self> {
        let digits = text.strip_prefix('#')?;
        if !digits.bytes().all(|digit| digit.is_ascii_hexdigit()) {
            return None;
        }
        let color = u32::from_str_radix(digits, 16).ok()?;
        match digits.len() {
            6 => Some(Self::hex(color << 8 | 0xff)),
            8 => Some(Self::hex(color)),
            _ => None,
        }
    }
}

/// По какой поверхности герой идёт внутри клетки.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Slope {
    Full,
    /// Поднимается вправо ◢.
    Right,
    /// Поднимается влево ◣.
    Left,
    Half,
}

impl Slope {
    /// Высота поверхности над низом клетки в точке x от её левого края, в пикселях.
    pub fn height(self, x: f64) -> f64 {
        match self {
            Self::Full => 16.,
            Self::Right => x.clamp(0., 16.),
            Self::Left => (16. - x).clamp(0., 16.),
            Self::Half => 8.,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TileDef {
    /// Русское имя служит и ключом перевода.
    pub name: &'static str,
    pub solid: bool,
    /// Секунды копки голыми лапами.
    pub hard: f64,
    pub drop: Item,
    /// Сила свечения.
    pub light: f64,
    /// Роет ли клетку тень-копатель.
    pub dig: bool,
    pub bouncy: bool,
    pub slippery: bool,
    /// Прыгучая клетка со своими числами RUBBER_*.
    pub rubber: bool,
    pub slope: Slope,
    /// Цвет осколков.
    pub color: Rgba,
}

/// Что делает предмет в лапе по правой кнопке.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Place {
    None,
    Tile(Tile),
    Machine(Machine),
    /// Фон клетки. 1 — обшивка, 2 — дощатая стенка, 3 — дупло.
    Sheath(u8),
    /// Лепит из снега горку.
    Shaper,
    /// Вешается на канат.
    Gondola,
    Throw(Throw),
    Bucket(Bucket),
    /// Пустая склянка, её наполняют у воды.
    Flask,
    /// Превращает героя.
    Wave(Form),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Throw {
    Star,
    Ball,
    Flask,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Bucket {
    Empty,
    Water,
    Fish,
}

/// Кем герой становится от пера или зелья.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Form {
    Bird,
    Mouse,
    Salamander,
    Penguin,
    Mole,
    Snail,
    Ball,
    Squirrel,
    Lizard,
}

impl Form {
    /// Чем ею становятся: зельем, а птичкой — пером.
    pub fn potion(self) -> Item {
        match self {
            Self::Bird => Item::FEATHER,
            Self::Mouse => Item::MOUSE_POTION,
            Self::Salamander => Item::FIRE_POTION,
            Self::Penguin => Item::ICE_POTION,
            Self::Mole => Item::MOUNTAIN_POTION,
            Self::Snail => Item::MUSHROOM_POTION,
            Self::Ball => Item::CITY_POTION,
            Self::Squirrel => Item::FOREST_POTION,
            Self::Lizard => Item::SAND_POTION,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ItemDef {
    pub name: &'static str,
    pub color: Rgba,
    /// Какой рисунок иконки берёт художник.
    pub shape: &'static str,
    pub stack: u16,
    pub place: Place,
    /// Сколько здоровья даёт. Ноль — не едят.
    pub food: f64,
    /// Предмет снят, но встречается в старых сохранениях.
    pub legacy: bool,
}

/// Когда рецепт появляется в списке. Сама вещь в рюкзаке открывает его всегда,
/// кроме Ingredient.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Reveal {
    Always,
    /// Нашёлся любой из ингредиентов.
    Ingredient,
    /// Нашлась любая вещь из списка, и игра об этом говорит.
    Found(&'static [Item]),
    /// То же, но молча.
    Quiet(&'static [Item]),
    /// Нашёлся снег. В Снегу открыт сразу.
    Snow,
    /// Команда помогла хоть одному жителю Мурграда.
    Village,
    /// Заколдованному склянкой, из породы, которую игра выбрала для него.
    Cure,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Recipe {
    pub out: Item,
    pub amount: u16,
    inputs: [(Item, u16); Self::MAX_INPUTS],
    count: usize,
    pub reveal: Reveal,
}

impl Recipe {
    /// Больше не бывает и в файле мира (WorldPack._parse_recipes).
    pub const MAX_INPUTS: usize = 4;

    pub const fn new(out: Item, amount: u16, inputs: &[(Item, u16)], reveal: Reveal) -> Self {
        let mut own = [(Item::NONE, 0); Self::MAX_INPUTS];
        let mut i = 0;
        while i < inputs.len() {
            own[i] = inputs[i];
            i += 1;
        }
        Self {
            out,
            amount,
            inputs: own,
            count: inputs.len(),
            reveal,
        }
    }

    pub fn inputs(&self) -> &[(Item, u16)] {
        &self.inputs[..self.count]
    }
}

/// Пишем только рецепты из файла мира, а они открыты сразу. Обычные есть в каждом каталоге.
impl State for Recipe {
    fn write(&self, out: &mut Vec<u8>) {
        self.out.write(out);
        self.amount.write(out);
        self.inputs().to_vec().write(out);
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        let (out, amount) = (Item::read(input)?, u16::read(input)?);
        let inputs = Vec::<(Item, u16)>::read(input)?;
        let fits = inputs.len() <= Self::MAX_INPUTS;
        fits.then(|| Self::new(out, amount, &inputs, Reveal::Always))
    }
}

/// Раздел списка рецептов: для чего вещь, а не из чего она сделана.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Section {
    Base,
    Beams,
    Logic,
    Farm,
    Worm,
    Resort,
    /// То, чего лапками не делают. Бывает только в каталоге мастерской.
    Raw,
}

#[derive(Clone, Copy, Debug)]
pub struct SectionDef {
    pub name: &'static str,
    /// Что в разделе лежит.
    pub about: &'static str,
    /// Предмет на значке.
    pub icon: Item,
    items: &'static [Item],
}

impl Section {
    pub const ALL: [Self; 7] = [
        Self::Base,
        Self::Beams,
        Self::Logic,
        Self::Farm,
        Self::Worm,
        Self::Resort,
        Self::Raw,
    ];

    /// Раздел вещи. `None` — игра ей раздела не дала.
    pub fn of(item: Item) -> Option<Self> {
        let holds = |section: &Self| section.def().items.contains(&item);
        Self::ALL.into_iter().find(holds)
    }

    /// Рецепт этой вещи показывают ещё и здесь.
    pub fn also(self, item: Item) -> bool {
        tables::ALSO.contains(&(item, self))
    }

    pub fn def(self) -> &'static SectionDef {
        &tables::SECTIONS[self as usize]
    }
}

/// Заметки о предмете (`ItemNotes`). Пустая строка — сказать нечего.
#[derive(Clone, Copy, Debug)]
pub struct Note {
    /// Что это и зачем.
    pub about: &'static str,
    /// Где взять то, чего не делают лапками и не копают.
    pub source: &'static str,
    /// Где искать руду.
    vein: &'static str,
    /// Что откроет рецепт, если одного сырья мало.
    hint: &'static str,
    /// Как пользоваться, по шагам.
    pub steps: &'static [&'static str],
}

/// Множество предметов — находки героя, чертежи команды.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct ItemSet([u64; Item::COUNT.div_ceil(64)]);

impl ItemSet {
    pub fn contains(&self, item: Item) -> bool {
        let i = usize::from(item.0);
        self.0
            .get(i / 64)
            .is_some_and(|word| word >> (i % 64) & 1 == 1)
    }

    /// true — предмета в множестве ещё не было. Незнакомый номер не запоминается.
    pub fn insert(&mut self, item: Item) -> bool {
        let i = usize::from(item.0);
        let new = i < Item::COUNT && !self.contains(item);
        if new {
            self.0[i / 64] |= 1 << (i % 64);
        }
        new
    }

    /// По возрастанию номеров.
    pub fn iter(&self) -> impl Iterator<Item = Item> + '_ {
        let all = (0..Item::COUNT as u16).map(Item);
        all.filter(|&item| self.contains(item))
    }

    fn remove(&mut self, item: Item) {
        if self.contains(item) {
            self.0[usize::from(item.0) / 64] &= !(1 << (item.0 % 64));
        }
    }

    fn intersects(&self, other: &Self) -> bool {
        self.0.iter().zip(other.0).any(|(a, b)| a & b != 0)
    }
}

impl FromIterator<Item> for ItemSet {
    fn from_iter<I: IntoIterator<Item = Item>>(items: I) -> Self {
        let mut set = Self::default();
        for item in items {
            set.insert(item);
        }
        set
    }
}

/// Что знают герой и его команда. От этого зависит, какие рецепты открыты.
#[derive(Clone, Copy, Debug, Default, State)]
pub struct Known {
    /// Побывало в рюкзаке этого героя.
    pub seen: ItemSet,
    pub blueprints: ItemSet,
    pub helped_village: bool,
    /// Идёт глава кампании.
    pub in_mission: bool,
    /// Порода для «Расколдунчика», если герой заколдован.
    pub cure: Option<Item>,
}

/// Каталог одного мира. Край меняет имена и добычу, файл мира добавляет блоки и рецепты.
#[derive(Clone, Debug)]
pub struct Catalog {
    pub biome: Biome,
    tiles: [TileDef; Tile::COUNT],
    items: [ItemDef; Item::COUNT],
    recipes: Vec<Recipe>,
    /// Свои блоки мира сервера по слотам.
    blocks: Vec<PackBlock>,
    /// Ниндзя здесь нет, работники приходят сами: заметки говорят об этом ([`Catalog::said`]).
    pub has_guests: bool,
}

/// Каталог по краю собирается тот же, поэтому из него пишем только то, что назвал файл мира.
impl State for Catalog {
    fn write(&self, out: &mut Vec<u8>) {
        self.biome.write(out);
        self.blocks.write(out);
        self.recipes[tables::RECIPES.len()..].to_vec().write(out);
        self.has_guests.write(out);
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        let biome = Biome::read(input)?;
        let blocks = Vec::<PackBlock>::read(input)?;
        let recipes = Vec::<Recipe>::read(input)?;
        let mut catalog = Self::with_pack(biome, &blocks, &recipes);
        catalog.has_guests = bool::read(input)?;
        (catalog.blocks.len() == blocks.len()).then_some(catalog)
    }
}

impl Catalog {
    pub fn new(biome: Biome) -> Self {
        Self {
            biome,
            tiles: tables::TILES,
            items: tables::ITEMS,
            recipes: tables::RECIPES.to_vec(),
            blocks: Vec::new(),
            has_guests: false,
        }
    }

    pub fn with_pack(biome: Biome, blocks: &[PackBlock], recipes: &[Recipe]) -> Self {
        let mut catalog = Self::new(biome);
        for (block, slot) in blocks.iter().zip(0..Tile::CUSTOM_SLOTS) {
            let tile = Tile(Tile::CUSTOM_0.0 + slot);
            catalog.tiles[usize::from(tile.0)] = TileDef {
                solid: block.solid,
                hard: block.hard,
                light: block.light,
                bouncy: block.bouncy,
                slippery: block.slippery,
                color: block.style.colors[0],
                ..tables::TILES[usize::from(tile.0)]
            };
            let item = &mut catalog.items[usize::from(tile.def().drop.0)];
            item.color = block.style.colors[0];
            item.legacy = false;
            catalog.blocks.push(block.clone());
        }
        catalog.add_recipes(recipes);
        catalog
    }

    /// Рецепты хозяина мира: они идут за обычными.
    pub(crate) fn add_recipes(&mut self, recipes: &[Recipe]) {
        self.recipes.extend_from_slice(recipes);
    }

    /// Как рисовать свои блоки этого мира, по слотам.
    pub fn styles(&self) -> [Style; Tile::CUSTOM_SLOTS as usize] {
        core::array::from_fn(|slot| {
            let block = self.blocks.get(slot);
            block.map(|block| block.style).unwrap_or_default()
        })
    }

    /// Незнакомый номер ведёт себя как воздух.
    pub fn tile(&self, tile: Tile) -> &TileDef {
        self.tiles
            .get(usize::from(tile.0))
            .unwrap_or(&self.tiles[0])
    }

    pub fn item(&self, item: Item) -> &ItemDef {
        self.items
            .get(usize::from(item.0))
            .unwrap_or(&self.items[0])
    }

    /// Держат ли такое в ящике заказа: вещь настоящая, не снятая из игры и не прокатная. Свой блок мира сервера
    /// настоящий только в своём мире.
    pub(crate) fn can_order(&self, item: Item) -> bool {
        item != Item::NONE && !self.item(item).legacy && !item.is_rented()
    }

    /// Как вещи и блоки зовутся в файле этого мира.
    pub(crate) fn names(&self) -> Names<'_> {
        Names(&self.blocks)
    }

    fn pack_name(&self, slot: Option<usize>) -> Option<&str> {
        self.blocks.get(slot?).map(|block| &block.name[..])
    }

    pub fn tile_name(&self, tile: Tile) -> &str {
        let local = tables::BIOME_NAMES
            .iter()
            .find(|&&(t, biome, _)| t == tile && biome == self.biome);
        let slot = usize::from(tile.0).checked_sub(usize::from(Tile::CUSTOM_0.0));
        local
            .map(|&(.., name)| name)
            .or_else(|| self.pack_name(slot))
            .unwrap_or(self.tile(tile).name)
    }

    pub fn item_name(&self, item: Item) -> &str {
        let slot = usize::from(item.0).checked_sub(usize::from(Item::CUSTOM_0.0));
        self.pack_name(slot).unwrap_or(self.item(item).name)
    }

    fn snow_ground(&self, tile: Tile) -> bool {
        self.biome == Biome::Snow && matches!(tile, Tile::GRASS | Tile::MOSS)
    }

    /// Что выпадает из клетки. Земля Снега сверху даёт снег.
    pub fn drop(&self, tile: Tile) -> Item {
        if self.snow_ground(tile) {
            Item::SNOW
        } else {
            self.tile(tile).drop
        }
    }

    /// Едут ли по клетке санки и лыжи.
    pub fn snowy(&self, tile: Tile) -> bool {
        matches!(
            tile,
            Tile::SNOW | Tile::SNOW_RAMP_R | Tile::SNOW_RAMP_L | Tile::SNOW_HALF | Tile::ICE
        ) || self.snow_ground(tile)
    }

    /// Следующая форма снега под шейпером. None — это не снег.
    pub fn shape_next(&self, tile: Tile) -> Option<Tile> {
        match tile {
            Tile::SNOW => Some(Tile::SNOW_RAMP_R),
            Tile::SNOW_RAMP_R => Some(Tile::SNOW_RAMP_L),
            Tile::SNOW_RAMP_L => Some(Tile::SNOW_HALF),
            Tile::SNOW_HALF => Some(Tile::SNOW),
            _ => self.snow_ground(tile).then_some(Tile::SNOW_RAMP_R),
        }
    }

    /// Порядок постоянный: номер рецепта уходит в сеть.
    pub fn recipes(&self) -> &[Recipe] {
        &self.recipes
    }

    pub fn recipe_for(&self, item: Item) -> Option<&Recipe> {
        self.recipes.iter().find(|recipe| recipe.out == item)
    }

    /// По какому рецепту вещь делают (`ItemNotes.recipe_of`). «Расколдунчик» делают из разного:
    /// нужен тот рецепт, что открыт, а закрыты все — последний.
    pub fn recipe_of(&self, item: Item, known: &Known) -> Option<&Recipe> {
        let mut own = self.recipes.iter().filter(|recipe| recipe.out == item);
        let open = |recipe: &&Recipe| recipe.reveal != Reveal::Cure || self.unlocked(recipe, known);
        own.clone().find(open).or_else(|| own.next_back())
    }

    /// Виден ли рецепт герою (DB.recipe_unlocked).
    pub fn unlocked(&self, recipe: &Recipe, known: &Known) -> bool {
        let seen = |item| known.seen.contains(item);
        let needs = |item| recipe.inputs().iter().any(|&(input, _)| input == item);
        // Первый урожай грядки открывает пресс и без чертежа.
        if recipe.out == Item::PRESS && !known.in_mission && seen(Item::SPORE_FIBER) {
            return true;
        }
        if !known.has_blueprint(recipe.out) {
            return false;
        }
        match recipe.reveal {
            Reveal::Always => true,
            Reveal::Ingredient => recipe.inputs().iter().any(|&(item, _)| seen(item)),
            Reveal::Found(items) | Reveal::Quiet(items) => {
                seen(recipe.out) || items.iter().any(|&item| seen(item))
            }
            Reveal::Snow => self.biome == Biome::Snow || seen(Item::SNOW) || seen(recipe.out),
            Reveal::Village => known.helped_village || seen(recipe.out),
            Reveal::Cure => known.cure.is_some_and(needs),
        }
    }

    /// Номера рецептов, которые откроет находка item (DB.recipes_opened_by).
    /// Отвечает одинаково и до находки, и сразу после неё.
    pub fn opened_by(&self, item: Item, known: &Known) -> impl Iterator<Item = usize> + '_ {
        let known = *known;
        let mut before = known.seen;
        before.remove(item);
        self.recipes
            .iter()
            .enumerate()
            .filter(move |(_, recipe)| {
                let keys: ItemSet = match recipe.reveal {
                    Reveal::Found(items) => items.iter().copied().collect(),
                    Reveal::Ingredient => recipe.inputs().iter().map(|&(key, _)| key).collect(),
                    Reveal::Snow if self.biome != Biome::Snow => [Item::SNOW].into_iter().collect(),
                    _ => ItemSet::default(),
                };
                let owned = recipe.reveal != Reveal::Ingredient && before.contains(recipe.out);
                keys.contains(item)
                    && !owned
                    && known.has_blueprint(recipe.out)
                    && !keys.intersects(&before)
            })
            .map(|(i, _)| i)
    }
}

impl Known {
    /// Чертёж по имени, под которым он лежит в сохранении.
    pub fn blueprint(name: &str) -> Option<Item> {
        let row = tables::BLUEPRINTS.iter().find(|&&(key, _)| key == name);
        row.map(|&(_, item)| item)
    }

    /// Имя, под которым чертёж этой вещи лежит в сохранении.
    pub fn blueprint_name(item: Item) -> Option<&'static str> {
        let row = tables::BLUEPRINTS.iter().find(|&&(_, known)| known == item);
        row.map(|&(key, _)| key)
    }

    /// Есть ли чертёж. Вещам не из списка чертежей он не нужен.
    pub fn has_blueprint(&self, item: Item) -> bool {
        !balance::BLUEPRINT_ORDER.contains(&item) || self.blueprints.contains(item)
    }
}

impl Tile {
    /// Слотов под свои блоки мира сервера.
    pub const CUSTOM_SLOTS: u8 = Self::CUSTOM_7.0 - Self::CUSTOM_0.0 + 1;

    fn def(self) -> &'static TileDef {
        &tables::TILES[usize::from(self.0)]
    }

    /// Клетка по имени из файла мира. Своих блоков мира и того, что кладёт только генератор, среди них нет
    /// (`WorldPack.tile_id`).
    pub(crate) fn from_key(key: &str) -> Option<Self> {
        let key = key.trim().to_uppercase();
        let number = (0..).zip(&ids::TILES).find(|(_, name)| **name == key);
        let tile = number.map(|(number, _)| Self(number))?;
        let is_custom = (Self::CUSTOM_0.0..=Self::CUSTOM_7.0).contains(&tile.0);
        let is_own = matches!(
            tile,
            Self::BEDROCK | Self::RELAY_CORE | Self::AIRLOCK | Self::AIRLOCK_OPEN
        );
        (!is_custom && !is_own).then_some(tile)
    }

    /// То же имя.
    pub(crate) fn key(self) -> &'static str {
        ids::TILES[usize::from(self.0)]
    }

    /// `blocks` — свои блоки этого мира.
    pub(crate) fn is_solid(self, blocks: &[PackBlock]) -> bool {
        let slot = self.0.checked_sub(Self::CUSTOM_0.0);
        let own = slot.and_then(|slot| blocks.get(usize::from(slot)));
        own.map_or(self.def().solid, |block| block.solid)
    }

    pub fn is_liquid(self) -> bool {
        matches!(self, Self::WATER | Self::LAVA)
    }

    /// Дверь на луче, закрытая или открытая.
    pub fn is_beam_door(self) -> bool {
        matches!(self, Self::LIGHT_DOOR | Self::LIGHT_DOOR_OPEN)
    }
}

impl Item {
    /// Вещь по имени из файла мира. Снятых из игры и своих блоков мира среди них нет (`WorldPack.item_id`).
    pub fn from_key(key: &str) -> Option<Self> {
        let key = key.trim().to_uppercase();
        let number = (1..).zip(&ids::ITEMS[1..]).find(|(_, name)| **name == key);
        let item = number.map(|(number, _)| Self(number))?;
        (!item.is_legacy() && !item.is_own()).then_some(item)
    }

    /// Как вещь зовут в файлах: номер у неё в каждой сборке мог быть свой, а имя одно.
    pub fn key(self) -> &'static str {
        ids::ITEMS
            .get(usize::from(self.0))
            .unwrap_or(&ids::ITEMS[0])
    }

    /// Свой блок мира сервера.
    pub(crate) fn is_own(self) -> bool {
        (Self::CUSTOM_0.0..=Self::CUSTOM_7.0).contains(&self.0)
    }

    /// Железный и медный блоки: своего предмета в игре у них больше нет, но они выпадают из таких же клеток. Сосед чинит
    /// ими постройки (`WorldPack._keeper_stock`).
    pub(crate) fn dropped(key: &str) -> Option<Self> {
        let key = key.trim().to_uppercase();
        let number = (1..).zip(&ids::ITEMS[1..]).find(|(_, name)| **name == key);
        let item = number.map(|(number, _)| Self(number))?;
        let falls = tables::TILES.iter().any(|tile| tile.drop == item);
        falls.then_some(item)
    }

    /// Куда её ставят.
    pub(crate) fn place(self) -> Place {
        let def = tables::ITEMS.get(usize::from(self.0));
        def.map_or(Place::None, |def| def.place)
    }

    /// Снаряжение, на котором едут по снегу. Прокатное ведёт себя как своё.
    pub fn ski_gear(self) -> Option<Self> {
        balance::RENT_ITEM
            .iter()
            .find(|&&(own, rented)| self == own || self == rented)
            .map(|&(own, _)| own)
    }

    pub fn is_rented(self) -> bool {
        self.ski_gear().is_some_and(|own| own != self)
    }

    /// Снята из игры: осталась только в старых сохранениях. Свой блок мира сервера — вещь настоящая.
    pub fn is_legacy(self) -> bool {
        let def = tables::ITEMS.get(usize::from(self.0));
        !self.is_own() && def.is_some_and(|def| def.legacy)
    }

    /// Делают ли её лапками.
    pub fn is_made(self) -> bool {
        tables::RECIPES.iter().any(|recipe| recipe.out == self)
    }

    /// Ступень кирки, 0 — это не кирка.
    pub fn pick_tier(self) -> usize {
        balance::CLAW_PICKS
            .iter()
            .position(|&(pick, _)| pick == self)
            .map_or(0, |i| i + 1)
    }

    /// Чинят ли ею постройки.
    pub fn mends(self) -> bool {
        matches!(self, Self::STONE | Self::SCRAP)
    }

    /// Какую постройку им ставят.
    pub fn machine(self) -> Option<Machine> {
        match tables::ITEMS.get(usize::from(self.0))?.place {
            Place::Machine(kind) => Some(kind),
            _ => None,
        }
    }

    /// Склянка для розыгрыша с этим зельем.
    pub fn flask(self) -> Option<Self> {
        let row = tables::FLASKS.iter().find(|&&(potion, _)| potion == self);
        row.map(|&(_, flask)| flask)
    }

    /// Какое зелье в этой склянке.
    pub fn flask_potion(self) -> Option<Self> {
        let row = tables::FLASKS.iter().find(|&&(_, flask)| flask == self);
        row.map(|&(potion, _)| potion)
    }

    pub fn is_potion(self) -> bool {
        self.flask().is_some()
    }
}

/// Во сколько раз быстрее копает кирка ступени tier.
pub fn pick_speed(tier: usize) -> f64 {
    let pick = tier.checked_sub(1).and_then(|i| balance::CLAW_PICKS.get(i));
    pick.map_or(1., |&(_, speed)| speed)
}

impl Machine {
    pub fn key(self) -> &'static str {
        ids::MACHINES[self as usize].1
    }

    /// Сколько клеток она занимает вверх, считая ту, в которой стоит.
    pub fn height(self) -> i32 {
        match self {
            Self::Goal | Self::Pylon | Self::SkiRental => 3,
            Self::Scoreboard | Self::Statue | Self::Hoop => 4,
            _ => 1,
        }
    }

    /// None — такой постройки больше нет, она встречается только в старых сохранениях.
    pub fn from_key(key: &str) -> Option<Self> {
        let row = ids::MACHINES.iter().find(|&&(_, name)| name == key);
        row.map(|&(machine, _)| machine)
    }

    /// Предмет, из которого ставят постройку. У поста хранителя его нет.
    pub fn item(self) -> Option<Item> {
        let mut items = tables::ITEMS.iter().zip(0..);
        items
            .find(|(def, _)| def.place == Place::Machine(self))
            .map(|(_, id)| Item(id))
    }
}
