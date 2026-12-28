//! Горные козы (scripts/entities/mountain_goats.gd): котики с рожками и бородкой живут у вершин с друзами
//! кристаллов. Скачут с уступа на уступ, чаще вверх, а подойдёт котик — «Мее-у!» и прочь.
//!
//! У каждого экрана козы свои, как белки: миру и друзьям о них ничего не известно.

use crate::{
    body::{cell_of, Space},
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{sin, Vec2},
    rng::Rng,
    sound::{Cue, Sound},
    terrain::{HEIGHT, WIDTH},
    world::GameWorld,
};
use alloc::vec::Vec;
use core::f64::consts::PI;

/// Сколько их и сколько раз каждая ищет себе уступ, не дальше стольких столбцов от вершины.
const HERD: usize = 5;
const TRIES: usize = 12;
const NEAR: i32 = 6;
/// Прыжок: сколько секунд в воздухе, на сколько столбцов и рядов и как высоко над прямой.
const HOP_TIME: f64 = 0.55;
const HOP_REACH: i32 = 4;
const HOP_UP: i32 = 4;
const HOP_ARC: f64 = 22.0;
/// Дальше стольких столбцов от своей вершины не уходит.
const HOME: i32 = 14;
/// Отдыхает между прыжками от стольких до стольких секунд.
const REST: [f64; 2] = [2.5, 6.0];
/// Котик ближе — блеет и скачет прочь. «Мее-у!» видно столько секунд.
const SHY: f64 = 56.0;
const BLEAT: f64 = 1.6;
const FADE: f64 = 0.4;
/// «GOAT»: случай коз не совпадает со случаем мира.
const SALT: i64 = 0x474F_4154;

/// Шкурки: основа и пятна.
const FURS: [(Rgba, Rgba); 3] = [
    (Rgba::opaque(0xF2EEE6), Rgba::opaque(0xC8B8A0)),
    (Rgba::opaque(0xE0D2BC), Rgba::opaque(0xA88E6E)),
    (Rgba::opaque(0xD6D6DC), Rgba::opaque(0x9A9AA8)),
];
const OUTLINE: Rgba = Rgba::opaque(0x4A4440);
const HORN: Rgba = Rgba::opaque(0x8A8078);
const HORN_TOP: Rgba = Rgba::opaque(0xB8AEA4);
const HOOF: Rgba = Rgba::opaque(0x3E3632);
const NOSE: Rgba = Rgba::opaque(0xE89AA0);
const BEARD: Rgba = Rgba::opaque(0xD8D0C4);
const BEARD_TIP: Rgba = Rgba::opaque(0xB8B0A4);

#[derive(Clone, Copy, Debug)]
struct Hop {
    from: Vec2,
    to: Vec2,
    /// Доля пути.
    share: f64,
}

#[derive(Clone, Debug)]
pub struct Goat {
    /// Где стоит: точка на земле между ног.
    feet: Vec2,
    /// Столбец её вершины.
    home: i32,
    /// Куда смотрит: 1 — вправо, −1 — влево.
    facing: i32,
    /// Сколько секунд до прыжка.
    rest: f64,
    hop: Option<Hop>,
    bleat: f64,
    fur: usize,
}

impl Goat {
    /// Где она сейчас. В прыжке — на дуге.
    pub fn at(&self) -> Vec2 {
        let Some(Hop { from, to, share }) = self.hop else {
            return self.feet;
        };
        let share = share.clamp(0.0, 1.0);
        let mut at = from.lerp(to, share);
        at.y = (at.y() - sin(PI * share) * HOP_ARC) as f32;
        at
    }

    /// Насколько видно «Мее-у!» над ней. `None` — молчит.
    pub fn bleats(&self) -> Option<f64> {
        (self.bleat > 0.0).then(|| (self.bleat / FADE).min(1.0))
    }

    /// Коза в числах: по ним её сверяют с игрой шаг за шагом.
    pub fn numbers(&self) -> [f64; 11] {
        let (to, share) = self
            .hop
            .map_or((self.feet, -1.0), |hop| (hop.to, hop.share));
        [
            self.feet.x(),
            self.feet.y(),
            self.home.into(),
            self.facing.into(),
            self.rest,
            share,
            to.x(),
            to.y(),
            self.bleat,
            self.fur as f64,
            self.at().y(),
        ]
    }

    /// Рисует козу. Начало холста — между ног. В прыжке ноги поджаты.
    pub fn draw(&self, canvas: &mut Canvas) {
        let (base, spots) = FURS[self.fur];
        let is_right = self.facing > 0;
        let mut paint = |x: f32, y: f32, w: f32, h: f32, color| {
            let x = if is_right { x } else { -x - w };
            canvas.rect(Rect::new(x, y, w, h), color);
        };
        let jumps = self.hop.is_some();
        let (leg, down) = if jumps { (2.0, 2.0) } else { (4.0, 0.0) };
        for x in [-6.0, -3.0, 2.0, 5.0] {
            paint(x, -leg, 2.0, leg, base.darkened(0.25));
            paint(x, -1.0, 2.0, 1.0, HOOF);
        }
        paint(-8.0, -11.0 + down, 15.0, 8.0, OUTLINE);
        paint(-7.0, -10.0 + down, 13.0, 6.0, base);
        paint(-5.0, -9.0 + down, 3.0, 2.0, spots);
        paint(1.0, -8.0 + down, 3.0, 2.0, spots);
        // Хвостик торчком.
        paint(-9.0, -13.0 + down, 2.0, 3.0, OUTLINE);
        paint(-9.0, -13.0 + down, 1.0, 2.0, base);
        let head = -17.0 + down;
        paint(5.0, head, 8.0, 7.0, OUTLINE);
        paint(6.0, head + 1.0, 6.0, 5.0, base);
        for ear in [6.0, 10.0] {
            paint(ear, head - 2.0, 2.0, 2.0, OUTLINE);
        }
        paint(4.0, head - 3.0, 3.0, 1.0, HORN);
        paint(2.0, head - 2.0, 2.0, 1.0, HORN);
        paint(5.0, head - 4.0, 2.0, 1.0, HORN_TOP);
        paint(9.0, head + 2.0, 1.0, 1.0, OUTLINE);
        paint(12.0, head + 3.0, 1.0, 1.0, NOSE);
        paint(9.0, head + 6.0, 2.0, 2.0, BEARD);
        paint(9.0, head + 8.0, 1.0, 1.0, BEARD_TIP);
    }
}

/// Стадо этого мира. Живёт оно только в Горах: у других краёв вершин нет.
pub struct Goats {
    pub list: Vec<Goat>,
    rng: Rng,
}

/// Где в столбце `x` стоять возле ряда `near`: твёрдая клетка, а над ней две пустые и сухие.
fn footing(space: &Space, x: i32, near: i32) -> Option<i32> {
    if !(1..WIDTH as i32 - 1).contains(&x) {
        return None;
    }
    let solid = |y: i32| space.def(x, y).solid;
    let stands = |&y: &i32| {
        let is_inside = (3..HEIGHT as i32 - 2).contains(&y);
        is_inside && solid(y) && !solid(y - 1) && !solid(y - 2) && !space.tile(x, y - 1).is_liquid()
    };
    let mut rows = (0..HOP_UP + 3).flat_map(|away| [near - away, near + away]);
    rows.find(stands)
}

fn spot(x: i32, y: i32) -> Vec2 {
    Vec2::new(f64::from(x * 16) + 8.0, f64::from(y * 16))
}

/// Клетка, на которой стоят.
fn ground(feet: Vec2) -> (i32, i32) {
    cell_of(feet.offset(0.0, 1.0))
}

impl Goats {
    /// Расселить коз по вершинам: у каждой одна-две, рядом с друзой.
    pub fn new(world: &GameWorld) -> Self {
        let land = &world.land;
        let space = world.space();
        let mut rng = Rng::new(land.seed ^ SALT);
        let mut list = Vec::new();
        for peak in land.peaks.iter().cycle().take(HERD) {
            for _ in 0..TRIES {
                let x = peak.x + rng.int(-NEAR, NEAR);
                if (x - peak.x).abs() < 2 {
                    continue;
                }
                let column = x.clamp(0, WIDTH as i32 - 1) as usize;
                let Some(y) = footing(&space, x, land.surface[column].into()) else {
                    continue;
                };
                list.push(Goat {
                    feet: spot(x, y),
                    home: peak.x,
                    facing: if x < peak.x { 1 } else { -1 },
                    rest: rng.span(REST),
                    hop: None,
                    bleat: 0.0,
                    fur: rng.int(0, FURS.len() as i32 - 1) as usize,
                });
                break;
            }
        }
        Self { list, rng }
    }

    /// Состояние случая: по нему стадо сверяют с игрой.
    pub fn luck(&self) -> i64 {
        self.rng.state()
    }

    /// Прошло столько секунд. `hero` — где котик этого экрана, `None` — его не видно. Ответ — кто заблеял.
    pub fn step(&mut self, world: &GameWorld, hero: Option<Vec2>, dt: f64) -> Vec<Cue> {
        let space = world.space();
        let mut cues = Vec::new();
        let Self { list, rng } = self;
        for goat in list {
            goat.bleat = (goat.bleat - dt).max(0.0);
            if let Some(hop) = &mut goat.hop {
                hop.share += dt / HOP_TIME;
                if hop.share >= 1.0 {
                    goat.feet = hop.to;
                    goat.hop = None;
                    goat.rest = rng.span(REST);
                }
                continue;
            }
            // Землю под ней выкопали — встаёт ниже.
            let (x, y) = ground(goat.feet);
            if !space.def(x, y).solid {
                if let Some(y) = footing(&space, x, y) {
                    goat.feet.y = (y * 16) as f32;
                }
            }
            let near = hero.filter(|&hero| goat.feet.distance_to(hero) < SHY);
            if let Some(hero) = near.filter(|_| goat.bleat <= 0.0) {
                goat.bleat = BLEAT;
                cues.push(Cue {
                    sound: Sound::CatMeow,
                    at: Some(goat.feet),
                    volume: -10.0,
                    pitch: 1.35.into(),
                });
                let away = goat.feet.x() - hero.x();
                goat.hop(&space, rng, away);
                continue;
            }
            goat.rest -= dt;
            if goat.rest <= 0.0 {
                goat.hop(&space, rng, 0.0);
            }
        }
        cues
    }
}

impl Goat {
    /// Прыгнуть на уступ рядом, лучше повыше. `away` — в какую сторону от котика, ноль — в любую.
    fn hop(&mut self, space: &Space, rng: &mut Rng, away: f64) {
        let (x, y) = ground(self.feet);
        let mut best: Option<(f64, (i32, i32))> = None;
        for step in (-HOP_REACH..=HOP_REACH).filter(|&step| step != 0) {
            let is_back = away != 0.0 && (step > 0) != (away > 0.0);
            let to = x + step;
            if is_back || (to - self.home).abs() > HOME {
                continue;
            }
            let Some(row) = footing(space, to, y) else {
                continue;
            };
            if y - row > HOP_UP || row - y > HOP_UP + 2 {
                continue;
            }
            let score = f64::from(y - row) * 1.5 + f64::from(rng.randf()) * 2.0;
            if best.is_none_or(|(most, _)| score > most) {
                best = Some((score, (to, row)));
            }
        }
        let Some((_, (x, y))) = best else {
            self.rest = rng.span(REST);
            return;
        };
        let to = spot(x, y);
        self.facing = if to.x > self.feet.x { 1 } else { -1 };
        self.hop = Some(Hop {
            from: self.feet,
            to,
            share: 0.0,
        });
    }
}
