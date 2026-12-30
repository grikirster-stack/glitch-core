//! Постройки, которые светят и кормят лучи: что они делают за шаг игры. Правила — `_process`
//! их скриптов в scripts/machines.

use super::{
    clock::STEP,
    fair,
    work::{Job, Pad, Rod},
    Barrel, Bud, Building, Burrow, Cauldron, Console, Dispenser, Feeder, FlowerLamp, GameWorld,
    Keeper, Launcher, Oven, Pail, Piano, Press, Siren, SporeBed, Workplace,
};
use crate::{
    beams::{Device, BLUE, GREEN, RED, WHITE},
    body::center,
    catalog::{
        balance::{
            ACCUMULATOR_CAP, BARREL_CAP, BUTTON_SECONDS, DYNAMITE_PER_FRAME, EMBER_COAL_SECONDS,
            EMBER_FUEL_MAX, FLOWER_LAMP_LIGHT, FLOWER_LAMP_RADIUS, FUEL, LENS_MUL,
            LENS_RADIUS_BONUS, LENS_WHITE_RADIUS, LIGHT_BUD_LIGHT, LIGHT_BUD_RADIUS,
            PHAROS_BLUE_RADIUS, PHAROS_BLUE_STUN_PERIOD, PHAROS_DOME_DOWN, PHAROS_DOME_HP,
            PHAROS_DOME_RADIUS, PHAROS_GREEN_HEAL, PHAROS_GREEN_PERIOD, PHAROS_GREEN_RADIUS,
            PHAROS_HP, PHAROS_LURE_HP, PHAROS_RED_PERIOD, PHAROS_WHITE_PERIOD, PHAROS_WHITE_RADIUS,
            PHAROS_YELLOW_POWER, SENSOR_RANGE, SIGNAL_LAMP_LIGHT, SIGNAL_LAMP_RADIUS,
        },
        Catalog, Item, Machine as Kind, Tile,
    },
    godot::Variant,
    inventory::Stack,
    knock::Blinks,
    light::{Light, LightId, RADIUS, RADIUS_PER_POWER},
    math::Vec2,
    state::State,
    terrain::WIDTH,
    worldgen::Cell,
};
use alloc::{boxed::Box, vec::Vec};

const CYAN: u8 = GREEN | BLUE;
pub(super) const MAGENTA: u8 = RED | BLUE;
const YELLOW: u8 = RED | GREEN;

/// Секунды между взглядами на небо и в соседние сундуки, у датчика и у плитки.
const SKY_PERIOD: f64 = 0.5;
const PULL_PERIOD: f64 = 1.0;
const SENSOR_PERIOD: f64 = 0.25;
const PLATE_PERIOD: f64 = 0.1;
/// Больше топлива в горелку не влезает.
const FUEL_MAX: u32 = 12;
/// Соседи по порядку, в котором у них ищут топливо.
const SIDES: [(i32, i32); 4] = [(1, 0), (0, 1), (-1, 0), (0, -1)];

/// Руда, которую белый маяк показывает сквозь породу, а крот чует.
pub(super) const ORES: [Tile; 7] = [
    Tile::COAL_ORE,
    Tile::COPPER_ORE,
    Tile::IRON_ORE,
    Tile::CRYSTAL_ORE,
    Tile::SCRAP_ORE,
    Tile::LIGHT_CRYSTAL,
    Tile::SULFUR_ORE,
];

/// Состояние постройки между шагами. Что она делает с лучом, хранят `Beams`.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub enum Work {
    /// Система этого вида ещё не перенесена, постройка стоит.
    #[default]
    Idle,
    Burner(Burner),
    Ember(Ember),
    Collector(Sky),
    Accumulator,
    /// Сколько секунд кнопка ещё нажата.
    Button(f64),
    /// Когда плитка и датчик проверят своё условие.
    Plate(f64),
    Sensor(f64),
    /// Цвет сигнальной лампы и её мигание: в нём узнают позывной.
    Lamp(u8, Option<LightId>, Blinks),
    Pharos(Pharos),
    SporeBed(SporeBed),
    Press(Press),
    Barrel(Barrel),
    Bud(Bud),
    FlowerLamp(FlowerLamp),
    Dispenser(Dispenser),
    Launcher(Launcher),
    Piano(Piano),
    Siren(Siren),
    Oven(Oven),
    Cauldron(Cauldron),
    Place(Box<Workplace>),
    Pail(Pail),
    Mail(Pad),
    Statue(super::Statue),
    Charge(super::Charge),
    Goal(super::Score),
    Hoop(super::Score),
    Burrow(Box<Burrow>),
    Feeder(Feeder),
    Console(Box<Console>),
    Keeper(Box<Keeper>),
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Burner {
    /// Топка в порядке загрузки, горит первая стопка.
    pub fuel: Vec<Stack>,
    /// Сколько секунд ещё горит начатая единица и какого цвета её пламя.
    pub left: f64,
    pub color: u8,
    pub enabled: bool,
    pull: f64,
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Ember {
    /// Уголь в топке, кроме того, что горит.
    pub coal: i32,
    pub left: f64,
    sky: Sky,
    pull: f64,
}

/// Открыто ли небо над постройкой и когда проверить снова.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Sky {
    pub open: bool,
    wait: f64,
}

/// Маяк.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Pharos {
    pub color: u8,
    pub lens: bool,
    /// Прожектор погашен рукой.
    pub lamp_off: bool,
    /// Купол голубого: держится ли, сколько ещё примет и через сколько вернётся.
    pub dome_up: bool,
    pub dome_hp: f64,
    dome_wait: f64,
    /// Какая по счёту картина лучей дала маяку нынешний цвет.
    pub(super) since: u64,
    heal: f64,
    reveal: f64,
    /// Красный: через сколько секунд выстрелит и посмотрит, есть ли в кого, и сколько раз стрелял.
    pub(super) aim: f64,
    pub(super) scan: f64,
    pub(super) shots: i64,
    /// Синий: через сколько секунд заморозит.
    frost: f64,
    light: Option<LightId>,
}

/// Часы, которые срабатывают раз в `period`.
pub(super) fn tick(wait: &mut f64, period: f64) -> bool {
    *wait -= STEP;
    let due = *wait <= 0.0;
    if due {
        *wait = period;
    }
    due
}

/// Цвет пламени. 0 — вещь не горит.
pub(super) fn flame(item: Item) -> u8 {
    match item {
        Item::COAL => RED,
        Item::COPPER_ORE => GREEN,
        Item::CRYSTAL => BLUE,
        _ => 0,
    }
}

impl Work {
    /// Состояние из записи постройки (`load_state`).
    pub(super) fn read(kind: Kind, saved: &Variant, catalog: &Catalog, open: bool) -> Self {
        if let Some(place) = Workplace::read(kind, saved, catalog) {
            return Self::Place(Box::new(place));
        }
        let sky = Sky { open, wait: 0.0 };
        let color = (saved.int("color", 0) & 7) as u8;
        let left = saved.float("burn_left", 0.0);
        match kind {
            Kind::Burner => {
                let fuel = saved.list("fuel").iter().map(super::stack);
                Self::Burner(Burner {
                    fuel: fuel.filter(|stack| flame(stack.item) != 0).collect(),
                    left,
                    color,
                    enabled: saved.flag("enabled", true),
                    pull: 0.0,
                })
            }
            Kind::Ember => Self::Ember(Ember {
                coal: saved.int("coal", 0).clamp(0, EMBER_FUEL_MAX.into()) as i32,
                left: left.max(0.0),
                sky,
                pull: 0.0,
            }),
            Kind::Collector => Self::Collector(sky),
            Kind::Accumulator => Self::Accumulator,
            Kind::Button => Self::Button(saved.float("hold_left", 0.0).max(0.0)),
            Kind::Plate => Self::Plate(0.0),
            Kind::Sensor => Self::Sensor(0.0),
            Kind::SignalLamp => Self::Lamp(0, None, Blinks::default()),
            Kind::Pharos => Self::Pharos(Pharos {
                color,
                lens: saved.flag("lens", false),
                lamp_off: saved.flag("lamp_off", false),
                dome_up: saved.flag("dome_up", true),
                dome_hp: saved.float("dome_hp", PHAROS_DOME_HP),
                dome_wait: saved.float("dome_down", 0.0),
                since: 0,
                heal: saved.float("heal_t", 0.0),
                reveal: saved.float("white_t", 0.0),
                aim: saved.float("cooldown", PHAROS_RED_PERIOD),
                scan: 0.0,
                shots: saved.int("shots", 0),
                frost: saved.float("frost_t", 0.0),
                light: None,
            }),
            Kind::SporeBed => Self::SporeBed(SporeBed::read(saved)),
            Kind::Press => Self::Press(Press::read(saved)),
            Kind::Barrel => Self::Barrel(Barrel::read(saved)),
            Kind::LightBud => Self::Bud(Bud::read(saved)),
            Kind::FlowerLamp => Self::FlowerLamp(FlowerLamp::read(saved)),
            Kind::Dispenser => Self::Dispenser(Dispenser::read(saved)),
            Kind::Launcher => Self::Launcher(Launcher::read(saved)),
            Kind::Piano => Self::Piano(Piano::read(saved)),
            Kind::Siren => Self::Siren(Siren::read(saved)),
            Kind::Oven => Self::Oven(Oven::read(saved)),
            Kind::Cauldron => Self::Cauldron(Cauldron::read(saved)),
            Kind::Pail => Self::Pail(Pail::read(saved)),
            Kind::Mail => Self::Mail(Pad::read(saved)),
            Kind::Statue => Self::Statue(super::Statue::read(saved)),
            Kind::Dynamite | Kind::AtomBomb => Self::Charge(super::Charge::read(kind, saved)),
            Kind::Goal => Self::Goal(super::Score::read(saved)),
            Kind::Hoop => Self::Hoop(super::Score::read(saved)),
            Kind::WormBurrow => Self::Burrow(Box::new(Burrow::read(saved))),
            Kind::WormFeeder => Self::Feeder(Feeder::read(saved)),
            Kind::Clockwork => Self::Console(Box::new(Console::read(saved, catalog))),
            Kind::KeeperPost => Self::Keeper(Box::new(Keeper::read(saved))),
            _ => Self::Idle,
        }
    }

    /// Доля готовности у тех, кто её считает.
    pub(super) fn progress(&self) -> Option<f64> {
        match self {
            Self::SporeBed(bed) => Some(bed.progress()),
            Self::Press(press) => Some(press.progress()),
            Self::Bud(bud) => Some(bud.grow),
            Self::Oven(oven) => oven.progress(),
            Self::Cauldron(cauldron) => cauldron.progress(),
            Self::Place(place) => place.has_catch().then_some(0.0),
            Self::Keeper(keeper) => Some(keeper.progress),
            _ => None,
        }
    }

    /// Дописать состояние в запись постройки (`save_state`). `day` — какой сегодня день.
    pub(super) fn save(&self, file: &mut Variant, day: i64) {
        match self {
            Self::Burner(burner) => {
                let fuel = burner.fuel.iter().map(super::save_stack);
                file.set("fuel", fuel.collect::<Variant>());
                file.set("burn_left", burner.left);
                file.set("color", burner.color);
                file.set("enabled", burner.enabled);
            }
            Self::Ember(ember) => {
                file.set("coal", ember.coal);
                file.set("burn_left", ember.left);
            }
            Self::Button(left) => file.set("hold_left", *left),
            Self::Pharos(pharos) => {
                file.set("color", pharos.color);
                file.set("lens", pharos.lens);
                file.set("lamp_off", pharos.lamp_off);
                file.set("dome_up", pharos.dome_up);
                file.set("dome_hp", pharos.dome_hp);
                file.set("dome_down", pharos.dome_wait);
                file.set("heal_t", pharos.heal);
                file.set("white_t", pharos.reveal);
                file.set("cooldown", pharos.aim);
                file.set("shots", pharos.shots);
                file.set("frost_t", pharos.frost);
            }
            Self::SporeBed(bed) => bed.save(file),
            Self::Press(press) => press.save(file),
            Self::Barrel(barrel) => file.set("water", barrel.water),
            Self::Bud(bud) => bud.save(file),
            Self::FlowerLamp(lamp) => file.set("petal", lamp.petal),
            Self::Dispenser(dispenser) => {
                file.set_or_drop("gift", dispenser.gift.then_some(true));
            }
            Self::Siren(siren) => siren.save(file),
            Self::Oven(oven) => oven.save(file),
            Self::Cauldron(cauldron) => cauldron.save(file),
            Self::Place(place) => place.save(file, day),
            Self::Pail(pail) => pail.save(file),
            Self::Mail(pad) => pad.save(file),
            Self::Statue(s) => s.save(file),
            Self::Charge(charge) => charge.save(file),
            Self::Goal(score) | Self::Hoop(score) => score.save(file),
            Self::Burrow(home) => home.save(file),
            Self::Feeder(feeder) => feeder.save(file),
            Self::Console(console) => console.save(file),
            Self::Keeper(keeper) => keeper.save(file),
            // Остальное о них знает запись в `Beams`.
            Self::Idle
            | Self::Collector(_)
            | Self::Accumulator
            | Self::Plate(_)
            | Self::Sensor(_)
            | Self::Launcher(_)
            | Self::Piano(_)
            | Self::Lamp(..) => {}
        }
    }

    /// Лампа, которую постройка держит в клетке. Её гасят, когда постройку снимают.
    pub(super) fn take_light(&mut self) -> Option<LightId> {
        match self {
            Self::Lamp(_, light, _) => light.take(),
            Self::Pharos(pharos) => pharos.light.take(),
            Self::Bud(bud) => bud.light.take(),
            Self::FlowerLamp(lamp) => lamp.light.take(),
            Self::Place(place) => match &mut place.job {
                Job::Guard(guard) => guard.light.take(),
                _ => None,
            },
            _ => None,
        }
    }
}

/// Сколько секунд горит одна такая вещь. Ноль — это не топливо.
fn burn_time(item: Item) -> f64 {
    let known = FUEL.iter().find(|(fuel, _)| *fuel == item);
    known.map_or(0.0, |&(_, time)| time)
}

impl Burner {
    pub(super) fn units(&self) -> u32 {
        self.fuel.iter().map(|stack| stack.count).sum()
    }

    /// Начать следующую единицу топлива.
    fn ignite(&mut self) {
        if self.left > 0.0 {
            return;
        }
        let Some(first) = self.fuel.first_mut() else {
            self.color = 0;
            return;
        };
        let item = first.take(1).item;
        if first.is_empty() {
            self.fuel.remove(0);
        }
        (self.left, self.color) = (burn_time(item), flame(item));
    }

    /// Пламя погасло, и одной единицы топлива как не было.
    pub(super) fn snuff(&mut self) {
        (self.left, self.color) = (0.0, 0);
        if let Some(first) = self.fuel.first_mut() {
            first.take(1);
            if first.is_empty() {
                self.fuel.remove(0);
            }
        }
    }

    pub(super) fn flame(&self) -> u8 {
        if self.enabled && self.left > 0.0 {
            self.color
        } else {
            0
        }
    }

    /// Топка пуста, и пламя догорело: гореть нечему, включена горелка или нет.
    pub fn is_out(&self) -> bool {
        self.left <= 0.0 && self.fuel.is_empty()
    }

    /// Годится ли вещь в топку.
    pub fn burns(&self, item: Item) -> bool {
        flame(item) != 0
    }

    /// Вынуть другое топливо и погасить пламя другого цвета. `None` — вынимать нечего.
    pub(super) fn make_room(&mut self, item: Item) -> Option<Vec<Stack>> {
        let alien = self.left > 0.0 && ![0, flame(item)].contains(&self.color);
        if !alien && self.fuel.iter().all(|stack| stack.item == item) {
            return None;
        }
        (self.left, self.color) = (0.0, 0);
        let fuel = core::mem::take(&mut self.fuel).into_iter();
        let (same, other) = fuel.partition(|stack| stack.item == item);
        self.fuel = same;
        Some(other)
    }

    /// Подбросить топливо. Возвращает, сколько влезло.
    fn add(&mut self, parcel: Stack) -> u32 {
        let taken = parcel.count.min(FUEL_MAX.saturating_sub(self.units()));
        if flame(parcel.item) == 0 || taken == 0 {
            return 0;
        }
        match self.fuel.iter_mut().find(|stack| stack.item == parcel.item) {
            Some(stack) => stack.count += taken,
            None => self.fuel.push(Stack::new(parcel.item, taken)),
        }
        if self.enabled {
            self.ignite();
        }
        taken
    }

    fn step(&mut self) {
        self.ignite();
        if self.left > 0.0 {
            self.left = (self.left - STEP).max(0.0);
            self.ignite();
        }
    }
}

impl Ember {
    fn burns(&self) -> bool {
        self.left > 0.0 || self.coal > 0
    }

    fn step(&mut self) {
        if self.left <= 0.0 && self.coal > 0 {
            self.coal -= 1;
            self.left = EMBER_COAL_SECONDS;
        }
        self.left = (self.left - STEP).max(0.0);
    }
}

impl Pharos {
    /// Прочность и купол под цвет (`Pharos._apply_color`).
    pub(super) fn settle(&mut self, hp: &mut f64, max_hp: &mut f64) {
        self.dome_up = self.color == CYAN;
        if self.dome_up {
            self.dome_hp = PHAROS_DOME_HP;
            self.dome_wait = 0.0;
        }
        if self.color == MAGENTA {
            *max_hp = PHAROS_LURE_HP;
            if *hp <= PHAROS_HP + 0.01 {
                *hp = PHAROS_LURE_HP;
            }
        } else {
            *max_hp = PHAROS_HP;
            *hp = hp.min(PHAROS_HP);
        }
    }

    /// Накрывает ли купол постройку на таком расстоянии.
    pub(super) fn shelters(&self, away: i32) -> bool {
        let lens = if self.lens { LENS_RADIUS_BONUS } else { 0 };
        self.dome_up && away <= PHAROS_DOME_RADIUS + lens
    }

    /// На столько клеток вокруг морозит синий.
    pub(super) fn frost_radius(&self) -> i32 {
        PHAROS_BLUE_RADIUS + if self.lens { LENS_RADIUS_BONUS } else { 0 }
    }

    /// Красный перезарядился, и пора искать цель.
    pub(super) fn takes_aim(&mut self) -> bool {
        if self.aim > 0.0 {
            self.aim -= STEP;
            if self.aim > 0.0 {
                return false;
            }
        }
        self.scan -= STEP;
        self.scan <= 0.0
    }

    /// Удар пришёлся в купол.
    pub(super) fn absorb(&mut self, amount: f64) {
        self.dome_hp = (self.dome_hp - amount).max(0.0);
        if self.dome_hp <= 0.0 {
            self.dome_up = false;
            self.dome_wait = PHAROS_DOME_DOWN;
        }
    }
}

impl GameWorld {
    /// Работа построек за шаг, по порядку стройки.
    pub(super) fn work(&mut self) {
        self.events.clear();
        let mut turns = DYNAMITE_PER_FRAME;
        let mut i = 0;
        while i < self.buildings.len() {
            match self.buildings[i].work {
                // Работник ходит по чужим постройкам и меняется местами с соседом.
                Work::Place(_) => self.as_owner(i, |world| world.run_place(i)),
                // А ракета берёт из чужих сундуков.
                Work::Mail(_) => {
                    self.buildings[i].work_time += STEP;
                    self.as_owner(i, |world| world.run_pad(i));
                }
                Work::Charge(_) => {
                    self.buildings[i].work_time += STEP;
                    i = self.run_charge(i, &mut turns);
                    continue;
                }
                // Червь берёт лакомство из кормушки и несёт груз в ящик.
                Work::Burrow(_) => {
                    self.buildings[i].work_time += STEP;
                    self.run_burrow(i);
                }
                Work::Feeder(_) => {
                    self.buildings[i].work_time += STEP;
                    self.run_feeder(i);
                }
                // Заводной котик ходит по миру и трогает чужие сундуки.
                Work::Console(_) => {
                    self.buildings[i].work_time += STEP;
                    self.run_console(i);
                }
                // Сосед чинит чужими лапами не тронутое: ставит блоки и машины, копает, рубит.
                Work::Keeper(_) => self.run_keeper(i),
                // Металл остывает, а счётчик работы станка при этом стоит.
                Work::Statue(_) => {
                    self.tick_statue(i, STEP);
                    self.kindle(i);
                }
                _ => self.run_work(i),
            }
            i += 1;
        }
        self.place_workers();
        self.beams.notice();
    }

    /// Шаг постройки, которой хватает своего состояния и лучей.
    fn run_work(&mut self, i: usize) {
        let mut work = core::mem::take(&mut self.buildings[i].work);
        if !matches!(work, Work::Idle) {
            self.buildings[i].work_time += STEP;
        }
        match &mut work {
            Work::Accumulator => self.beams.tune(i, |device| match device {
                Device::Accumulator(store) => store.advance(STEP),
                _ => false,
            }),
            Work::Burner(burner) => self.run_burner(i, burner),
            Work::Ember(ember) => self.run_ember(i, ember),
            Work::Collector(sky) => self.run_collector(i, sky),
            Work::Button(left) => self.run_button(i, left),
            Work::Plate(wait) => {
                if tick(wait, PLATE_PERIOD) {
                    self.open_gate(i, self.is_pressed(i));
                }
            }
            Work::Sensor(wait) => {
                // Первая проверка после постройки или смены режима — дело лап, а не автоматики.
                let is_fresh = *wait == 0.;
                if tick(wait, SENSOR_PERIOD) {
                    let is_on = self.is_triggered(i);
                    if is_on != self.gate(i) && !is_fresh {
                        self.note_sensor(i);
                    }
                    self.open_gate(i, is_on);
                }
            }
            Work::Pharos(pharos) => self.run_pharos(i, pharos),
            Work::Oven(oven) => self.run_oven(i, oven),
            Work::Cauldron(cauldron) => self.run_cauldron(i, cauldron),
            Work::Pail(pail) => self.run_pail(pail),
            Work::Goal(score) | Work::Hoop(score) => {
                // «ГОЛ!» погас, и луч снова гаснет в сетке.
                if score.fade() {
                    self.open_gate(i, false);
                }
            }
            farm => self.run_farm(i, farm),
        }
        self.buildings[i].work = work;
        self.kindle(i);
    }

    /// Налёт погасил коллектор или огонёк, починка зажгла.
    pub(super) fn rekindle(&mut self, i: usize) {
        let Building {
            ref work, broken, ..
        } = self.buildings[i];
        let day = self.clock.is_sunny();
        let lit = match work {
            Work::Collector(sky) => sky.open && day,
            Work::Ember(ember) => ember.sky.open && day || ember.burns(),
            _ => return,
        };
        self.beams.tune_late(i, |device| match device {
            Device::Collector { on } | Device::Ember { on, .. } => *on = lit && !broken,
            _ => {}
        });
    }

    fn run_burner(&mut self, i: usize, burner: &mut Burner) {
        let device = &self.beams.placed()[i].device;
        let stopped = matches!(device, Device::Burner { stopped: true, .. });
        if burner.enabled && !stopped {
            burner.step();
        }
        if tick(&mut burner.pull, PULL_PERIOD) && burner.units() < 2 {
            let found = self.take_beside(i, |item| flame(item) != 0);
            burner.add(found);
        }
        self.show_flame(i, burner.flame());
    }

    /// Каким цветом горелка светит без хозяина. 0 — не горит: погасла, выключена, остановлена налётом или
    /// огоньком (`Burner.burning`).
    pub(super) fn paper_flame(&self, i: usize) -> u8 {
        let device = &self.beams.placed()[i].device;
        let stopped = matches!(device, Device::Burner { stopped: true, .. });
        match &self.buildings[i].work {
            Work::Burner(burner) if !stopped => burner.flame(),
            _ => 0,
        }
    }

    /// Погасшая горелка берёт следующую единицу топлива, а топку пополняет из сундука вплотную
    /// (`Burner.paper_ignite`). Возвращает её цвет.
    pub(super) fn refuel(&mut self, i: usize) -> u8 {
        let is_broken = self.buildings[i].broken;
        let device = &self.beams.placed()[i].device;
        let stopped = matches!(device, Device::Burner { stopped: true, .. });
        let mut work = core::mem::take(&mut self.buildings[i].work);
        if let Work::Burner(burner) = &mut work {
            if burner.enabled && !is_broken && !stopped && burner.left <= 0.0 {
                for _ in 0..2 {
                    let before = burner.units();
                    if before >= 2 {
                        break;
                    }
                    let found = self.take_beside(i, |item| flame(item) != 0);
                    burner.add(found);
                    if burner.units() == before {
                        break;
                    }
                }
                burner.ignite();
            }
        }
        self.buildings[i].work = work;
        if is_broken {
            0
        } else {
            self.paper_flame(i)
        }
    }

    /// Сколько секунд ещё горит начатая единица топлива.
    pub(super) fn burns_for(&self, i: usize) -> f64 {
        match &self.buildings[i].work {
            Work::Burner(burner) => burner.left,
            _ => 0.0,
        }
    }

    /// Сколько секунд ей ещё гореть вместе с тем, что в топке и в сундуках вплотную: оттуда она берёт сама
    /// (`CallDeeds.fuel_seconds`). Погасшая не горит нисколько.
    pub(super) fn burns_in_all(&self, i: usize) -> f64 {
        let Building {
            cell,
            builder,
            ref work,
            ..
        } = self.buildings[i];
        let Work::Burner(burner) = work else {
            return 0.0;
        };
        if self.paper_flame(i) == 0 {
            return 0.0;
        }
        let beside = SIDES.into_iter().filter_map(|(dx, dy)| {
            let beside = self.building_at(Cell {
                x: cell.x + dx,
                y: cell.y + dy,
            })?;
            let chest = self.buildings[beside].chest.as_ref()?;
            self.gives_to(beside, builder).then_some(&chest.slots)
        });
        let stored = beside.flatten().chain(&burner.fuel);
        let lasts = stored.map(|stack| f64::from(stack.count) * burn_time(stack.item));
        burner.left + lasts.sum::<f64>()
    }

    /// Горелка прогорела столько секунд. `true` — единица топлива кончилась.
    pub(super) fn burn(&mut self, i: usize, seconds: f64) -> bool {
        let Work::Burner(burner) = &mut self.buildings[i].work else {
            return false;
        };
        burner.left = (burner.left - seconds).max(0.0);
        let is_out = burner.left <= 0.0001;
        if is_out {
            burner.left = 0.0;
        }
        is_out
    }

    /// Сложить лучи на бумаге: двери и свет в клетках о них узнают на первом шаге игры.
    pub(super) fn trace_on_paper(&mut self) {
        for i in 0..self.buildings.len() {
            if let Work::Burner(burner) = &self.buildings[i].work {
                let now = burner.flame();
                self.show_flame(i, now);
            }
        }
        self.beams.rebuild(self.cells.tiles(), self.cells.solids());
        self.receive_light();
    }

    fn show_flame(&mut self, i: usize, now: u8) {
        self.beams.tune(i, |device| match device {
            Device::Burner { flame, .. } => core::mem::replace(flame, now) != now,
            _ => false,
        });
    }

    fn run_ember(&mut self, i: usize, ember: &mut Ember) {
        if tick(&mut ember.sky.wait, SKY_PERIOD) {
            ember.sky.open = self.is_open(self.buildings[i].cell);
        }
        let sunny = ember.sky.open && self.clock.is_sunny();
        if !sunny {
            ember.step();
        }
        if tick(&mut ember.pull, PULL_PERIOD) && ember.coal < 2 {
            let found = self.take_beside(i, |item| item == Item::COAL);
            ember.coal += found.count as i32;
        }
        let lit = !self.buildings[i].broken && (sunny || ember.burns());
        self.beams.tune(i, |device| match device {
            Device::Ember { on, .. } => core::mem::replace(on, lit) != lit,
            _ => false,
        });
    }

    fn run_collector(&mut self, i: usize, sky: &mut Sky) {
        if tick(&mut sky.wait, SKY_PERIOD) {
            sky.open = self.is_open(self.buildings[i].cell);
        }
        self.shine(i, sky.open);
    }

    /// Коллектор даёт луч днём под открытым небом.
    fn shine(&mut self, i: usize, open: bool) {
        let lit = open && !self.buildings[i].broken && self.clock.is_sunny();
        self.beams.tune(i, |device| match device {
            Device::Collector { on } => core::mem::replace(on, lit) != lit,
            _ => false,
        });
    }

    fn run_button(&mut self, i: usize, left: &mut f64) {
        if !self.gate(i) {
            return;
        }
        *left -= STEP;
        if *left <= 0.0 {
            *left = 0.0;
            self.open_gate(i, false);
        }
    }

    fn run_pharos(&mut self, i: usize, pharos: &mut Pharos) {
        let Cell { x, y } = self.buildings[i].cell;
        match pharos.color {
            GREEN if tick(&mut pharos.heal, PHAROS_GREEN_PERIOD) => {
                for (n, other) in self.buildings.iter_mut().enumerate() {
                    let far = (other.cell.x - x).abs() + (other.cell.y - y).abs();
                    if n != i && far <= PHAROS_GREEN_RADIUS && other.hp < other.max_hp - 0.01 {
                        other.hp = (other.hp + PHAROS_GREEN_HEAL).min(other.max_hp);
                    }
                }
            }
            BLUE if tick(&mut pharos.frost, PHAROS_BLUE_STUN_PERIOD) => {
                self.freeze(Cell { x, y }, pharos.frost_radius());
            }
            CYAN if !pharos.dome_up => {
                pharos.dome_wait -= STEP;
                if pharos.dome_wait <= 0.0 {
                    pharos.dome_hp = PHAROS_DOME_HP;
                    pharos.dome_up = true;
                }
            }
            WHITE if tick(&mut pharos.reveal, PHAROS_WHITE_PERIOD) => {
                let radius = if pharos.lens {
                    LENS_WHITE_RADIUS
                } else {
                    PHAROS_WHITE_RADIUS
                };
                for y in y - radius..=y + radius {
                    for x in x - radius..=x + radius {
                        let known = super::inside(x.into(), y.into());
                        if known.is_some() && ORES.contains(&Tile(self.cells.tile(x, y))) {
                            self.explored[y as usize * WIDTH + x as usize] = 1;
                        }
                    }
                }
            }
            _ => {}
        }
    }

    /// Лампы, маяки и хозяйство узнают цвет луча сразу после перестроения.
    pub(super) fn receive_light(&mut self) {
        for i in 0..self.buildings.len() {
            let building = &mut self.buildings[i];
            let is_soiled = self.splash.is_on(building.cell);
            match (&mut building.work, &self.beams.placed()[i].device) {
                // Под кляксой лампа не горит.
                (Work::Lamp(color, light, _), Device::Eye(seen))
                    if *color != if is_soiled { 0 } else { seen.last } =>
                {
                    *color = if is_soiled { 0 } else { seen.last };
                    if let Some(old) = light.take() {
                        self.lights.remove(old);
                    }
                    if *color != 0 {
                        let radius = SIGNAL_LAMP_RADIUS * 16.0;
                        let Cell { x, y } = building.cell;
                        let lamp = Light::in_cell(x, y, radius, SIGNAL_LAMP_LIGHT);
                        *light = Some(self.lights.add(lamp));
                    }
                }
                (Work::Pharos(pharos), Device::Wall { lit }) if pharos.color != *lit => {
                    pharos.color = *lit;
                    pharos.since = self.beams.changed();
                    pharos.heal = 0.0;
                    pharos.reveal = 0.0;
                    pharos.frost = 0.0;
                    pharos.scan = 0.0;
                    pharos.aim = if *lit == RED { PHAROS_RED_PERIOD } else { 0.0 };
                    pharos.settle(&mut building.hp, &mut building.max_hp);
                }
                (Work::SporeBed(bed), Device::Wall { lit }) => bed.lit = *lit == WHITE,
                (Work::Bud(bud), Device::Wall { lit }) => bud.lit = *lit,
                (Work::Siren(siren), Device::Wall { lit }) => siren.charging = *lit != 0,
                _ => {}
            }
            self.kindle(i);
        }
    }

    /// Зажечь свет заново: сменилась линза, рубильник или лепесток.
    pub(super) fn relight(&mut self, i: usize) {
        if let Some(light) = self.buildings[i].work.take_light() {
            self.lights.remove(light);
        }
        self.kindle(i);
    }

    /// Зажечь или погасить то, что светит само: прожектор жёлтого маяка, раскрытый цветок и
    /// фонарик с лепестком.
    fn kindle(&mut self, i: usize) {
        let Building { work, cell, .. } = &mut self.buildings[i];
        let (light, shine) = match work {
            Work::Pharos(pharos) => {
                let lens = if pharos.lens { LENS_MUL } else { 1.0 };
                let power = PHAROS_YELLOW_POWER * lens;
                let on = pharos.color == YELLOW && !pharos.lamp_off;
                let shine = (RADIUS + power * RADIUS_PER_POWER, power);
                (&mut pharos.light, on.then_some(shine))
            }
            Work::Bud(bud) => {
                let shine = (LIGHT_BUD_RADIUS * 16.0, LIGHT_BUD_LIGHT);
                (&mut bud.light, (bud.bloom != 0).then_some(shine))
            }
            Work::FlowerLamp(lamp) => {
                let shine = (FLOWER_LAMP_RADIUS * 16.0, FLOWER_LAMP_LIGHT);
                (&mut lamp.light, (lamp.petal != 0).then_some(shine))
            }
            _ => return,
        };
        match shine {
            Some((radius, power)) if light.is_none() => {
                let shine = Light::in_cell(cell.x, cell.y, radius, power);
                *light = Some(self.lights.add(shine));
            }
            None => {
                if let Some(old) = light.take() {
                    self.lights.remove(old);
                }
            }
            _ => {}
        }
    }

    /// Сменилась клетка: постройки, которые смотрят на небо, под ней проверяют его сразу.
    pub(super) fn look_up(&mut self, column: i32) {
        for i in 0..self.buildings.len() {
            let cell = self.buildings[i].cell;
            if cell.x != column {
                continue;
            }
            let open = self.is_open(cell);
            match &mut self.buildings[i].work {
                Work::Ember(ember) => ember.sky.open = open,
                Work::Collector(sky) if sky.open != open => {
                    sky.open = open;
                    self.shine(i, open);
                }
                _ => {}
            }
        }
    }

    /// Подбросить топливо в горелку. Возвращает, сколько влезло. Луч зажигается в этом же шаге.
    pub fn feed(&mut self, i: usize, parcel: Stack) -> u32 {
        let Work::Burner(burner) = &mut self.buildings[i].work else {
            return 0;
        };
        let taken = burner.add(parcel);
        let now = burner.flame();
        self.show_flame(i, now);
        taken
    }

    /// Нажать кнопку. Луч идёт, пока она не отпустится.
    pub fn press(&mut self, i: usize) {
        if let Work::Button(left) = &mut self.buildings[i].work {
            *left = BUTTON_SECONDS;
            self.open_gate(i, true);
        }
    }

    /// Перекинуть рычаг.
    pub fn flip(&mut self, i: usize) {
        if self.buildings[i].kind == Kind::Lever {
            self.open_gate(i, !self.gate(i));
        }
    }

    /// Открыт ли рычаг, горит ли датчик.
    pub(super) fn gate(&self, i: usize) -> bool {
        matches!(
            self.beams.placed()[i].device,
            Device::Gate { open: true, .. }
        )
    }

    pub(super) fn open_gate(&mut self, i: usize, now: bool) {
        self.beams.tune(i, |device| match device {
            Device::Gate { open, .. } => core::mem::replace(open, now) != now,
            _ => false,
        });
    }

    /// Взять одну вещь из соседнего сундука, если его хозяин не против.
    fn take_beside(&mut self, i: usize, wants: impl Fn(Item) -> bool) -> Stack {
        let Building { cell, builder, .. } = self.buildings[i];
        for (dx, dy) in SIDES {
            let beside = Cell {
                x: cell.x + dx,
                y: cell.y + dy,
            };
            let Some(n) = self.building_at(beside) else {
                continue;
            };
            if self.buildings[n].chest.is_none() {
                continue;
            } else if !self.gives_to(n, builder) {
                self.tell_refused(n, i);
                continue;
            }
            let mut slots = self.buildings[n].slots().iter_mut();
            if let Some(slot) = slots.find(|slot| !slot.is_empty() && wants(slot.item)) {
                return slot.take(1);
            }
        }
        Stack::EMPTY
    }

    /// Над клеткой ничего твёрдого до самого верха мира.
    pub(super) fn is_open(&self, Cell { x, y }: Cell) -> bool {
        (0..y).all(|y| !self.cells.solid(self.cells.tile(x, y)))
    }

    /// Стоит ли на плитке живой котик, житель, тень, ниндзя или заводной котик, лежит ли на ней мячик.
    fn is_pressed(&self, i: usize) -> bool {
        let Cell { x, y } = self.buildings[i].cell;
        let corner = |inset: i32| Vec2::new(f64::from(x * 16 + inset), f64::from(y * 16 + inset));
        let from = corner(-4);
        let covers = |Vec2 { x, y }: Vec2| {
            (from.x..from.x + 24.0).contains(&x) && (from.y..from.y + 24.0).contains(&y)
        };
        let mut cats = self.cats();
        let stands = cats.any(|hero| !hero.is_dead() && hero.touches(corner(2), 12.0));
        let villagers = self.villagers.iter().filter(|villager| !villager.is_gone);
        let villagers = villagers.map(|villager| villager.body.at);
        let balls = self.balls.list.iter().map(|ball| ball.position);
        let mut others = villagers.chain(self.foes()).chain(balls);
        let consoles = || (0..self.buildings.len()).filter_map(|n| self.clockwork_cell(n));
        stands || others.any(covers) || consoles().any(|cell| cell == Cell { x, y })
    }

    /// Условие датчика.
    fn is_triggered(&mut self, i: usize) -> bool {
        let Cell { x, y } = self.buildings[i].cell;
        let beside = [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)];
        let beside = beside.map(|(x, y)| self.building_at(Cell { x, y }));
        let mut beside = beside.into_iter().flatten();
        match self.beams.placed()[i].dir {
            0 => !self.clock.is_night(),
            1 => self.clock.is_night(),
            2 => {
                let near = |at: Vec2| at.distance_to(center((x, y))) <= SENSOR_RANGE * 16.0;
                let mut spelled = self.ninjas.iter().filter(|ninja| ninja.is_spelled());
                self.phantoms.iter().any(|shade| near(shade.position))
                    || spelled.any(|ninja| near(ninja.position))
                    || self.wilds.iter().any(|worm| near(worm.position))
                    || self.angry_giant().is_some_and(near)
            }
            3 => beside.any(|n| self.is_full(n)),
            5 => beside.any(|n| self.is_low(n)),
            fair::STRANGER => self.sees_stranger(i),
            6 => self.is_behind(self.buildings[i].builder),
            _ => false,
        }
    }

    /// Больше не влезет (`sense_full`).
    fn is_full(&self, i: usize) -> bool {
        if let Some(full) = self.request_full(i) {
            return full;
        }
        match (&self.buildings[i].work, &self.beams.placed()[i].device) {
            (Work::Burner(burner), _) => burner.units() >= FUEL_MAX,
            (Work::Ember(ember), _) => ember.coal >= EMBER_FUEL_MAX,
            (Work::Barrel(barrel), _) => barrel.buckets() >= BARREL_CAP,
            (Work::Pail(pail), _) => pail.room() == 0,
            (Work::Feeder(feeder), _) => feeder.is_full(),
            (Work::Place(_), _) if self.rod(i).is_some_and(Rod::is_full) => true,
            (Work::Place(_), _) => self.buildings[i].is_filled(),
            (_, Device::Accumulator(store)) => store.stored >= ACCUMULATOR_CAP * 0.98,
            _ => {
                let chest = self.plain_chest(i);
                let is_full = |slots: &[Stack]| slots.iter().all(|slot| !slot.is_empty());
                chest.is_some_and(|slots| is_full(slots) || self.has_waiting_miner(i))
            }
        }
    }

    /// Стоит ли вплотную пульт, чей котик докопал в этот сундук и ждёт, что руду заберут.
    fn has_waiting_miner(&self, chest: usize) -> bool {
        let Cell { x, y } = self.buildings[chest].cell;
        let mut beside = SIDES.into_iter().filter_map(|(dx, dy)| {
            let (x, y) = (x + dx, y + dy);
            self.building_at(Cell { x, y })
        });
        beside.any(|i| self.waits_with_ore(i, chest))
    }

    /// Почти кончилось (`sense_low`).
    fn is_low(&mut self, i: usize) -> bool {
        if let Some(low) = self.request_low(i) {
            return low;
        }
        if self.bench(i).is_some_and(|bench| !bench.queue.is_empty()) {
            return self.is_bench_idle(i);
        }
        match (&self.buildings[i].work, &self.beams.placed()[i].device) {
            (Work::Burner(burner), _) => burner.fuel.is_empty(),
            (Work::Ember(ember), _) => ember.coal == 0,
            (Work::Barrel(barrel), _) => barrel.buckets() <= 0,
            (Work::Pail(_), _) => self.is_pail_low(i),
            (Work::Feeder(feeder), _) => feeder.stock.is_empty(),
            (Work::Place(_), _) if self.rod(i).is_some_and(Rod::is_low) => true,
            (Work::Place(_), _) if self.is_stall_low(i) => true,
            (Work::Place(_), _) => self.buildings[i].is_short(),
            (_, Device::Accumulator(store)) => store.stored <= ACCUMULATOR_CAP * 0.1,
            _ => {
                let chest = self.plain_chest(i);
                chest.is_some_and(|slots| slots.iter().all(Stack::is_empty))
            }
        }
    }

    /// Ящик червя считает по-своему, ему нужна его система.
    fn plain_chest(&self, i: usize) -> Option<&[Stack]> {
        let building = &self.buildings[i];
        let chest = building.chest.as_ref();
        chest
            .filter(|_| building.kind == Kind::Chest)
            .map(|chest| &chest.slots[..])
    }
}
