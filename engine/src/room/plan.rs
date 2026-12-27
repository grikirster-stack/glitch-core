//! План домика изнутри (`HouseInterior.build`): этажей столько же, сколько снаружи, на каждом свои вещи
//! и окна. Сид — отпечаток чертежа, поэтому у одного дома внутри всегда одно и то же.

use super::{Fixture, Room, Shop, Spot, Thing, STOREY};
use crate::{
    body::TILE,
    canvas::Rect,
    hash,
    math::{round, Vec2},
    rng::Rng,
    terrain::Biome,
    worldgen::house::{House, Kind},
};
use alloc::{vec, vec::Vec};
use Fixture::*;

/// Ширина карты со стенами: на столько клеток шире дома, не у́же и не шире этого.
const WIDER: i32 = 4;
const NARROWEST: i32 = 10;
const NARROWEST_SHOP: i32 = 11;
const WIDEST: i32 = 15;
/// Где в домике в один этаж ещё и лавка, комната шире на столько.
const SHOP: i32 = 3;
/// Этажей в городском доме не больше, а в ратуше ровно столько: зал, кабинет и часы в башне.
const TALLEST: i32 = 4;
const HALL: i32 = 3;
/// Свободных столбцов в комнате башни и самое меньшее в мансарде.
const TOWER: i32 = 5;
const ATTIC: i32 = 6;
/// Середина двери от её левого края.
const DOOR_MIDDLE: f64 = 11.0;

/// Чем занят дом Города котиков: что на вывеске, то и внутри (`VillageHouse.trade`).
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Trade {
    Fish,
    Green,
    Bank,
    Toys,
    Bakery,
    Hall,
    Home,
}

impl Trade {
    /// `None` — домик жителя.
    pub fn of(house: &House) -> Option<Self> {
        const SHOPS: [Trade; 4] = [Trade::Fish, Trade::Green, Trade::Bank, Trade::Toys];
        match house.kind {
            Kind::Hall => Some(Self::Hall),
            Kind::Bakery => Some(Self::Bakery),
            Kind::Town => Some(house.awning.map_or(Self::Home, |shop| SHOPS[shop])),
            _ => None,
        }
    }

    /// Как занятие названо в сохранениях игры.
    pub(crate) fn id(self) -> &'static str {
        match self {
            Self::Fish => "fish",
            Self::Green => "green",
            Self::Bank => "bank",
            Self::Toys => "toys",
            Self::Bakery => "bakery",
            Self::Hall => "hall",
            Self::Home => "home",
        }
    }

    /// Обстановка первого этажа, главное первым.
    fn wares(self) -> &'static [Fixture] {
        match self {
            Self::Fish => &[Counter(Shop::Fish), Aquarium, Barrel],
            Self::Green => &[Counter(Shop::Green), Crates, Pots],
            Self::Bank => &[Teller, Safe, Coins],
            Self::Toys => &[Counter(Shop::Toys), ToyShelf, Yarn],
            Self::Bakery => &[Oven, Counter(Shop::Pie), Flour],
            Self::Hall => &[Desk, Board, Flagpole],
            Self::Home => &[Yarn, Pots, Bowl],
        }
    }
}

/// Спальня наверху и жилые этажи между первым и верхним.
const BEDROOM: [Fixture; 3] = [Bed, Secret, Shelf];
const FAMILY: [[Fixture; 3]; 2] = [[Bowl, Clock, Pots], [Yarn, Picture, Globe]];
/// Кабинет ратуши и комната часов в её башне.
const OFFICE: [Fixture; 5] = [Shelf, Globe, Picture, Shelf, Clock];
const CLOCK_ROOM: [Fixture; 2] = [Gears, Secret];

/// Лавка в доме жителя: в Снегу у кузнеца, в Мурграде у разведчика.
pub(crate) fn home_shop(house: &House, biome: Biome) -> Option<Shop> {
    match (biome, house.kind) {
        (Biome::Snow, Kind::Smith) => Some(Shop::Snow),
        (Biome::Meadow, Kind::Scout) => Some(Shop::Home),
        _ => None,
    }
}

/// Вещи по ремеслу хозяина.
fn craft(kind: Kind) -> &'static [Fixture] {
    match kind {
        Kind::Elder => &[Chair, Yarn],
        Kind::Smith => &[Anvil, Forge],
        Kind::Hero => &[Easel, Chest, Yarn],
        Kind::Garden => &[Pots, Pots],
        Kind::Alien => &[Console],
        Kind::Scout => &[Chart, Backpack],
        Kind::Stars => &[Telescope, Globe],
        Kind::Town | Kind::Hall | Kind::Bakery => &[],
    }
}

/// Вещи края: печка от мороза, вентилятор от жары.
fn native(biome: Biome) -> &'static [Fixture] {
    match biome {
        Biome::Meadow => &[],
        Biome::Snow | Biome::Forest => &[Stove],
        Biome::Mushroom => &[Glowcaps],
        Biome::City => &[Clock, Picture],
        Biome::Mountains => &[Picks, Stove],
        Biome::Hell => &[Fan, LavaLamp],
        Biome::Bones => &[Picks],
    }
}

impl Fixture {
    /// Ширина в клетках.
    pub(super) fn width(self) -> i32 {
        match self {
            Gears => 3,
            Bed | Forge | Pots | Console | Chart | Oven | Counter(_) | Aquarium | Teller | Desk
            | Board => 2,
            _ => 1,
        }
    }

    /// Стоит высоко и закрыла бы окно.
    fn is_tall(self) -> bool {
        matches!(
            self,
            Shelf
                | Forge
                | Chart
                | Console
                | Easel
                | Telescope
                | Oven
                | Stove
                | Picks
                | Fan
                | Clock
                | Picture
                | Aquarium
                | Teller
                | ToyShelf
                | Board
                | Flagpole
                | Gears
        )
    }
}

/// Сколько этажей внутри (`storeys_of`).
fn storeys(house: &House) -> i32 {
    let main = house.blocks.iter().filter(|b| !b.wing && !b.tower);
    match house.kind {
        Kind::Hall => HALL,
        Kind::Town => (main.count() as i32).clamp(2, TALLEST),
        _ if house.blocks.iter().any(|block| block.rows.0 > 0) => 2,
        _ => 1,
    }
}

/// Какая доля ширины дома левее этой точки, в столбцах комнаты.
fn share(at: f64, whole: f64, columns: i32) -> i32 {
    round(at / whole * f64::from(columns))
}

/// Свободные столбцы верхнего этажа: та же доля ширины, что снаружи (`upper_span`).
fn attic(house: &House, columns: i32) -> (i32, i32) {
    let whole = (1, columns - 1);
    let upper = house.blocks.iter().filter(|b| !b.wing && !b.tower);
    let upper = upper.filter(|block| block.rows.0 > 0);
    let top = upper.reduce(|top, block| {
        if block.rows.0 > top.rows.0 {
            block
        } else {
            top
        }
    });
    let Some((left, right)) = top.map(|block| block.cols) else {
        return whole;
    };
    if left <= 0 && right >= house.cols {
        return whole;
    }
    let side = |cols: i32| 1 + share(cols.into(), house.cols.into(), columns - 2);
    let (mut from, mut to) = (side(left), side(right));
    while to - from < ATTIC && (from > 1 || to < columns - 1) {
        if from > 1 {
            from -= 1;
        }
        if to - from < ATTIC && to < columns - 1 {
            to += 1;
        }
    }
    (from, to)
}

impl Room {
    /// Комнаты этого дома. `floor` — левый нижний угол корпуса, карта стоит дверью к двери.
    pub fn house(house: &House, biome: Biome, floor: Vec2) -> Self {
        Self::furnished(house, biome, floor).0
    }

    /// Те же комнаты и случай, по которому их обставили: из него же берут строчки книжек на полке.
    pub(crate) fn furnished(house: &House, biome: Biome, floor: Vec2) -> (Self, Rng) {
        let shop = home_shop(house, biome);
        let trade = Trade::of(house);
        let storeys = storeys(house);
        let extra = if shop.is_some() && storeys == 1 {
            SHOP
        } else {
            0
        };
        let narrowest = if trade.is_some() {
            NARROWEST_SHOP
        } else {
            NARROWEST
        };
        let columns = (house.cols + WIDER + extra).clamp(narrowest, WIDEST);
        let door = house.door + DOOR_MIDDLE;
        let part = (door / house.width().max(1.0)).clamp(0.0, 1.0);
        let column = (round(part * f64::from(columns - 3)) + 1).clamp(1, columns - 2);
        let corner = floor.offset(door - (f64::from(column) + 0.5) * TILE, 0.0);
        let mut room = Self::new(corner, columns, storeys, column);
        for floor in 1..storeys {
            for column in 0..columns {
                room.put(column, Self::slab(floor), Spot::Wall);
            }
        }
        if storeys > 1 {
            room.raise_ladder(house);
        }
        room.store = house.wing().map(|wing| {
            if wing.cols.0 == 0 {
                (1, 4)
            } else {
                (columns - 4, columns - 1)
            }
        });
        let aside = if column < columns / 2 { 1 } else { -1 };
        room.host = (columns / 2 + aside).clamp(1, columns - 2);

        let mut mover = Mover {
            taken: vec![Vec::new(); storeys as usize],
            dice: Rng::new(hash::text(&house.signature()).into()),
            room,
        };
        mover.furnish(house.kind, trade, shop, biome);
        mover.glaze();
        (mover.room, mover.dice)
    }

    /// Одна лесенка сквозь все этажи. Верхний бывает у́же остальных: башня или мансарда.
    fn raise_ladder(&mut self, house: &House) {
        let (columns, door) = (self.columns, self.door);
        let storeys = self.spans.len() as i32;
        let mut ladder = if door >= columns / 2 { 2 } else { columns - 3 };
        let farthest = |(from, to): (i32, i32)| {
            if to - 1 - door >= door - from {
                to - 1
            } else {
                from
            }
        };
        if house.kind == Kind::Hall {
            let from = (door - TOWER / 2).clamp(2, columns - 2 - TOWER);
            let span = (from, from + TOWER);
            self.narrow_top(span);
            ladder = farthest(span);
        } else {
            let span = attic(house, columns);
            if span != (1, columns - 1) {
                self.narrow_top(span);
                if !(span.0..span.1).contains(&ladder) {
                    ladder = farthest(span);
                }
            }
        }
        self.ladder = Some(ladder);
        for floor in 1..storeys {
            for row in Self::slab(floor) + 1..Self::slab(floor - 1) {
                self.put(ladder, row, Spot::Ladder);
            }
            self.put(ladder, Self::slab(floor), Spot::Hatch);
        }
    }

    /// Верхний этаж у́же карты: по бокам от его стен над крышей пусто.
    fn narrow_top(&mut self, (from, to): (i32, i32)) {
        let top = self.spans.len() as i32 - 1;
        self.spans[top as usize] = (from, to);
        for row in 1 - self.rows..Self::slab(top) {
            for column in 0..self.columns {
                if column < from - 1 || column > to {
                    self.put(column, row, Spot::Void);
                } else if column == from - 1 || column == to {
                    self.put(column, row, Spot::Wall);
                }
            }
        }
    }
}

/// Расставляет вещи и окна.
struct Mover {
    room: Room,
    /// Занятые столбцы каждого этажа.
    taken: Vec<Vec<i32>>,
    dice: Rng,
}

impl Mover {
    fn furnish(&mut self, kind: Kind, trade: Option<Trade>, shop: Option<Shop>, biome: Biome) {
        self.taken[0].push(self.room.door);
        if let Some(ladder) = self.room.ladder {
            for taken in &mut self.taken {
                taken.push(ladder);
            }
        }
        if let Some(trade) = trade {
            return self.furnish_town(trade, biome);
        }
        let top = self.taken.len() as i32 - 1;
        // Прилавку нужны две клетки подряд, поэтому он первый.
        if let Some(shop) = shop {
            self.add(Counter(shop), 0, None, true);
        }
        let hidden = self.room.store.filter(|_| top == 0);
        self.add(Secret, top, hidden, false);
        self.add(Bed, top, None, false);
        for &thing in craft(kind) {
            self.add(thing, 0, None, false);
        }
        self.add(Shelf, top, None, false);
        self.add(Bowl, 0, None, false);
        for &thing in native(biome) {
            if !self.add(thing, 0, None, false) && top > 0 {
                self.add(thing, top, None, false);
            }
        }
    }

    /// Первый этаж городского дома занят его делом, выше живут, на самом верху спальня.
    fn furnish_town(&mut self, trade: Trade, biome: Biome) {
        let top = self.taken.len() as i32 - 1;
        let mut ground = trade.wares().to_vec();
        if top == 0 {
            // Лежанка и секретик тут же, за прилавком. Широкие вещи встают первыми.
            if let Some(store) = self.room.store {
                self.add(Secret, 0, Some(store), true);
            }
            ground.extend(BEDROOM.into_iter().filter(|&thing| !self.has(thing)));
            ground.sort_by_key(|thing| thing.width() == 1);
        }
        for thing in ground {
            self.add(thing, 0, None, true);
        }
        for floor in 1..=top {
            let things: &[Fixture] = match trade {
                Trade::Hall if floor == top => &CLOCK_ROOM,
                Trade::Hall => &OFFICE,
                _ if floor == top => &BEDROOM,
                _ => &FAMILY[(floor - 1) as usize % FAMILY.len()],
            };
            for &thing in things {
                self.add(thing, floor, None, true);
            }
        }
        if trade == Trade::Hall {
            return;
        }
        for &thing in native(biome) {
            if !self.has(thing) && !self.add(thing, 0, None, true) {
                self.add(thing, top, None, true);
            }
        }
    }

    fn has(&self, kind: Fixture) -> bool {
        self.room.things.iter().any(|thing| thing.kind == kind)
    }

    /// Поставить вещь на свободное место этажа. `snug` — вплотную к стене или к соседней вещи, чтобы
    /// место не дробилось. `false` — не влезла.
    fn add(&mut self, kind: Fixture, floor: i32, within: Option<(i32, i32)>, snug: bool) -> bool {
        let width = kind.width();
        let (from, to) = within.unwrap_or(self.room.spans[floor as usize]);
        let taken = &mut self.taken[floor as usize];
        let free = (from..=to - width).filter(|&c| !(c..c + width).any(|c| taken.contains(&c)));
        let mut free: Vec<i32> = free.collect();
        if snug {
            let beside = |c: &i32| {
                let (c, end) = (*c, *c + width);
                c == from || end == to || taken.contains(&(c - 1)) || taken.contains(&end)
            };
            let tight: Vec<i32> = free.iter().copied().filter(beside).collect();
            if !tight.is_empty() {
                free = tight;
            }
        }
        if free.is_empty() {
            return false;
        }
        let column = free[self.dice.int(0, free.len() as i32 - 1) as usize];
        taken.extend(column..column + width);
        self.room.things.push(Thing {
            kind,
            column,
            width,
            floor,
        });
        true
    }

    /// Окна мимо двери, лесенки и высокой мебели.
    fn glaze(&mut self) {
        for (floor, &(from, to)) in (0..).zip(&self.room.spans) {
            let door = self.room.door;
            let things = self.room.things.iter();
            let tall = things.filter(|thing| thing.floor == floor && thing.kind.is_tall());
            let mut busy: Vec<i32> = tall
                .flat_map(|thing| thing.column..thing.column + thing.width)
                .chain(self.room.ladder)
                .collect();
            if floor == 0 {
                busy.extend([door - 1, door, door + 1]);
            }
            let is_free = |c: &i32| !busy.contains(c) && !busy.contains(&(c + 1));
            let mut free: Vec<i32> = (from..to - 1).filter(is_free).collect();
            let count = if to - from < 10 { 1 } else { 2 };
            for _ in 0..count {
                if free.is_empty() {
                    break;
                }
                let place = self.dice.int(0, free.len() as i32 - 1) as usize;
                let column = free.remove(place);
                let ceiling = (Room::slab(floor) - STOREY + 1) * 16;
                let (x, y) = (column * 16 + 2, ceiling + 12);
                let window = Rect::new(x as f32, y as f32, 24.0, 22.0);
                let mut others = self.room.windows.iter();
                if !others.any(|other| other.grow(6.0).intersects(window)) {
                    self.room.windows.push(window);
                }
            }
        }
    }
}
