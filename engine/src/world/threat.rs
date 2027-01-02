//! Ночь в мире: выпускает теней, которых прислал директор, водит их и считает удары.
//! scripts/autoload/threat.gd и то, что котик и маяки делают с тенями и ниндзя.

use super::{
    clock::STEP,
    ninja::touches,
    phantom::{Others, Phantom, RING},
    power::{flame, Work, MAGENTA},
    Building, Cause, FountainReply, GameWorld, Input, Memo, Ninja, Raid, Reply,
};
use crate::{
    beams::{Device, BLUE, RED},
    body::{cell_of, center},
    catalog::{
        balance::{
            BIRD_SPLASH_COOLDOWN, BLACK_BOX_CHANCE, BURROWER_DROP_IRON, CLAW_CD, CLAW_DMG,
            GRATE_BREAK_TIME, GRATE_HP, GRATE_REACH_PX, LENS_LURE_BONUS_PX, LENS_MUL,
            LENS_RANGE_TILES, MAX_PHANTOMS, PHANTOM_FISH, PHAROS_BLUE_SLOW, PHAROS_BLUE_STUN,
            PHAROS_LURE_PX, PHAROS_RANGE_TILES, PHAROS_RED_DAMAGE, PHAROS_RED_PERIOD, ROAR_R,
            ROAR_TIME, SHADE_DROP_COAL, SWARM_DROP_COPPER, TURRET_PRIORITY, TURRET_SCAN_PERIOD,
        },
        Form, Item, Machine as Kind, Tile,
    },
    godot::Variant,
    hero::{Hero, Voice, SIZE},
    inventory::Stack,
    math::Vec2,
    night::{self, Body, Event, Ground, Night, Shadow, Tonight},
    paws::REACH,
    rng::Rng,
    sound::Sound,
    state::State,
    worldgen::Cell,
};
use alloc::{vec, vec::Vec};

/// Дальше стольких клеток от лагеря топливо тени не чуют.
const FUEL_REACH: i32 = 24;
/// Ближе стольких пикселей к курсору котик достаёт тень когтями. Ниндзя — если курсор на нём
/// или не дальше стольких пикселей.
const SLASH: f64 = 20.0;
const SLASH_NINJA: f64 = 8.0;
const SLASH_WORM: f64 = 16.0;
/// Импульс: радиус, оглушение, урон тени и ниндзя и секунды до следующего.
const PULSE_RADIUS: f64 = 130.0;
const PULSE_STUN: f64 = 3.0;
const PULSE_DAMAGE: f64 = 10.0;
const PULSE_MOB: f64 = 30.0;
const PULSE_PERIOD: f64 = 8.0;
/// Тень вполсилы помнит о котике столько секунд.
const EASY: f64 = 60.0;
/// Рыбка за тень — герою не дальше стольких пикселей от точки удара.
const CREDIT: f64 = 40.0;
/// Решётки копатели грызут раз в столько секунд.
const GNAW_PERIOD: f64 = 0.25;
/// Маяк бьёт из точки на столько пикселей выше своей середины.
pub(super) const MUZZLE: f64 = 6.0;

/// Что случилось на этом шаге с тенями и постройками. По этим событиям клиент пускает пар,
/// искры и звук.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub enum Omen {
    /// Из вентиляции пошёл пар: скоро отсюда выйдет тень.
    Steam {
        cell: Cell,
        kind: Shadow,
    },
    Arrived {
        kind: Shadow,
        at: Vec2,
    },
    /// Застрявшая вышла в другом месте.
    Reborn {
        kind: Shadow,
        at: Vec2,
    },
    /// Двойник замер под взглядом.
    Whisper {
        at: Vec2,
    },
    Buzz {
        at: Vec2,
        pitch: f64,
    },
    /// Котика ударили.
    Bite {
        kind: Shadow,
        at: Vec2,
    },
    /// Котик взмахнул когтями, ударил лапой по мячику или дал импульс.
    Slash {
        at: Vec2,
    },
    Kicked {
        at: Vec2,
    },
    Pulse {
        at: Vec2,
    },
    /// Смесь зелий рычит или чихает: котик вместо импульса, а житель-тирекс — ему в ответ.
    Voiced {
        at: Vec2,
        facing: i32,
        voice: Voice,
        by_hero: bool,
    },
    /// Разбилась склянка. Внутри было чьё-то зелье, а то и вода.
    Shattered {
        at: Vec2,
        potion: Option<Form>,
    },
    /// Копатель вырыл клетку или прогрыз решётку.
    Dug {
        cell: Cell,
        tile: Tile,
    },
    /// Земля дрожит: под ящик лезет дикий червь, и из клетки сыплется крошка.
    Rumble {
        cell: Cell,
        tile: Tile,
    },
    /// От клетки отлетел осколок: по стене ударил Большой Мур, блок поставил или выкопал заводной котик.
    Smashed {
        cell: Cell,
        tile: Tile,
    },
    /// Постройку сломали или разобрали.
    Wrecked {
        cell: Cell,
        kind: Kind,
    },
    /// Блок встал в свою клетку призрака схемы.
    Fitted {
        cell: Cell,
    },
    /// Гудит сирена.
    Blare {
        at: Vec2,
    },
    /// Взорвался заряд. Радиус круга — в клетках.
    Blast {
        cell: Cell,
        radius: i32,
    },
    /// Красный маяк попал в тень, синий её заморозил.
    Zap {
        from: Vec2,
        to: Vec2,
    },
    Frost {
        cell: Cell,
    },
    /// Тень рассеялась. `credit` — чья это заслуга, `star` — звёздочки ниндзя. Здесь и дальше котика
    /// называет его место среди игроков.
    Dispelled {
        kind: Shadow,
        at: Vec2,
        credit: Option<usize>,
        star: bool,
    },
    /// Пришёл отряд ниндзя.
    Ambush,
    /// Облачко дыма: ниндзя появился, ушёл или расколдован, а с жителя спали чары.
    Puff {
        at: Vec2,
    },
    /// Ниндзя шагнул дымом.
    Smoke {
        from: Vec2,
        to: Vec2,
    },
    /// Замахнулся и бросил звёздочку.
    WindUp {
        at: Vec2,
    },
    Threw {
        at: Vec2,
    },
    /// Первый удар по ниндзя: чары треснули. `tell` — кому пора об этом сказать.
    Cracked {
        at: Vec2,
        tell: Option<usize>,
    },
    /// Ниндзя расколдован. `credit` — чья это заслуга.
    Freed {
        at: Vec2,
        credit: Option<usize>,
    },
    /// Звёздочку отбили, она отскочила от резины, задела тень, ранила котика.
    Parried {
        at: Vec2,
    },
    Rebound {
        at: Vec2,
    },
    Scratched {
        at: Vec2,
    },
    Pricked {
        at: Vec2,
    },
    /// Воткнулась в стену. `teach` — кому пора рассказать, что её можно забрать.
    Stuck {
        at: Vec2,
        teach: Option<usize>,
    },
    /// Прилетела стая ночных птиц.
    Flock,
    /// Котик `by` сбил птицу. Упало перо, а с `elytra` — ещё и элитры. `teach` — пора рассказать, что с
    /// пером делать.
    Downed {
        by: usize,
        at: Vec2,
        elytra: bool,
        teach: bool,
    },
    /// Поймал её сачком, махнув им в точку `aim`.
    Netted {
        by: usize,
        at: Vec2,
        aim: Vec2,
        teach: bool,
    },
    /// Котик попил из фонтана, плеснул лапкой или загадал желание.
    Fountain(FountainReply),
}

/// Что летело в начале шага: брошенное на нём самом двинется со следующего.
#[derive(Clone, Copy, Debug)]
pub(super) struct Flying {
    pub stars: usize,
    pub flasks: usize,
    /// Были ли капли и кляксы.
    pub splash: bool,
}

/// Память ночи, которой нет у директора.
#[derive(State)]
pub(super) struct Threat {
    /// Шаги теней. По ним стареет то, что они запомнили.
    pub steps: u64,
    /// Случай теней. Он свой, чтобы добыча и растения от ночи не зависели.
    pub dice: Rng,
    /// Сколько теней вышло за игру.
    pub spawned: i64,
    /// Постройки, снятые на этом шаге. Тени забывают о них в конце хода.
    pub gone: Vec<Cell>,
}

impl Threat {
    pub fn new(seed: i64) -> Self {
        Self {
            steps: 0,
            dice: Rng::new(seed),
            spawned: 0,
            gone: Vec::new(),
        }
    }

    /// Котик улетел, и тени остались там. Их часы и случай у игры одни на все края.
    pub(super) fn follow(&mut self, old: &mut Self) {
        self.steps = old.steps;
        core::mem::swap(&mut self.dice, &mut old.dice);
    }
}

/// Тень под этим номером и все остальные.
fn apart(pack: &mut [Phantom], i: usize) -> (&mut Phantom, Others<'_>) {
    let (before, rest) = pack.split_at_mut(i);
    let (phantom, after) = rest.split_first_mut().expect("тень на месте");
    (phantom, [before, after])
}

impl GameWorld {
    /// Ход теней, Большого Мура, котёнка, ниндзя и всего, что летело до этого шага: в кадре Godot это
    /// физика, она идёт сразу после котика и вещей. Капли и кляксы идут за склянками, красные маяки стреляют
    /// последними.
    pub(super) fn move_foes(&mut self, flying: Flying, editing: bool) {
        self.threat.steps += 1;
        let song = self.song_at();
        let mut pack = core::mem::take(&mut self.phantoms);
        for i in 0..pack.len() {
            let (phantom, mut others) = apart(&mut pack, i);
            match song {
                _ if !phantom.alive => {}
                Some(song) => phantom.heed(self, song),
                None => phantom.step(self, &mut others),
            }
        }
        self.share_turn();
        self.phantoms = pack;
        self.move_birds();
        self.offstage(editing, Self::move_giant);
        self.move_kitten();
        self.move_ninjas();
        self.move_wilds();
        self.move_stars(flying.stars);
        self.move_cat();
        self.move_flasks(flying.flasks);
        if flying.splash {
            self.move_splash();
        }
        let mut pack = core::mem::take(&mut self.phantoms);
        if song.is_none() {
            self.fire_red(&mut pack);
        }
        pack.retain(|phantom| phantom.alive);
        self.phantoms = pack;
        self.forget_gone();
    }

    /// Где тени, ниндзя, дикие черви, Большой Мур и котёнок: для плиток и дверей они такие же живые, как
    /// котик.
    pub(super) fn foes(&self) -> impl Iterator<Item = Vec2> + '_ {
        let shades = self.phantoms.iter().map(|shade| shade.position);
        let ninjas = self.ninjas.iter().map(|ninja| ninja.position);
        let worms = self.wilds.iter().map(|worm| worm.position);
        let giant = self.giant.iter().map(|giant| giant.body.position);
        let kitten = self.kitten.iter().map(|kitten| kitten.body.position);
        shades.chain(ninjas).chain(worms).chain(giant).chain(kitten)
    }

    /// Рассказать теням, каких построек больше нет.
    fn forget_gone(&mut self) {
        let gone = core::mem::take(&mut self.threat.gone);
        if !gone.is_empty() {
            for phantom in &mut self.phantoms {
                phantom.forget(&gone);
            }
        }
    }

    // ------------------------------------------------------------------ НОЧЬ

    /// Насколько опасна ночь. Где теней нет, там и вентиляции тихие.
    pub fn danger(&self) -> f64 {
        self.rules().danger
    }

    /// Вентиляции без решётки.
    pub fn open_vents(&self) -> impl Iterator<Item = Cell> + '_ {
        let sealed = |cell: &Cell| self.grates.iter().any(|(grate, _)| grate == cell);
        let vents = self.land.vents.iter().copied();
        vents.filter(move |cell| !sealed(cell))
    }

    /// Шаг директора: кто выходит, кому пора отойти. Посередине его идёт налёт.
    pub(super) fn watch_night(&mut self) {
        self.forget_gone();
        self.each_cat(Self::hear_dusk);
        // Поёт семёрка: ночь ждёт, пока дослушают.
        if self.song_at().is_some() {
            return;
        }
        let dark = self.clock.is_night();
        let tonight = self.tonight();
        let restless = dark || tonight.relay;
        if !restless && self.night.is_idle() && self.raid.is_idle() {
            return;
        }
        let mut pack = core::mem::take(&mut self.phantoms);
        if restless {
            for phantom in &mut pack {
                phantom.gap = phantom.touch_gap(self);
            }
        }
        let bodies: Vec<Body> = pack.iter().map(Phantom::body).collect();
        let base: Vec<Vec2> = self.base_cells().map(|c| center((c.x, c.y))).collect();
        let was_active = self.night.active;
        let heroes = self.quarries(&pack);
        let scene = night::Scene {
            tonight,
            dark,
            scripted: self.is_story(),
            danger: self.danger(),
            heroes: &heroes,
            home: self.spawn,
            bodies: &bodies,
            base: &base,
        };
        let mut events = Vec::new();
        self.ask_night(|night, ground| night.release(STEP, &scene, ground, &mut events));
        for event in events.drain(..) {
            self.obey(event, &mut pack, dark);
        }
        let left = self.night.pending.len();
        self.ears().for_each(|ear| ear.quiet(left));
        self.phantoms = pack;
        if !self.is_story() && !self.is_beyond() {
            self.run_raid();
        }
        // Кто только что вышел, уже за кем-то гонится.
        let heroes = self.quarries(&self.phantoms);
        let scene = night::Scene {
            heroes: &heroes,
            ..scene
        };
        self.ask_night(|night, ground| night.lead(STEP, &scene, ground, &mut events));
        if self.night.active && !was_active {
            self.count("wave", 1);
        }
        let mut pack = core::mem::take(&mut self.phantoms);
        for event in events {
            self.obey(event, &mut pack, dark);
        }
        self.phantoms = pack;
        self.send_shade();
    }

    /// За кем тени могут прийти и сколько уже гонится за каждым. Все в гостях — остаётся хозяин мира.
    fn quarries(&self, pack: &[Phantom]) -> Vec<night::Hero> {
        let hunts = |p: &&Phantom, who| !p.is_spy() && p.quarry_seat(self) == who;
        let chased = |who: usize| pack.iter().filter(|p| hunts(p, who)).count();
        let quarry = |who: usize| night::Hero {
            at: self.cat(who).position,
            chased: chased(who),
        };
        if self.players() == 1 {
            return vec![quarry(0)];
        }
        let outside = |&who: &usize| self.cat(who).is_outside();
        let mut seats: Vec<usize> = (0..self.players()).filter(outside).collect();
        // За новенькими ночь не приходит, пока на улице есть кто-то ещё.
        if seats.iter().any(|&who| self.is_local(who)) {
            seats.retain(|&who| self.is_local(who));
        } else if seats.is_empty() {
            seats.push(0);
        }
        seats.into_iter().map(quarry).collect()
    }

    /// Спросить директора и показать ему, где тени могут выйти.
    fn ask_night<T>(&mut self, ask: impl FnOnce(&mut Night, &mut Ground) -> T) -> T {
        let sealed: Vec<Cell> = self.grates.iter().map(|&(cell, _)| cell).collect();
        let mut ground = Ground {
            catalog: &self.catalog,
            cells: &self.cells,
            surface: &self.land.surface,
            vents: &self.land.vents,
            sealed: &sealed,
            lights: &self.lights,
            paths: &mut self.paths,
        };
        ask(&mut self.night, &mut ground)
    }

    /// Отсюда скоро выйдет тень: клетка парит и гудит.
    pub(super) fn steam(&mut self, cell: Cell, kind: Shadow) {
        self.omens.push(Omen::Steam { cell, kind });
        self.ears().for_each(|ear| ear.warn(cell));
    }

    fn obey(&mut self, event: Event, pack: &mut Vec<Phantom>, dark: bool) {
        match event {
            // Состав ночи сложили раньше, чем двойнику дали имя: с тенями он больше не выйдет.
            Event::Warning { kind, .. } | Event::Arrival { kind, .. }
                if kind == Shadow::Doppel && self.is_twin_friend() => {}
            Event::Warning { cell, kind } => self.steam(cell, kind),
            Event::Arrival {
                kind,
                at,
                pack: number,
                seek,
                raid,
            } => {
                let mut phantom = if raid {
                    self.rouse_raider(at)
                } else {
                    self.rouse(kind, at, number)
                };
                if !raid && self.has_easy_shades() {
                    phantom.go_easy(EASY);
                }
                if let Some(seconds) = seek {
                    // Новенького ночь не ищет: тень идёт к другому котику, а без других бродит сама по себе.
                    let near = self.cat_near(at, |hero| hero.is_outside() && hero.quiet == 0);
                    let any = || (0..self.players()).find(|&who| self.is_local(who));
                    if let Some(who) = near.or_else(any) {
                        let at = self.cat(who).position;
                        phantom.call(seconds, at, !self.knock.shelters(at));
                    }
                }
                if dark || self.rainbow.hold.is_some() {
                    phantom.gap = phantom.touch_gap(self);
                }
                // Стая выходит разом, и сигнал на неё один.
                if dark && (number == 0 || pack.iter().all(|other| other.pack != number)) {
                    self.hear(Sound::Alarm, -20.0, 1.6);
                }
                pack.push(phantom);
                self.omens.push(Omen::Arrived { kind, at });
            }
            // У налёта и лазутчика свой курс, отзывать их некому.
            Event::Retreat { seconds } => {
                let Cell { x, y } = self.land.camp;
                for phantom in pack.iter_mut().filter(|phantom| !phantom.is_small()) {
                    phantom.retreat(seconds, center((x, y)));
                }
            }
            Event::Breath { rest, pause } => {
                for i in 0..pack.len() {
                    let (phantom, mut others) = apart(pack, i);
                    if phantom.gap <= RING && !phantom.is_small() {
                        phantom.exhale_together(self, &mut others, rest, pause);
                    }
                }
            }
        }
    }

    /// Новая тень в этой точке, следующая по счёту.
    fn rouse(&mut self, kind: Shadow, at: Vec2, pack: u32) -> Phantom {
        let phantom = Phantom::new(kind, at, pack, &mut self.threat.dice);
        self.enroll(phantom)
    }

    /// Дать вышедшей тени номер.
    pub(super) fn enroll(&mut self, mut phantom: Phantom) -> Phantom {
        phantom.number = self.threat.spawned;
        self.threat.spawned += 1;
        phantom
    }

    /// От чего зависит трудность ночи.
    fn tonight(&self) -> Tonight {
        let burning = (0..self.buildings.len()).filter(|&i| self.burns(i));
        let stores = self
            .buildings
            .iter()
            .filter(|b| b.kind == Kind::Accumulator);
        Tonight {
            day: self.clock.day as i32,
            signal_sent: self.rainbow.sent,
            relay: self.rainbow.hold.is_some(),
            players: self.locals() as i32,
            burning: burning.count() as i32,
            // В игре маяки ночь не утяжеляют: у них нет `lit()`, которого ждёт `Threat`.
            lit_pharos: 0,
            accumulators: stores.count() as i32,
            fuel: self.has_fuel(),
            mission: self.is_story(),
            twin_named: self.is_twin_friend(),
        }
    }

    /// Горит ли горелка под этим номером.
    pub(super) fn burns(&self, i: usize) -> bool {
        let device = &self.beams.placed()[i].device;
        let stopped = matches!(device, Device::Burner { stopped: true, .. });
        let work = &self.buildings[i].work;
        !stopped && matches!(work, Work::Burner(burner) if burner.flame() != 0)
    }

    /// Лежит ли у лагеря топливо, которое положил игрок. Сундук самого лагеря не в счёт.
    fn has_fuel(&self) -> bool {
        let camp = self.land.camp;
        let near = |cell: Cell| {
            (cell.x - camp.x).abs() <= FUEL_REACH && (cell.y - camp.y).abs() <= FUEL_REACH
        };
        let burns = |stack: &Stack| !stack.is_empty() && flame(stack.item) != 0;
        self.buildings.iter().any(|building| {
            let stored = match (&building.work, &building.chest) {
                (Work::Burner(burner), _) => burner.units() > 0,
                (_, Some(chest)) if building.kind == Kind::Chest => {
                    !building.permanent && chest.slots.iter().any(burns)
                }
                _ => false,
            };
            stored && near(building.cell)
        })
    }

    /// Где тени, вставшей без дороги, выйти заново.
    pub(super) fn rebirth_cell(
        &mut self,
        phantom: &Phantom,
        anchor: Vec2,
        avoid: Option<Cell>,
    ) -> Option<Cell> {
        self.ask_night(|night, ground| night.rebirth_cell(ground, phantom.position, anchor, avoid))
    }

    /// Ночь из файла: директор, счёт вышедших теней и налёт на базу.
    pub(super) fn restore_night(&mut self) {
        let saved = self.rest.get("threat").cloned().unwrap_or(Variant::Nil);
        let game = self.rest.get("game").unwrap_or(&Variant::Nil);
        let seed = self.land.seed ^ self.clock.seconds.to_bits() as i64;
        self.night = Night::read(&saved, seed);
        self.threat.spawned = saved.int("spawned_total", 0);
        self.raid = Raid::read(game, &saved);
        self.restore_raider(&saved);
    }

    /// Раздел ночи для файла. Вернувшиеся в состав тени выйдут и посчитаются заново. Тень налёта
    /// останется там, где была, о ней пишет сам налёт. Лазутчик не из ночной стаи, его в файле нет.
    pub(super) fn save_night(&self, mut file: Variant) -> Variant {
        let pack = self.phantoms.iter().filter(|phantom| !phantom.is_spy());
        let alive = pack.clone().filter(|phantom| !phantom.is_raider());
        self.night
            .save(&mut file, alive.map(|phantom| (phantom.kind, phantom.pack)));
        let spawned = self.threat.spawned - pack.count() as i64;
        file.set("spawned_total", spawned.max(0));
        file
    }

    // ------------------------------------------------------------------ ПОСТРОЙКИ

    /// Копатели грызут решётки, до которых достают. Сломанная открывает вентиляцию.
    pub(super) fn gnaw_grates(&mut self) {
        if self.grates.is_empty() || self.song_at().is_some() {
            self.gnawed = 0.0;
            return;
        }
        self.gnawed += STEP;
        if self.gnawed < GNAW_PERIOD {
            return;
        }
        let bite = GRATE_HP / GRATE_BREAK_TIME * core::mem::take(&mut self.gnawed);
        let mut broken = Vec::new();
        for (cell, hp) in &mut self.grates {
            let at = center((cell.x, cell.y));
            let mut diggers = self.phantoms.iter().filter(|p| p.kind == Shadow::Burrower);
            if diggers
                .any(|p| at.distance_squared_to(p.position) <= GRATE_REACH_PX * GRATE_REACH_PX)
            {
                *hp -= bite;
                if *hp <= 0.0 {
                    broken.push(*cell);
                }
            }
        }
        for cell in broken {
            self.set_tile(cell.x, cell.y, Tile::AIR.0);
            let tile = Tile::VENT_GRATE;
            self.omens.push(Omen::Dug { cell, tile });
        }
    }

    /// Во сколько раз медленнее идёт тень в этой точке: рядом с синим маяком холодно.
    pub(super) fn chill_at(&self, at: Vec2) -> f64 {
        let (x, y) = cell_of(at);
        let cold = |building: &Building| match &building.work {
            Work::Pharos(pharos) if pharos.color == BLUE => {
                let Cell { x: left, y: top } = building.cell;
                (x - left).abs().max((y - top).abs()) <= pharos.frost_radius()
            }
            _ => false,
        };
        if self.buildings.iter().any(cold) {
            PHAROS_BLUE_SLOW
        } else {
            1.0
        }
    }

    /// Ближний пурпурный маяк, который слышит тень.
    pub(super) fn lure_at(&self, at: Vec2) -> Option<Cell> {
        let mut best = None;
        for building in &self.buildings {
            let Work::Pharos(pharos) = &building.work else {
                continue;
            };
            if pharos.color != MAGENTA {
                continue;
            }
            let lens = if pharos.lens { LENS_LURE_BONUS_PX } else { 0.0 };
            let gap = at.distance_to(center((building.cell.x, building.cell.y)));
            let closer = best
                .is_none_or(|(near, since, _)| gap < near || gap == near && pharos.since < since);
            if gap < PHAROS_LURE_PX + lens && closer {
                best = Some((gap, pharos.since, building.cell));
            }
        }
        best.map(|(.., cell)| cell)
    }

    /// Ближняя горящая горелка или пурпурный маяк. `robs` — годится и копилка с рыбками.
    pub(super) fn prey_near(&self, at: Vec2, radius: f64, robs: bool) -> Option<Cell> {
        let mut best = (radius, None);
        for (i, building) in self.buildings.iter().enumerate() {
            let lure = matches!(&building.work, Work::Pharos(pharos) if pharos.color == MAGENTA);
            let gap = at.distance_to(center((building.cell.x, building.cell.y)));
            if gap < best.0 && (lure || self.burns(i) || robs && self.can_rob(i)) {
                best = (gap, Some(building.cell));
            }
        }
        best.1
    }

    pub(super) fn is_burning(&self, cell: Cell) -> bool {
        self.building_at(cell).is_some_and(|i| self.burns(i))
    }

    /// Тень погасила горелку и съела единицу топлива.
    pub(super) fn snuff(&mut self, cell: Cell) {
        if let Some(i) = self.building_at(cell) {
            if let Work::Burner(burner) = &mut self.buildings[i].work {
                burner.snuff();
            }
        }
    }

    /// Тень ударила постройку. Сломается ли от неё и предмет, решает случай.
    pub(super) fn maul(&mut self, cell: Cell, damage: f64) {
        let Some(i) = self.building_at(cell) else {
            return;
        };
        if self.wound(i, damage) {
            let luck = self.rng.randf().into();
            self.wreck(i, luck);
        }
    }

    /// Красные маяки жгут тех, кого видят. Стреляют после хода теней.
    fn fire_red(&mut self, pack: &mut [Phantom]) {
        for i in 0..self.buildings.len() {
            let cell = self.buildings[i].cell;
            let Work::Pharos(pharos) = &mut self.buildings[i].work else {
                continue;
            };
            if pharos.color != RED || !pharos.takes_aim() {
                continue;
            }
            let (tiles, power) = if pharos.lens {
                (LENS_RANGE_TILES, LENS_MUL)
            } else {
                (PHAROS_RANGE_TILES, 1.0)
            };
            let target = self.choose_target(pack, cell, tiles * 16.0);
            let Work::Pharos(pharos) = &mut self.buildings[i].work else {
                continue;
            };
            let Some(target) = target else {
                pharos.scan = TURRET_SCAN_PERIOD;
                continue;
            };
            pharos.aim = PHAROS_RED_PERIOD;
            pharos.shots += 1;
            let from = center((cell.x, cell.y));
            self.omens.push(Omen::Zap {
                from: from.offset(0.0, -MUZZLE),
                to: pack[target].position,
            });
            self.hurt_phantom(&mut pack[target], PHAROS_RED_DAMAGE * power, from, false);
        }
    }

    /// Кого бьёт маяк: сначала опасных для базы, из них — ближнего, и только кого видно.
    fn choose_target(&self, pack: &[Phantom], from: Cell, reach: f64) -> Option<usize> {
        let at = center((from.x, from.y));
        let mut best: Option<(usize, f64, usize)> = None;
        for (i, phantom) in pack.iter().enumerate().filter(|(_, p)| p.alive) {
            let gap = phantom.position.distance_squared_to(at);
            let kind = phantom.kind.id();
            let rank = TURRET_PRIORITY.iter().position(|&other| other == kind);
            let rank = rank.unwrap_or(TURRET_PRIORITY.len());
            let better =
                best.is_none_or(|(other, near, _)| rank < other || rank == other && gap < near);
            let place = cell_of(phantom.position);
            let near = gap <= reach * reach;
            if near && better && self.in_sight((from.x, from.y), place) {
                best = Some((rank, gap, i));
            }
        }
        best.map(|(.., i)| i)
    }

    /// Синий маяк раз в несколько секунд замораживает теней вокруг.
    pub(super) fn freeze(&mut self, cell: Cell, radius: i32) {
        for phantom in &mut self.phantoms {
            let (x, y) = cell_of(phantom.position);
            if (x - cell.x).abs().max((y - cell.y).abs()) <= radius {
                phantom.daze(PHAROS_BLUE_STUN);
                self.omens.push(Omen::Frost {
                    cell: Cell { x, y },
                });
            }
        }
    }

    // ------------------------------------------------------------------ КОТИК

    /// Есть ли в этой точке, кого бить: тогда лапа не копает.
    pub(super) fn has_prey(&self, at: Vec2) -> bool {
        let is_shade = |shade: &Phantom| shade.position.distance_to(at) < SLASH;
        let is_ninja =
            |ninja: &Ninja| ninja.is_spelled() && touches((ninja.position, SIZE), SLASH_NINJA, at);
        let is_ready = self.hero.claws <= 0.0;
        at.distance_to(self.hero.position) <= REACH
            && (is_ready && self.star_to_parry(at).is_some()
                || self.phantoms.iter().any(is_shade)
                || self.bird_at_hand(at).is_some()
                || self.ninjas.iter().any(is_ninja)
                || !self.holds_bait() && self.wild_at(at, SLASH_WORM)
                || self.is_giant_aimed(at)
                || self.ball_at_hand(at).is_some())
    }

    /// Взмах когтями: отбить звёздочку, ударить под курсором тень, а нет её — птицу, ниндзя, дикого
    /// червя, Большого Мура или мячик. С лакомством в лапе червя не бьют: его угощают. `true` — нажатие
    /// занято ударом, копать им не выйдет.
    pub(super) fn slash(&mut self, input: Input) -> bool {
        let at = input.hands.at;
        let from = self.hero.position;
        if !input.hands.dig || self.hero.is_dead() || !self.has_prey(at) {
            return false;
        }
        let ready = self.hero.claws <= 0.0;
        if ready && self.parry(at) {
            return true;
        }
        let ninja = |ninja: &Ninja| touches((ninja.position, SIZE), SLASH_NINJA, at);
        let mut spelled = self.ninjas.iter().filter(|ninja| ninja.is_spelled());
        let mut pack = core::mem::take(&mut self.phantoms);
        let mut shades = pack.iter_mut();
        let shade = shades.find(|shade| shade.position.distance_to(at) < SLASH);
        let bird = self.bird_at_hand(at).filter(|_| shade.is_none());
        let is_armed = shade.is_some() || bird.is_some() || spelled.any(ninja);
        let worm = !is_armed && !self.holds_bait() && self.wild_at(at, SLASH_WORM);
        let busy = is_armed || worm || self.is_giant_aimed(at);
        if let Some(bird) = bird.filter(|_| ready) {
            self.swing_at_bird(bird, at);
        } else if busy && ready {
            self.hero.claws = CLAW_CD;
            self.note_effort();
            self.omens.push(Omen::Slash { at });
            match shade {
                Some(shade) => self.hurt_phantom(shade, CLAW_DMG, from, false),
                None if self.strike_ninja(ninja, CLAW_DMG, from, true) => {}
                None if worm => _ = self.strike_wild(at, SLASH_WORM, CLAW_DMG),
                None => self.provoke_giant(),
            }
        }
        self.phantoms = pack;
        let ball = self.ball_at_hand(at).filter(|_| !busy);
        if let Some(ball) = ball.filter(|_| ready) {
            self.kick_ball(ball, at);
        }
        busy || ball.is_some()
    }

    /// Насколько заряжен импульс, а у птички — «Плюх»: 1 — готов.
    pub fn charge(&self) -> f64 {
        if self.hero.is_bird() {
            return 1.0 - self.hero.reload / BIRD_SPLASH_COOLDOWN;
        }
        1.0 - self.hero.pulse / (PULSE_PERIOD * self.traits.pulse)
    }

    /// Импульс оглушает и чуть ранит всех теней рядом, ниндзя и дикому червю достаётся сильнее, а Большой
    /// Мур обижается. У смеси зелий вместо него голос ([`Voice`]): от рыка тени бегут, только налёт идёт
    /// своим курсом. Возвращает, что вышло с фитилями.
    pub(super) fn pulse(&mut self) -> Option<Reply> {
        if self.hero.is_dead() || self.hero.pulse > 0.0 {
            return None;
        }
        self.hero.pulse = PULSE_PERIOD * self.traits.pulse;
        let at = self.hero.position;
        let voice = self.hero.voice();
        let reply = match voice {
            Some(voice) => self.speak_up(voice),
            None => {
                self.hero.feats.pulsed = true;
                self.omens.push(Omen::Pulse { at });
                None
            }
        };
        let roars = voice == Some(Voice::Roar);
        let mut pack = core::mem::take(&mut self.phantoms);
        for phantom in &mut pack {
            let away = phantom.position.distance_to(at);
            let flees = roars && !phantom.is_small();
            if away < PULSE_RADIUS {
                if !flees {
                    phantom.drop_fish(self);
                    phantom.daze(PULSE_STUN);
                }
                self.hurt_phantom(phantom, PULSE_DAMAGE, at, false);
            }
            if flees && away < ROAR_R && phantom.alive {
                phantom.drop_fish(self);
                phantom.scare(ROAR_TIME, at);
            }
        }
        self.phantoms = pack;
        let mut squad = core::mem::take(&mut self.ninjas);
        for ninja in &mut squad {
            if ninja.position.distance_to(at) < PULSE_RADIUS {
                self.hurt_ninja(ninja, PULSE_MOB, at, true);
            }
        }
        self.ninjas = squad;
        self.shock_wilds(PULSE_RADIUS, PULSE_MOB);
        // Рык Мура не трогает: он сам так шипит на теней.
        if !roars && self.is_giant_near(at, PULSE_RADIUS) {
            self.provoke_giant();
        }
        reply
    }

    /// Позвать тень: из этой клетки пойдёт пар, а потом она выйдет.
    pub fn beckon(&mut self, cell: Cell, kind: Shadow) {
        let mut events = Vec::new();
        self.night.warn(cell, kind, &mut events);
        self.steam(cell, kind);
    }

    /// Тень выходит прямо здесь, без пара. `None` — больше предела их в мире не бывает.
    pub(super) fn summon(&mut self, kind: Shadow, at: Vec2) -> Option<&mut Phantom> {
        if self.phantoms.len() as i32 >= MAX_PHANTOMS {
            return None;
        }
        let phantom = self.rouse(kind, at, 0);
        self.omens.push(Omen::Arrived { kind, at });
        self.phantoms.push(phantom);
        self.phantoms.last_mut()
    }

    /// Начать случай теней заново: сверка с игрой ведёт его с того же места.
    pub fn roll_shadows(&mut self, seed: i64) {
        self.threat.dice = Rng::new(seed);
    }

    /// Состояние случая теней.
    pub fn shadow_rolls(&self) -> i64 {
        self.threat.dice.state()
    }

    /// Напугать теней вокруг точки: сирена, взрыв, звон сторожа. Возвращает, сколько их было.
    pub fn scare(&mut self, at: Vec2, radius: f64, seconds: f64) -> u32 {
        let mut pack = core::mem::take(&mut self.phantoms);
        let mut count = 0;
        for phantom in &mut pack {
            if phantom.position.distance_squared_to(at) <= radius * radius {
                phantom.drop_fish(self);
                phantom.scare(seconds, at);
                count += 1;
            }
        }
        self.phantoms = pack;
        count
    }

    /// Удар по тени из точки `from`. Рассеявшаяся роняет добычу и, если повезёт, шкатулку. Лазутчика
    /// соседа удар ловит. `star` — её задела звёздочка ниндзя, это не заслуга котика.
    pub(super) fn hurt_phantom(
        &mut self,
        phantom: &mut Phantom,
        damage: f64,
        from: Vec2,
        star: bool,
    ) {
        if phantom.is_spy() {
            return self.catch_spy(phantom, from);
        } else if !phantom.hurt(damage, from) {
            return;
        }
        if phantom.is_raider() {
            self.repel_raid();
        }
        let (kind, at) = (phantom.kind, phantom.position);
        if !star {
            self.count("stats_kills", 1);
        }
        let near = |hero: &Hero| hero.position.distance_to(from) < CREDIT;
        let hunter = self.cats().position(near).filter(|_| !star);
        self.omens.push(Omen::Dispelled {
            kind,
            at,
            credit: hunter,
            star,
        });
        if let Some(who) = hunter {
            let fish = PHANTOM_FISH.iter().find(|(id, _)| *id == kind.id());
            let fish = fish.map_or(0, |&(_, fish)| fish);
            self.as_cat(who, |world| {
                world.jot(Memo::Dispelled);
                world.purse.earn(fish, Cause::Shadow);
            });
        }
        phantom.drop_fish(self);
        let loot = match kind {
            Shadow::Shade => Some((Item::COAL, SHADE_DROP_COAL)),
            Shadow::Swarm => Some((Item::COPPER_ORE, SWARM_DROP_COPPER)),
            Shadow::Burrower => Some((Item::IRON_ORE, BURROWER_DROP_IRON)),
            Shadow::Echo | Shadow::Doppel => None,
        };
        if let Some((item, count)) = loot {
            self.drops.toss(Stack::new(item, count as u32), at);
        }
        let chance = match kind {
            Shadow::Doppel => 1.0,
            // Стая делит шанс на всех, иначе она была бы самой щедрой.
            _ => BLACK_BOX_CHANCE / f64::from(kind.spec().pack.unwrap_or(1).max(1)),
        };
        if self.threat.dice.chance(chance) {
            self.drops.toss(Stack::new(Item::BLACK_BOX, 1), at);
        }
    }

    /// Прибавить к счётчику из раздела игры, у которого в ядре нет своего поля.
    pub(super) fn count(&mut self, key: &str, more: i64) {
        let game = self.rest.get("game");
        let now = game.map_or(0, |game| game.int(key, 0));
        self.set_game(key, (now + more).into());
    }
}
