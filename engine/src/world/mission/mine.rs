//! Глава 6: шахта фонарщика под почтой Снега. Приборов здесь почти нет. Сугроб копают, трос натягивают, гондолу вешают,
//! а по тёплой стенке стучат лапой — всё настоящее, как в свободной игре. Кто стучит, глава не говорит: это ребёнок
//! узнает сам.

use super::{base::beside, Mission, CREW};
use crate::{
    body::{cell_of, center},
    campaign::{
        props::WARM,
        Station::{self, *},
        TRIO,
    },
    canvas::Rect,
    catalog::{Item, Machine as Kind, Tile},
    inventory::Stack,
    knock::{Caller, Chime, UNDER},
    math::{move_toward, Vec2},
    state::State,
    world::{Cabin, GameWorld, STEP},
    worldgen::Cell,
};
use alloc::vec::Vec;

/// Дно шахты на столько рядов ниже котика, который стоит у люка.
pub const DEPTH: i32 = 54;
/// Ход от шахты ведёт налево и под уклон: с этих клеток пол на ряд ниже. По обе стороны от завала ещё три клетки
/// ровные: прокопанный ход низкий, и со ступени в него не запрыгнуть.
const STEPS: [i32; 6] = [-23, -28, -33, -46, -49, -52];
/// Над полом столько рядов воздуха.
const TALL: i32 = 5;
/// Котик у шахты, если до неё не больше стольких клеток.
const LEVEL: i32 = 18;
/// Зал с тёплой стенкой: его середина, клеток от шахты, половина ширины и высота посередине.
const HALL: i32 = -61;
pub const WIDE: i32 = 9;
const HIGH: i32 = 9;
/// Правый край хода: там стоит сундук.
const RIGHT: i32 = 4;
/// Завал, от края до края.
const RUBBLE: (i32, i32) = (-42, -39);
/// Сугроб над люком: сколько клеток в каждую сторону, по рядам от земли вверх. Копают его середину, над крышкой.
const DRIFT: [i32; 3] = [3, 2, 1];
const LID: i32 = 1;
/// Лампа фонарщика — на столько клеток левее шахты.
const WICK: i32 = -28;
/// Кристаллы в стенах шахты: в скольких рядах от люка первый, через сколько следующий, по очереди слева и справа.
const CRYSTALS: (i32, i32) = (5, 7);
/// Запасной сундук у люка: сколько клеток от него.
const CHEST: i32 = 6;

/// Что даёт Ива. Про запас то же самое лежит в сундуках у люка и на дне.
const KIT: [(Item, u32); 3] = [(Item::CABLE, 1), (Item::GONDOLA, 1), (Item::FLASHLIGHT, 1)];

/// Эти дела глава замечает сама: их делают не у прибора.
const DEEDS: [Station; 8] = [Hark, Drift, Rope, Cage, Depth, Torch, Rubble, Rise];

/// Через сколько секунд снизу стучат снова: пока ищут, откуда, когда котик уже у стенки и в остальное время.
const SEARCH: f64 = 4.0;
const NEAR: f64 = 6.5;
const CALM: f64 = 11.0;
/// Отстучали — и столько секунд снизу не зовут сами, а слушают.
const LISTEN: f64 = 2.5;
/// Издалека стук приходит тихо, но с той стороны, где стенка: звук и свет не дальше стольких точек от котика.
const FAINT: f64 = 560.0;
/// По стенке достают с такого расстояния: она большая. И на столько рядов над полом её середина.
const ARM: f64 = 72.0;
const CHEST_HIGH: i32 = 4;
/// Столько секунд ищут на слух, а потом покажет стрелка.
const HUNT: f64 = 25.0;
/// Столько раз стенка повторяет, прежде чем котик поверит, что его слышат.
const ECHOES: u8 = 2;

const AGAIN: &str = "Точь-в-точь! За стенкой повторили твой стук. А если по-другому?";

/// Что глава помнит о стуке.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub(super) struct Vigil {
    /// Через сколько секунд снизу снова постучат.
    wait: f64,
    /// Сколько секунд котик ищет, где стучат.
    hunt: f64,
    /// Сколько раз стенка повторила за ним.
    echoes: u8,
}

/// Ряд, по которому ходят в этом столбце хода, от люка.
fn walk(aside: i32) -> i32 {
    DEPTH + STEPS.iter().filter(|&&step| aside <= step).count() as i32
}

/// Сколько рядов воздуха над ним. В зале потолок сводом.
fn height(aside: i32) -> i32 {
    let away = (aside - HALL).abs();
    if away > WIDE {
        TALL
    } else {
        (HIGH + 5 - away).clamp(TALL, HIGH)
    }
}

/// Где под землёй стоят станции. `mouth` — клетка над люком.
pub(super) fn places(mouth: Cell) -> Vec<(Station, Cell)> {
    let places = [
        (Depth, -2),
        (Torch, -4),
        (Wick, WICK),
        (Rubble, RUBBLE.1 + 1),
        (Wall, HALL),
    ];
    let place = |(station, aside)| (station, beside(mouth, (aside, walk(aside))));
    places.into_iter().map(place).collect()
}

impl Mission {
    /// Клетка над люком. `None` — это другая глава.
    pub(super) fn mouth(&self) -> Option<Cell> {
        self.cell_of(Drift)
    }

    /// Верхняя и нижняя опоры подъёмника.
    fn pylons(&self) -> Option<[Cell; 2]> {
        let mouth = self.mouth()?;
        Some([mouth, beside(mouth, (0, DEPTH))])
    }

    /// Под землёй ли эта точка: в шахте или в ходу от неё.
    fn is_deep(&self, at: Vec2) -> bool {
        let mouth = self.mouth();
        mouth.is_some_and(|mouth| cell_of(at).1 > mouth.y + DEPTH / 2)
    }

    /// Середина тёплой стенки.
    fn wall(&self) -> Option<Vec2> {
        let Cell { x, y } = self.cell_of(Wall).filter(|_| self.mouth().is_some())?;
        Some(center((x, y - CHEST_HIGH)))
    }

    /// Чего в этой главе не выкопать: крышку люка с краями шахты и пол хода. Под ним пещеры, из которых не выбраться.
    pub(in crate::world) fn is_rock(&self, x: i32, y: i32) -> bool {
        let Some(mouth) = self.mouth() else {
            return false;
        };
        let (aside, below) = (x - mouth.x, y - mouth.y);
        let is_lid = aside.abs() <= LID + 1 && (1..=2).contains(&below);
        let floor = walk(aside);
        let is_floor =
            (HALL - WIDE..=RIGHT).contains(&aside) && (floor + 1..=floor + 2).contains(&below);
        is_lid || is_floor
    }

    /// Мягкий ли снег в этой клетке: он лежит на дне шахты.
    pub(in crate::world) fn is_shaft_snow(&self, x: i32, y: i32) -> bool {
        let mouth = self.mouth();
        mouth.is_some_and(|mouth| (x - mouth.x).abs() <= LID && y == mouth.y + DEPTH + 1)
    }

    /// Задача, за которой сейчас идут.
    fn errand(&self) -> Option<Station> {
        let mut tasks = self.episode()?.tasks.iter().enumerate();
        let next = tasks.find(|(i, _)| self.latched >> i & 1 == 0);
        next.map(|(_, task)| task[0])
    }
}

impl GameWorld {
    // ------------------------------------------------------------------ ШАХТА

    /// Вырыть шахту с ходом и залом и засыпать люк снегом.
    pub(super) fn dig_mine(&mut self, mission: &Mission) {
        let Some(mouth) = mission.mouth() else {
            return;
        };
        let at = |aside: i32, below: i32| (mouth.x + aside, mouth.y + below);
        for aside in HALL - WIDE..=RIGHT {
            let floor = walk(aside);
            self.pave(
                at(aside, floor + 1 - height(aside)),
                at(aside, floor),
                Tile::AIR,
            );
            // Под ходом пещеры: пол ровный и без дыр.
            self.stop_holes(at(aside, floor + 1), at(aside, floor + 2));
        }
        // Дальше зала хода нет.
        let end = HALL - WIDE;
        let (high, low) = (walk(end) - HIGH, walk(end) + 2);
        self.stop_holes(at(end - 4, high), at(end - 1, low));
        self.pave(at(-LID, 2), at(LID, DEPTH), Tile::AIR);
        for (i, below) in (CRYSTALS.0..DEPTH - TALL)
            .step_by(CRYSTALS.1 as usize)
            .enumerate()
        {
            let side = if i % 2 == 0 { -1 } else { 1 };
            let (x, y) = at(side * (LID + 1), below);
            self.put(x, y, Tile::LIGHT_CRYSTAL);
        }
        // Под люк нападал снег: падать на него не больно.
        self.pave(at(-LID, DEPTH + 1), at(LID, DEPTH + 1), Tile::SNOW);
        for aside in RUBBLE.0..=RUBBLE.1 {
            let (x, floor) = at(aside, walk(aside));
            for y in (floor - 2 * TALL..=floor).rev() {
                if self.is_solid(x, y) {
                    break;
                }
                let is_dirt = (3 * x + 5 * y) % 7 < 3;
                self.put(x, y, if is_dirt { Tile::DIRT } else { Tile::STONE });
            }
        }
        self.pave(at(-LID, 1), at(LID, 1), Tile::LOG);
        // В сугробе ничего не растёт: колоски торчали бы из люка.
        for plant in &mut self.plants {
            let Cell { x, y } = plant.ground;
            let is_near = (x - mouth.x).abs() <= DRIFT[0] && (y - mouth.y).abs() <= TALL;
            plant.alive &= !is_near;
        }
        for (row, half) in (0..).zip(DRIFT) {
            for (x, mut y) in (-half..=half).map(|aside| at(aside, -row)) {
                self.put(x, y, Tile::SNOW);
                // По краям земля бывает ниже: снег лежит до неё.
                while row == 0 && !self.is_solid(x, y + 1) {
                    y += 1;
                    self.put(x, y, Tile::SNOW);
                }
            }
        }
        let x = mouth.x + CHEST;
        let y = i32::from(self.land.surface[x as usize]) - 1;
        let (right, low) = at(RIGHT - 1, DEPTH);
        for cell in [Cell { x, y }, Cell { x: right, y: low }] {
            self.install_chest(cell, &KIT);
        }
    }

    /// Заделать пустоты камнем, а породу не трогать.
    fn stop_holes(&mut self, (left, top): (i32, i32), (right, bottom): (i32, i32)) {
        for y in top..=bottom {
            for x in left..=right {
                if !self.is_solid(x, y) {
                    self.put(x, y, Tile::STONE);
                }
            }
        }
    }

    /// Крышку подняли вместе с Ивой: в ней дыра как раз под гондолу, а над шахтой и на дне стоят опоры.
    pub(super) fn open_shaft(&mut self) {
        let pylons = self.mission.as_ref().and_then(Mission::pylons);
        let Some([top, bottom]) = pylons else {
            return;
        };
        self.put(top.x, top.y + 1, Tile::AIR);
        for pylon in [top, bottom] {
            self.rig(Kind::Pylon, pylon, Vec::new());
        }
        for (item, count) in KIT {
            self.hand_over(Stack::new(item, count));
        }
    }

    /// Лампа фонарщика горит — и видно, что дальше по ходу.
    pub(super) fn light_wick(&mut self) {
        let lamp = self
            .mission
            .as_ref()
            .and_then(|mission| mission.cell_of(Wick));
        if let Some(Cell { x, y }) = lamp {
            self.each_cat(|world| world.reveal_around(x, y, 2 * TALL));
        }
    }

    /// Вторая опора подъёмника. Неподалёку стоит канатка курорта, но трос от люка идёт на дно шахты.
    pub(in crate::world) fn shaft_partner(&self, pylon: Cell) -> Option<Cell> {
        let [top, bottom] = self.mission.as_ref()?.pylons()?;
        match pylon {
            _ if pylon == top => Some(bottom),
            _ if pylon == bottom => Some(top),
            _ => None,
        }
    }

    // ------------------------------------------------------------------ ШАГ

    pub(super) fn tend_mine(&mut self) {
        self.gather_trio();
        self.let_out();
        for station in DEEDS {
            let waits = self
                .running()
                .is_some_and(|mission| mission.is_open(station));
            if waits && self.is_settled(station) {
                self.complete(station);
            }
        }
        self.call_from_below();
    }

    /// Уголёк греется у печки, а Ива с Тишей бегут к люку, когда его нашли.
    fn gather_trio(&mut self) {
        let Some(mission) = &self.mission else {
            return;
        };
        let (Some(stove), Some(lid), Some(mouth)) = (
            mission.place(Stove),
            mission.place(Lid),
            mission.place(Drift),
        ) else {
            return;
        };
        let mut goals = WARM.map(|aside| stove.x() + aside);
        if mission.has(Hark) {
            (goals[1], goals[2]) = (lid.x(), lid.x() - (mouth.x() - lid.x()) * 0.4);
        }
        let party = &mission.party;
        let from = |i: usize| party.get(i).map_or(goals[i], |at: &Vec2| at.x());
        let steps = [0, 1, 2].map(|i| move_toward(from(i), goals[i], CREW * STEP));
        let party = steps.map(|x| self.on_the_road(x)).to_vec();
        debug_assert_eq!(party.len(), TRIO.len());
        if let Some(mission) = &mut self.mission {
            mission.party = party;
        }
    }

    /// Гондола приехала, и котик выходит сам: иначе она постоит и увезёт его обратно.
    fn let_out(&mut self) {
        self.each_cat(|world| {
            let cabin = world.hero.ride.and_then(|id| world.cable.cabin(id));
            if cabin.is_some_and(Cabin::has_arrived) {
                world.alight();
            }
        });
    }

    /// Сделано ли это дело в самом мире.
    fn is_settled(&self, station: Station) -> bool {
        let Some((mission, mouth)) = self.running().and_then(|own| Some((own, own.mouth()?)))
        else {
            return false;
        };
        let awake = || (0..self.players()).filter(|&who| !self.cat(who).is_dead());
        // Сколько клеток от люка вбок и вниз до каждого, кто стоит на своих лапах.
        let stands = |is_there: &dyn Fn(i32, i32) -> bool| {
            let mut cats = awake().map(|who| self.cat(who));
            cats.any(|cat| {
                let (x, y) = cell_of(cat.position);
                cat.ride.is_none() && is_there(x - mouth.x, y - mouth.y)
            })
        };
        match station {
            Hark => stands(&|aside, below| aside.abs() <= DRIFT[0] + 1 && below.abs() <= TALL),
            Drift => self.snow_over(mouth).is_empty(),
            Rope => !self.cable.tied(mouth).is_empty(),
            Cage => self.cable.cabin_on_line(mouth).is_some(),
            Depth => stands(&|aside, below| aside.abs() <= LEVEL && below > DEPTH - TALL),
            Torch => awake().any(|who| {
                let paw = self.bag_of(who).selected_stack().item;
                paw == Item::FLASHLIGHT && mission.is_deep(self.cat(who).position)
            }),
            Rubble => stands(&|aside, below| aside < RUBBLE.0 && below > DEPTH / 2),
            Rise => stands(&|aside, below| aside.abs() <= LEVEL && below <= LID),
            _ => false,
        }
    }

    /// Снег над крышкой люка, который ещё не убрали, сверху вниз.
    fn snow_over(&self, mouth: Cell) -> Vec<Cell> {
        let rows = (0..DRIFT.len() as i32).rev();
        let cells = rows.flat_map(|row| (-LID..=LID).map(move |aside| (aside, -row)));
        let cells = cells.map(|shift| beside(mouth, shift));
        cells.filter(|&Cell { x, y }| self.is_solid(x, y)).collect()
    }

    /// Сколько снега над люком убрали и сколько его было. У стенки — сколько раз она повторила стук.
    pub(super) fn mine_progress(&self, mission: &Mission, station: Station) -> Option<(i32, i32)> {
        let mouth = mission.mouth()?;
        Some(match station {
            Drift => {
                let whole = DRIFT.len() as i32 * (2 * LID + 1);
                let done = mission.has(Drift);
                let left = if done { 0 } else { self.snow_over(mouth).len() };
                (whole - left as i32, whole)
            }
            Wall if mission.has(Wall) => (ECHOES.into(), ECHOES.into()),
            Wall => (mission.mine.echoes.into(), ECHOES.into()),
            _ => return None,
        })
    }

    // ------------------------------------------------------------------ СТУК

    /// Снизу стучат сами: наверху это слышно из-под люка, а в шахте — из-за тёплой стенки.
    fn call_from_below(&mut self) {
        let is_ringing = self.knock.is_ringing();
        let is_near = self.wall_spot().is_some_and(|Cell { x, y }| {
            let wall = center((x, y));
            let mut cats = self.cats();
            cats.any(|cat| cat.position.distance_to(wall) < 16.0 * f64::from(WIDE))
        });
        let Some(mission) = &mut self.mission else {
            return;
        };
        let is_search = mission.is_open(Hark);
        let vigil = &mut mission.mine;
        if is_search {
            vigil.hunt += STEP;
        }
        vigil.wait -= STEP;
        if is_ringing {
            vigil.wait = vigil.wait.max(LISTEN);
        }
        if vigil.wait > 0.0 {
            return;
        }
        vigil.wait = match () {
            () if is_search => SEARCH,
            () if is_near => NEAR,
            () => CALM,
        };
        let mut chime = Chime::call(false);
        chime.caller = Caller::Deep;
        self.start_chime(chime);
    }

    /// Откуда стучат для того, кто в этой точке.
    pub(in crate::world) fn mine_source(&self, at: Vec2) -> Option<Vec2> {
        if let Some(source) = self.letter_source() {
            return Some(source);
        }
        let mission = self.mission.as_ref()?;
        if mission.is_deep(at) {
            return Some(at + (mission.wall()? - at).limit_length(FAINT));
        }
        let mouth = mission.place(Drift)?;
        Some(mouth.offset(0.0, 16.0 * f64::from(UNDER)))
    }

    /// Середина стенки, если до неё дошло дело и котик достаёт: туда и показывает E.
    pub(in crate::world) fn wall_at_hand(&self) -> Option<Cell> {
        let Cell { x, y } = self.wall_spot()?;
        let is_near = center((x, y)).distance_to(self.hero.position) < ARM;
        is_near.then_some(Cell {
            x,
            y: y - CHEST_HIGH,
        })
    }

    /// Вся стенка, по которой стучат: её середина и рамка вокруг.
    pub(in crate::world) fn wall_frame(&self) -> Option<(Vec2, Rect)> {
        const FRAME: Rect = Rect::new(-ARM as f32, -ARM as f32, 2.0 * ARM as f32, 148.0);
        let Cell { x, y } = self.wall_at_hand()?;
        Some((center((x, y)), FRAME))
    }

    /// Где стучат по тёплой стенке: до неё дошло дело.
    pub(in crate::world) fn wall_spot(&self) -> Option<Cell> {
        let mission = self.running()?;
        let is_time = mission.is_open(Wall) || mission.has(Wall);
        mission.mouth()?;
        mission.cell_of(Wall).filter(|_| is_time)
    }

    /// E у стенки: первый удар начинает фразу, остальные ложатся в неё. Пока оттуда отвечают, лапа ждёт.
    pub(in crate::world) fn tap_wall(&mut self) {
        let Some(Cell { x, y }) = self.wall_spot() else {
            return;
        };
        if self.knock.is_answering() {
            return;
        }
        self.strike(Caller::Paw(center((x, y))), Chime::phrase(true));
    }

    /// Стенка повторила то, что стучал котик, и добавила своё.
    pub(in crate::world) fn hear_wall(&mut self) {
        let Some(mission) = self.mission.as_mut().filter(|own| own.is_open(Wall)) else {
            return;
        };
        mission.mine.echoes += 1;
        if mission.mine.echoes < ECHOES {
            self.tell_all(AGAIN);
        } else {
            self.complete(Wall);
        }
    }

    // ------------------------------------------------------------------ КУДА ИДТИ

    /// Куда ведёт стрелка. Дело наверху, а котик внизу, или наоборот — к подъёмнику.
    pub(super) fn mine_arrow(&self, mission: &Mission, station: Station) -> Option<Vec2> {
        if self.hero.ride.is_some() {
            return None;
        }
        let (mouth, pylons) = (mission.mouth()?, mission.pylons()?);
        let is_below = mission.is_deep(self.hero.position);
        let Cell { x, y } = pylons[usize::from(is_below)];
        let lift = center((x, y));
        let middle = |Cell { x, y }: Cell| center((x, y));
        if station == Wall && is_below {
            // Пока оттуда стучат, рамка заслоняла бы круги.
            let is_hidden = self.knock.is_shown() && self.wall_at_hand().is_some();
            return mission.wall().filter(|_| !is_hidden);
        }
        let goal = match station {
            // Сначала ищут на слух.
            Hark if mission.mine.hunt < HUNT => return None,
            Torch if is_below => return None,
            Rope | Cage => return Some(lift),
            Drift => middle(*self.snow_over(mouth).first()?),
            // Камни убраны — теперь на ту сторону.
            Rubble => middle(self.stone_ahead(mouth).unwrap_or_else(|| {
                let beyond = RUBBLE.0 - 1;
                beside(mouth, (beyond, walk(beyond)))
            })),
            station => mission.place(station)?,
        };
        Some(if mission.is_deep(goal) == is_below {
            goal
        } else {
            lift
        })
    }

    /// Ближний к котику камень завала, за который берутся: в двух нижних рядах, верхний раньше.
    fn stone_ahead(&self, mouth: Cell) -> Option<Cell> {
        let mut cells = (RUBBLE.0..=RUBBLE.1).rev().flat_map(|aside| {
            let floor = walk(aside);
            [floor - 1, floor].map(|below| beside(mouth, (aside, below)))
        });
        cells.find(|&Cell { x, y }| self.is_solid(x, y))
    }

    /// Подсказка о том, что происходит прямо сейчас. `None` — хватит слов самой задачи.
    pub(super) fn mine_hint(&self, mission: &Mission) -> Option<&'static str> {
        if let Some(cabin) = self.hero.ride.and_then(|id| self.cable.cabin(id)) {
            return Some(if cabin.is_moving {
                "Едем! Держись и слушай."
            } else {
                "Садись поудобнее: сейчас поедем!"
            });
        }
        let station = mission.errand()?;
        if station == Hark && mission.mine.hunt >= HUNT {
            return Some("Стучат там, куда ведёт стрелка.");
        }
        let (here, place) = (self.hero.position, mission.place(station)?);
        let needs_lift =
            !matches!(station, Rope | Cage) && mission.is_deep(here) != mission.is_deep(place);
        let [top, bottom] = mission.pylons()?;
        let pylon = if mission.is_deep(here) { bottom } else { top };
        let cabin = self.cable.cabin_on_line(top);
        Some(match station {
            _ if needs_lift && cabin.is_some_and(|cabin| cabin.stands_at(pylon)) => {
                "Нажми E у опоры и садись: гондола поедет сама."
            }
            _ if needs_lift && cabin.is_some() => {
                "Гондола на другом конце. Нажми E у опоры — она приедет."
            }
            Wall if mission.mine.echoes > 0 => "Постучи ещё раз, по-другому: в любом ритме!",
            _ => return None,
        })
    }
}
