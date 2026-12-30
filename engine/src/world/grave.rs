//! Могилки: где погиб котик, там остаётся его могилка (scripts/world/graves.gd, `add_grave`,
//! `grave_near` и `_graves_fall` из scripts/autoload/world.gd, `_grave_interact` и `_grave_put`
//! из scripts/entities/player.gd).
//!
//! Вид даёт само место, а надпись, гравировку и украшение — номер, который считают из клетки,
//! ника и дня. Рисунок — [`graves`](crate::graves).

use super::{clock::STEP, Deed, GameWorld, Reply};
use crate::{
    body::{cell_of, center},
    catalog::{Item, Tile},
    godot::Variant,
    hash,
    hero::Hurt,
    math::Vec2,
    profile::DEFAULT_NICK,
    sound::{Cue, Sound},
    state::State,
    terrain::{Biome, HEIGHT, WIDTH},
    view::deep_row,
    worldgen::Cell,
};
use alloc::{format, string::String, vec, vec::Vec};

/// Столько букв ника помещается на камне.
const NICK: usize = 24;
/// Больше могилок мир не хранит: первыми уходят старые.
const MOST: usize = 32;
pub const MOST_FLOWERS: u8 = 6;
/// Докуда достают клавиши E и X, пиксели до середины клетки могилки.
const REACH: f64 = 30.0;
/// Могилку, которую ставят в воздух, опускают к земле не дальше стольких клеток.
const LOWERS: i32 = 4;
/// Во столько клеток вбок ищут место, если клетка уже занята другой могилкой.
const BESIDE: i32 = 3;
/// Землю выкопали — могилка падает на дно ямы с таким ускорением и поднимает пыль на столько
/// секунд.
const PULL: f64 = 900.0;
pub(crate) const DUST: f64 = 0.4;
/// Дальше от котика стук упавшей могилки не звучит.
const SEEN: f64 = 900.0;

/// Где стоит могилка. От этого её вид и строка надписи.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Spot {
    Meadow,
    Snow,
    Mushroom,
    Cave,
    Deep,
    Water,
    Lava,
    Village,
    Camp,
    Peak,
    Ash,
    City,
    Forest,
    Bones,
}

const SPOTS: [(Spot, &str); 14] = [
    (Spot::Meadow, "meadow"),
    (Spot::Snow, "snow"),
    (Spot::Mushroom, "mushroom"),
    (Spot::Cave, "cave"),
    (Spot::Deep, "deep"),
    (Spot::Water, "water"),
    (Spot::Lava, "lava"),
    (Spot::Village, "village"),
    (Spot::Camp, "camp"),
    (Spot::Peak, "peak"),
    (Spot::Ash, "ash"),
    (Spot::City, "city"),
    (Spot::Forest, "forest"),
    (Spot::Bones, "bones"),
];

impl Spot {
    /// Название в файле мира.
    pub fn name(self) -> &'static str {
        let mut spots = SPOTS.iter();
        spots.find(|(spot, _)| *spot == self).unwrap().1
    }
}

const TITLES: [&str; 4] = [
    "Здесь прилёг котик %s",
    "Тут отдыхает %s",
    "Здесь бывал котик %s",
    "Мур. Здесь %s",
];

/// Почему он упал. Последняя строка — для остальных причин.
const CAUSES: [(&str, &[&str]); 8] = [
    (
        "fall",
        &[
            "Полетать без крыльев не вышло.",
            "«Высоко!» — и прыг.",
            "Где земля? Нашлась.",
        ],
    ),
    (
        "lava",
        &[
            "Горячая ли лава? Горячая!",
            "Лапки у лавы погрелись. Перегрелись.",
        ],
    ),
    (
        "drown",
        &["Рыбка пряталась слишком глубоко.", "Под водой не подышишь."],
    ),
    (
        "shadow",
        &[
            "Тени застали в темноте. Носи фонарик!",
            "Горелка не успела загореться.",
        ],
    ),
    (
        "ninja",
        &["Звёздочка ниндзя — прямо в нос.", "Ниндзя были быстрее."],
    ),
    (
        "worm",
        &[
            "Встреча с Большим червём. Червь победил.",
            "Ямка вышла прямо в пасть червю.",
        ],
    ),
    (
        "giant",
        &[
            "Большого Мура за хвост не дёргают.",
            "Большой Мур проснулся не в духе.",
        ],
    ),
    (
        "",
        &[
            "Просто очень хотелось спать.",
            "На рыбалке. Скоро вернётся!",
        ],
    ),
];

/// Как в записи могилки называется то, что добило котика.
pub(super) fn cause(hurt: Option<Hurt>) -> &'static str {
    match hurt {
        Some(Hurt::Fall) => "fall",
        Some(Hurt::Lava) => "lava",
        Some(Hurt::Drown) => "drown",
        Some(Hurt::Shadow) => "shadow",
        Some(Hurt::Ninja) => "ninja",
        Some(Hurt::Worm) => "worm",
        Some(Hurt::Giant) => "giant",
        None => "",
    }
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Grave {
    pub cell: Cell,
    pub spot: Spot,
    pub nick: String,
    /// Окрас котика: им повязан бантик.
    pub coat: u8,
    pub day: i64,
    /// Отчего котик упал, ключ из файла.
    pub cause: String,
    pub flowers: u8,
    /// Которая это жизнь котика.
    pub life: i64,
    pub seed: i64,
    /// На сколько клеток она ниже поверхности.
    pub depth: i64,
    /// Её несёт в лапах игрок с таким номером. В файле мира она стоит на прежнем месте.
    pub carried: bool,
    bearer: i64,
    /// Подножие. Пока могилка падает или едет в лапах, оно не там, где клетка.
    pub at: Vec2,
    speed: f64,
    /// Сколько ещё видна пыль из-под упавшей.
    pub dust: f64,
}

/// Середина подножия в клетке.
fn foot(Cell { x, y }: Cell) -> Vec2 {
    Vec2::new(f64::from(x * 16 + 8), f64::from((y + 1) * 16))
}

fn below(Cell { x, y }: Cell) -> Cell {
    Cell { x, y: y + 1 }
}

impl Grave {
    /// Выбор из списка по номеру могилки. У каждой черты своя соль.
    pub(crate) fn pick<T: Copy>(&self, list: &[T], salt: i64) -> T {
        list[hash::ints(&[self.seed, salt]) as usize % list.len()]
    }

    /// Надпись по строкам: чья она, почему, где и когда, сколько жизней и цветов.
    pub fn epitaph(&self) -> Vec<String> {
        let title = self.pick(&TITLES, 1).replace("%s", &self.nick);
        let mut causes = CAUSES.iter();
        let known = causes.find(|(key, _)| *key == self.cause);
        let (_, why) = known.unwrap_or(&CAUSES[CAUSES.len() - 1]);
        let why = self.pick(why, 2);
        let left = 8 - (self.life - 1).rem_euclid(9);
        let lives = if left > 0 {
            format!("Жизней осталось: {left} из 9. Мяу!")
        } else {
            "Это была девятая жизнь — котики считают заново!".into()
        };
        let mut lines = vec![
            title,
            why.into(),
            format!("{}. День {}.", self.place(), self.day),
            lives,
        ];
        if self.flowers > 0 {
            lines.push(format!("Цветов принесли: {}", self.flowers));
        }
        lines
    }

    fn place(&self) -> String {
        let place = match self.spot {
            Spot::Meadow => "На лугу",
            Spot::Snow => "В снегах",
            Spot::Mushroom => "В грибном лесу",
            Spot::Cave => return format!("В пещере, {} под землёй", cells(self.depth)),
            Spot::Deep => return format!("В глубине у лавы, {} вниз", cells(self.depth)),
            Spot::Water => "На дне озера",
            Spot::Lava => "У самой лавы",
            Spot::Village => "В Мурграде",
            Spot::Camp => "У лагеря",
            Spot::Peak => "В горах",
            Spot::Ash => "В Адском краю",
            Spot::City => "В Городе котиков",
            Spot::Forest => "В Ёлочном лесу",
            Spot::Bones => "В Костяном краю",
        };
        place.into()
    }

    /// Запись из файла. Мусор — `None`, как в `Graves.sanitize`.
    pub fn read(saved: &Variant) -> Option<Self> {
        let number = |key| match saved.get(key) {
            Some(&Variant::Int(number)) => Some(number),
            _ => None,
        };
        let words = |key, most| -> Option<String> {
            Some(saved.get(key)?.as_str()?.chars().take(most).collect())
        };
        let (x, y) = (number("x")?, number("y")?);
        let kind = words("kind", usize::MAX)?;
        let &(spot, _) = SPOTS.iter().find(|(_, name)| *name == kind)?;
        let inside = (0..WIDTH as i64).contains(&x) && (0..HEIGHT as i64).contains(&y);
        let cell = Cell {
            x: x as i32,
            y: y as i32,
        };
        inside.then_some(Self {
            cell,
            spot,
            nick: words("nick", 24)?,
            coat: number("coat")?.clamp(0, 15) as u8,
            day: number("day")?.max(1),
            cause: words("cause", 12).unwrap_or_default(),
            flowers: number("flowers")?.clamp(0, MOST_FLOWERS.into()) as u8,
            life: number("life")?.max(1),
            seed: number("seed")?,
            depth: saved.int("depth", 0),
            carried: false,
            bearer: 0,
            at: foot(cell),
            speed: 0.0,
            dust: 0.0,
        })
    }

    pub fn save(&self) -> Variant {
        let mut file = Variant::Nil;
        file.set("x", self.cell.x);
        file.set("y", self.cell.y);
        file.set("nick", self.nick.as_str());
        file.set("coat", self.coat);
        file.set("day", self.day);
        file.set("cause", self.cause.as_str());
        file.set("flowers", self.flowers);
        file.set("life", self.life);
        file.set("kind", self.spot.name());
        file.set("seed", self.seed);
        file.set("depth", self.depth);
        file
    }
}

/// «1 клетка», «3 клетки», «12 клеток».
fn cells(count: i64) -> String {
    let word = match (count % 10, count % 100) {
        (_, 11..=14) => "клеток",
        (1, _) => "клетка",
        (2..=4, _) => "клетки",
        _ => "клеток",
    };
    format!("{count} {word}")
}

impl GameWorld {
    /// Котик погиб здесь. Поставить могилку некуда — не будет и её. В главе кампании их не ставят.
    pub fn bury(&mut self) {
        if self.is_story() {
            return;
        }
        self.drop_grave();
        let Some(grave) = self.raise_grave(self.hero.position, cause(self.hero.hurt)) else {
            return;
        };
        self.graves.push(grave);
        let extra = self.graves.len().saturating_sub(MOST);
        self.graves.drain(..extra);
        self.stand_graves();
    }

    /// Котик упал или ушёл из игры с могилкой в лапах: она встаёт здесь, а если тут негде, то на прежнее
    /// место.
    pub(super) fn drop_grave(&mut self) {
        let Some(held) = self.carried_grave() else {
            return;
        };
        let (x, y) = cell_of(self.hero.position);
        match self.grave_ground(Cell { x, y }) {
            Some(cell) => self.move_grave(held, cell),
            None => self.graves[held].carried = false,
        }
        self.stand_graves();
    }

    /// Имя котика для могилки.
    fn grave_nick(&self) -> &str {
        match self.sower.nick.as_str() {
            "" => DEFAULT_NICK,
            nick => nick,
        }
    }

    fn raise_grave(&self, at: Vec2, cause: &str) -> Option<Grave> {
        let (x, top) = cell_of(at);
        let mut rows = (top..top + 60).take_while(|y| y + 1 < HEIGHT as i32 - 3);
        let y = rows.find(|&y| self.is_firm(x, y + 1) && !self.is_firm(x, y))?;
        let cell = self.beside(Cell { x, y });
        let wet = [Cell { x, y: top }, cell].map(|cell| self.is_water(cell));
        let nick = self.grave_nick();
        let known = self.graves.iter().filter(|grave| grave.nick == nick);
        let lives = known.count() as i64;
        let day = self.clock.day;
        let parts = [
            hash::int(cell.x.into()),
            hash::int(cell.y.into()),
            hash::int(self.land.seed),
            hash::text(nick),
            hash::int(day),
            hash::int(lives),
        ];
        Some(Grave {
            cell,
            spot: self.grave_spot(cell, wet.contains(&true), cause),
            nick: nick.chars().take(NICK).collect(),
            coat: self.sower.coat,
            day,
            cause: cause.into(),
            flowers: 0,
            life: lives + 1,
            seed: hash::list(parts).into(),
            depth: self.grave_depth(cell),
            carried: false,
            bearer: 0,
            at: foot(cell),
            speed: 0.0,
            dust: 0.0,
        })
    }

    fn is_firm(&self, x: i32, y: i32) -> bool {
        self.cells.solid(self.cells.tile(x, y))
    }

    fn grave_depth(&self, Cell { x, y }: Cell) -> i64 {
        (y - self.surface_at(x)).max(0).into()
    }

    fn surface_at(&self, x: i32) -> i32 {
        self.land.surface[x.clamp(0, WIDTH as i32 - 1) as usize].into()
    }

    /// Вид могилки по месту.
    fn grave_spot(&self, cell: Cell, wet: bool, cause: &str) -> Spot {
        /// Половина улицы деревни и лагеря, клетки.
        const VILLAGE: i32 = 50;
        const CAMP: i32 = 18;
        if wet {
            return Spot::Water;
        }
        let Cell { x, y } = cell;
        let hot = |y| (x - 2..=x + 2).any(|x| self.cells.tile(x, y) == Tile::LAVA.0);
        if cause == "lava" || (y - 2..=y + 2).any(hot) {
            return Spot::Lava;
        }
        let top = self.surface_at(x);
        let village = self.land.village.as_ref();
        let street = village.is_some_and(|village| (x - village.cell.x).abs() <= VILLAGE);
        if y <= top + 2 && street {
            return Spot::Village;
        }
        if y <= top + 2 && (x - WIDTH as i32 / 2).abs() <= CAMP {
            return Spot::Camp;
        }
        if y > top + 3 {
            let deep = y >= deep_row(&self.land.surface, x as usize);
            return if deep { Spot::Deep } else { Spot::Cave };
        }
        match self.land.biome {
            Biome::Meadow => Spot::Meadow,
            Biome::Snow => Spot::Snow,
            Biome::Mushroom => Spot::Mushroom,
            Biome::Mountains => Spot::Peak,
            Biome::Hell => Spot::Ash,
            Biome::City => Spot::City,
            Biome::Forest => Spot::Forest,
            Biome::Bones => Spot::Bones,
        }
    }

    /// Могилка в клетке. Та, что в лапах, не в счёт.
    fn has_grave(&self, cell: Cell) -> bool {
        let mut standing = self.graves.iter().filter(|grave| !grave.carried);
        standing.any(|grave| grave.cell == cell)
    }

    fn is_taken(&self, cell: Cell) -> bool {
        self.is_firm(cell.x, cell.y) || self.building_at(cell).is_some() || self.has_grave(cell)
    }

    /// Та же клетка, а если в ней уже стоит могилка — свободная рядом, на той же земле и не за
    /// стеной. Рядом негде — всё-таки та же.
    fn beside(&self, cell: Cell) -> Cell {
        if !self.has_grave(cell) {
            return cell;
        }
        let mut walls = [false; 2];
        for step in 1..=BESIDE {
            for (side, wall) in [1, -1].into_iter().zip(&mut walls) {
                let at = Cell {
                    x: cell.x + side * step,
                    ..cell
                };
                if *wall || !(1..WIDTH as i32 - 1).contains(&at.x) {
                    continue;
                }
                *wall = self.is_firm(at.x, at.y);
                if self.is_firm(at.x, at.y + 1) && !self.is_taken(at) {
                    return at;
                }
            }
        }
        cell
    }

    /// Куда встанет могилка у этой клетки: навели на землю — на неё сверху, навели в воздух —
    /// вниз до земли. `None` — некуда.
    fn grave_ground(&self, cell: Cell) -> Option<Cell> {
        if cell.x < 1 || cell.x >= WIDTH as i32 - 1 || cell.y < 2 {
            return None;
        }
        let above = Cell {
            y: cell.y - 1,
            ..cell
        };
        let mut at = [cell, above].into_iter().find(|&at| !self.is_taken(at))?;
        for _ in 0..=LOWERS {
            if at.y + 1 >= HEIGHT as i32 - 3 {
                break;
            }
            if self.is_firm(at.x, at.y + 1) {
                return Some(at);
            }
            at = below(at);
            if self.is_taken(at) {
                break;
            }
        }
        None
    }

    /// Могилка на новом месте: вид и глубина — по нему, цветы и жизни прежние.
    fn move_grave(&mut self, i: usize, cell: Cell) {
        let spot = self.grave_spot(cell, self.is_water(cell), &self.graves[i].cause);
        let depth = self.grave_depth(cell);
        let grave = &mut self.graves[i];
        (grave.cell, grave.spot, grave.depth) = (cell, spot, depth);
        grave.carried = false;
    }

    /// Список сменился: все могилки встают на свои места. Та, чьё место стало ниже, падает туда
    /// на глазах, а переставленная в другой столбец появляется сразу.
    fn stand_graves(&mut self) {
        self.grave_watch = None;
        for grave in &mut self.graves {
            let foot = foot(grave.cell);
            let falls = (grave.at.x() - foot.x()).abs() < 1.0 && grave.at.y < foot.y;
            grave.at = Vec2 {
                x: foot.x,
                y: if falls && !grave.carried {
                    grave.at.y
                } else {
                    foot.y
                },
            };
            (grave.speed, grave.dust) = (0.0, 0.0);
        }
    }

    /// Шаг могилок: из-под одних выкопали землю, другие падают на дно ямы, а одна, может быть,
    /// едет над головой котика.
    pub fn tend_graves(&mut self) {
        if self.sink_graves() {
            return;
        }
        for i in 0..self.graves.len() {
            let Grave {
                carried, bearer, ..
            } = self.graves[i];
            let bearer = self.seat_of(bearer).filter(|_| carried);
            let head = bearer.map(|who| self.cat(who).position.offset(0.0, -18.0));
            let grave = &mut self.graves[i];
            let rest = foot(grave.cell).y;
            let mut landed = false;
            if let Some(head) = head {
                grave.at = head;
            } else if grave.at.y < rest {
                grave.speed += PULL * STEP;
                let y = grave.at.y() + grave.speed * STEP;
                grave.at.y = y.min(rest.into()) as f32;
                landed = grave.at.y >= rest;
            }
            if landed {
                (grave.speed, grave.dust) = (0.0, DUST);
            }
            grave.dust = (grave.dust - STEP).max(0.0);
            let at = grave.at;
            if landed && self.cats().any(|cat| cat.position.distance_to(at) < SEEN) {
                self.ring(Cue {
                    sound: Sound::Place,
                    at: Some(at),
                    volume: -10.0,
                    pitch: 0.7.into(),
                });
            }
        }
    }

    /// Опустить могилки, под которыми больше нет земли. Смотрим только после перемен в мире.
    fn sink_graves(&mut self) -> bool {
        let revision = self.cells.revision();
        if self.grave_watch == Some(revision) {
            return false;
        }
        self.grave_watch = Some(revision);
        let mut fell = false;
        for i in 0..self.graves.len() {
            let Grave { cell, carried, .. } = self.graves[i];
            if let Some(bottom) = self.pit(cell).filter(|_| !carried) {
                self.move_grave(i, bottom);
                fell = true;
            }
        }
        if fell {
            self.stand_graves();
        }
        fell
    }

    /// Дно ямы под могилкой. `None` — земля на месте, клетку застроили или дна нет.
    fn pit(&self, cell: Cell) -> Option<Cell> {
        let Cell { x, y } = cell;
        if self.is_firm(x, y + 1) || self.is_firm(x, y) {
            return None;
        }
        let bottom = (y + 1..HEIGHT as i32 - 1).find(|&y| self.is_firm(x, y + 1))?;
        Some(self.beside(Cell { x, y: bottom }))
    }

    /// Могилка, которую котик несёт в лапах.
    pub fn carried_grave(&self) -> Option<usize> {
        let mine = |grave: &Grave| grave.carried && grave.bearer == self.uid;
        self.graves.iter().position(mine)
    }

    /// Ближайшая к точке могилка, до которой достают E и X.
    pub fn grave_near(&self, at: Vec2) -> Option<usize> {
        let standing = self.graves.iter().enumerate();
        let standing = standing.filter(|(_, grave)| !grave.carried);
        let away = standing.map(|(i, grave)| (grave.at.offset(0.0, -8.0).distance_to(at), i));
        let near = away.filter(|&(away, _)| away < REACH);
        near.min_by(|(a, _), (b, _)| a.total_cmp(b)).map(|(_, i)| i)
    }

    /// Клавиша E у могилки: положить цветок из лапы или прочесть надпись.
    pub fn visit_grave(&mut self, i: usize) -> Reply {
        if self.bag.selected_stack().item != Item::FLOWER {
            return Reply::Epitaph(i);
        }
        if self.graves[i].flowers >= MOST_FLOWERS {
            return Reply::Overgrown(i);
        }
        self.graves[i].flowers += 1;
        self.stand_graves();
        self.bag.slots[self.bag.selected].take(1);
        self.hear(Sound::Pickup, -10.0, 1.3);
        Reply::Flowered(i)
    }

    /// Клавиша X с могилкой в лапах: поставить её у этой клетки. `None` — в лапах её нет.
    pub fn put_grave(&mut self, cell: Cell) -> Option<Reply> {
        let held = self.carried_grave()?;
        let Some(ground) = self.grave_ground(cell) else {
            return Some(Reply::Groundless);
        };
        self.move_grave(held, ground);
        self.stand_graves();
        self.hear(Sound::Place, -8.0, 0.8);
        Some(Reply::Settled(held))
    }

    /// Клавиша X: взять в лапы могилку, на которую навели, а если навели мимо — ту, что рядом.
    pub fn lift_grave(&mut self, aim: Cell) -> Option<Reply> {
        let aimed = self.grave_near(center((aim.x, aim.y)));
        self.lift(aimed.or_else(|| self.hinted_grave(aim))?)
    }

    /// Клавиша X, а показывают дальше, чем достают лапы.
    pub(super) fn reach_for_grave(&mut self, aim: Cell) -> Option<Reply> {
        if self.carried_grave().is_some() {
            return Some(Reply::Distant);
        }
        self.lift(self.hinted_grave(aim)?)
    }

    /// В своей игре котик переносит любую могилку, и ту, что осталась от гостя, а в общем мире — только свою.
    pub fn may_move_grave(&self, i: usize) -> bool {
        let is_shared = self.players() > 1 || self.is_served();
        let own = self.grave_nick().chars().take(NICK);
        !is_shared || own.eq(self.graves[i].nick.chars())
    }

    fn lift(&mut self, i: usize) -> Option<Reply> {
        if !self.may_move_grave(i) {
            return Some(Reply::Mourned);
        }
        let grave = &mut self.graves[i];
        (grave.carried, grave.bearer) = (true, self.uid);
        self.stand_graves();
        self.hear(Sound::Pickup, -10.0, 0.9);
        Some(Reply::Lifted(i))
    }

    /// Могилка, про которую сейчас клавиша E.
    fn hinted_grave(&self, aim: Cell) -> Option<usize> {
        let target = self.target(aim)?;
        let near = self.grave_near(self.hero.position);
        near.filter(|_| target.deed == Deed::Grave)
    }
}
