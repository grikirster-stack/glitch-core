//! Какая схема пригодится двору сейчас (`SchemeAdvice`; docs/logic.md, «Схемы хозяйства»). Тетрадь длинная, и
//! ребёнок не угадает, что двору поможет страница 12: в 18 дневниках игры (23.12.2026) нет ни одного огонька, хотя
//! стояли три удочки, копилки и ящик заказа. Советник смотрит на постройки котика и называет страницу и причину:
//! рыбы мало — «Пруд дышит», копилку обокрали — «Копилка под замком». Схема уже стоит — совета нет.

use super::super::{
    worm::{Lack, Mood},
    GameWorld,
};
use crate::{
    beams::STEPS,
    body::cell_of,
    catalog::{balance::BEAM_LEN, Item, Machine as Kind, Tile},
    scheme::{Scheme, PAGES},
    terrain::{HEIGHT, WIDTH},
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};

/// Столько советов показывает тетрадь: больше — снова длинный список.
const MOST: usize = 3;
/// Датчик охраны или пульт ближе стольких клеток — место уже под присмотром.
const NEAR: i32 = 10;
/// Глубже стольких клеток от поверхности заводному шахтёру есть что копать.
const DEEP: i32 = 25;
/// Столько камня для груза стоит поручить котику: одна установка приносит 34–39 (сценарий clockwork_mine).
const CARGO_STONE: u32 = 30;
/// Сундук с заказанным товаром не дальше стольких клеток от ящика: есть что возить.
const HAUL_NEAR: i32 = 24;
/// Режимы датчика.
const ENEMY: u8 = 2;
const BOX: u8 = 3;
const STRANGER: u8 = 4;
const LOW: u8 = 5;
const RACE: u8 = 6;
/// Вплотную: слева, справа, сверху и снизу (`BeamSensor.SIDES`).
const SIDES: [(i32, i32); 4] = [(-1, 0), (1, 0), (0, -1), (0, 1)];

/// Совет двору.
#[derive(Clone, Debug, PartialEq)]
pub struct Advice {
    /// Страница тетради.
    pub page: usize,
    /// Что не так — строка для тетради и ленты.
    pub why: String,
    /// Постройка, к которой схему стоит пристроить. `None` — схема встанет рядом с котиком.
    pub cell: Option<Cell>,
    /// Сказать и в ленте. Тихие советы — только в тетради.
    pub is_loud: bool,
}

impl Advice {
    pub fn title(&self) -> &'static str {
        PAGES[self.page].title
    }
}

/// Свои постройки, на которые смотрят советы.
#[derive(Default)]
struct Yard {
    rods: Vec<usize>,
    pails: Vec<usize>,
    boxes: Vec<usize>,
    benches: Vec<usize>,
    stalls: Vec<usize>,
    burrows: Vec<usize>,
    /// Эти — чьи угодно.
    consoles: Vec<usize>,
    stores: Vec<usize>,
    burners: Vec<usize>,
    ovens: Vec<usize>,
    lamps: Vec<usize>,
}

fn apart(a: Cell, b: Cell) -> i32 {
    (a.x - b.x).abs().max((a.y - b.y).abs())
}

impl GameWorld {
    /// Советы котику, чей ход, важные первыми (`SchemeAdvice.picks`). В мастерской и в главе их нет.
    pub fn scheme_advice(&self) -> Vec<Advice> {
        let mut out = Vec::new();
        if self.is_workshop() || self.is_story() {
            return out;
        }
        let yard = self.advice_yard();
        self.advise_pond(&mut out, &yard);
        self.advise_lock(&mut out, &yard);
        self.advise_full(&mut out, &yard);
        self.advise_order(&mut out, &yard);
        self.advise_bake(&mut out, &yard);
        self.advise_race(&mut out, &yard);
        self.advise_call(&mut out, &yard);
        self.advise_feed(&mut out, &yard);
        self.advise_burn(&mut out, &yard);
        self.advise_miner(&mut out, &yard);
        self.advise_night(&mut out, &yard);
        self.advise_answer(&mut out, &yard);
        out.truncate(MOST);
        out
    }

    /// Совет для этой страницы. `None` — её сейчас не советуют.
    pub fn advice_of(&self, page: usize) -> Option<Advice> {
        let mut advice = self.scheme_advice().into_iter();
        advice.find(|advice| advice.page == page)
    }

    /// Совет о такой схеме: она — готовая страница тетради, и её сейчас советуют.
    pub(super) fn advice_for(&self, scheme: &Scheme) -> Option<Advice> {
        let mut advice = self.scheme_advice().into_iter();
        advice.find(|advice| PAGES[advice.page].scheme() == *scheme)
    }

    /// Постройка, о которой совет: она уже стоит, схема встанет к ней, и второй такой не нужно (`SchemeBook.standing`).
    pub fn standing(&self, advice: &Advice) -> Option<Item> {
        let cell = advice.cell?;
        self.buildings[self.building_at(cell)?].kind.item()
    }

    /// Свои постройки двора по видам (`_yard`). Ничья копилка — не хозяйство котика, а чужой двор на карте.
    fn advice_yard(&self) -> Yard {
        let mut yard = Yard::default();
        for (i, building) in self.buildings.iter().enumerate() {
            let is_own = self.owner(i) == Some(self.uid);
            let list = match building.kind {
                Kind::Rod if is_own => &mut yard.rods,
                Kind::Pail if is_own => &mut yard.pails,
                Kind::OrderBox if is_own => &mut yard.boxes,
                Kind::Bench if is_own => &mut yard.benches,
                Kind::Stall if is_own => &mut yard.stalls,
                Kind::WormBurrow if is_own => &mut yard.burrows,
                Kind::Clockwork => &mut yard.consoles,
                Kind::Accumulator => &mut yard.stores,
                Kind::Burner => &mut yard.burners,
                Kind::Oven => &mut yard.ovens,
                Kind::SignalLamp => &mut yard.lamps,
                _ => continue,
            };
            list.push(i);
        }
        yard
    }

    /// Добавить совет, если такая страница есть и её блоки не под закрытым чертежом (`_add`, `open_to_build`).
    fn advise(
        &self,
        out: &mut Vec<Advice>,
        title: &str,
        why: String,
        cell: Option<Cell>,
        is_loud: bool,
    ) {
        let Some(page) = PAGES.iter().position(|page| page.title == title) else {
            return;
        };
        let known = self.known();
        let needs = PAGES[page].scheme().needs(&self.catalog);
        if needs.iter().all(|&(item, _)| known.has_blueprint(item)) {
            out.push(Advice {
                page,
                why,
                cell,
                is_loud,
            });
        }
    }

    /// Стоит ли вплотную к клетке датчик в этом режиме (`_sensed`).
    fn is_sensed(&self, Cell { x, y }: Cell, mode: u8) -> bool {
        SIDES.iter().any(|&(dx, dy)| {
            self.is_sensor(
                Cell {
                    x: x + dx,
                    y: y + dy,
                },
                mode,
            )
        })
    }

    fn is_sensor(&self, cell: Cell, mode: u8) -> bool {
        let sensor = self.building_at(cell);
        sensor.is_some_and(|i| {
            self.buildings[i].kind == Kind::Sensor && self.beams.placed()[i].dir == mode
        })
    }

    /// Чей-то он, кроме котика: такой пульт или лампа — не его забота. Ничьи и поставленные хозяином мира в одиночной
    /// игре — его.
    fn is_others(&self, i: usize) -> bool {
        let builder = self.buildings[i].builder;
        builder != self.uid && (builder > 0 || self.uid > 0)
    }

    /// Рыбы осталась треть: рыбаки выбирают пруд быстрее, чем он растёт. Одному рыбаку в здоровом пруду схема
    /// ничего не даёт (ADR-0036), и её не советуют.
    fn advise_pond(&self, out: &mut Vec<Advice>, yard: &Yard) {
        let hired = |i: usize| {
            self.workplace(i)
                .is_some_and(|place| place.worker.is_some())
        };
        let rod = yard
            .rods
            .iter()
            .find(|&&i| hired(i) && self.is_overfished(i));
        let Some((&i, rod)) = rod.and_then(|i| Some((i, self.rod(*i)?))) else {
            return;
        };
        let why = format!(
            "Рыбы в пруду мало: {} из {}. Пусть подрастёт.",
            rod.fish, rod.cap
        );
        self.advise(out, "Пруд дышит", why, Some(self.buildings[i].cell), true);
    }

    /// Из копилки таскают рыбок, а замка нет.
    fn advise_lock(&self, out: &mut Vec<Advice>, yard: &Yard) {
        let day = self.clock.day;
        let robbed = |i: usize| {
            self.pail(i)
                .map_or((0, 0), |pail| (pail.robbed_tonight(day), pail.fish))
        };
        let mut worst: Option<usize> = None;
        for &i in yard.pails.iter().filter(|&&i| !self.is_pail_guarded(i)) {
            if worst.is_none_or(|worst| robbed(i) > robbed(worst)) {
                worst = Some(i);
            }
        }
        let Some(worst) = worst else {
            return;
        };
        let [now, was] = self.pail_losses(self.uid);
        let lost = i64::from(robbed(worst).0).max(now).max(was);
        if lost > 0 {
            let why = format!("Из копилки унесли рыбок: {lost}. Замок отдаст меньше.");
            self.advise(
                out,
                "Копилка под замком",
                why,
                Some(self.buildings[worst].cell),
                true,
            );
        }
    }

    /// Копилка под лучом или рядом датчик охраны — своя схема у неё уже есть.
    fn is_pail_guarded(&self, i: usize) -> bool {
        if self.is_pail_locked(i) {
            return true;
        }
        let Cell { x, y } = self.buildings[i].cell;
        let around = (-NEAR..=NEAR).flat_map(|dy| {
            (-NEAR..=NEAR).map(move |dx| Cell {
                x: x + dx,
                y: y + dy,
            })
        });
        let mut guards =
            around.filter(|&cell| self.is_sensor(cell, ENEMY) || self.is_sensor(cell, STRANGER));
        guards.next().is_some()
    }

    fn advise_full(&self, out: &mut Vec<Advice>, yard: &Yard) {
        let full = |i: usize| self.pail(i).is_some_and(|pail| pail.room() == 0);
        let pail = yard
            .pails
            .iter()
            .find(|&&i| full(i) && !self.is_sensed(self.buildings[i].cell, BOX));
        if let Some(&i) = pail {
            let why = "Копилка полна: новый улов класть некуда.".into();
            self.advise(
                out,
                "Копилка полна",
                why,
                Some(self.buildings[i].cell),
                true,
            );
        }
    }

    /// Заказ не набран: верстак делает заказанное — зовём к нему работника; товар лежит в сундуке рядом, а носильщика
    /// у ящика нет — вещи возит заводной котик.
    fn advise_order(&self, out: &mut Vec<Advice>, yard: &Yard) {
        let known = self.known();
        let makes = |item: Item| {
            let recipe = self.catalog.recipe_of(item, &known);
            recipe.is_some_and(|recipe| self.catalog.unlocked(recipe, &known))
        };
        for &i in &yard.boxes {
            let building = &self.buildings[i];
            if !building.is_short() || self.is_sensed(building.cell, LOW) {
                continue;
            }
            if let Some(&bench) = yard.benches.first().filter(|_| self.asks(i, makes)) {
                let why = "Заказ не набран. Луч позовёт работника к верстаку.".into();
                return self.advise(
                    out,
                    "Заказ зовёт",
                    why,
                    Some(self.buildings[bench].cell),
                    true,
                );
            }
            let has_porter = self
                .workplace(i)
                .is_some_and(|place| place.worker.is_some());
            if !has_porter && self.asks(i, |item| self.is_stocked(i, item)) {
                let why = "Заказ не набран. Пусть вещи возит заводной котик.".into();
                return self.advise(out, "Заводной подвоз", why, Some(building.cell), true);
            }
        }
    }

    /// Есть ли в ящике ненабранная строка хозяина, для вещи которой верно `fits` (`_asks`).
    fn asks(&self, i: usize, fits: impl Fn(Item) -> bool) -> bool {
        let building = &self.buildings[i];
        let rows = building
            .orders()
            .into_iter()
            .flat_map(|orders| orders.rows.iter().flatten());
        let mut own = rows.filter(|row| !row.auto);
        own.any(|row| building.count_of(row.item) < row.count && fits(row.item))
    }

    /// Лежит ли вещь в своём сундуке недалеко от ящика (`_stocked`).
    fn is_stocked(&self, at: usize, item: Item) -> bool {
        let near = self.buildings[at].cell;
        self.buildings.iter().any(|building| {
            let chest = building
                .chest
                .as_ref()
                .filter(|_| building.kind == Kind::Chest);
            let is_own = chest.is_some_and(|chest| chest.owner == Some(self.uid))
                && !self.is_treasure(building.cell);
            is_own && apart(building.cell, near) <= HAUL_NEAR && building.count_of(item) > 0
        })
    }

    /// Заказаны пироги, печка своя, а пульта заводного котика рядом нет — плоды в неё носит сам хозяин. Готовые пироги
    /// лежат в сундуке — их дело возить, а не печь.
    fn advise_bake(&self, out: &mut Vec<Advice>, yard: &Yard) {
        let pies = |item: Item| matches!(item, Item::PIE | Item::APPLE_PIE);
        let asked = yard.boxes.iter().any(|&i| {
            self.buildings[i].is_short()
                && self.asks(i, |item| pies(item) && !self.is_stocked(i, item))
        });
        if !asked {
            return;
        }
        for &oven in yard.ovens.iter().filter(|&&oven| self.is_own_station(oven)) {
            let cell = self.buildings[oven].cell;
            let served = yard
                .consoles
                .iter()
                .any(|&i| apart(self.buildings[i].cell, cell) <= NEAR);
            if !served {
                let why = "Пироги не набраны. Плоды в печку отнесёт заводной котик.".into();
                return self.advise(out, "Заводная пекарня", why, Some(cell), true);
            }
        }
    }

    fn advise_race(&self, out: &mut Vec<Advice>, yard: &Yard) {
        let uid = self.uid;
        let Some(&stall) = yard.stalls.first() else {
            return;
        };
        if !self.takes_part(uid) || !self.is_behind(uid) {
            return;
        }
        let mut racing = self.buildings.iter().enumerate();
        let has_sensor = racing.any(|(i, building)| {
            building.kind == Kind::Sensor
                && self.beams.placed()[i].dir == RACE
                && building.builder == uid
        });
        if !has_sensor {
            let why = "Ты отстаёшь на ярмарке. Луч позовёт продавца сразу.".into();
            self.advise(
                out,
                "Соперник впереди",
                why,
                Some(self.buildings[stall].cell),
                true,
            );
        }
    }

    /// Свой заводной шахтёр докопал и стоит, а датчика у его сундука нет: котик об этом не узнает.
    fn advise_call(&self, out: &mut Vec<Advice>, yard: &Yard) {
        for &i in yard.consoles.iter().filter(|&&i| !self.is_others(i)) {
            let chest = self
                .console_chest(i)
                .filter(|&chest| self.buildings[chest].kind == Kind::Chest);
            let Some(chest) = chest.filter(|&chest| self.waits_with_ore(i, chest)) else {
                continue;
            };
            let cell = self.buildings[chest].cell;
            if !self.is_sensed(cell, BOX) {
                let why = "Заводной котик докопал: забери руду. Датчик позовёт сам.".into();
                return self.advise(out, "Шахтёр зовёт", why, Some(cell), true);
            }
        }
    }

    /// Свой червь спит голодный, а раздатчика у его кормушки нет.
    fn advise_feed(&self, out: &mut Vec<Advice>, yard: &Yard) {
        for &home in &yard.burrows {
            let worm = self.burrow(home).and_then(|burrow| burrow.worm.as_ref());
            let is_hungry =
                worm.is_some_and(|worm| worm.mood == Mood::Sleeps && worm.lack == Some(Lack::Food));
            let Some(bowl) = self.worm_feeder(home).filter(|_| is_hungry) else {
                continue;
            };
            let cell = self.buildings[bowl].cell;
            if !self.has_dispenser(cell) {
                let why = "Червь спит голодный. Лакомства даст раздатчик.".into();
                return self.advise(out, "Червь сыт", why, Some(cell), true);
            }
        }
    }

    /// Есть ли у клетки раздатчик: его сундук пуст — это забота хозяина, а не новой схемы (`_served`).
    fn has_dispenser(&self, Cell { x, y }: Cell) -> bool {
        let around = (-2..=2).flat_map(|dy| {
            (-2..=2).map(move |dx| Cell {
                x: x + dx,
                y: y + dy,
            })
        });
        let mut around = around.filter_map(|cell| self.building_at(cell));
        around.any(|i| self.buildings[i].kind == Kind::Dispenser)
    }

    /// Своя горелка днём под небом жжёт топливо, а луч её никому не нужен.
    fn advise_burn(&self, out: &mut Vec<Advice>, yard: &Yard) {
        if self.clock.is_night() {
            return;
        }
        for &i in &yard.burners {
            let cell = self.buildings[i].cell;
            let is_wasted = self.paper_flame(i) != 0 && self.is_own_station(i);
            if is_wasted && self.has_sky_over(cell) && self.shines_idle(i) {
                let why = "Горелка жжёт топливо и днём. Луч огонька включит её на ночь.".into();
                return self.advise(out, "Горелка на ночь", why, Some(cell), true);
            }
        }
    }

    /// Над клеткой одно небо (`Ember.sky_over`).
    fn has_sky_over(&self, Cell { x, y }: Cell) -> bool {
        let inside = (0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y);
        inside && (0..y).all(|above| !self.cells.solid(self.cells.tile(x, above)))
    }

    /// Луч горелки никуда не ведёт: на первой же преграде нет ни постройки, ни двери (`_shines_idle`).
    fn shines_idle(&self, i: usize) -> bool {
        let (right, down) = STEPS[usize::from(self.beams.placed()[i].dir & 7)];
        let Cell { mut x, mut y } = self.buildings[i].cell;
        for _ in 0..BEAM_LEN {
            (x, y) = (x + right, y + down);
            if !(0..WIDTH as i32).contains(&x) || !(0..HEIGHT as i32).contains(&y) {
                return true;
            }
            let tile = Tile(self.cells.tile(x, y));
            if self.building_at(Cell { x, y }).is_some()
                || matches!(tile, Tile::LIGHT_DOOR | Tile::LIGHT_DOOR_OPEN)
            {
                return false;
            }
            if self.cells.solid(tile.0) {
                return true;
            }
        }
        true
    }

    /// Котик глубоко под землёй, а пульта рядом нет.
    fn advise_miner(&self, out: &mut Vec<Advice>, yard: &Yard) {
        let (x, y) = cell_of(self.hero.position);
        let Some(&ground) = usize::try_from(x)
            .ok()
            .and_then(|x| self.land.surface.get(x))
        else {
            return;
        };
        let at = Cell { x, y };
        let is_watched = yard
            .consoles
            .iter()
            .any(|&i| apart(self.buildings[i].cell, at) <= NEAR * 2);
        if y - i32::from(ground) < DEEP || is_watched {
            return;
        }
        let stone = self.stone_to_dig();
        let why = if stone >= CARGO_STONE {
            format!("На груз не хватает камня: {stone}. Котик накопает его сам.")
        } else {
            "Ты глубоко: тут много руды, и котик накопает её сам.".into()
        };
        self.advise(out, "Заводной шахтёр", why, None, true);
    }

    /// Сколько камня ещё нужно грузу и нет на складе (`Voyage.cargo_to_dig`).
    fn stone_to_dig(&self) -> u32 {
        if self.voyage.board.is_none() || self.is_loaded() {
            return 0;
        }
        let line = self
            .voyage
            .cargo
            .iter()
            .find(|line| line.item == Item::STONE);
        line.map_or(0, |line| line.need.saturating_sub(line.have))
    }

    /// Верстак с работником ночью стоит. Совет тихий: ночная смена — на любителя.
    fn advise_night(&self, out: &mut Vec<Advice>, yard: &Yard) {
        let hired = |i: &&usize| {
            self.workplace(**i)
                .is_some_and(|place| place.worker.is_some())
        };
        let Some(&bench) = yard.benches.iter().find(hired) else {
            return;
        };
        let cell = self.buildings[bench].cell;
        if yard
            .stores
            .iter()
            .all(|&i| apart(self.buildings[i].cell, cell) > NEAR)
        {
            let why = "Ночью верстак стоит. Накопленное солнце его разбудит.".into();
            self.advise(out, "Ночная смена", why, Some(cell), false);
        }
    }

    /// Снизу стучат, и у котика стоит своя цветная лампа, а позвать ею он не пробовал. Лампа между двух пианино —
    /// схема уже стоит и ждёт вечера. Совет тихий: это история, а не дело двора.
    fn advise_answer(&self, out: &mut Vec<Advice>, yard: &Yard) {
        if !self.lamp_waits() {
            return;
        }
        let is_piano = |cell: Cell| {
            self.building_at(cell)
                .is_some_and(|i| self.buildings[i].kind == Kind::Piano)
        };
        let mut is_mine = false;
        for &i in yard.lamps.iter().filter(|&&i| !self.is_others(i)) {
            let Cell { x, y } = self.buildings[i].cell;
            if is_piano(Cell { x: x - 1, y }) && is_piano(Cell { x: x + 1, y }) {
                return;
            }
            is_mine = true;
        }
        if is_mine {
            let why = "Снизу слышат стук. А видят ли они свет? Мигни лампой!".into();
            self.advise(out, "Отзовись!", why, None, false);
        }
    }
}
