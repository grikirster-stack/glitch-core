//! Письмо звонаря: чаша, на дне которой Ядро, — радужные слои, молоточек, который по нему звенит, и огонёк внутри.

use super::{lerp, side, Site, TIMBER, WARM};
use crate::{
    campaign::{sketch::Pen, Station},
    canvas::Canvas,
    catalog::Rgba,
    knock::halo,
    math::{cos, sin, Vec2},
    world::CORE,
    worldgen::letters::BOWL,
};
use core::f64::consts::{PI, TAU};

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// Ядро: радиус и слои, снаружи внутрь.
const RADIUS: f64 = 36.0;
const LAYERS: [Rgba; 6] = [
    c(0xE0504A),
    c(0xF0A03C),
    c(0xF2DC5E),
    c(0x6CC46A),
    c(0x4FA8D8),
    c(0x9A6CD0),
];
const OUTLINE: Rgba = c(0x2A1E24);
const LIGHT: Rgba = c(0xFFF3C4);
const GLOW: Rgba = Rgba::rgb(1.0, 0.7, 0.36);
/// Чаша за Ядром, сверху вниз. Она чуть шире своих ступенек: между ними не должно быть видно неба.
const SPARE: f64 = 26.0;
const DEPTHS: [Rgba; 4] = [c(0x3A1714), c(0x4E1F16), c(0x6E2D18), c(0x95401C)];
const LAVA: Rgba = c(0xF07A2E);
const SPARK: Rgba = c(0xFFC24D);
/// Звон расходится столько секунд, а молоточком машут столько.
const RINGS: f64 = 0.8;
const SWING: f64 = 0.28;
/// Эхо вопроса обходит чашу за столько секунд.
const ECHO: f64 = 2.4;

impl Site<'_> {
    /// Жаркая чаша за клетками мира: чем глубже, тем светлее, и по стенкам течёт лава.
    pub(super) fn heart(&self, canvas: &mut Canvas) {
        let (middle, half, deep) = BOWL;
        let (wide, low) = (side(half + deep), side(deep));
        canvas.aside(self.ground(middle), |canvas| {
            let mut pen = Pen(canvas);
            let count = DEPTHS.len() as f64;
            for (i, ink) in DEPTHS.into_iter().enumerate() {
                let (from, to) = (i as f64 / count, (i as f64 + 1.0) / count);
                let edge = |share: f64| lerp(wide, side(half), share) + SPARE;
                pen.shape(
                    &[
                        (-edge(from), low * from),
                        (edge(from), low * from),
                        (edge(to), low * to),
                        (-edge(to), low * to),
                    ],
                    ink,
                );
            }
            for (x, high, thick) in [(-104.0, 52.0, 9.0), (-82.0, 76.0, 5.0), (98.0, 58.0, 10.0)] {
                self.stream(&mut pen, (x, high), low, thick);
            }
        });
    }

    /// Струйка лавы из норки в стене: капли бегут вниз.
    fn stream(&self, pen: &mut Pen, (x, high): (f64, f64), low: f64, wide: f64) {
        pen.disk((x, high), wide * 1.25, OUTLINE);
        pen.disk((x, high + 1.0), wide * 0.95, c(0x8A2E14));
        pen.disk((x, high + 2.0), wide * 0.5, LAVA);
        pen.rect((x - wide * 0.5, high, wide, low - high), LAVA);
        pen.rect((x - wide * 0.5, high, 2.0, low - high), SPARK.alpha(0.7));
        for i in 0..4 {
            let share = (self.age * 0.5 + f64::from(i) * 0.25) % 1.0;
            pen.rect((x - 1.0, lerp(high, low, share), 3.0, 7.0), SPARK);
        }
    }

    /// Ядро светит само, темнота его не гасит.
    pub(super) fn heart_core(&self, canvas: &mut Canvas) {
        let Some(foot) = self.foot(Station::Shell) else {
            return;
        };
        let push = self.world.knock.push();
        let warm = 0.5 + 0.5 * sin(self.age * 1.8);
        canvas.aside(foot.offset(0.0, -CORE), |canvas| {
            halo(
                canvas,
                Vec2::default(),
                150.0,
                GLOW.alpha(0.24 + 0.16 * push),
            );
            halo(
                canvas,
                Vec2::default(),
                84.0,
                GLOW.alpha(0.34 + 0.22 * push),
            );
            let mut pen = Pen(canvas);
            // Лапы из чёрного камня держат его над полом.
            for way in [-1.0, 1.0] {
                pen.shape(
                    &[
                        (way * 12.0, 33.0),
                        (way * 30.0, 16.0),
                        (way * 27.0, CORE),
                        (way * 15.0, CORE),
                    ],
                    OUTLINE,
                );
            }
            pen.0.enlarged((1.0 + 0.03 * push) as f32, |canvas| {
                layers(&mut Pen(canvas), warm);
            });
            self.ember(pen.0);
            self.chimes(&mut pen);
        });
        self.sparks(canvas);
    }

    /// Огонёк внутри: сперва он бродит сам по себе, а позвали — подплывает к тому, кто слушает.
    fn ember(&self, canvas: &mut Canvas) {
        let near = self.mission.act.ember.near;
        let Some(foot) = self.foot(Station::Shell) else {
            return;
        };
        let way = if self.world.hero.position.x() < foot.x() {
            -1.0
        } else {
            1.0
        };
        let turn = self.age * 0.9;
        let roams = (RADIUS * 0.24 * cos(turn), RADIUS * 0.2 * sin(turn * 1.7));
        let comes = (way * RADIUS * 0.68, RADIUS * 0.22 + sin(self.age * 2.2));
        let at = Vec2::new(lerp(roams.0, comes.0, near), lerp(roams.1, comes.1, near));
        let beat = self.world.knock.push();
        let light = 0.55 + 0.35 * near + 0.1 * sin(self.age * 5.0);
        halo(
            canvas,
            at,
            15.0 + 13.0 * near + 8.0 * beat,
            LIGHT.alpha(light),
        );
        let mut pen = Pen(canvas);
        pen.disk((at.x(), at.y()), 3.0 + 2.0 * near + 1.5 * beat, Rgba::WHITE);
    }

    /// Постучали — звенит. Приложили ухо — слышно стук. Спросили — по чаше идёт эхо.
    fn chimes(&self, pen: &mut Pen) {
        let act = &self.mission.act;
        let has_rung = act.count > 0 && self.mission.is_open(Station::Shell)
            || self.mission.found.last() == Some(&Station::Shell);
        if has_rung && act.time < RINGS {
            let share = act.time / RINGS;
            for i in 0..3 {
                let radius = RADIUS + 6.0 + 30.0 * share + 9.0 * f64::from(i);
                pen.arc(
                    (0.0, 0.0),
                    radius,
                    (0.0, TAU),
                    40,
                    2.0,
                    LIGHT.alpha(0.8 * (1.0 - share)),
                );
            }
        }
        if act.held > 0.0 && self.mission.is_open(Station::Ear) {
            let Some(foot) = self.foot(Station::Shell) else {
                return;
            };
            let away = self.world.hero.position.x() - foot.x();
            let (from, to) = if away < 0.0 {
                (PI - 0.5, PI + 0.5)
            } else {
                (-0.5, 0.5)
            };
            for i in 0..3 {
                let share = (act.held + f64::from(i) * 0.33) % 1.0;
                let radius = lerp(RADIUS * 0.5, away.abs().max(RADIUS + 8.0), share);
                let light = 0.9 * sin(share * PI);
                pen.arc(
                    (0.0, 0.0),
                    radius,
                    (from, to),
                    14,
                    2.0,
                    Rgba::WHITE.alpha(light),
                );
            }
        }
        if self.mission.found.last() == Some(&Station::Shout) && act.time < ECHO {
            let share = act.time / ECHO;
            for i in 0..3 {
                let radius = 30.0 + 190.0 * share - 16.0 * f64::from(i);
                if radius > 0.0 {
                    let light = 0.5 * (1.0 - share) * (1.0 - 0.25 * f64::from(i));
                    pen.arc((0.0, 12.0), radius, (PI, TAU), 36, 2.0, LIGHT.alpha(light));
                }
            }
        }
    }

    /// Искры поднимаются из чаши.
    fn sparks(&self, canvas: &mut Canvas) {
        let (middle, half, deep) = BOWL;
        canvas.aside(self.ground(middle).offset(0.0, side(deep)), |canvas| {
            let mut pen = Pen(canvas);
            for i in 0..18 {
                let i = f64::from(i);
                let phase = (self.age * 0.16 + i * 0.618) % 1.0;
                let x = side(half) * 1.5 * (2.0 * ((i * 0.7549) % 1.0) - 1.0);
                let x = x * (1.0 + 0.5 * phase) + 5.0 * sin(self.age + i);
                let light = sin(phase * PI) * 0.9;
                pen.rect((x, -side(deep) * 1.1 * phase, 2.0, 2.0), SPARK.alpha(light));
            }
        });
    }

    /// Молоточек в лапе: им стучат по Ядру.
    pub(super) fn heart_mallet(&self, canvas: &mut Canvas) {
        if !self.mission.is_open(Station::Shell) && !self.mission.is_open(Station::Descend) {
            return;
        }
        let (hero, act) = (&self.world.hero, &self.mission.act);
        let blow = if act.count > 0 {
            (1.0 - act.time / SWING).clamp(0.0, 1.0)
        } else {
            0.0
        };
        let way = f64::from(hero.facing);
        let turn = lerp(-1.1, 0.1, sin(blow * PI * 0.5));
        let tip = (way * cos(turn) * 11.0, sin(turn) * 11.0);
        canvas.aside(hero.position.offset(way * 7.0, -1.0), |canvas| {
            let mut pen = Pen(canvas);
            pen.line((0.0, 0.0), tip, 2.0, TIMBER);
            pen.disk(tip, 4.5, OUTLINE);
            pen.disk(tip, 3.5, WARM);
            pen.rect((tip.0 - 1.0, tip.1 - 3.0, 2.0, 6.0), c(0xE0504A));
        });
    }
}

fn layers(pen: &mut Pen, warm: f64) {
    pen.disk((0.0, 0.0), RADIUS + 2.0, OUTLINE);
    for (i, ink) in LAYERS.into_iter().enumerate() {
        pen.disk((0.0, 0.0), RADIUS * (1.0 - 0.1 * i as f64), ink);
    }
    pen.disk((0.0, 0.0), RADIUS * 0.42, c(0xFFE9B0));
    pen.disk(
        (0.0, 0.0),
        RADIUS * (0.22 + 0.06 * warm),
        Rgba::WHITE.alpha(0.8),
    );
    // Блик: оно гладкое и целое.
    pen.arc(
        (0.0, 0.0),
        RADIUS * 0.86,
        (PI * 1.12, PI * 1.42),
        10,
        3.0,
        Rgba::WHITE.alpha(0.6),
    );
}
