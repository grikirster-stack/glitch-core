//! Следы, которые живут доли секунды: пар из вентиляции, взмах лапы, кольцо импульса, молния
//! маяка, крошка (scripts/ui/world_fx.gd) и дым ниндзя (`CatMob.Puff`). Здесь же решётки
//! вентиляций и купол голубого маяка.
//!
//! Атомный гриб — в [`mushroom`](crate::mushroom), столб над Радужным ядром и след кота — в [`rainbow`].
//! Пар над остывшей лавой придёт со своей системой.

use crate::{
    art::{
        pal::{BEAM, RUBBER_GLOSS, S_BASE},
        SIZE,
    },
    beams::{BLUE, GREEN, RED},
    body::{cell_of, center, TILE},
    canvas::{Canvas, Rect},
    catalog::{
        balance::{DYNAMITE_RADIUS, PHAROS_DOME_RADIUS, VENT_TELEGRAPH},
        Form, Machine, Rgba,
    },
    drops, flask,
    hero::{Feats, Hero, Voice},
    math::{cos, sin, Vec2},
    night::Shadow,
    ninja, paws, rainbow,
    rng::Rng,
    shout::{self, Shout},
    world::{Building, GameWorld, Mood, Omen, Potion, RainbowEvent, Reply, Work, ARCS, STEP},
    worldgen::Cell,
};
use alloc::{collections::VecDeque, vec::Vec};
use core::f64::consts::TAU;

/// Больше стольких разом не бывает: новый след вытесняет самый старый.
const CHIPS: usize = 160;
const RINGS: usize = 48;
const SLASHES: usize = 32;
const PUFFS: usize = 120;
const BREATHS: usize = 16;
const BOLTS: usize = 24;
const CLOUDS: usize = 24;
const BLASTS: usize = 8;

/// Сколько секунд живут взмах, кольцо, молния, облачко дыма и вспышка взрыва.
const SLASH: f64 = 0.22;
const RING: f64 = 0.7;
const BOLT: f64 = 0.14;
const CLOUD: f64 = 0.55;
const BLAST: f64 = 0.55;
/// Взрыв бросает столько искр и пускает столько клубов дыма. У атомной бомбы их больше, и летят они от
/// середины воронки, а не со всей волны.
const BURST: [usize; 2] = [18, 40];
const SMOKE: [usize; 2] = [5, 9];
const MIDDLE: f64 = 160.;
/// Вентиляция перед выходом тени пускает клуб раз в столько секунд, а в сумерках — реже.
const PUFF_GAP: f64 = 0.07;
const DUSK_GAP: f64 = 0.45;
const DUSK_STRENGTH: f64 = 0.45;
const PUFF: f64 = 1.3;
/// Изломов у молнии.
const KINKS: usize = 7;
/// Крошка у острия бура летит раз в столько секунд.
const DRILL_GAP: f64 = 0.2;
/// Разобранная или сломанная постройка сыплет крошку столько раз.
const WRECK: usize = 4;

const WAVE: Rgba = Rgba::rgb(0.4, 0.9, 1.0);
const BLARE: Rgba = Rgba::rgb(1.0, 0.55, 0.15);
const FITTED: Rgba = Rgba::rgb(0.6, 1.0, 0.7);
const STEAM: Rgba = Rgba::rgb(0.78, 0.82, 0.86);
const DUST: Rgba = Rgba::rgb(0.8, 0.8, 0.85);
const PATCH: Rgba = Rgba::rgb(0.75, 0.7, 0.6);
const SCRAP: Rgba = Rgba::rgb(0.5, 0.5, 0.55);
const FLASH: Rgba = Rgba::opaque(0xFFF1A8);
const FRONT: Rgba = Rgba::opaque(0xFFB24A);
const EMBERS: [Rgba; 4] = [
    Rgba::opaque(0xFFD23F),
    Rgba::opaque(0xFF8A3C),
    Rgba::opaque(0xFFF6C8),
    Rgba::opaque(0xC9C3B5),
];

/// Крошка: летит и падает.
struct Chip {
    at: Vec2,
    speed: Vec2,
    left: f64,
    size: f64,
    color: Rgba,
}

/// Клуб пара: всплывает, растёт и тает.
struct Puff {
    at: Vec2,
    speed: Vec2,
    left: f64,
    whole: f64,
    size: f64,
    alpha: f64,
}

/// Вентиляция, из которой скоро выйдет тень.
struct Breath {
    at: Vec2,
    left: f64,
    wait: f64,
}

/// Радужное ядро: какие дуги в нём горят и идёт ли отсчёт сигнала.
#[derive(Clone, Copy, Debug)]
pub struct Beacon {
    pub cell: Cell,
    /// Бит на дугу, как в [`ARCS`].
    pub arcs: u8,
    pub calls: bool,
    /// Часы, по которым бьётся кольцо вокруг ядра.
    pub time: f64,
}

impl Beacon {
    fn of(world: &GameWorld) -> Option<Self> {
        let rainbow = &world.rainbow;
        Some(Self {
            cell: rainbow.cell?,
            arcs: rainbow.arcs,
            calls: rainbow.hold.is_some(),
            time: world.clock.seconds,
        })
    }
}

/// След на одном месте и сколько секунд он живёт.
struct Mark<T> {
    shape: T,
    color: Rgba,
    age: f64,
}

pub struct Sparks {
    chips: VecDeque<Chip>,
    rings: VecDeque<Mark<Vec2>>,
    slashes: VecDeque<Mark<Vec2>>,
    bolts: VecDeque<Mark<[Vec2; KINKS + 1]>>,
    breaths: VecDeque<Breath>,
    puffs: VecDeque<Puff>,
    /// Облачка дыма: где и сколько уже секунд.
    clouds: VecDeque<(Vec2, f64)>,
    /// Рык и чих.
    pub shouts: Vec<Shout>,
    /// Взрывы: середина и радиус круга.
    blasts: VecDeque<Mark<(Vec2, f64)>>,
    /// Сколько секунд вентиляции в сумерках не дымили.
    calm: f64,
    /// «Меньше глитча и мерцания»: взрыв обходится без вспышки.
    pub dim: bool,
    dice: Rng,
}

/// Новый след, а если их уже слишком много — вместо самого старого.
fn push<T>(list: &mut VecDeque<T>, most: usize, item: T) {
    if list.len() >= most {
        list.pop_front();
    }
    list.push_back(item);
}

fn age<T>(list: &mut VecDeque<Mark<T>>, life: f64, dt: f64) {
    for mark in list.iter_mut() {
        mark.age += dt;
    }
    list.retain(|mark| mark.age <= life);
}

fn middle(cell: Cell) -> Vec2 {
    center((cell.x, cell.y))
}

fn spot(at: Vec2) -> Cell {
    let (x, y) = cell_of(at);
    Cell { x, y }
}

/// Каким цветом искрится то, что зверь учуял.
fn scent(form: Form) -> Rgba {
    match form {
        Form::Mole => Rgba::rgb(0.86, 0.7, 0.45),
        Form::Squirrel => Rgba::rgb(0.86, 0.52, 0.26),
        _ => Rgba::rgb(0.89, 0.72, 0.4),
    }
}

fn fade(color: Rgba, alpha: f64) -> Rgba {
    color.alpha(alpha)
}

impl Sparks {
    pub fn new(seed: i64) -> Self {
        Self {
            chips: VecDeque::new(),
            rings: VecDeque::new(),
            slashes: VecDeque::new(),
            bolts: VecDeque::new(),
            breaths: VecDeque::new(),
            puffs: VecDeque::new(),
            clouds: VecDeque::new(),
            shouts: Vec::new(),
            blasts: VecDeque::new(),
            calm: 0.,
            dim: false,
            dice: Rng::new(seed),
        }
    }

    /// Крошка из клетки.
    pub fn chip(&mut self, cell: Cell, color: Rgba) {
        let at = middle(cell);
        for _ in 0..4 {
            let mut dice = |from, to| self.dice.between(from, to);
            let chip = Chip {
                at: at + Vec2::new(dice(-5., 5.), dice(-5., 5.)),
                speed: Vec2::new(dice(-70., 70.), dice(-140., -50.)),
                left: dice(0.25, 0.55),
                size: dice(1.5, 3.),
                color,
            };
            push(&mut self.chips, CHIPS, chip);
        }
    }

    /// Рык или чих из этой точки.
    pub fn shout(&mut self, at: Vec2, facing: i32, voice: Voice) {
        let shout = Shout::new(at, facing, voice, &mut self.dice);
        self.shouts.push(shout);
    }

    /// Брызги от удара (WorldFx.spawn_burst). Положение и скорость случайны
    /// только у зрителя, на траектории других камней это не сказывается.
    pub fn burst(&mut self, at: Vec2, color: Rgba, velocity: Vec2) {
        for _ in 0..5 {
            let mut dice = |from, to| self.dice.between(from, to);
            let chip = Chip {
                at: at.offset(dice(-4., 4.), dice(-1.5, 1.5)),
                speed: velocity.offset(dice(-55., 55.), dice(-40., 20.)),
                left: dice(0.2, 0.42),
                size: dice(1.5, 2.5),
                color,
            };
            push(&mut self.chips, CHIPS, chip);
        }
    }

    /// Кольцо, которое разбегается из точки.
    pub fn ring(&mut self, at: Vec2, color: Rgba) {
        let ring = Mark {
            shape: at,
            color,
            age: 0.,
        };
        push(&mut self.rings, RINGS, ring);
    }

    pub fn slash(&mut self, at: Vec2) {
        let slash = Mark {
            shape: at,
            color: Rgba::WHITE,
            age: 0.,
        };
        push(&mut self.slashes, SLASHES, slash);
    }

    /// Облачко дыма: ниндзя появился, шагнул или ушёл.
    pub fn cloud(&mut self, at: Vec2) {
        push(&mut self.clouds, CLOUDS, (at, 0.));
    }

    /// Взрыв с таким кругом: искры, дым и волна. Волну атомной бомбы рисует [`Mushroom`].
    pub fn blast(&mut self, at: Vec2, radius: f64, is_atomic: bool) {
        let radius = if is_atomic {
            radius.min(MIDDLE)
        } else {
            let blast = Mark {
                shape: (at, radius),
                color: FRONT,
                age: 0.,
            };
            push(&mut self.blasts, BLASTS, blast);
            radius
        };
        let burst = BURST[usize::from(is_atomic)];
        for i in 0..burst {
            let mut dice = |from, to| self.dice.between(from, to);
            // `Vector2.from_angle` берёт угол в f32.
            let turn = (TAU * i as f64 / burst as f64 + dice(-0.2, 0.2)) as f32;
            let turn = f64::from(turn);
            let way = Vec2::new(cos(turn), sin(turn)) * radius;
            let chip = Chip {
                at: at + way * dice(0.1, 0.6),
                speed: way * dice(1.6, 3.2) + Vec2::new(0., -70.),
                left: dice(0.3, 0.55),
                size: dice(2., 3.5),
                color: EMBERS[i % EMBERS.len()],
            };
            push(&mut self.chips, CHIPS, chip);
        }
        let rise = if is_atomic { -0.2 } else { -0.5 };
        for _ in 0..SMOKE[usize::from(is_atomic)] {
            let mut dice = |from, to| self.dice.between(from, to);
            let aside = Vec2::new(dice(-0.6, 0.6), dice(rise, 0.1)) * radius;
            self.puff(at + aside, 1.);
        }
    }

    /// Молния от маяка к тени.
    pub fn bolt(&mut self, from: Vec2, to: Vec2, color: Rgba) {
        let way = to - from;
        let across = Vec2 {
            x: -way.y,
            y: way.x,
        }
        .normalized();
        let swing = (way.length() * 0.08).clamp(2., 7.) as f32;
        let shape = core::array::from_fn(|i| {
            let aside = if i == 0 || i == KINKS {
                0.
            } else {
                self.dice.between(-swing, swing)
            };
            from + way * (i as f64 / KINKS as f64) + across * aside
        });
        let bolt = Mark {
            shape,
            color,
            age: 0.,
        };
        push(&mut self.bolts, BOLTS, bolt);
    }

    /// Вентиляция выдыхает пар: скоро из неё выйдет тень.
    pub fn breathe(&mut self, cell: Cell) {
        let breath = Breath {
            at: middle(cell),
            left: VENT_TELEGRAPH,
            wait: PUFF_GAP,
        };
        push(&mut self.breaths, BREATHS, breath);
    }

    /// Клуб пара. Сила 1 — выдох перед выходом тени, меньше — сумеречная дымка.
    fn puff(&mut self, at: Vec2, strength: f64) {
        let mut dice = |from, to| self.dice.between(from, to);
        let whole = PUFF * (0.6 + 0.4 * strength);
        let puff = Puff {
            at: at + Vec2::new(dice(-4., 4.), dice(-3., 1.)),
            speed: Vec2::new(dice(-22., 22.), dice(-46., -22.) * strength),
            left: whole,
            whole,
            size: dice(2.5, 4.) * (0.7 + 0.3 * strength),
            alpha: 0.42 * strength + 0.12,
        };
        push(&mut self.puffs, PUFFS, puff);
    }

    /// В сумерках открытые вентиляции кадра слегка курятся. `None` — сумерек нет.
    pub fn smoke(&mut self, open: Option<impl Iterator<Item = Cell>>, view: Rect, dt: f64) {
        let Some(open) = open else {
            self.calm = 0.;
            return;
        };
        self.calm += dt;
        if self.calm < DUSK_GAP {
            return;
        }
        self.calm = 0.;
        let near = view.grow(16.);
        for at in open.map(middle).filter(|at| near.contains(at.x, at.y)) {
            self.puff(at, DUSK_STRENGTH);
        }
    }

    /// Следы двигаются и гаснут.
    pub fn advance(&mut self, dt: f64) {
        for chip in &mut self.chips {
            chip.speed = chip.speed + Vec2::new(0., 520.) * dt;
            chip.at = chip.at + chip.speed * dt;
            chip.left -= dt;
        }
        self.chips.retain(|chip| chip.left > 0.);
        age(&mut self.rings, RING, dt);
        age(&mut self.slashes, SLASH, dt);
        age(&mut self.blasts, BLAST, dt);
        for i in (0..self.breaths.len()).rev() {
            let breath = &mut self.breaths[i];
            breath.left -= dt;
            breath.wait += dt;
            let at = breath.at;
            while self.breaths[i].wait >= PUFF_GAP {
                self.breaths[i].wait -= PUFF_GAP;
                self.puff(at, 1.);
            }
        }
        self.breaths.retain(|breath| breath.left > 0.);
        for puff in &mut self.puffs {
            puff.speed = Vec2::new(
                puff.speed.x() * (1. - (1.6 * dt).min(1.)),
                puff.speed.y() - 18. * dt,
            );
            puff.at = puff.at + puff.speed * dt;
            puff.size += 5. * dt;
            puff.left -= dt;
        }
        self.puffs.retain(|puff| puff.left > 0.);
        age(&mut self.bolts, BOLT, dt);
        self.clouds.iter_mut().for_each(|(_, age)| *age += dt);
        self.clouds.retain(|&(_, age)| age <= CLOUD);
        self.shouts.iter_mut().for_each(|shout| shout.left -= dt);
        self.shouts.retain(|shout| shout.left > 0.);
    }

    /// Замечает, что случилось в мире на прошедшем шаге, и проживает этот шаг. `view` — кадр в
    /// точках мира, `known` — что из сделанного лапами на экране уже было.
    pub fn step(&mut self, world: &GameWorld, view: Rect, known: &[paws::Event]) {
        for omen in &world.omens {
            self.heed(world, omen);
        }
        for potion in &world.potions {
            if let Potion::Smelled(form, cell) = *potion {
                self.chip(cell, scent(form));
            }
        }
        for &at in &world.eruption.impacts {
            self.burst(
                at.offset(0., -6.),
                Rgba::opaque(0xFF8A34),
                Vec2::new(0., -60.),
            );
            self.burst(
                at.offset(0., -4.),
                Rgba::opaque(0x5A4A50),
                Vec2::new(0., -30.),
            );
        }
        let events = world.paws.events.iter();
        for event in events.filter(|event| !known.contains(event)) {
            self.dig(world, event);
        }
        for event in &world.drops.events {
            if let drops::Event::Crumbled(at) = *event {
                self.chip(spot(at), DUST);
            }
        }
        for event in &world.rainbow.events {
            let color = match *event {
                RainbowEvent::Lit(color, _) => BEAM[usize::from(color)],
                RainbowEvent::Launched => Rgba::WHITE,
                _ => continue,
            };
            self.ring(middle(world.rainbow.cell.unwrap_or(world.land.camp)), color);
        }
        if let Some(Reply::Repaired(cell)) = world.reply {
            self.chip(cell, PATCH);
        }
        self.rebound(&world.hero);
        self.drill(world);
        let dusk = world.clock.is_dusk() && world.danger() > 0.;
        self.smoke(dusk.then(|| world.open_vents()), view, STEP);
        self.advance(STEP);
    }

    /// Столько же осколков от ластика в редакторе, сколько при обычном сносе.
    pub fn wreck(&mut self, world: &GameWorld, cell: Cell, kind: Machine) {
        let color = kind.item().map(|item| world.catalog.item(item).color);
        for _ in 0..WRECK {
            self.chip(cell, color.unwrap_or(SCRAP));
        }
    }

    /// Крошка от клетки, которую копают или раскопали.
    pub fn dig(&mut self, world: &GameWorld, event: &paws::Event) {
        if let paws::Event::Struck { cell, tile } | paws::Event::Broken { cell, tile } = *event {
            let (x, y) = cell;
            self.chip(Cell { x, y }, world.catalog.tile(tile).color);
        }
    }

    pub fn blare(&mut self, at: Vec2) {
        self.ring(at, BLARE);
    }

    fn heed(&mut self, world: &GameWorld, omen: &Omen) {
        match *omen {
            Omen::Steam { cell, .. } => self.breathe(cell),
            Omen::Slash { at }
            | Omen::Kicked { at }
            | Omen::Parried { at }
            | Omen::Netted { aim: at, .. } => self.slash(at),
            Omen::Puff { at } => self.cloud(at),
            Omen::Smoke { from, to } => [from, to].into_iter().for_each(|at| self.cloud(at)),
            Omen::Pulse { at } => self.ring(at, WAVE),
            Omen::Voiced {
                at,
                facing,
                voice,
                by_hero,
            } => {
                if by_hero {
                    let is_warm = voice != Voice::Ice;
                    self.ring(at, if is_warm { shout::WAVE } else { WAVE });
                }
                self.shout(at, facing, voice);
            }
            Omen::Shattered { at, potion } => {
                let liquid = flask::liquid(&world.catalog, potion);
                for (white, up) in [(0.3, -60.), (0.8, -30.)] {
                    self.burst(at, liquid.lerp(Rgba::WHITE, white), Vec2::new(0., up));
                }
            }
            Omen::Blare { at } => self.blare(at),
            Omen::Blast { cell, radius } => {
                let is_atomic = radius > DYNAMITE_RADIUS;
                self.blast(middle(cell), (f64::from(radius) + 0.5) * TILE, is_atomic);
            }
            Omen::Dug { cell, tile }
            | Omen::Rumble { cell, tile }
            | Omen::Smashed { cell, tile } => {
                self.chip(cell, world.catalog.tile(tile).color);
            }
            Omen::Zap { from, to } => self.bolt(from, to, BEAM[usize::from(RED)]),
            Omen::Frost { cell } => self.chip(cell, BEAM[usize::from(BLUE)]),
            Omen::Wrecked { cell, kind } => self.wreck(world, cell, kind),
            Omen::Fitted { cell } => self.ring(middle(cell), FITTED),
            Omen::Arrived { .. }
            | Omen::Reborn { .. }
            | Omen::Whisper { .. }
            | Omen::Buzz { .. }
            | Omen::Bite { .. }
            | Omen::Dispelled { .. }
            | Omen::Ambush
            | Omen::WindUp { .. }
            | Omen::Threw { .. }
            | Omen::Cracked { .. }
            | Omen::Freed { .. }
            | Omen::Rebound { .. }
            | Omen::Scratched { .. }
            | Omen::Pricked { .. }
            | Omen::Stuck { .. }
            | Omen::Flock
            | Omen::Downed { .. }
            | Omen::Fountain(_) => (),
        }
    }

    /// Брызги от резины летят туда, куда она отбросила котика (`Player._rubber_fx`).
    fn rebound(&mut self, hero: &Hero) {
        let Feats {
            bounced,
            off_wall,
            off_ceiling,
            ..
        } = hero.feats;
        let half = hero.size() * 0.5;
        let away = if hero.velocity.x < 0. { -1. } else { 1. };
        for (hit, (x, y), (dx, dy)) in [
            (off_ceiling, (0., -half.y()), (0., 90.)),
            (off_wall, (-away * half.x(), 0.), (away * 90., -27.)),
            (bounced.is_some(), (0., half.y()), (0., -90.)),
        ] {
            if hit {
                let at = hero.position.offset(x, y);
                self.burst(at, RUBBER_GLOSS, Vec2::new(dx, dy));
            }
        }
    }

    /// Копатель в погоне бурит, и от острия летит порода.
    fn drill(&mut self, world: &GameWorld) {
        let beat = |phase: f64| (phase / DRILL_GAP) as i64;
        for phantom in &world.phantoms {
            let bores = phantom.kind == Shadow::Burrower
                && phantom.mood == Mood::Chase
                && phantom.stun <= 0.;
            if bores && beat(phantom.phase) != beat(phantom.phase - STEP) {
                let tip = phantom.position.offset(f64::from(phantom.facing) * 12., 7.);
                self.chip(spot(tip), S_BASE);
            }
        }
    }

    /// Рисует следы, вентиляции и купола маяков поверх мира, в его точках.
    pub fn draw(&self, canvas: &mut Canvas, world: &GameWorld, view: Rect) {
        let domed = |building: &Building| match &building.work {
            Work::Pharos(pharos) => pharos.color == GREEN | BLUE && pharos.dome_up,
            _ => false,
        };
        let domes = world.buildings.iter().filter(|building| domed(building));
        let domes: Vec<_> = domes.map(|building| building.cell).collect();
        self.paint(canvas, &world.land.vents, Beacon::of(world), &domes, view);
    }

    /// То же, когда вентиляции, ядро и маяки с куполом известны.
    pub fn paint(
        &self,
        canvas: &mut Canvas,
        vents: &[Cell],
        beacon: Option<Beacon>,
        domes: &[Cell],
        view: Rect,
    ) {
        for shout in &self.shouts {
            canvas.move_to(shout.at);
            shout.draw(canvas);
        }
        canvas.move_to(Vec2::default());
        self::vents(canvas, vents, view);
        if let Some(beacon) = beacon {
            self::beacon(canvas, beacon, view);
        }
        for &(at, age) in &self.clouds {
            canvas.move_to(at);
            ninja::puff(canvas, age / CLOUD);
        }
        canvas.move_to(Vec2::default());
        for chip in &self.chips {
            let size = chip.size as f32;
            let rect = Rect::new(chip.at.x, chip.at.y, size, size);
            canvas.rect(rect, fade(chip.color, (chip.left / 0.55).clamp(0., 1.)));
        }
        for ring in &self.rings {
            let share = ring.age / RING;
            let color = fade(ring.color, (1. - share) * 0.8);
            canvas.arc(ring.shape, 10. + share * 120., (0., TAU), 40, 3., color);
        }
        for blast in &self.blasts {
            let (at, radius) = blast.shape;
            let share = (blast.age / BLAST).clamp(0., 1.);
            let left = 1. - share;
            if !self.dim {
                let color = fade(FLASH, left * left * 0.55);
                canvas.disk(at, radius * (0.55 + 0.45 * share), color);
            }
            let color = fade(blast.color, left * 0.9);
            canvas.arc(at, radius * (0.6 + 0.7 * share), (0., TAU), 48, 3., color);
        }
        for puff in &self.puffs {
            let share = (puff.left / puff.whole).clamp(0., 1.);
            canvas.disk(puff.at, puff.size, fade(STEAM, puff.alpha * share));
        }
        if let Some(beacon) = beacon {
            self::arcs(canvas, beacon);
        }
        self::domes(canvas, domes, view);
        for bolt in &self.bolts {
            let share = 1. - bolt.age / BOLT;
            let lines = [(bolt.color, 0.28, 4.), (Rgba::WHITE, 0.9, 1.5)];
            for (color, alpha, width) in lines {
                for way in bolt.shape.windows(2) {
                    canvas.stroke(way[0], way[1], width, fade(color, alpha * share));
                }
            }
        }
        for slash in &self.slashes {
            let share = slash.age / SLASH;
            let turn = (-0.9 + share * 1.8, 0.9 + share * 1.8);
            let color = fade(slash.color, 1. - share);
            canvas.arc(slash.shape, 14. + share * 8., turn, 12, 3., color);
        }
    }
}

/// Вентиляции кадра. Решётка лежит под ними.
fn vents(canvas: &mut Canvas, vents: &[Cell], view: Rect) {
    const HALF: f32 = 6.;
    let near = view.grow(8.);
    let seen = vents.iter().map(|&vent| middle(vent));
    for at in seen.filter(|at| near.contains(at.x, at.y)) {
        let shaft = Rect::new(at.x - HALF, at.y - HALF, HALF * 2., HALF * 2.);
        canvas.rect(shaft, Rgba::rgb(0.18, 0.20, 0.24).alpha(0.9));
        canvas.frame(shaft, 1., Rgba::rgb(0.45, 0.55, 0.65).alpha(0.8));
        for i in 0..3 {
            let bar = at.offset(f64::from(i * 4 - 4), 0.);
            let (top, bottom) = (bar.offset(0., -4.), bar.offset(0., 4.));
            canvas.stroke(top, bottom, 1., Rgba::rgb(0.35, 0.42, 0.5));
        }
    }
}

/// Кольцо вокруг ядра, в котором горят все дуги, и столб, пока держат сигнал.
fn beacon(canvas: &mut Canvas, beacon: Beacon, view: Rect) {
    let at = middle(beacon.cell);
    if beacon.arcs.count_ones() as usize == ARCS.len() {
        let pulse = 0.5 + 0.5 * sin(beacon.time * 3.);
        let color = Rgba::WHITE.alpha(0.55);
        canvas.arc(at, 18. + pulse * 4., (0., TAU), 28, 2., color);
    }
    let top = middle(Cell {
        y: 0,
        ..beacon.cell
    });
    let shaft = Rect::new(at.x, top.y, 0., at.y - top.y);
    if beacon.calls && view.grow(32.).intersects(shaft) {
        rainbow::column(canvas, beacon.cell);
    }
}

/// Пластина над ядром: столбик на каждую дугу, над зажжённым — сама дуга.
fn arcs(canvas: &mut Canvas, beacon: Beacon) {
    const DIM: Rgba = Rgba::rgb(0.42, 0.44, 0.48).alpha(0.9);
    const PLATE: Rgba = Rgba::rgb(0.08, 0.09, 0.12).alpha(0.92);
    canvas.move_to(middle(beacon.cell));
    canvas.rect(Rect::new(-12., -14., 22., 8.), PLATE);
    for (arc, color) in ARCS.into_iter().enumerate() {
        let x = arc as f32 * 3. - 10.;
        let is_lit = beacon.arcs >> arc & 1 == 1;
        let ink = if is_lit {
            BEAM[usize::from(color)]
        } else {
            DIM
        };
        canvas.rect(Rect::new(x, -12., 2., 5.), ink);
        if is_lit {
            for (left, top) in [(x, -16.), (x - 1., -18.), (x + 1., -18.)] {
                canvas.rect(Rect::new(left, top, 2., 2.), ink);
            }
        }
    }
    canvas.move_to(Vec2::default());
}

/// Купола голубых маяков. Погашенный не виден: защита кончилась.
fn domes(canvas: &mut Canvas, places: &[Cell], view: Rect) {
    const SPAN: f32 = ((PHAROS_DOME_RADIUS * 2 + 1) * SIZE) as f32;
    let color = BEAM[usize::from(GREEN | BLUE)];
    let near = view.grow(SIZE as f32);
    for at in places.iter().map(|&place| middle(place)) {
        let dome = Rect::new(at.x - SPAN / 2., at.y - SPAN / 2., SPAN, SPAN);
        let across = dome.x < near.right() && dome.right() > near.x;
        if across && dome.y < near.bottom() && dome.bottom() > near.y {
            canvas.rect(dome, color.alpha(0.16));
            canvas.frame(dome, 1., color.alpha(0.55));
        }
    }
}
