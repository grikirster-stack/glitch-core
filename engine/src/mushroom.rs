//! Атомный взрыв на экране (`WorldFX._on_atom_draw`): по старой кромке земли и воды бежит фронт волны, за
//! ним поднимаются пыль и брызги, блоки летят в завал и на вал, а под открытым небом растёт гриб.

use crate::{
    body::{center, TILE},
    canvas::{Canvas, Rect},
    catalog::{Catalog, Rgba},
    math::{sin, smoothstep, Vec2},
    pixels::Image,
    sound::{Cue, Sound},
    world::{arrival, Flung, Scenery, Shore, WAVE},
    worldgen::Cell,
};
use alloc::{rc::Rc, vec::Vec};
use core::f64::consts::{PI, TAU};

/// Столько секунд живёт гриб.
const LIFE: f64 = 5.;
/// Столько видны брызги и пыль за фронтом, столько самое большее летит блок, а потом оседает его пыль.
const SPRAY: f64 = 0.83;
const FLIGHT: f64 = 0.9;
const SETTLE: f64 = 0.42;
const FLASH: f64 = 0.11;
/// Гул приходит чуть позже фронта. Всплеск слышно из воды не дальше стольких точек.
const LAG: f64 = 0.1;
const SPLASH: f64 = 180.;
/// Углов у круга пыли и вспышки.
const CORNERS: usize = 18;

const GLARE: Rgba = Rgba::opaque(0xFFF1A8);
const SHADOW: Rgba = Rgba::opaque(0x3F394A);
const HOT: Rgba = Rgba::opaque(0x97422C);
const COOL: Rgba = Rgba::opaque(0xB6A7B6);
const LIT: Rgba = Rgba::opaque(0xF3A659);
const WATER: Rgba = Rgba::opaque(0xB8F1E9);
const CREST: Rgba = Rgba::opaque(0xFFD795);
const CLAY: Rgba = Rgba::opaque(0xA96851);
const ASH: Rgba = Rgba::opaque(0x8B7784);
const PALE: Rgba = Rgba::opaque(0xD9CCD3);

/// Блок, картинку которого просит взрыв.
#[derive(Clone, Copy)]
pub enum Block<'a> {
    /// Каким он стоял на карте до взрыва.
    Standing(Cell),
    /// Каким вылетел.
    Flying(&'a Flung),
}

/// Кромка и картинка её блока.
struct Spot {
    shore: Shore,
    look: Option<Rc<Image>>,
}

struct Flight {
    flung: Flung,
    from: Vec2,
    to: Vec2,
    color: Rgba,
    look: Option<Rc<Image>>,
}

pub struct Mushroom {
    cell: Cell,
    at: Vec2,
    /// Круг взрыва в точках.
    reach: f64,
    age: f64,
    is_open: bool,
    profile: Vec<Option<Shore>>,
    spots: Vec<Spot>,
    flights: Vec<Flight>,
    /// Звуки, которые придут вместе с фронтом, и когда.
    echoes: Vec<(f64, Cue)>,
}

fn mix(from: f64, to: f64, share: f64) -> f64 {
    from + (to - from) * share
}

fn lip(shore: &Shore) -> Vec2 {
    let up = if shore.is_wet { 0. } else { TILE * 0.51 };
    shore.at - Vec2::new(0., up)
}

/// Квадрат с такой стороной, повёрнутый вокруг своей середины: углы по часовой стрелке.
fn square(at: Vec2, side: f64, turn: f64) -> [Vec2; 4] {
    let half = side * 0.5;
    let corner = |x: f64, y: f64| at + Vec2::new(x * half, y * half).rotated(turn);
    [
        corner(-1., -1.),
        corner(1., -1.),
        corner(1., 1.),
        corner(-1., 1.),
    ]
}

fn disc(canvas: &mut Canvas, at: Vec2, radius: f64, ink: Rgba) {
    let point = |i: usize| at + Vec2::from_angle(TAU * i as f64 / CORNERS as f64) * radius;
    canvas.blob((0..CORNERS).map(point).collect(), ink);
}

/// Пыль от удара блока, `share` — сколько она уже осела.
fn dust(canvas: &mut Canvas, flight: &Flight, share: f64) {
    for i in 0..3 {
        let i = f64::from(i);
        let up = share * (8. + 9. * flight.flung.seed);
        let aside = Vec2::new((i - 1.) * (6. + 18. * share), -up);
        let size = (6. + share * 11.) * (1. - 0.16 * i);
        let ink = flight.color.lightened(0.25).alpha((1. - share) * 0.35);
        disc(canvas, flight.to + aside, size, ink);
    }
}

impl Mushroom {
    /// `ear` — откуда слушает игрок, `look` — какими блоки были на карте.
    pub fn new(
        scenery: &Scenery,
        catalog: &Catalog,
        ear: Vec2,
        look: impl Fn(Block) -> Option<Rc<Image>>,
    ) -> Self {
        let place = |Cell { x, y }: Cell| center((x, y));
        let at = place(scenery.cell);
        let reach = (f64::from(scenery.radius) + 0.5) * TILE;
        let sound = |sound, at, volume, pitch: f64| Cue {
            sound,
            at: Some(at),
            volume,
            pitch: pitch.into(),
        };
        let near = (ear - at).limit_length(reach);
        let roll = sound(Sound::AtomRumble, at + near, -3., 1.);
        let mut echoes = Vec::from([(arrival(near, reach, scenery.aspect()) + LAG, roll)]);
        let far = |shore: &Shore| shore.at.distance_squared_to(ear);
        let splash = scenery.shores.iter().filter(|shore| shore.is_wet);
        let splash = splash.filter(|shore| far(shore) < SPLASH * SPLASH);
        if let Some(shore) = splash.min_by(|a, b| far(a).total_cmp(&far(b))) {
            echoes.push((
                shore.arrives,
                sound(Sound::BirdSplash, shore.at, -2.5, 0.72),
            ));
        }
        let spots = scenery.shores.iter().map(|&shore| Spot {
            shore,
            look: (!shore.is_wet)
                .then(|| look(Block::Standing(shore.cell)))
                .flatten(),
        });
        let flights = scenery.flung.iter().map(|&flung| Flight {
            flung,
            from: place(flung.from),
            to: place(flung.to),
            color: catalog.tile(flung.tile).color,
            look: look(Block::Flying(&flung)),
        });
        Self {
            cell: scenery.cell,
            at,
            reach,
            age: 0.,
            is_open: scenery.is_open,
            profile: scenery.profile.clone(),
            spots: spots.collect(),
            flights: flights.collect(),
            echoes,
        }
    }

    /// Проживает кадр и отдаёт звуки, которые до игрока уже дошли.
    pub fn advance(&mut self, dt: f64) -> impl Iterator<Item = Cue> + '_ {
        self.age += dt;
        let age = self.age;
        let come = self
            .echoes
            .extract_if(.., move |&mut (time, _)| time <= age);
        come.map(|(_, cue)| cue)
    }

    pub fn is_over(&self) -> bool {
        self.age > LIFE
    }

    /// `view` — кадр в точках мира. `calm` — «Меньше глитча»: вспышки нет.
    pub fn draw(&self, canvas: &mut Canvas, view: Rect, calm: bool) {
        let size = (self.reach * 0.82).clamp(86., 150.);
        let size = size.min(f64::from(view.h) * 0.36);
        let near = view.grow(84.);
        if self.age < WAVE + SPRAY {
            self.draw_front(canvas, near);
        }
        let corner = self.at - Vec2::new(size * 1.6, size * 2.);
        let (wide, tall) = ((size * 3.2) as f32, (size * 2.4) as f32);
        if view.intersects(Rect::new(corner.x, corner.y, wide, tall)) {
            if !calm && self.age < FLASH {
                let share = self.age / FLASH;
                let ink = GLARE.alpha(0.48 * (1. - share));
                disc(canvas, self.at, size * mix(0.17, 0.52, share), ink);
            }
            if self.is_open {
                self.draw_cloud(canvas, size);
            }
        }
        if self.age < WAVE + SPRAY {
            for spot in &self.spots {
                if near.contains(spot.shore.at.x, spot.shore.at.y) {
                    self.draw_spray(canvas, spot);
                }
            }
        }
        if self.age < WAVE + FLIGHT + SETTLE {
            self.draw_flights(canvas, near);
        }
    }

    /// Светлая кромка бежит по рельефу. Через обрыв она не перескакивает, а на воде меняет цвет.
    fn draw_front(&self, canvas: &mut Canvas, near: Rect) {
        for pair in self.profile.windows(2) {
            let [Some(start), Some(end)] = pair else {
                continue;
            };
            let (from, to) = (lip(start), lip(end));
            let (first, last) = (start.arrives, end.arrives);
            let is_seen = near.contains(from.x, from.y) || near.contains(to.x, to.y);
            let is_smooth = (from.y() - to.y()).abs() <= TILE * 2.1;
            let lives = first.min(last)..first.max(last) + 0.32;
            if !is_seen || !is_smooth || !lives.contains(&self.age) {
                continue;
            }
            let passed = (self.age - (first + last) * 0.5).max(0.);
            let fade = 1. - smoothstep(0.035, 0.32, passed);
            let ink = if start.is_wet && end.is_wet {
                WATER
            } else {
                CREST
            };
            let share = (self.age - lives.start) / (first - last).abs().max(0.01);
            let share = share.clamp(0., 1.);
            let (from, to) = if first <= last {
                (from, from.lerp(to, share))
            } else {
                (to.lerp(from, share), to)
            };
            let above = Vec2::new(0., -1.);
            canvas.stroke(from + above, to + above, 9., ink.alpha(fade * 0.32));
            canvas.stroke(from, to, 3., ink.alpha(fade * 0.81));
        }
    }

    /// Горячий столб поднимает шляпку, она расходится, остывает и уходит по ветру.
    fn draw_cloud(&self, canvas: &mut Canvas, size: f64) {
        let (at, age) = (self.at, self.age);
        let lift = smoothstep(0., 1.7, age);
        let spread = smoothstep(0.27, 1.78, age);
        let cool = smoothstep(0.38, 2.7, age);
        let opacity = smoothstep(0., 0.15, age) * (1. - smoothstep(2.6, LIFE, age));
        let wind = smoothstep(0.9, LIFE, age);
        let up = -mix(0.08, 0.98, lift) - 0.16 * wind;
        let top = at + Vec2::new(0.32 * wind - 0.08 * lift, up) * size;
        let dry = CLAY.lerp(COOL, cool);
        let deep = HOT.lerp(SHADOW, cool);
        let glow = LIT.lerp(ASH, cool);
        let cream = GLARE.lerp(PALE, cool);
        let mut puff = |at: Vec2, size: (f64, f64), (age, phase), count, ink: Rgba, alpha| {
            let size = Vec2::new(size.0, size.1);
            billow(canvas, at, size, (age, phase), count, ink.alpha(alpha));
        };
        let chimney = opacity * (1. - smoothstep(1.91, 3.24, age));
        if chimney > 0.015 {
            for i in 0..5 {
                let u = f64::from(i) / 5.;
                let churn = sin(f64::from(i) * 1.84 - age * 2.7);
                let aside = Vec2::new(churn * (0.03 + 0.035 * u), 0.035) * size;
                let foot = at.lerp(top, u * 0.9) + aside;
                let scale = size * (0.2 - 0.075 * u);
                let alpha = chimney * (0.4 + 0.39 * u);
                let ink = deep.lerp(dry, u * 0.33);
                puff(
                    foot,
                    (scale, scale * 1.19),
                    (age, 1.7 + u * 2.),
                    24,
                    ink,
                    alpha,
                );
                let inner = foot + Vec2::new(-scale * 0.11, -scale * 0.2);
                let wide = (scale * 0.63, scale * 0.79);
                puff(inner, wide, (age, u * 2.), 20, glow, chimney * 0.53);
            }
        }
        let cap = Vec2::new(
            size * mix(0.21, 0.92, spread),
            size * (mix(0.24, 0.43, spread) - 0.026 * wind),
        );
        let mut mass = |(x, y), (w, h), life, count, ink, alpha| {
            let at = top + Vec2::new(cap.x() * x, cap.y() * y);
            puff(at, (cap.x() * w, cap.y() * h), life, count, ink, alpha);
        };
        // Массы дыма подламываются в разное время, высокая уходит по ветру первой.
        let roll = sin(age * 2.4) * 0.1;
        let crown = (-0.08 + 0.16 * wind, -0.55);
        let smoke = dry.lerp(cream, 0.32);
        let side = dry.lerp(glow, 0.39);
        let belly = deep.lerp(glow, 0.39);
        mass(
            (0.06, 0.14),
            (1.07, 0.89),
            (age, 0.2),
            44,
            deep,
            opacity * 0.93,
        );
        mass(
            (0.44, -0.12 - roll),
            (0.6, 0.77),
            (age, 1.2),
            32,
            dry,
            opacity * 0.96,
        );
        mass(crown, (0.67, 0.83), (age, 2.1), 36, smoke, opacity * 0.93);
        mass(
            (-0.48, 0.02 + roll),
            (0.57, 0.81),
            (age, 3.7),
            32,
            side,
            opacity * 0.94,
        );
        mass(
            (0.12, 0.3),
            (0.77, 0.52),
            (age, 5.7),
            34,
            belly,
            opacity * 0.9,
        );
        let heat = opacity * (1. - smoothstep(0.66, 1.72, age));
        if heat > 0.018 {
            mass(
                (-0.23, -0.1),
                (0.65, 0.49),
                (age * 1.2, 0.7),
                26,
                glow,
                heat * 0.9,
            );
            mass(
                (-0.35, -0.23),
                (0.39, 0.25),
                (age * 1.35, 2.1),
                22,
                cream,
                heat * 0.85,
            );
        }
        let skirt = smoothstep(0., 0.22, age) * (1. - smoothstep(0.38, 1.8, age));
        if skirt > 0.02 {
            for i in 0..7 {
                let n = f64::from(i);
                let u = (n - 3.) / 3.;
                let rise = -age * (0.035 + 0.13 * (1. - u.abs()));
                let at = at + Vec2::new(u * (0.2 + age * 1.35), rise) * size;
                let wide = (size * 0.27, size * (0.07 + 0.02 * f64::from(i % 2)));
                let ink = deep.lerp(glow, 0.28 + 0.06 * n);
                puff(at, wide, (age, n), 18, ink, skirt * 0.47);
            }
        }
    }

    /// Что взлетает с кромки, когда по ней прошёл фронт: из воды — брызги, с земли — крошка.
    fn draw_spray(&self, canvas: &mut Canvas, spot: &Spot) {
        let Shore {
            cell,
            at,
            arrives,
            is_wet,
            is_changed,
            seed,
        } = spot.shore;
        let age = self.age - arrives;
        if !(0. ..SPRAY).contains(&age) {
            return;
        }
        let side = if cell.x < self.cell.x { -1. } else { 1. };
        let alpha = 1. - smoothstep(0.23, SPRAY, age);
        let front = 1. - smoothstep(0., 0.24, age);
        let (ink, width) = if is_wet { (WATER, 3.) } else { (GLARE, 2.3) };
        let lip = lip(&spot.shore);
        if front > 0. {
            let away = Vec2::new(side * (9. + age * 90.), -5. - 6. * seed);
            canvas.stroke(lip, lip + away, width, ink.alpha(front * 0.94));
        }
        let whole = Rect::new(0., 0., TILE as f32, TILE as f32);
        if let Some(look) = spot.look.as_ref().filter(|_| is_changed && age < 0.17) {
            let squash = sin(age / 0.17 * PI) * 3.;
            let corner = at - Vec2::new(TILE * 0.5, TILE * 0.5 - squash);
            let to = Rect::new(corner.x, corner.y, whole.w, (TILE - squash) as f32);
            let tint = Rgba::rgb(0.88, 0.74, 0.64).alpha(front);
            canvas.region(look, to, whole, tint);
        }
        for i in 0..if is_wet { 4 } else { 3 } {
            let i = f64::from(i);
            let speed = seed * 29. + 40. + i * 20.;
            let up = if is_wet { 44. } else { 0. } + 54. + i * 17. + seed * 23.;
            let drop = lip + Vec2::new(side * age * speed, age * (age * 112. - up));
            if is_wet {
                let tail = drop - Vec2::new(side * 3., age * 7. - 3.);
                canvas.stroke(drop, tail, 1.5, ink.alpha(alpha * 0.88));
                continue;
            }
            let size = 3. + seed * 2.5 + i * 0.65;
            let turn = seed * TAU + side * age * 7.;
            if let Some(look) = &spot.look {
                let from = Rect::new((1. + i * 3.) as f32, 3., size as f32, size as f32);
                let tint = Rgba::rgb(1., 0.88, 0.69).alpha(alpha);
                canvas.turned(look, square(drop, size, turn), from, tint);
            } else {
                let tip = drop + Vec2::from_angle(turn) * size;
                canvas.stroke(drop, tip, 2.5, LIT.alpha(alpha));
            }
        }
    }

    /// Блоки летят и кувыркаются. Сначала тёмные подложки, на них блоки, сверху пыль тех, что уже упали.
    fn draw_flights(&self, canvas: &mut Canvas, near: Rect) {
        let mut flying = Vec::new();
        let mut landed = Vec::new();
        for flight in &self.flights {
            let (from, to, seed) = (flight.from, flight.to, flight.flung.seed);
            let age = self.age - flight.flung.arrives;
            let whole = mix(0.54, FLIGHT, seed);
            if !(0. ..whole + SETTLE).contains(&age) {
                continue;
            }
            if age >= whole {
                if near.contains(to.x, to.y) {
                    landed.push((flight, (age - whole) / SETTLE));
                }
                continue;
            }
            let share = age / whole;
            let lift = ((to.x() - from.x()).abs() * 0.19).clamp(13., 58.) + 8. * seed;
            let at = from.lerp(to, share) - Vec2::new(0., 4. * share * (1. - share) * lift);
            if !near.contains(at.x, at.y) {
                continue;
            }
            let way = if to.x < from.x { -1. } else { 1. };
            let turn = way * (0.28 + share * mix(2.4, 5.3, seed));
            let side = TILE * mix(0.72, 1.02, seed);
            let shade = flight.color.darkened(0.56).alpha(0.88);
            canvas.blob(square(at, side + 2., turn).into(), shade);
            flying.push((flight, square(at, side, turn)));
        }
        let whole = Rect::new(0., 0., TILE as f32, TILE as f32);
        for (flight, corners) in flying {
            match &flight.look {
                Some(look) => canvas.turned(look, corners, whole, Rgba::rgb(1., 0.92, 0.8)),
                None => canvas.blob(corners.into(), flight.color),
            }
        }
        for (flight, share) in landed {
            dust(canvas, flight, share);
        }
    }
}

/// Клуб дыма с такими полуосями: край ходит волнами, и чем старше клуб, тем дальше они ушли.
fn billow(
    canvas: &mut Canvas,
    at: Vec2,
    size: Vec2,
    (age, phase): (f64, f64),
    count: usize,
    ink: Rgba,
) {
    let (bend, slow, fast) = (1.4 + phase, phase - age * 1.27, phase + age * 1.45);
    let point = |i: usize| {
        let turn = TAU / count as f64 * i as f64;
        let ripple = 1.
            + sin(turn * 3. + bend) * 0.12
            + sin(turn * 5. + slow) * 0.1
            + sin(turn * 9. + fast) * 0.033;
        let way = Vec2::from_angle(TAU * i as f64 / count as f64);
        at + Vec2::new(way.x() * size.x(), way.y() * size.y()) * ripple
    };
    canvas.blob((0..count).map(point).collect(), ink);
}
