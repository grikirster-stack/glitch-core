//! «Точка сбора»: декорация принадлежит линзе, не карте мира. Цели для пальца и котики
//! нарисованы с одним началом и масштабом, даже когда камера догоняет героя на узком экране.
mod sky;
use super::{
    meeting::{mate_at, stop_at, Meeting, FLOWER, KITTEN, LANDING, PLACES},
    star,
};
use crate::{
    canvas::{Canvas, Rect},
    cat::{self, patch::Embroidery, Gesture, Look, Mood, Outfit, Pose, Stance},
    catalog::Rgba,
    echo::{
        song::{Song, SCALE},
        tone, Art,
    },
    math::{move_toward, round, sin, Vec2},
    reactions::{draw_face, Face},
    rocket::{Ship, HEIGHT},
    seven::LANDS,
};
use alloc::vec::Vec;
use core::f64::consts::{PI, TAU};

/// Размещение безопасной части экрана и мест полянки (meeting_clearing.gd).
#[derive(Clone, Copy)]
pub struct Layout {
    pub room: Rect,
    pub origin: Vec2,
    pub zoom: f64,
}
impl Layout {
    pub fn new(room: Rect, hero_x: f64) -> Self {
        let w = f64::from(room.w);
        let h = f64::from(room.h);
        let ground = f64::from(room.bottom())
            - if h < 380. {
                128.
            } else {
                (h * 0.30).clamp(161., 260.)
            };
        let zoom = (w / 452.)
            .clamp(1.65, 4.)
            .min((ground - f64::from(room.y)) / 110.)
            .max(0.1);
        let scroll = (zoom * 229. - w * 0.5).max(0.);
        let origin = Vec2::new(
            f64::from(room.x) + w * 0.5 - (hero_x * zoom).clamp(-scroll, scroll),
            ground,
        )
        .rounded();
        Self { room, origin, zoom }
    }
    pub fn at(self, x: f64, y: f64) -> Vec2 {
        self.origin + Vec2::new(x, y) * self.zoom
    }
    /// Цель грядки — Some(None); пол вне целей — None.
    pub fn hit(self, point: Vec2) -> Option<Option<usize>> {
        let radius = (22. * self.zoom).max(22.);
        core::iter::once(None).chain((0..7).map(Some)).find(|&s| {
            let delta = point - self.at(s.map_or(FLOWER, |i| PLACES[i]), -16.);
            delta.x().abs() <= radius && delta.y().abs() <= radius * 1.32
        })
    }
}

pub struct Clearing {
    sky: sky::Sky,
    ship: Ship,
    seed: i64,
    friends: Vec<(i64, Look, f64)>,
}

impl Clearing {
    pub fn new(seed: i64, song: &Song, art: &Art) -> Self {
        Self {
            sky: sky::Sky::new(seed, song, art),
            ship: Ship::bake(),
            seed,
            friends: Vec::new(),
        }
    }
    /// Только товарищи в той же комнате; за котиком идут не больше трёх. UID удерживает каждого на своём пути.
    pub fn follow(&mut self, who: impl Iterator<Item = (i64, Look)>, spot: Option<usize>, dt: f64) {
        let mut next = Vec::new();
        for (i, (id, look)) in who.take(3).enumerate() {
            let goal = mate_at(spot, i);
            let from = self
                .friends
                .iter()
                .find(|f| f.0 == id)
                .map_or(goal, |f| f.2);
            next.push((id, look, move_toward(from, goal, 174. * dt)));
        }
        self.friends = next;
    }

    pub fn draw(
        &self,
        c: &mut Canvas,
        layout: Layout,
        m: &Meeting,
        song: &Song,
        own: Look,
        embroidery: Option<Embroidery<'_>>,
        calm: bool,
    ) {
        let z = layout.zoom;
        let t = m.time;
        let mask = m.mask(song);
        self.sky
            .draw(c, layout.room, layout.origin.y(), z, mask, t, m.reply, calm);
        let mut ship = layout.at(-43., -9.);
        let flies = m.landing > 0.;
        if flies {
            let fraction = m.landing / LANDING;
            ship = ship.offset(0., -(layout.origin.y() + 24.) * fraction * fraction);
            let flame = if calm {
                20.
            } else {
                20. + f64::from(round(2. * sin(t * 15.) + sin(t * 23.)))
            };
            self.ship.flame(c, ship, z, flame * z, Rgba::WHITE);
        }
        self.ship.hull(c, ship, z, HEIGHT, flies, Rgba::WHITE);
        for (seat, x) in PLACES.into_iter().enumerate() {
            let feet = layout.at(x, 0.);
            let land = LANDS[seat];
            let phase = (seat + 2) as f64 * 1.7;
            let look = member(self.seed, seat);
            let color = tone(SCALE[seat]);
            let active = m.spot == Some(seat);
            let smile = (flies || active && m.arrived).then_some(Face::Happy);
            actor(
                c,
                feet,
                z,
                look,
                Outfit::of(land),
                Some(color),
                None,
                if m.x >= x { 1 } else { -1 },
                false,
                active || flies,
                smile,
                phase,
                t,
                calm,
            );
            let light = feet.offset(0., -(42. + sin(t * 2.5 + seat as f64)) * z);
            c.disk(light, z * 7., Rgba::opaque(0x0c0d24).alpha(0.64));
            star(c, light, color, z * if active { 7. } else { 4.4 }, 1.);
            if active {
                c.arc(light, 9. * z, (0., TAU), 28, 1.5, Rgba::WHITE);
            }
        }
        let sings = m.voice > 0. && m.spot.is_none();
        let mood = if m.reply > 0. {
            Some(Face::Wow)
        } else if m.bloom > 0. && m.bloom < 1. {
            Some(Face::Shine)
        } else {
            None
        };
        actor(
            c,
            layout.at(KITTEN, 1.),
            z * 0.68,
            NEWBORN,
            Outfit::default(),
            None,
            None,
            -1,
            false,
            m.spot.is_none(),
            if sings { Some(Face::Sing) } else { mood },
            0.,
            t,
            calm,
        );
        if !flies {
            let mood = if sings && m.duet {
                Some(Face::Sing)
            } else {
                mood
            };
            for (i, &(_, look, x)) in self.friends.iter().enumerate().rev() {
                let goal = mate_at(m.spot, i);
                let target = if x != goal {
                    goal
                } else {
                    m.spot.map_or(FLOWER, |s| PLACES[s])
                };
                actor(
                    c,
                    layout.at(x, 5. - i as f64),
                    z,
                    look,
                    Outfit::default(),
                    None,
                    None,
                    if target > x { 1 } else { -1 },
                    x != goal,
                    false,
                    mood,
                    (12 - i) as f64 * 1.7,
                    t,
                    calm,
                );
            }
            let faces_right = if m.arrived {
                m.spot.is_none_or(|s| s >= 3)
            } else {
                stop_at(m.spot) > m.x
            };
            let feet = layout.at(m.x, 6.);
            actor(
                c,
                feet,
                z,
                own,
                Outfit::default(),
                None,
                embroidery,
                if faces_right { 1 } else { -1 },
                !m.arrived,
                false,
                mood,
                1.7,
                t,
                calm,
            );
            if m.spot.is_some() || !m.arrived {
                star(
                    c,
                    feet.offset(0., -38. * z),
                    Rgba::opaque(0xf7ca78),
                    3. * z,
                    1.,
                );
            }
        }
        c.aside(layout.at(FLOWER, 8.).rounded(), |c| {
            c.enlarged(z as f32, |c| garden(c, m, song))
        });
    }
}

/// Котёнок Мурры.
pub(crate) const NEWBORN: Look = Look(12 | 4 << 4 | 2 << 8 | 3 << 12);

/// Как выглядит тот из Первой семёрки, чьё это место в гамме. Номер дома решает, какая у кого шёрстка: в линзе и в самом
/// новом мире они одни и те же.
pub(crate) fn member(home: i64, seat: usize) -> Look {
    const COATS: [u16; 7] = [2, 10, 4, 13, 8, 5, 9];
    let coat = COATS[(home.rem_euclid(7) as usize + seat) % 7];
    let head = 4 + ((home >> 4) + (LANDS[seat] as i64 - 1)).rem_euclid(4) as u16;
    Look(coat | head << 4 | 2 << 8 | (seat as u16 % 4) << 12)
}

/// Котик на поляне. `feet` — где он стоит, `z` — во сколько раз он крупнее обычного.
#[allow(clippy::too_many_arguments)]
pub(crate) fn actor(
    c: &mut Canvas,
    feet: Vec2,
    z: f64,
    look: Look,
    outfit: Outfit,
    tint: Option<Rgba>,
    stitch: Option<Embroidery<'_>>,
    facing: i32,
    walking: bool,
    wave: bool,
    expression: Option<Face>,
    phase: f64,
    t: f64,
    calm: bool,
) {
    // Узкий овал тени в мировых точках, под лапами каждого котика.
    for y in -2_i32..=2 {
        let w = [9., 8., 5.][y.unsigned_abs() as usize] * z;
        c.rect(
            Rect::new(
                feet.x - w as f32,
                feet.y + y as f32 * z as f32,
                (2. * w) as f32,
                z as f32,
            ),
            Rgba::hex(0x16204099),
        );
    }
    let moving = walking && !calm;
    let pose = Pose {
        facing,
        walk: if moving { t * 11. + phase } else { 0. },
        breath: if calm { 0. } else { t + phase },
        speed: if moving { 1. } else { 0. },
        air: false,
        work: wave,
        crouch: false,
        stance: Stance::Free,
    };
    let mood = Mood {
        tint: tint.map(|color| (color, 0.15)),
        ..Mood::default()
    };
    let torso = cat::tops(&pose).1;
    let wave_hand = if wave {
        Gesture::Reach {
            from: Vec2::new(3., f64::from(torso) + 1.),
            to: Vec2::new(
                9.,
                f64::from(torso) - if calm { 1. } else { sin(t * 9. + phase) },
            ),
        }
    } else {
        Gesture::None
    };
    c.aside(feet.offset(0., -11. * z).rounded(), |c| {
        c.enlarged(z as f32, |c| {
            cat::draw_clothed(c, look, &pose, &mood, &outfit, (stitch, None), wave_hand);
            if let Some(hue) = tint {
                badge(c, &pose, hue);
            }
            if !calm {
                let face =
                    expression.or_else(|| (((t + phase) % 4.7) < 0.12).then_some(Face::Blink));
                if let Some(face) = face {
                    draw_face(
                        c,
                        face,
                        &pose,
                        tint.map_or(look.fur(), |col| look.fur().lerp(col, 0.15)),
                        outfit.respirator,
                    );
                }
            }
        })
    });
}

/// Значок у него на грудке — цвета его голоса. Точка ноль — середина котика.
pub(crate) fn badge(c: &mut Canvas, pose: &Pose, hue: Rgba) {
    let (_, torso) = cat::tops(pose);
    let x = if pose.facing > 0 { 0. } else { -4. };
    c.rect(
        Rect::new(x - 1., torso + 1., 5., 5.),
        Rgba::opaque(0x251e42),
    );
    c.rect(Rect::new(x, torso + 2., 3., 3.), hue);
    c.rect(Rect::new(x, torso + 2., 1., 1.), Rgba::WHITE);
}

/// Грядка: посередине её — точка ноль.
pub(crate) fn bed(c: &mut Canvas) {
    for (x, y, w, h, col) in [
        (-10., -3., 21., 6., 0x482444),
        (-9., -4., 19., 5., 0xba6354),
        (-7., -5., 15., 4., 0x70384f),
        (-8., -1., 17., 1., 0xffc679),
    ] {
        c.rect(Rect::new(x, y, w, h), Rgba::opaque(col));
    }
}

/// Цветок из семечка: `grown` — насколько он вырос, `hue` — его цвет. Возвращает середину венчика.
pub(crate) fn flower(c: &mut Canvas, grown: f64, hue: Rgba) -> Vec2 {
    let ink = Rgba::opaque;
    let h = f64::from(round(grown * 15.));
    let tip = Vec2::new(0., -4. - h);
    c.rect(Rect::new(0., tip.y, 2., h as f32), ink(0x7ecb59));
    c.rect(
        Rect::new(-4., (-5. - h * 0.4) as f32, 5., 3.),
        ink(0xdaf576),
    );
    c.rect(Rect::new(2., (-3. - h * 0.5) as f32, 4., 2.), ink(0x9aea69));
    c.disk(tip, 12., hue.alpha(0.2));
    for i in 0..5 {
        c.disk(
            (tip + Vec2::new(0., -1.).rotated(TAU * f64::from(i) / 5.) * (h * 0.32)).rounded(),
            h * 0.24,
            hue,
        );
    }
    star(c, tip, Rgba::WHITE, h * 0.27, 1.);
    tip
}

fn garden(c: &mut Canvas, m: &Meeting, song: &Song) {
    let ink = Rgba::opaque;
    bed(c);
    if m.bloom == 0. {
        star(
            c,
            Vec2::new(0., -8. + sin(m.time * 2.5)),
            tone(m.mask(song)).lightened(0.42),
            4.2,
            1.,
        );
        return;
    }
    let tip = flower(c, (m.bloom * 1.8).min(1.), tone(song.gift));
    let f = ((m.bloom - 0.55) / 0.45).clamp(0., 1.);
    if f > 0. {
        let seed = tip.offset(12. * f, 18. * f - 17. * sin(PI * f));
        c.disk(seed, 5., ink(0xf7ca78).alpha(0.25));
        c.rect(Rect::new(seed.x - 2., seed.y - 2., 4., 5.), ink(0xf7ca78));
        star(c, seed, Rgba::WHITE, 2.6 + sin(m.time * 3.2), 1.);
    }
}
