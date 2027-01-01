//! Дворы Снежка и Ириски (scripts/world/fair_yards.gd). Постройки, вода, запасы и растения живут в обычных списках
//! мира, а здесь — где дворы стоят и чьё там всё. Координата двора — клетка копилки.

use super::GameWorld;
use crate::{
    body::cell_of,
    canvas::Rect,
    catalog::{Item, Machine as Kind, Rgba},
    cells::WATER_FULL,
    fair::{Id, ANGLER, MERCHANT},
    godot::Variant,
    inventory::Stack,
    state::State,
    terrain::{
        tile::{AIR, GRASS, PLANKS},
        HEIGHT, WIDTH,
    },
    world::{
        building::{self, Building, YARDS},
        plant::{self, Plant},
    },
    worldgen::{Area, Cell, PlantKind},
};
use alloc::vec::Vec;

const W: i32 = WIDTH as i32;
const H: i32 = HEIGHT as i32;
/// Настил тянется на столько клеток от копилки, а место вокруг него — ещё дальше.
const DECK: i32 = 12;
const MARGIN: i32 = 22;
/// Ближе стольких клеток к лагерю двор не встаёт.
const FAR: i32 = 54;
/// Ступенек с каждого края настила.
const LEDGES: i32 = 4;

/// Что где стоит, считая от копилки: вбок и вниз.
pub(super) type Spot = (i32, i32);
const ROD: Spot = (3, 0);
pub(super) const POND: Spot = (4, 1);
const SHOP: Spot = (-1, 0);
pub(super) const STORE: Spot = (-3, 0);
const PAD: Spot = (-6, 0);
const BASKET: Spot = (2, 0);
const ORCHARD: [i32; 3] = [4, 7, 10];
/// Чаша пруда: стенки в этих столбцах и ряд дна. У выросшего пруда дно на ряд ниже.
pub(super) const BOWL: [i32; 2] = [3, 12];
pub(super) const FLOOR: i32 = 4;

/// Сосед по ярмарке.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Bot {
    /// Снежок. У него пруд и рыбак.
    Angler,
    /// Ириска. У неё лавка, сад и почта.
    Merchant,
}

impl Bot {
    pub const ALL: [Self; 2] = [Self::Angler, Self::Merchant];

    pub fn id(self) -> Id {
        match self {
            Self::Angler => ANGLER,
            Self::Merchant => MERCHANT,
        }
    }

    pub fn of(id: Id) -> Option<Self> {
        Self::ALL.into_iter().find(|bot| bot.id() == id)
    }

    /// Под этим номером он числится хозяином построек.
    pub(in crate::world) fn owner(self) -> i64 {
        YARDS[self as usize]
    }

    pub(in crate::world) fn of_owner(uid: i64) -> Option<Self> {
        Self::ALL.into_iter().find(|bot| bot.owner() == uid)
    }

    /// Доска его вывески, считая от середины копилки: у Снежка она слева, у Ириски справа (`draw_sign`).
    pub fn sign(self) -> Rect {
        Rect::new(self.side() - 43.0, -83.0, 86.0, 26.0)
    }

    /// Где середина вывески, если считать от копилки.
    pub fn side(self) -> f32 {
        match self {
            Self::Angler => -36.0,
            Self::Merchant => 36.0,
        }
    }

    /// Цвет вывески.
    pub fn tint(self) -> Rgba {
        match self {
            Self::Angler => Rgba::opaque(0x6CD6DD),
            Self::Merchant => Rgba::opaque(0xFFB967),
        }
    }

    /// Цвет шарфа его лазутчика.
    pub fn scarf(self) -> Rgba {
        match self {
            Self::Angler => Rgba::opaque(0x7FD0F0),
            Self::Merchant => Rgba::opaque(0xF0A23C),
        }
    }
}

/// Клетки дворов: сами настилы с тем, что над ними и под ними, и ступеньки, пока они целы.
#[derive(Default)]
pub(in crate::world) struct Yards {
    lots: Option<[Cell; 2]>,
    steps: Vec<(Bot, Cell)>,
}

impl Yards {
    pub fn owner(&self, cell: Cell) -> Option<Bot> {
        let lots = self.lots?;
        let holds = |bot: &Bot| {
            let lot = lots[*bot as usize];
            let (dx, dy) = (cell.x - lot.x, cell.y - lot.y);
            let under_bowl = (BOWL[0]..=BOWL[1]).contains(&dx) && dy == FLOOR + 1;
            dx.abs() <= DECK && (-5..=4).contains(&dy)
                || *bot == Bot::Angler && under_bowl
                || self.steps.contains(&(*bot, cell))
        };
        Bot::ALL.into_iter().find(holds)
    }
}

pub(super) fn beside(Cell { x, y }: Cell, (right, down): Spot) -> Cell {
    Cell {
        x: x + right,
        y: y + down,
    }
}

/// Ступеньки с этого края настила, сверху вниз.
fn ledges(at: Cell, side: i32) -> impl Iterator<Item = Cell> {
    (0..LEDGES).map(move |i| beside(at, (side * (DECK + 2 + i * 2), 3 + i * 2)))
}

impl GameWorld {
    // ------------------------------------------------------------------ ГДЕ ДВОРЫ

    /// Копилка соседа — под его вывеской. `None` — двора ещё нет.
    pub fn yard_cell(&self, bot: Bot) -> Option<Cell> {
        self.fair.lots.map(|lots| lots[bot as usize])
    }

    /// Чья вывеска висит над копилкой в этой клетке (`has_sign`).
    pub fn sign_at(&self, cell: Cell) -> Option<Bot> {
        let hangs = |bot: &Bot| self.yard_cell(*bot) == Some(cell);
        Bot::ALL.into_iter().find(hangs)
    }

    /// Чей это двор. Его клетки взрывы и лапы не трогают (`site_at`).
    pub fn yard_at(&self, cell: Cell) -> Option<Bot> {
        let near = |lot: &Cell| {
            // Клетка бывает и из чужой команды по сети, какой угодно.
            let dy = cell.y.saturating_sub(lot.y);
            cell.x.abs_diff(lot.x) <= (DECK + 2 * LEDGES) as u32
                && (-5..=2 * LEDGES + 1).contains(&dy)
        };
        let is_near = self.fair.lots?.iter().any(near);
        is_near.then(|| self.yards().owner(cell)).flatten()
    }

    /// Чем сейчас заняты дворы. Одной клетке хватает [`GameWorld::yard_at`], а когда их много, дворы собирают раз.
    pub(in crate::world) fn yards(&self) -> Yards {
        let Some(lots) = self.fair.lots else {
            return Yards::default();
        };
        let step = beside(lots[Bot::Angler as usize], super::grow::STEP);
        let sides = Bot::ALL.into_iter().flat_map(|bot| [(bot, -1), (bot, 1)]);
        let ledges = sides.flat_map(|(bot, side)| {
            let ledges = ledges(lots[bot as usize], side);
            ledges.map(move |ledge| (bot, ledge))
        });
        let steps = [(Bot::Angler, step)].into_iter().chain(ledges);
        Yards {
            lots: Some(lots),
            steps: steps
                .filter(|(_, Cell { x, y })| self.cells.tile(*x, *y) == PLANKS)
                .collect(),
        }
    }

    /// Заходит ли эта рамка на настил с постройками.
    pub(in crate::world) fn lots_touch(&self, area: &Area) -> bool {
        let lots = self.fair.lots.iter().flatten();
        let mut decks = lots.map(|lot| Area {
            x: lot.x - DECK,
            y: lot.y - 5,
            w: 2 * DECK + 1,
            h: 10,
        });
        decks.any(|deck| deck.intersects(area))
    }

    /// Не копается: фундамент деревни или двор соседа (`World.is_protected`). В главе кампании — ещё и пол шахты.
    pub(in crate::world) fn is_protected(&self, x: i32, y: i32) -> bool {
        let mission = self.mission.as_ref();
        self.yard_at(Cell { x, y }).is_some()
            || self.land.is_protected(x, y)
            || mission.is_some_and(|mission| mission.is_rock(x, y))
    }

    /// Чей это сад. С деревьев соседа плоды не собирают и сами деревья не рубят (`orchard_at`).
    pub(in crate::world) fn orchard_of(&self, plant: &Plant) -> Option<Bot> {
        let lots = self.fair.lots?;
        let (x, y) = plant.stands();
        let grows = |bot: &Bot| {
            let lot = lots[*bot as usize];
            let dx = x - lot.x;
            y == lot.y + 1
                && match bot {
                    Bot::Angler => super::grow::TREES.contains(&dx),
                    Bot::Merchant => {
                        ORCHARD.contains(&dx) || super::grow::GARDEN.iter().any(|&(at, _)| at == dx)
                    }
                }
        };
        Bot::ALL.into_iter().find(grows)
    }

    // ------------------------------------------------------------------ ИЗ ФАЙЛА

    /// Адреса дворов. Копилок на месте нет — дворов тоже (`restore`).
    pub(super) fn read_lots(&self, saved: Option<&Variant>) -> Option<[Cell; 2]> {
        let saved = saved.and_then(Variant::as_dictionary)?;
        let cell = |bot: Bot| {
            let id = Variant::Int(bot.id().into());
            let (_, cell) = saved.0.iter().find(|(key, _)| *key == id)?;
            let cell = crate::world::cell(cell)?;
            let is_inside = (MARGIN..W - MARGIN).contains(&cell.x) && (8..H - 12).contains(&cell.y);
            let bank = self.pail(self.building_at(cell)?)?;
            Some(cell).filter(|_| is_inside && bank.owner == Some(bot.owner()))
        };
        let lots = [cell(Bot::Angler)?, cell(Bot::Merchant)?];
        let is_apart = (lots[0].x - lots[1].x).abs() >= MARGIN * 2;
        (saved.0.len() == 2 && is_apart).then_some(lots)
    }

    pub(in crate::world) fn save_lots(&self) -> Option<Variant> {
        let lots = self.fair.lots?;
        let lots = Bot::ALL.map(|bot| (i64::from(bot.id()).into(), lots[bot as usize].into()));
        Some(Variant::Dictionary(crate::godot::Dictionary(lots.into())))
    }

    // ------------------------------------------------------------------ НОВЫЕ ДВОРЫ

    /// Место двора с этой стороны от лагеря, а нет его там — с другой. Ни поверхность, ни деревья, ни постройки
    /// ради него не трогают: на склоне ищут дальше (`_find`).
    fn find_lot(&self, side: i32, other: Option<Cell>) -> Option<Cell> {
        for side in [side, -side] {
            for distance in (FAR..W).step_by(3) {
                let x = self.land.camp.x + side * distance;
                if !(MARGIN..W - MARGIN).contains(&x) {
                    break;
                }
                if other.is_some_and(|other| (x - other.x).abs() < MARGIN * 2) {
                    continue;
                }
                let around = (x - MARGIN..=x + MARGIN).map(|x| self.land.surface[x as usize]);
                let ground: i32 = around.min()?.into();
                let spots = [8, 11, 14].map(|lift| Cell {
                    x,
                    y: ground - lift,
                });
                let spot = spots
                    .into_iter()
                    .find(|&at| at.y >= 8 && self.has_lot_room(at));
                if spot.is_some() {
                    return spot;
                }
            }
        }
        None
    }

    /// Свободно ли место и поднимется ли котик по ступенькам хотя бы с одного края (`_clear`).
    fn has_lot_room(&self, at: Cell) -> bool {
        let area = Area {
            x: at.x - MARGIN,
            y: at.y - 7,
            w: 2 * MARGIN + 1,
            h: 13,
        };
        let holds = |hero: &crate::hero::Hero| {
            let (x, y) = cell_of(hero.position);
            area.contains(x, y)
        };
        let wide = Area {
            x: area.x - 2,
            y: area.y - 2,
            w: area.w + 4,
            h: area.h + 4,
        };
        let grows = |plant: &Plant| {
            let (x, y) = plant.stands();
            plant.alive && wide.contains(x, y)
        };
        let is_built = |building: &Building| area.contains(building.cell.x, building.cell.y);
        let is_open = |x: i32, y: i32| self.cells.tile(x, y) == AIR && !self.is_protected(x, y);
        let mut rows = area.y..area.y + area.h;
        if self.cats().any(holds)
            || self.plants.iter().any(grows)
            || self.buildings.iter().any(is_built)
            || !rows.all(|y| (area.x..area.x + area.w).all(|x| is_open(x, y)))
        {
            return false;
        }
        for side in [-1, 1] {
            let mut is_reachable = false;
            for ledge in ledges(at, side) {
                if self.building_at(ledge).is_some() {
                    return false;
                }
                if self.cells.tile(ledge.x, ledge.y) != AIR {
                    break;
                }
                let rise = i32::from(self.land.surface[ledge.x as usize]) - ledge.y;
                is_reachable |= (1..=3).contains(&rise);
            }
            if is_reachable {
                return true;
            }
        }
        false
    }

    /// Дворы Снежка и Ириски, если их ещё нет. `false` — в этом мире для них нет места (`establish`).
    pub(super) fn found_fair(&mut self) -> bool {
        if self.fair.lots.is_some() {
            return true;
        }
        let lake = self.find_lot(-1, None);
        let Some((lake, market)) =
            lake.and_then(|lake| Some((lake, self.find_lot(1, Some(lake))?)))
        else {
            return false;
        };
        self.fair.lots = Some([lake, market]);
        self.lay_deck(lake);
        self.lay_deck(market);
        self.dig_pond(lake);
        self.grow_neighbor(Bot::Angler, super::grow::TREES[0], PlantKind::Apple);
        self.found_bank(Bot::Angler, 8);
        if let Some(rod) = self.put_up(Bot::Angler, Kind::Rod, ROD, Vec::new()) {
            self.staff(rod, 0);
        }
        self.found_bank(Bot::Merchant, 12);
        for dx in ORCHARD {
            self.grow_neighbor(Bot::Merchant, dx, PlantKind::Apple);
        }
        let store = self.put_up(Bot::Merchant, Kind::Chest, STORE, Vec::new());
        self.put_up(Bot::Merchant, Kind::Mail, PAD, Vec::new());
        if let Some(store) = store {
            let fruit = self.fruits().local(Item::APPLE);
            self.stow_goods(store, fruit, 30);
            self.stow_goods(store, Item::COAL, 4);
            // Первую посылку Ириска отправила накануне: иначе первые смены выходили бы у неё пустыми.
            self.send_first_rocket(Bot::Merchant.owner(), store);
        }
        if let Some(stall) = self.put_up(Bot::Merchant, Kind::Stall, SHOP, Vec::new()) {
            self.staff(stall, 1);
        }
        if let Some(basket) = self.put_up(Bot::Merchant, Kind::Basket, BASKET, Vec::new()) {
            self.staff(basket, 2);
        }
        true
    }

    fn found_bank(&mut self, bot: Bot, fish: i32) {
        self.put_up(bot, Kind::Pail, (0, 0), Vec::from([("fish", fish.into())]));
    }

    /// Настил и ступеньки к нему, пока под ними воздух (`_deck`).
    fn lay_deck(&mut self, at: Cell) {
        for dx in -DECK..=DECK {
            self.set_tile(at.x + dx, at.y + 1, PLANKS);
        }
        for side in [-1, 1] {
            for Cell { x, y } in ledges(at, side) {
                let is_built = self.building_at(Cell { x, y }).is_some();
                let ground: i32 = self.land.surface[x as usize].into();
                if self.cells.tile(x, y) != AIR || is_built || y >= ground {
                    break;
                }
                self.set_tile(x, y, PLANKS);
            }
        }
    }

    /// Чаша восемь на три даёт те же двенадцать мест, что пруд игрока.
    fn dig_pond(&mut self, lake: Cell) {
        for dx in BOWL[0]..=BOWL[1] {
            for dy in 1..=FLOOR {
                let Cell { x, y } = beside(lake, (dx, dy));
                if BOWL.contains(&dx) || dy == FLOOR {
                    self.set_tile(x, y, PLANKS);
                } else {
                    if dy == 1 {
                        self.set_tile(x, y, AIR);
                    }
                    self.cells.set_water(x, y, WATER_FULL);
                }
            }
        }
        self.notice();
        if let Some(water) = self.water_body(beside(lake, POND)) {
            let water = &mut self.waters.list[water];
            water.release(8);
            water.owner.get_or_insert(Bot::Angler.owner());
        }
    }

    /// Постройка соседа: разобрать и сломать её нельзя (`_machine`).
    pub(super) fn put_up(
        &mut self,
        bot: Bot,
        kind: Kind,
        spot: Spot,
        mut own: Vec<(&str, Variant)>,
    ) -> Option<usize> {
        let cell = beside(self.yard_cell(bot)?, spot);
        if self.building_at(cell).is_some() || self.cells.tile(cell.x, cell.y) != AIR {
            return None;
        }
        own.push(("permanent", true.into()));
        own.push(("by", bot.owner().into()));
        let has_owner = matches!(
            kind,
            Kind::Basket
                | Kind::Chest
                | Kind::Mail
                | Kind::OrderBox
                | Kind::Pail
                | Kind::Rod
                | Kind::Stall
        );
        if has_owner {
            own.push(("owner_uid", bot.owner().into()));
        }
        if has_owner && !matches!(kind, Kind::Chest | Kind::OrderBox) {
            own.push(("owner_nick", bot.name().into()));
        }
        let record = building::record(kind, cell, own);
        let building = Building::read(record, &self.catalog, |cell| self.is_open(cell))?;
        self.install(building);
        Some(self.buildings.len() - 1)
    }

    /// Взрослое дерево или куст с плодами на настиле (`_plant`).
    pub(super) fn grow_neighbor(&mut self, bot: Bot, dx: i32, kind: PlantKind) {
        let Some(lot) = self.yard_cell(bot) else {
            return;
        };
        let ground = beside(lot, (dx, 1));
        self.set_tile(ground.x, ground.y, GRASS);
        let kind = self.land.native(kind);
        let mut tree = Plant::new(kind, ground);
        tree.born = plant::GROWN;
        if kind.takes_dna() {
            tree.by = bot.name().into();
        }
        self.plants.push(tree);
    }

    pub(super) fn stow_goods(&mut self, i: usize, item: Item, count: u32) -> u32 {
        self.buildings[i]
            .stow(&self.catalog, Stack::new(item, count))
            .count
    }
}
