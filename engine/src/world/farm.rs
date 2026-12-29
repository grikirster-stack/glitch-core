//! Постройки, которые работают сами: грядка, пресс, дождевая бочка, раздатчик, салютница, сирена
//! и мяу-пианино. Правила — их скрипты в scripts/machines, цветок света — в [`flower`].

pub(super) mod flower;

use super::{power::tick, Brewed, Building, Chest, GameWorld, Omen, Pace, Reply, Work, STEP};
use crate::{
    beams::{Device, STEPS},
    body::{center, TILE},
    catalog::{
        balance::{
            BARREL_CAP, BARREL_PER_SHIFT, BARREL_SKY_CELLS, DAY_LENGTH, DISPENSER_COOLDOWN,
            DISPENSER_TOSS, LAUNCHER_COOLDOWN, PLAY_CYCLE, PRESS_BUFFER, PRESS_FIBER_IN,
            PRESS_PANEL_OUT, PRESS_QUEUE, PRESS_SECONDS, SIREN_RADIUS_TILES, SIREN_RECHARGE,
            SIREN_TIME, SPORE_BED_SECONDS, SPORE_BED_TRAY,
        },
        Item, Machine as Kind,
    },
    echo::song::SEMITONES,
    godot::Variant,
    inventory::Stack,
    math::{floor, pow, Vec2},
    sound::Sound,
    state::State,
    terrain::Biome,
    worldgen::Cell,
};

/// Раз в столько секунд бочка смотрит на небо, а раздатчик — не забрали ли выданное.
const RAIN_PERIOD: f64 = 3.0;
const WAIT_PERIOD: f64 = 0.5;
/// Где раздатчик ищет то, что уже бросил: столько клеток вперёд и столько вбок.
const WAIT_AHEAD: i32 = 4;
const WAIT_ASIDE: i32 = 2;

/// Что постройка сделала сама, без игрока. Слова, звук и искры — дело клиента.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum FarmEvent {
    /// Пресс встал, и вот почему.
    Press(Cell, PressState),
    /// Салютница выстрелила.
    Salute(Cell),
    /// Котёл доварил.
    Brewed(Brewed),
}

/// Грядка: под белым лучом растёт волокно, готовое ждёт в лотке.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct SporeBed {
    pub tray: i32,
    /// Сколько секунд белого луча накопило следующее волокно.
    pub grow: f64,
    pub lit: bool,
    made: i64,
}

/// Чем занят пресс.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum PressState {
    /// Ждёт волокно.
    Idle,
    Working,
    /// Панели некуда класть.
    Full,
    /// Со стороны входа лежит не волокно или грядка смотрит мимо.
    WrongSide,
}

/// Пресс: два волокна — четыре панели. Берёт там, куда смотрит, отдаёт за спину.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Press {
    /// Волокно в работе и сколько таких же порций ждёт.
    pub batch: i32,
    pub queued: i32,
    /// Секунды работы над порцией.
    pub job: f64,
    pub panels: i32,
    /// Сколько секунд ещё светится выход.
    pub flash: f64,
    refusal: Option<PressState>,
    /// О чём он уже сказал.
    said: Option<PressState>,
    made: i64,
    pushed: i64,
}

/// Бочка под открытым небом копит дождь.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Barrel {
    /// Вёдра воды, копятся дробно.
    pub water: f64,
    /// Над ней открытое небо.
    pub open: bool,
    wait: f64,
}

/// Раздатчик: луч зажёгся — одна вещь из сундука рядом летит вперёд.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Dispenser {
    /// На нём цветок: брошенное берёт любой.
    pub gift: bool,
    /// Прошлый раз выдать было нечего, и не потому ли, что сундук чужой.
    pub empty: bool,
    pub locked: bool,
    /// Такая вещь ещё лежит у носика, он ждёт, пока её заберут.
    pub waits: Option<Item>,
    /// Вспышка у носика, 1 → 0.
    pub flash: f64,
    rest: f64,
    wait: f64,
    was_lit: bool,
    /// Номер последней брошенной вещи.
    last: Option<u32>,
}

/// Салютница: луч зажёгся — салют.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Launcher {
    /// Сколько секунд она перезаряжается.
    pub rest: f64,
    was_lit: bool,
}

/// Пианино: луч зажёгся — на ближайшем такте логики котик мяукает своей нотой.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Piano {
    /// Вспышка клавиши, 1 → 0.
    pub flash: f64,
    was_lit: bool,
}

/// Сирена копит заряд под лучом, полный гонит теней.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Siren {
    pub charge: f64,
    pub charging: bool,
    blasts: i64,
}

impl Piano {
    pub(super) fn read(saved: &Variant) -> Self {
        Self {
            flash: 0.0,
            was_lit: was_lit(saved),
        }
    }
}

/// Неотрицательное число из файла.
fn count(saved: &Variant, key: &str) -> i32 {
    saved.int(key, 0).clamp(0, i32::MAX.into()) as i32
}

/// Горел ли луч, когда мир записали: тогда после загрузки это не вспышка.
fn was_lit(saved: &Variant) -> bool {
    saved
        .get("beam_memory")
        .is_some_and(|memory| memory.flag("lit", false))
}

impl SporeBed {
    pub(super) fn read(saved: &Variant) -> Self {
        Self {
            tray: count(saved, "tray"),
            grow: saved.float("grow", 0.0).max(0.0),
            lit: false,
            made: saved.int("made", 0).max(0),
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        file.set("tray", self.tray);
        file.set("grow", self.grow);
        file.set("made", self.made);
    }

    pub(super) fn is_full(&self) -> bool {
        self.tray >= SPORE_BED_TRAY
    }

    /// Сколько волокна выросло на ней за всё время.
    pub(super) fn made(&self) -> i64 {
        self.made
    }

    pub(super) fn progress(&self) -> f64 {
        if self.is_full() {
            1.0
        } else {
            (self.grow / SPORE_BED_SECONDS).clamp(0.0, 1.0)
        }
    }

    fn step(&mut self) {
        if !self.lit || self.is_full() {
            return;
        }
        self.grow += STEP;
        while self.grow >= SPORE_BED_SECONDS && !self.is_full() {
            self.grow -= SPORE_BED_SECONDS;
            self.tray += 1;
            self.made += 1;
        }
        if self.is_full() {
            self.grow = 0.0;
        }
    }
}

impl Press {
    pub(super) fn read(saved: &Variant) -> Self {
        Self {
            batch: count(saved, "batch"),
            queued: count(saved, "queued"),
            job: saved.float("job", saved.float("work", 0.0)).max(0.0),
            panels: count(saved, "out_buf"),
            made: saved.int("made", 0).max(0),
            pushed: saved.int("pushed", 0).max(0),
            ..Self::default()
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        file.set("batch", self.batch);
        file.set("queued", self.queued);
        file.set("job", self.job);
        file.set("out_buf", self.panels);
        file.set("made", self.made);
        file.set("pushed", self.pushed);
    }

    /// Всё волокно внутри: в работе и в очереди.
    pub(super) fn fiber(&self) -> i64 {
        i64::from(self.batch) + i64::from(self.queued) * i64::from(PRESS_FIBER_IN)
    }

    /// Сколько порций ещё влезет.
    pub(super) fn room(&self) -> i32 {
        (PRESS_QUEUE - self.queued - i32::from(self.batch > 0)).max(0)
    }

    fn is_full(&self) -> bool {
        self.panels + PRESS_PANEL_OUT > PRESS_BUFFER * PRESS_PANEL_OUT
    }

    pub(super) fn progress(&self) -> f64 {
        if self.batch > 0 {
            (self.job / PRESS_SECONDS).clamp(0.0, 1.0)
        } else {
            0.0
        }
    }

    pub fn state(&self) -> PressState {
        let wrong = self.refusal == Some(PressState::WrongSide);
        let full = self.refusal == Some(PressState::Full) && self.panels > 0;
        if wrong && self.batch <= 0 && self.queued <= 0 {
            PressState::WrongSide
        } else if self.is_full() {
            PressState::Full
        } else if self.batch > 0 {
            PressState::Working
        } else if full {
            PressState::Full
        } else if wrong {
            PressState::WrongSide
        } else {
            PressState::Idle
        }
    }

    fn accept(&mut self) {
        self.refusal = None;
        self.flash = 0.45;
        if self.batch > 0 {
            self.queued += 1;
        } else {
            self.batch = PRESS_FIBER_IN;
            self.job = 0.0;
        }
    }

    /// Положить волокно руками. Берёт только целые порции, отвечает, сколько штук взял.
    fn load(&mut self, count: i32) -> i32 {
        let portions = (count / PRESS_FIBER_IN).min(self.room());
        for _ in 0..portions {
            self.accept();
        }
        portions * PRESS_FIBER_IN
    }

    /// Волокно привезла тележка. Возвращает, сколько штук пресс взял, а полный показывает отказ.
    pub(super) fn deliver(&mut self, count: u32) -> u32 {
        let taken = self.load(count as i32);
        if taken == 0 && self.room() == 0 {
            self.refusal = Some(PressState::Full);
        }
        taken as u32
    }

    /// Панели ушли. Появилось место — отказ снят.
    fn release(&mut self, count: i32) {
        self.panels -= count;
        if !self.is_full() && self.refusal == Some(PressState::Full) {
            self.refusal = None;
        }
    }

    fn step(&mut self) {
        // Полный выход работу не отменяет: порция ждёт с тем же числом секунд.
        if self.batch <= 0 || self.is_full() {
            return;
        }
        self.job += STEP;
        if self.job < PRESS_SECONDS {
            return;
        }
        self.job = 0.0;
        self.batch = if self.queued > 0 { PRESS_FIBER_IN } else { 0 };
        self.queued = (self.queued - 1).max(0);
        self.panels += PRESS_PANEL_OUT;
        self.made += 1;
        self.flash = 0.55;
    }
}

impl Barrel {
    pub(super) fn read(saved: &Variant) -> Self {
        Self {
            water: saved.float("water", 0.0).clamp(0.0, BARREL_CAP.into()),
            open: true,
            wait: 0.0,
        }
    }

    /// Сколько целых вёдер можно набрать.
    pub fn buckets(&self) -> i32 {
        floor(self.water + 0.0001)
    }

    fn fill(&mut self, water: f64) {
        self.water = (self.water + water).min(BARREL_CAP.into());
    }
}

impl Dispenser {
    pub(super) fn read(saved: &Variant) -> Self {
        Self {
            gift: saved.flag("gift", false),
            was_lit: was_lit(saved),
            ..Self::default()
        }
    }
}

impl Launcher {
    pub(super) fn read(saved: &Variant) -> Self {
        Self {
            was_lit: was_lit(saved),
            rest: 0.0,
        }
    }
}

impl Siren {
    /// Гудела ли она хоть раз.
    pub(super) fn has_sounded(&self) -> bool {
        self.blasts > 0
    }

    pub(super) fn read(saved: &Variant) -> Self {
        Self {
            charge: saved.float("charge", 0.0).clamp(0.0, SIREN_RECHARGE),
            charging: saved.flag("charging", false),
            blasts: saved.int("blasts", 0),
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        file.set("charge", self.charge);
        file.set("charging", self.charging);
        file.set("blasts", self.blasts);
    }

    pub fn is_ready(&self) -> bool {
        self.charge >= SIREN_RECHARGE - 0.01
    }
}

/// Клетка с этой стороны от `cell`.
pub(super) fn next_to(Cell { x, y }: Cell, dir: u8) -> Cell {
    let (dx, dy) = STEPS[usize::from(dir & 3)];
    Cell {
        x: x + dx,
        y: y + dy,
    }
}

impl GameWorld {
    /// Шаг постройки хозяйства. Прочие виды здесь стоят.
    pub(super) fn run_farm(&mut self, i: usize, work: &mut Work) {
        match work {
            Work::SporeBed(bed) => self.run_bed(i, bed),
            Work::Press(press) => self.run_press(i, press),
            Work::Barrel(barrel) => self.run_barrel(i, barrel),
            Work::Bud(bud) => self.run_bud(i, bud),
            Work::Dispenser(dispenser) => self.run_dispenser(i, dispenser),
            Work::Launcher(launcher) => {
                let lit = self.is_lit(i);
                launcher.rest = (launcher.rest - STEP).max(0.0);
                if lit && !launcher.was_lit && launcher.rest <= 0.0 {
                    launcher.rest = LAUNCHER_COOLDOWN;
                    let cell = self.buildings[i].cell;
                    self.events.push(FarmEvent::Salute(cell));
                    self.hear_at(cell, Sound::FireworkWhoosh, -6.0, 0.9..=1.1);
                }
                launcher.was_lit = lit;
            }
            Work::Siren(siren) if siren.charging => {
                siren.charge = (siren.charge + STEP).min(SIREN_RECHARGE);
            }
            Work::Piano(piano) => piano.flash = (piano.flash - STEP * 3.0).max(0.0),
            _ => {}
        }
    }

    fn run_bed(&mut self, i: usize, bed: &mut SporeBed) {
        let building = &mut self.buildings[i];
        if building.broken {
            return;
        }
        bed.step();
        building.progress = bed.progress();
        let tray = next_to(building.cell, self.beams.placed()[i].dir);
        if bed.tray > 0 && self.put_into(tray, Item::SPORE_FIBER) == Some(true) {
            bed.tray -= 1;
        }
    }

    fn run_press(&mut self, i: usize, press: &mut Press) {
        press.flash = (press.flash - STEP).max(0.0);
        let Building { cell, broken, .. } = self.buildings[i];
        if broken {
            return;
        }
        let dir = self.beams.placed()[i].dir;
        // Сначала отдать: иначе очередь заберёт волокно, для которого нет места.
        if press.panels > 0 {
            match self.put_into(next_to(cell, dir + 2), Item::PANEL) {
                Some(true) => {
                    press.release(1);
                    press.pushed += 1;
                    press.flash = 0.35;
                }
                Some(false) => press.refusal = Some(PressState::Full),
                None => {}
            }
        }
        self.feed_press(i, press);
        press.step();
        self.buildings[i].progress = press.progress();
        let state = press.state();
        let known = press.said.replace(state) == Some(state);
        if !known && matches!(state, PressState::Full | PressState::WrongSide) {
            self.events.push(FarmEvent::Press(cell, state));
        }
    }

    /// Пресс берёт порцию волокна из лотка грядки или из сундука перед собой.
    fn feed_press(&mut self, i: usize, press: &mut Press) {
        if press.room() == 0 {
            return;
        }
        let Building { cell, builder, .. } = self.buildings[i];
        let dir = self.beams.placed()[i].dir;
        let Some(n) = self.building_at(next_to(cell, dir)) else {
            return;
        };
        let meets = self.beams.placed()[n].dir == (dir + 2) & 3;
        let gives = self.gives_to(n, builder);
        if !gives {
            self.tell_refused(n, i);
        }
        let source = &mut self.buildings[n];
        if let Work::SporeBed(bed) = &mut source.work {
            if !meets {
                press.refusal = Some(PressState::WrongSide);
            } else if bed.tray >= PRESS_FIBER_IN {
                bed.tray -= PRESS_FIBER_IN;
                source.progress = bed.progress();
                press.accept();
            }
            return;
        }
        let chest = source.chest.as_mut();
        let Some(Chest { slots, .. }) = chest.filter(|_| gives) else {
            return;
        };
        let mut need = PRESS_FIBER_IN as u32;
        let fiber = slots.iter().filter(|slot| slot.item == Item::SPORE_FIBER);
        if fiber.map(|slot| slot.count).sum::<u32>() < need {
            let other = |slot: &Stack| !slot.is_empty() && slot.item != Item::SPORE_FIBER;
            if slots.iter().any(other) {
                press.refusal = Some(PressState::WrongSide);
            }
        } else if press.is_full() && press.batch > 0 {
            press.refusal = Some(PressState::Full);
        } else {
            for slot in slots.iter_mut() {
                if slot.item == Item::SPORE_FIBER {
                    need -= slot.take(need).count;
                }
            }
            press.accept();
        }
    }

    /// Положить одну вещь в ящик этой клетки. `None` — ящика там нет.
    fn put_into(&mut self, cell: Cell, item: Item) -> Option<bool> {
        let n = self.building_at(cell)?;
        self.buildings[n].receive(&self.catalog, item)
    }

    fn run_barrel(&mut self, i: usize, barrel: &mut Barrel) {
        let cell = self.buildings[i].cell;
        if tick(&mut barrel.wait, RAIN_PERIOD) {
            barrel.open = self.sees_rain(cell);
        }
        if barrel.open {
            let day = match self.clock.pace {
                Pace::Game => PLAY_CYCLE,
                _ => DAY_LENGTH,
            };
            barrel.fill(self.rain() * STEP / day);
        }
    }

    /// Есть ли дождю куда падать: над бочкой пусто.
    fn sees_rain(&self, cell: Cell) -> bool {
        let clear = |up: i32| up > cell.y || self.is_free(cell, (0, -up));
        (1..=BARREL_SKY_CELLS).all(clear)
    }

    /// Дождь лил столько секунд подряд (`RainBarrel.rest`). Возвращает, сколько вёдер набралось во всех
    /// бочках.
    pub(super) fn rain_on_barrels(&mut self, seconds: f64) -> i32 {
        let water = self.rain() * seconds / DAY_LENGTH;
        let mut buckets = 0;
        for i in 0..self.buildings.len() {
            if self.buildings[i].kind != Kind::Barrel {
                continue;
            }
            let is_open = self.sees_rain(self.buildings[i].cell);
            if let Work::Barrel(barrel) = &mut self.buildings[i].work {
                barrel.open = is_open;
                if is_open {
                    let before = barrel.buckets();
                    barrel.fill(water);
                    buckets += barrel.buckets() - before;
                }
            }
        }
        buckets
    }

    /// Сколько вёдер дождя выпадает за сутки: в снегу вдвое, в Адском краю ни капли.
    pub fn rain(&self) -> f64 {
        match self.land.biome {
            Biome::Snow => BARREL_PER_SHIFT * 2.0,
            Biome::Hell => 0.0,
            _ => BARREL_PER_SHIFT,
        }
    }

    /// Упирается ли в постройку луч.
    pub(super) fn is_lit(&self, i: usize) -> bool {
        matches!(self.beams.placed()[i].device, Device::Eye(seen) if seen.last != 0)
    }

    fn run_dispenser(&mut self, i: usize, dispenser: &mut Dispenser) {
        let lit = self.is_lit(i);
        dispenser.rest = (dispenser.rest - STEP).max(0.0);
        dispenser.flash = (dispenser.flash - STEP * 3.0).max(0.0);
        if lit && !dispenser.was_lit && dispenser.rest <= 0.0 {
            self.dispense(i, dispenser);
        }
        dispenser.was_lit = lit;
        if let Some(item) = dispenser.waits {
            if tick(&mut dispenser.wait, WAIT_PERIOD) && !self.lies_ahead(i, dispenser, item) {
                dispenser.waits = None;
            }
        }
    }

    /// Выдать одну вещь из сундука рядом. Перед носиком лежит не больше одной каждого вида.
    fn dispense(&mut self, i: usize, dispenser: &mut Dispenser) {
        dispenser.rest = DISPENSER_COOLDOWN;
        dispenser.flash = 1.0;
        let Building { cell, builder, .. } = self.buildings[i];
        let dir = self.beams.placed()[i].dir & 3;
        let (mut waits, mut refused) = (None, false);
        for side in (0..4).filter(|&side| side != dir) {
            let Some(n) = self.building_at(next_to(cell, side)) else {
                continue;
            };
            if self.buildings[n].chest.is_none() {
                continue;
            } else if !self.gives_to(n, builder) {
                refused = true;
                self.tell_refused(n, i);
                continue;
            }
            let chest = self.buildings[n].chest.iter();
            let mut slots = chest.flat_map(|chest| &chest.slots);
            let free = slots.position(|slot| {
                let lies = !slot.is_empty() && self.lies_ahead(i, dispenser, slot.item);
                if lies {
                    waits = Some(slot.item);
                }
                !slot.is_empty() && !lies
            });
            let Some(free) = free else { continue };
            let Some(chest) = &mut self.buildings[n].chest else {
                continue;
            };
            // Семечко с памятью, пройдя раздатчик, забывает своё дерево: так и в игре.
            let item = chest.slots[free].take(1).item;
            let chest = self.buildings[n].cell;
            dispenser.last = Some(self.toss_ahead(cell, dir, item, chest));
            dispenser.waits = None;
            (dispenser.empty, dispenser.locked) = (false, false);
            self.hear_at(cell, Sound::Craft, -8.0, 1.3);
            return;
        }
        dispenser.waits = waits;
        dispenser.wait = WAIT_PERIOD;
        dispenser.empty = waits.is_none();
        dispenser.locked = waits.is_none() && refused;
        let (volume, pitch) = if dispenser.empty {
            (-14.0, 0.6)
        } else {
            (-18.0, 0.9)
        };
        self.hear_at(cell, Sound::Power, volume, pitch);
    }

    /// Бросить вещь из этого сундука носиком вперёд. Возвращает её номер.
    fn toss_ahead(&mut self, cell: Cell, dir: u8, item: Item, chest: Cell) -> u32 {
        let ahead = next_to(cell, dir);
        let solid = self.cells.solid(self.cells.tile(ahead.x, ahead.y));
        let at = if solid {
            center((cell.x, cell.y)).offset(0.0, -6.0)
        } else {
            center((ahead.x, ahead.y))
        };
        let (dx, dy) = STEPS[usize::from(dir)];
        let toss = |step: i32| f64::from(step) * DISPENSER_TOSS;
        let velocity = Vec2::new(toss(dx), toss(dy) - 60.0);
        self.drops.launch(Stack::new(item, 1), at, velocity, chest)
    }

    /// Забрать волокно с грядки или панели с пресса.
    pub(super) fn collect(&mut self, i: usize, at: Vec2) -> Option<Reply> {
        let building = &mut self.buildings[i];
        let (item, count) = match &mut building.work {
            Work::SporeBed(bed) if bed.tray > 0 => {
                (Item::SPORE_FIBER, core::mem::take(&mut bed.tray))
            }
            Work::Press(press) if press.panels > 0 => {
                let panels = press.panels;
                press.release(panels);
                (Item::PANEL, panels)
            }
            _ => return None,
        };
        building.progress = building.work.progress().unwrap_or(building.progress);
        let parcel = Stack::new(item, count as u32);
        self.hand_over_at(parcel, at);
        Some(Reply::Collected(parcel))
    }

    /// Положить волокно из лапы в пресс.
    pub(super) fn load_press(&mut self, i: usize) -> Option<Reply> {
        let held = self.bag.selected_stack().count;
        let Work::Press(press) = &mut self.buildings[i].work else {
            return None;
        };
        let taken = press.load(held as i32);
        let progress = press.progress();
        let building = &mut self.buildings[i];
        building.progress = progress;
        let cell = building.cell;
        self.spend(taken as u32);
        (taken > 0).then_some(Reply::Loaded(cell))
    }

    /// Набрать ведро из бочки, если в рюкзаке есть пустое.
    pub(super) fn draw_water(&mut self, i: usize, at: Vec2) -> Reply {
        let building = &mut self.buildings[i];
        let cell = building.cell;
        match &mut building.work {
            Work::Barrel(barrel) if barrel.buckets() > 0 && self.bag.remove(Item::BUCKET, 1) => {
                barrel.water -= 1.0;
                self.hand_over_at(Stack::new(Item::BUCKET_WATER, 1), at);
                self.hear_at(cell, Sound::Pickup, -10.0, 0.8);
                Reply::Switched(cell)
            }
            _ => Reply::Status(cell),
        }
    }

    /// Дать гудок, если заряд полон. Тени вокруг разбегаются.
    pub(super) fn sound_siren(&mut self, i: usize) -> Reply {
        let building = &mut self.buildings[i];
        let cell = building.cell;
        match &mut building.work {
            Work::Siren(siren) if siren.is_ready() => {
                siren.charge = 0.0;
                siren.blasts += 1;
            }
            _ => return Reply::Status(cell),
        }
        self.credit_deed(i);
        let at = center((cell.x, cell.y));
        self.scare(at, SIREN_RADIUS_TILES * TILE, SIREN_TIME);
        self.omens.push(Omen::Blare { at });
        self.hear_at(cell, Sound::Siren, -4.0, 1.0);
        Reply::Switched(cell)
    }

    /// Такт логики: луч, который зажёгся с прошлого такта, играет ноту.
    pub(super) fn strike_pianos(&mut self) {
        for i in 0..self.buildings.len() {
            let Work::Piano(piano) = &mut self.buildings[i].work else {
                continue;
            };
            let device = self.beams.placed()[i].device;
            let lit = matches!(device, Device::Gate { passed, .. } if passed.last != 0);
            if !core::mem::replace(&mut piano.was_lit, lit) && lit {
                self.play_note(i);
            }
        }
    }

    pub(super) fn play_note(&mut self, i: usize) {
        let building = &mut self.buildings[i];
        if let Work::Piano(piano) = &mut building.work {
            piano.flash = 1.0;
        }
        let cell = building.cell;
        let note = usize::from(self.beams.placed()[i].dir) % SEMITONES.len();
        self.hear_at(cell, Sound::CatMeow, -4.0, pow(2.0, SEMITONES[note] / 12.0));
    }

    /// Повязать на раздатчик цветок из лапы, а если он там уже есть — снять.
    pub(super) fn tie_flower(&mut self, i: usize) -> Reply {
        if let Some(owner) = self.barred_by(i) {
            return Reply::Untied(owner);
        }
        let building = &mut self.buildings[i];
        let cell = building.cell;
        let Work::Dispenser(dispenser) = &mut building.work else {
            return Reply::Foreign(cell);
        };
        dispenser.gift = !dispenser.gift;
        dispenser.flash = 1.0;
        let gift = dispenser.gift;
        if gift {
            self.spend(1);
        } else {
            self.hand_over(Stack::new(Item::FLOWER, 1));
        }
        self.hear_at(cell, Sound::Place, -10.0, 1.3);
        Reply::Tied(gift)
    }

    /// Лежит ли ещё перед раздатчиком или летит от него такая вещь.
    fn lies_ahead(&self, i: usize, dispenser: &Dispenser, item: Item) -> bool {
        let thrown = dispenser.last.and_then(|number| self.drops.find(number));
        let flies = thrown
            .is_some_and(|drop| drop.stack.item == item && !drop.grounded && !drop.is_pulled());
        let cell = self.buildings[i].cell;
        let (dx, dy) = STEPS[usize::from(self.beams.placed()[i].dir & 3)];
        flies
            || self.drops.lies(item, |x, y| {
                let (x, y) = (x - cell.x, y - cell.y);
                (-1..=WAIT_AHEAD).contains(&(x * dx + y * dy))
                    && (x * dy + y * dx).abs() <= WAIT_ASIDE
            })
    }
}
