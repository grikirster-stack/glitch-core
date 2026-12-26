//! Кухня: печка и [котёл](cauldron). Правила — scripts/machines/oven.gd и cauldron.gd.

pub(super) mod cauldron;

use super::{Building, GameWorld, Reply, Work, STEP};
use crate::{
    body::center,
    catalog::{
        balance::{
            BREAD_COAL, BREAD_FLOUR, COOKIE_COAL, COOKIE_COCONUT, COOKIE_FLOUR, COOKIE_OUT,
            OVEN_BAKE_TIME, OVEN_SETS, PANCAKE_COAL, PANCAKE_EGGS, PANCAKE_FLOUR, PANCAKE_MILK,
            PANCAKE_OUT, PIE_CHERRIES, PIE_COAL, PIE_EGGS, PIE_FLOUR, WORK_CHEST_CELLS,
        },
        Item, Machine as Kind,
    },
    godot::{Dictionary, Variant},
    inventory::{Inventory, Stack},
    sound::Sound,
    terrain::Biome,
    worldgen::Cell,
};
use alloc::{vec, vec::Vec};

/// Больше одного припаса из файла не берём.
const STOCK_MAX: i64 = 99;

/// Что печёт печка. Порядок — номера из файла мира.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum Bake {
    #[default]
    Pie,
    ApplePie,
    Bread,
    Cookies,
    Pancakes,
}

/// Строка рецепта: любая из этих вещей, столько штук. Первую называет подсказка.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Part {
    pub any: &'static [Item],
    pub count: u32,
}

impl Bake {
    const ALL: [Self; 5] = [
        Self::Pie,
        Self::ApplePie,
        Self::Bread,
        Self::Cookies,
        Self::Pancakes,
    ];

    /// Незнакомый номер — вишнёвый пирог.
    fn read(saved: &Variant, key: &str) -> Self {
        let id = usize::try_from(saved.int(key, 0));
        let known = id.ok().and_then(|id| Self::ALL.get(id));
        known.copied().unwrap_or_default()
    }

    pub fn item(self) -> Item {
        match self {
            Self::Pie => Item::PIE,
            Self::ApplePie => Item::APPLE_PIE,
            Self::Bread => Item::BREAD,
            Self::Cookies => Item::COOKIE,
            Self::Pancakes => Item::PANCAKE,
        }
    }

    /// Сколько штук выходит из одной закладки.
    pub fn pieces(self) -> i32 {
        match self {
            Self::Cookies => COOKIE_OUT,
            Self::Pancakes => PANCAKE_OUT,
            _ => 1,
        }
    }

    /// Рецепт. Где не растут сакуры, в пирог идёт местный плод, а привозная вишня — следом.
    pub fn parts(self, biome: Biome) -> Vec<Part> {
        let fruit: &[Item] = match biome {
            Biome::Meadow | Biome::City => &[Item::CHERRY],
            Biome::Snow | Biome::Mountains | Biome::Forest => &[Item::SEED_SPRUCE, Item::CHERRY],
            Biome::Mushroom | Biome::Hell => &[Item::MUSHROOM, Item::CHERRY],
            Biome::Bones => &[Item::COCONUT, Item::CHERRY],
        };
        let flour = |count| (&[Item::FLOUR][..], count);
        let egg = |count| (&[Item::EGG][..], count);
        let coal = |count| (&[Item::COAL][..], count);
        let rows = match self {
            Self::Pie => vec![
                flour(PIE_FLOUR),
                egg(PIE_EGGS),
                (fruit, PIE_CHERRIES),
                coal(PIE_COAL),
            ],
            Self::ApplePie => vec![
                flour(PIE_FLOUR),
                egg(PIE_EGGS),
                (&[Item::APPLE], PIE_CHERRIES),
                coal(PIE_COAL),
            ],
            Self::Bread => vec![flour(BREAD_FLOUR), coal(BREAD_COAL)],
            Self::Cookies => vec![
                flour(COOKIE_FLOUR),
                (&[Item::COCONUT], COOKIE_COCONUT),
                coal(COOKIE_COAL),
            ],
            Self::Pancakes => vec![
                flour(PANCAKE_FLOUR),
                egg(PANCAKE_EGGS),
                (&[Item::MILK], PANCAKE_MILK),
                coal(PANCAKE_COAL),
            ],
        };
        let part = |(any, count): (_, i32)| Part {
            any,
            count: count as u32,
        };
        rows.into_iter().map(part).collect()
    }

    /// Что печь с этой вещью в лапе. `None` — она ничего не выбирает.
    pub fn chosen_by(item: Item, biome: Biome) -> Option<Self> {
        let itself = Self::ALL.into_iter().find(|bake| bake.item() == item);
        let fruit = || Self::Pie.parts(biome)[2].any.contains(&item);
        itself.or_else(|| match item {
            _ if fruit() => Some(Self::Pie),
            Item::APPLE => Some(Self::ApplePie),
            Item::COCONUT => Some(Self::Cookies),
            Item::FLOUR => Some(Self::Bread),
            Item::MILK => Some(Self::Pancakes),
            _ => None,
        })
    }
}

/// Печка. Припасы лежат в том порядке, в котором их положили.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Oven {
    pub stock: Vec<Stack>,
    /// Что она печёт и что сейчас в печи: сменили выпечку — начатое допекается прежним.
    pub bake: Bake,
    pub inside: Bake,
    /// Сколько секунд оно уже в печи. `None` — печь пуста.
    pub job: Option<f64>,
    /// Припасы, из которых печётся начатое.
    pub in_work: Vec<Stack>,
    made: i64,
}

/// Сколько вещей для этой строки рецепта лежит в припасах.
fn amount(stock: &[Stack], part: &Part) -> u32 {
    let fits = stock.iter().filter(|stack| part.any.contains(&stack.item));
    fits.map(|stack| stack.count).sum()
}

/// На сколько закладок хватит припасов.
fn sets(stock: &[Stack], parts: &[Part]) -> u32 {
    let sets = parts.iter().map(|part| amount(stock, part) / part.count);
    sets.fold(OVEN_SETS as u32, u32::min)
}

/// Доложить припас к такому же, а новый — в конец.
fn put(stock: &mut Vec<Stack>, parcel: Stack) {
    match stock.iter_mut().find(|stack| stack.item == parcel.item) {
        Some(stack) => stack.count += parcel.count,
        None => stock.push(parcel),
    }
}

/// Что взять из рюкзака, чтобы припасов стало на столько закладок. `Err` — чего не хватает.
fn plan(
    bag: &Inventory,
    stock: &[Stack],
    parts: &[Part],
    sets: u32,
) -> Result<Vec<Stack>, Vec<Stack>> {
    let (mut take, mut lack) = (Vec::new(), Vec::new());
    for part in parts {
        let mut left = (sets * part.count).saturating_sub(amount(stock, part));
        for &item in part.any {
            let count = left.min(bag.count_of(item));
            if count > 0 {
                take.push(Stack::new(item, count));
                left -= count;
            }
        }
        if left > 0 {
            lack.push(Stack::new(part.any[0], left));
        }
    }
    if lack.is_empty() {
        Ok(take)
    } else {
        Err(lack)
    }
}

/// Припасы из файла. Чужих вещей печка не берёт.
fn read_stock(saved: &Variant, key: &str) -> Vec<Stack> {
    let known = |item: Item| {
        let parts = |bake: Bake| {
            Biome::ALL
                .into_iter()
                .flat_map(move |land| bake.parts(land))
        };
        let mut parts = Bake::ALL.into_iter().flat_map(parts);
        parts.any(|part| part.any.contains(&item))
    };
    let saved = saved.get(key).and_then(Variant::as_dictionary);
    let rows = saved.into_iter().flat_map(|saved| &saved.0);
    let stacks = rows.filter_map(|(id, count)| {
        let item = Item(u16::try_from(id.as_int()?).ok()?);
        let count = count.as_int()?.clamp(0, STOCK_MAX) as u32;
        Some(Stack::new(item, count)).filter(|stack| !stack.is_empty() && known(item))
    });
    stacks.collect()
}

fn save_stock(stock: &[Stack]) -> Option<Variant> {
    let row = |stack: &Stack| (stack.item.0.into(), stack.count.into());
    let rows: Vec<_> = stock.iter().map(row).collect();
    (!rows.is_empty()).then_some(Variant::Dictionary(Dictionary(rows)))
}

impl Oven {
    pub(super) fn read(saved: &Variant) -> Self {
        let bake = Bake::read(saved, "bake");
        let mut oven = Self {
            stock: read_stock(saved, "stock"),
            bake,
            inside: bake,
            job: None,
            in_work: read_stock(saved, "in_work"),
            made: saved.int("made", 0).max(0),
        };
        if saved.flag("baking", false) && !oven.in_work.is_empty() {
            oven.inside = Bake::read(saved, "in_oven");
            oven.job = Some(saved.float("job", 0.0).clamp(0.0, OVEN_BAKE_TIME));
        } else {
            oven.in_work.clear();
        }
        oven
    }

    pub(super) fn save(&self, file: &mut Variant) {
        let number = |bake: Bake| Some(bake as i64).filter(|&bake| bake != 0);
        let inside = self.job.and_then(|_| number(self.inside));
        file.set_or_drop("stock", save_stock(&self.stock));
        file.set_or_drop("bake", number(self.bake));
        file.set_or_drop("baking", self.job.map(|_| true));
        file.set_or_drop("job", self.job);
        file.set_or_drop("in_work", save_stock(&self.in_work));
        file.set_or_drop("in_oven", inside);
        file.set_or_drop("made", Some(self.made).filter(|&made| made > 0));
    }

    /// На сколько закладок в печке припасов, не считая того, что печётся.
    pub fn sets(&self, biome: Biome) -> u32 {
        sets(&self.stock, &self.bake.parts(biome))
    }

    /// Сколько ещё таких вещей она возьмёт.
    pub(super) fn room(&self, item: Item, biome: Biome) -> u32 {
        let parts = self.bake.parts(biome);
        let part = parts.iter().find(|part| part.any.contains(&item));
        part.map_or(0, |part| {
            (OVEN_SETS as u32 * part.count).saturating_sub(amount(&self.stock, part))
        })
    }

    /// Что высыплется, если печку снять: припасы и то, что было в печи.
    pub(super) fn contents(&self) -> impl Iterator<Item = Stack> + '_ {
        self.stock.iter().chain(&self.in_work).copied()
    }

    /// Доля готовности. У пустой печи — ноль, а начатое помнит её само.
    pub(super) fn progress(&self) -> Option<f64> {
        self.job.is_none().then_some(0.0)
    }

    /// Отправить закладку в печь, если она пуста и припасов хватает.
    fn start(&mut self, biome: Biome) -> bool {
        let parts = self.bake.parts(biome);
        if self.job.is_some() || sets(&self.stock, &parts) == 0 {
            return false;
        }
        self.in_work.clear();
        for part in parts {
            let mut left = part.count;
            for item in part.any {
                let stack = self.stock.iter_mut().find(|stack| stack.item == *item);
                let taken = stack.map_or(Stack::EMPTY, |stack| stack.take(left));
                if !taken.is_empty() {
                    left -= taken.count;
                    put(&mut self.in_work, taken);
                }
            }
        }
        self.stock.retain(|stack| !stack.is_empty());
        self.inside = self.bake;
        self.job = Some(0.0);
        true
    }
}

impl GameWorld {
    /// Что собрались печь с вещью в лапе и чего на это не хватает в рюкзаке.
    pub fn oven_lacks(&self, oven: &Oven) -> (Bake, Vec<Stack>) {
        let biome = self.land.biome;
        let held = self.bag.selected_stack().item;
        let bake = Bake::chosen_by(held, biome).unwrap_or(oven.bake);
        let parts = bake.parts(biome);
        let next = sets(&oven.stock, &parts) + 1;
        let lack = plan(&self.bag, &oven.stock, &parts, next).err();
        (bake, lack.unwrap_or_default())
    }

    /// Клавиша E у печки: заложить из рюкзака припасы ещё на одну закладку. Вещь в лапе выбирает
    /// выпечку, и припасы прежней, которые новой не нужны, возвращаются в рюкзак.
    pub(super) fn stock_oven(&mut self, i: usize) -> Reply {
        let Building { cell, broken, .. } = self.buildings[i];
        let biome = self.land.biome;
        let held = self.bag.selected_stack().item;
        let Work::Oven(oven) = &mut self.buildings[i].work else {
            return Reply::Foreign(cell);
        };
        if broken {
            return Reply::Status(cell);
        }
        let bake = Bake::chosen_by(held, biome).unwrap_or(oven.bake);
        let parts = bake.parts(biome);
        let same = bake == oven.bake;
        let suits = |stack: &Stack| same || parts.iter().any(|part| part.any.contains(&stack.item));
        let (keep, back): (Vec<_>, Vec<_>) = oven.stock.iter().copied().partition(suits);
        let ready = sets(&keep, &parts);
        let full = ready >= OVEN_SETS as u32;
        if full && same {
            return Reply::Full(cell);
        }
        let taken = if full {
            Vec::new()
        } else {
            match plan(&self.bag, &keep, &parts, ready + 1) {
                Ok(taken) => taken,
                Err(_) => return Reply::Lacking(cell),
            }
        };
        (oven.bake, oven.stock) = (bake, keep);
        for &stack in &back {
            let left = self.bag.add(&self.catalog, stack);
            self.spill(left, center((cell.x, cell.y)).offset(0.0, -4.0), false);
        }
        for &stack in &taken {
            self.bag.remove(stack.item, stack.count);
        }
        if !taken.is_empty() {
            self.hear_at(cell, Sound::Place, -10.0, 0.9);
        }
        if let Work::Oven(oven) = &mut self.buildings[i].work {
            taken
                .into_iter()
                .for_each(|stack| put(&mut oven.stock, stack));
            if oven.start(biome) {
                self.hear_oven(cell);
            }
        }
        Reply::Stocked(cell, !back.is_empty())
    }

    /// Положить припас из лапы издалека.
    pub(super) fn load_oven(&mut self, i: usize) -> Option<Reply> {
        let held = self.bag.selected_stack();
        let building = &mut self.buildings[i];
        let Work::Oven(oven) = &mut building.work else {
            return None;
        };
        let count = held.count.min(oven.room(held.item, self.land.biome));
        if count == 0 {
            return None;
        }
        put(&mut oven.stock, Stack::new(held.item, count));
        let cell = building.cell;
        self.spend(count);
        Some(Reply::Loaded(cell))
    }

    fn hear_oven(&mut self, cell: Cell) {
        self.hear_at(cell, Sound::Craft, -12.0, 0.8);
    }

    pub(super) fn run_oven(&mut self, i: usize, oven: &mut Oven) {
        let Building { cell, broken, .. } = self.buildings[i];
        if broken {
            return;
        }
        if oven.start(self.land.biome) {
            self.hear_oven(cell);
        }
        let Some(job) = &mut oven.job else {
            return;
        };
        *job += STEP;
        self.buildings[i].progress = (*job / OVEN_BAKE_TIME).clamp(0.0, 1.0);
        if *job < OVEN_BAKE_TIME {
            return;
        }
        oven.job = None;
        oven.in_work.clear();
        oven.made += 1;
        self.buildings[i].progress = 0.0;
        let baked = Stack::new(oven.inside.item(), oven.inside.pieces() as u32);
        let left = self.stow_near(cell, baked);
        self.spill(left, center((cell.x, cell.y)).offset(0.0, -6.0), false);
        self.hear_at(cell, Sound::GondolaBell, -10.0, 1.3);
    }

    /// Разложить вещи по сундукам рядом, начиная с ближних. Сундук с замочком и ящик червя
    /// хозяйство не трогает. Возвращает то, чему не хватило места.
    fn stow_near(&mut self, at: Cell, mut parcel: Stack) -> Stack {
        let away = |cell: Cell| (cell.x - at.x, cell.y - at.y);
        let near = |building: &Building| {
            let (dx, dy) = away(building.cell);
            let open = building.chest.as_ref().is_some_and(|chest| !chest.locked);
            let close = dx.abs().max(dy.abs()) <= WORK_CHEST_CELLS;
            open && close && building.kind != Kind::RequestBox
        };
        let chests = self.buildings.iter().enumerate();
        let mut chests: Vec<_> = chests
            .filter(|(_, building)| near(building))
            .map(|(n, building)| {
                let (dx, dy) = away(building.cell);
                (dx * dx + dy * dy, dx, dy, n)
            })
            .collect();
        chests.sort_unstable();
        for (.., n) in chests {
            parcel = self.buildings[n].stow(&self.catalog, parcel);
            if parcel.is_empty() {
                break;
            }
        }
        parcel
    }
}
