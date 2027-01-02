//! Письмо вожака: укрытия, из которых торчат ушки, хвостик из шести котят и тени, лежанка у костра и общий зевок.

use super::{blink::campfire, Site, FRAME, WARM};
use crate::{
    campaign::{
        sketch::{Pen, AMBER},
        Station,
    },
    canvas::Canvas,
    cat::{Look, Pose, Stance, OUTLINE},
    catalog::Rgba,
    echo::{song::SCALE, tone},
    kitten::{self, Figure},
    knock::halo,
    math::{sin, Vec2},
    nap,
    night::Shadow,
    shades::{self, Shade},
    terrain::Biome,
    world::{Cub, CAMPFIRE, HIDES, SHADE, YAWN},
};

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// Какие они, по порядку укрытий: рыжий, белый, серый, пятнистый, тёмный и сиамский.
const COATS: [Look; HIDES.len()] = [Look(2), Look(5), Look(4), Look(8), Look(3), Look(7)];
const LEAF: [Rgba; 3] = [c(0x2F6B4A), c(0x3F8A5A), c(0x5CAB6C)];
const BARK: [Rgba; 2] = [c(0x5E4232), c(0x7E5C44)];
const STRAW: [Rgba; 2] = [c(0xB5854A), c(0xE0B46E)];
const SPIRIT: Rgba = c(0x2A2146);
/// Котёнок рисуется вокруг своей серединки, а стоит — вот на столько ниже.
const STANDS: f64 = 3.5;
/// Из укрытия ушки торчат на столько точек выше земли. Ближе стольких точек котёнок волнуется.
const PEEKS: [f64; HIDES.len()] = [20.0, 21.0, 19.0, 17.0, 17.0, 23.0];
const NEAR: f64 = 110.0;
/// Лежанка: половина ширины и на сколько точек от земли на ней лежат.
const BED: f64 = 58.0;
const SOFT: f64 = 6.0;
/// Тень-котёнок во столько раз меньше взрослой.
const SMALL: f32 = 0.62;

/// Чем отличаются укрытия. Начало координат — земля под серединой.
fn hide(pen: &mut Pen, which: usize) {
    match which {
        0 => {
            for (x, y, radius, ink) in [
                (-9.0, -8.0, 9.0, LEAF[0]),
                (9.0, -8.0, 10.0, LEAF[0]),
                (0.0, -11.0, 11.0, LEAF[1]),
                (-4.0, -14.0, 5.0, LEAF[2]),
            ] {
                pen.disk((x, y), radius, ink);
            }
            for (x, y) in [(-11.0, -9.0), (5.0, -7.0), (11.0, -12.0), (-2.0, -5.0)] {
                pen.rect((x, y, 3.0, 3.0), c(0xE0504A));
            }
        }
        1 => {
            pen.rect((-12.0, -16.0, 24.0, 16.0), BARK[0]);
            pen.rect((-10.0, -16.0, 4.0, 16.0), BARK[1]);
            pen.rect((3.0, -16.0, 3.0, 16.0), BARK[1]);
            pen.rect((-13.0, -18.0, 26.0, 4.0), c(0xC99A62));
            pen.rect((-16.0, -4.0, 32.0, 4.0), BARK[0]);
        }
        2 => {
            pen.shape(
                &[(-14.0, -15.0), (14.0, -15.0), (11.0, 0.0), (-11.0, 0.0)],
                STRAW[0],
            );
            for row in 0..3 {
                let y = -13.0 + 5.0 * f64::from(row);
                for i in 0..5 {
                    let x = -11.0 + 5.0 * f64::from(i) + f64::from(row % 2) * 2.0;
                    pen.rect((x, y, 3.0, 2.0), STRAW[1]);
                }
            }
            pen.rect((-16.0, -17.0, 32.0, 4.0), STRAW[1]);
        }
        3 => {
            pen.shape(
                &[
                    (-22.0, 0.0),
                    (-14.0, -9.0),
                    (-2.0, -14.0),
                    (12.0, -10.0),
                    (22.0, 0.0),
                ],
                c(0xB5643A),
            );
            for (i, ink) in [0xE0904A, 0xD9534A, 0xF0C050, 0xC97A3A]
                .into_iter()
                .enumerate()
            {
                let x = -14.0 + 8.0 * i as f64;
                pen.rect((x, -8.0 + (i % 2) as f64 * 3.0, 6.0, 3.0), c(ink));
                pen.rect((x + 3.0, -4.0, 5.0, 2.0), c(ink));
            }
        }
        4 => {
            pen.rect((-20.0, -14.0, 36.0, 14.0), BARK[0]);
            pen.rect((-20.0, -12.0, 36.0, 3.0), BARK[1]);
            pen.rect((-20.0, -5.0, 36.0, 2.0), BARK[1]);
            pen.disk((16.0, -7.0), 7.5, c(0xC99A62));
            pen.disk((16.0, -7.0), 5.0, FRAME);
        }
        _ => {
            pen.rect((-5.0, -12.0, 10.0, 12.0), c(0xF0E2C8));
            pen.shape(
                &[
                    (-18.0, -11.0),
                    (-13.0, -20.0),
                    (0.0, -24.0),
                    (13.0, -20.0),
                    (18.0, -11.0),
                ],
                c(0xD9534A),
            );
            for (x, y) in [(-10.0, -17.0), (2.0, -21.0), (9.0, -15.0)] {
                pen.rect((x, y, 4.0, 3.0), c(0xFFF2E2));
            }
        }
    }
}

/// Две макушки с ушками над укрытием: одни ушки и глаза.
fn peek(pen: &mut Pen, look: Look, age: f64) {
    let [base, dark, iris] = look.colors();
    for x in [-5.0, 2.0] {
        pen.rect((x, -5.0, 3.0, 5.0), OUTLINE);
        pen.rect((x + 1.0, -4.0, 1.0, 4.0), dark);
    }
    pen.rect((-6.0, -2.0, 12.0, 9.0), OUTLINE);
    pen.rect((-5.0, -1.0, 10.0, 8.0), base);
    if age % 3.1 > 0.14 {
        pen.rect((-3.0, 1.0, 2.0, 2.0), iris);
        pen.rect((1.0, 1.0, 2.0, 2.0), iris);
    }
}

/// Свернулся и спит: спинка, ушки и хвост вокруг.
fn curled(pen: &mut Pen, [base, dark]: [Rgba; 2], edge: Rgba, breath: f64) {
    let rise = if sin(breath * 2.2) > 0.0 { 1.0 } else { 0.0 };
    pen.rect((-7.0, -7.0 - rise, 14.0, 7.0 + rise), edge);
    pen.rect((-5.0, -9.0 - rise, 9.0, 3.0), edge);
    pen.rect((-6.0, -6.0 - rise, 12.0, 5.0 + rise), base);
    pen.rect((-4.0, -8.0 - rise, 7.0, 2.0), base);
    pen.rect((-3.0, -7.0 - rise, 2.0, 1.0), dark);
    // Мордочка справа, хвост закрывает носик.
    for x in [2.0, 6.0] {
        pen.rect((x, -9.0, 2.0, 3.0), edge);
    }
    pen.rect((1.0, -7.0, 8.0, 7.0), edge);
    pen.rect((2.0, -6.0, 6.0, 5.0), base);
    pen.rect((3.0, -4.0, 2.0, 1.0), edge);
    pen.rect((6.0, -4.0, 2.0, 1.0), edge);
    pen.rect((-5.0, -2.0, 9.0, 2.0), dark);
}

/// Мур-р-р: дуги расходятся от мурлыки в обе стороны, выше и слабее.
pub(super) fn purr(pen: &mut Pen, age: f64, ink: Rgba) {
    for way in [-1.0, 1.0] {
        for i in 0..3 {
            let share = (age * 0.7 + f64::from(i) / 3.0) % 1.0;
            let (x, y) = (way * (12.0 + 16.0 * share), -4.0 - 7.0 * share);
            let light = ink.alpha(0.9 * (1.0 - share));
            pen.rect((x - 1.0, y - 4.0, 2.0, 8.0), light);
            pen.rect((x - 1.0 - way * 2.0, y - 6.0, 2.0, 2.0), light);
            pen.rect((x - 1.0 - way * 2.0, y + 4.0, 2.0, 2.0), light);
        }
    }
}

impl Site<'_> {
    /// Лежанка из веток и мха: она за клетками мира, а края у неё — впереди.
    pub(super) fn brood(&self, canvas: &mut Canvas) {
        canvas.aside(self.ground(0), |canvas| {
            let mut pen = Pen(canvas);
            pen.shape(
                &[
                    (-BED - 6.0, 0.0),
                    (-BED, -15.0),
                    (BED, -15.0),
                    (BED + 6.0, 0.0),
                ],
                BARK[0],
            );
            pen.rect((-BED + 4.0, -14.0, 2.0 * BED - 8.0, 10.0), c(0x8FBF6A));
        });
    }

    /// Укрытия, хвостик и край лежанки.
    pub(super) fn brood_front(&self, canvas: &mut Canvas) {
        let (age, brood) = (self.age, &self.mission.act.brood);
        let seeks = self.mission.is_running() && !self.mission.has(Station::Litter);
        for (which, aside) in HIDES.into_iter().enumerate() {
            let ground = self.ground(aside);
            canvas.aside(ground, |canvas| {
                if seeks && !brood.has(which) {
                    let away = (self.world.hero.position.x() - ground.x()).abs();
                    let (pace, high) = if away < NEAR { (9.0, 3.5) } else { (2.2, 2.0) };
                    let hop = high * sin(age * pace + which as f64 * 1.7);
                    canvas.aside(Vec2::new(0.0, -PEEKS[which] - hop), |canvas| {
                        peek(&mut Pen(canvas), COATS[which], age + which as f64);
                    });
                }
                hide(&mut Pen(canvas), which);
            });
        }
        let time = self.world.clock.seconds;
        for cub in &brood.cubs {
            self.cub(canvas, cub, time);
        }
        canvas.aside(self.ground(0), |canvas| {
            let mut pen = Pen(canvas);
            for i in 0..9 {
                let x = -BED - 4.0 + 13.5 * f64::from(i);
                pen.rect(
                    (x, -5.0 - f64::from(i % 2), 15.0, 5.0),
                    BARK[i as usize % 2],
                );
                pen.rect((x + 4.0, -6.0 - f64::from(i % 2), 5.0, 2.0), LEAF[1]);
            }
        });
    }

    fn cub(&self, canvas: &mut Canvas, cub: &Cub, time: f64) {
        let who = usize::from(cub.who);
        let hop = if cub.stride > 0.0 {
            sin(cub.stride).abs() * 2.5
        } else {
            0.0
        };
        // Дошёл до своего места на лежанке — запрыгнул на неё.
        let is_abed = self.mission.has(Station::Nest) && cub.stride == 0.0 || cub.is_asleep;
        let high = if is_abed { SOFT } else { hop };
        let at = cub.at.offset(0.0, STANDS - high);
        if who == SHADE {
            return self.small_shade(canvas, cub, at);
        }
        let scarf = tone(SCALE[who]);
        canvas.aside(at, |canvas| {
            if cub.is_asleep {
                let [base, dark, _] = COATS[who].colors();
                canvas.aside(Vec2::new(0.0, 4.5), |canvas| {
                    let mut pen = Pen(canvas);
                    curled(&mut pen, [base, dark], OUTLINE, time + who as f64);
                    pen.rect((-1.0, -3.0, 3.0, 2.0), scarf);
                });
                let rise = (time * 0.5 + who as f64 * 0.37) % 1.0;
                let over = Vec2::new(6.0 + 4.0 * rise, -8.0 - 12.0 * rise);
                nap::draw_letter(canvas, over, 4, Rgba::WHITE.alpha(0.8 * (1.0 - rise)));
                return;
            }
            let figure = Figure {
                at: cub.at,
                look: COATS[who],
                facing: cub.facing,
                // Рот открыт, пока он зевает.
                breath: if cub.yawn > 0.0 {
                    YAWN - cub.yawn
                } else {
                    time + 0.4 * who as f64
                },
                calls: cub.yawn > 0.0,
                rides: false,
                home: None,
            };
            kitten::draw(canvas, &figure);
            Pen(canvas).rect((-3.0, 0.0, 6.0, 2.0), scarf);
        });
    }

    /// Седьмая: тень ростом с котёнка. Уснула — и тает, как сон.
    fn small_shade(&self, canvas: &mut Canvas, cub: &Cub, at: Vec2) {
        let (age, melted) = (self.age, self.mission.act.brood.melted);
        if cub.is_asleep {
            canvas.aside(at.offset(0.0, 4.5), |canvas| {
                canvas.faded(1.0 - melted, |canvas| {
                    curled(&mut Pen(canvas), [SPIRIT, c(0x4A3C78)], c(0x171030), age);
                });
                let mut pen = Pen(canvas);
                for i in 0..10 {
                    let i = f64::from(i);
                    let share = (melted * 1.4 - i * 0.04).clamp(0.0, 1.0);
                    let x = 9.0 * sin(i * 2.4) + 4.0 * sin(age * 2.0 + i);
                    let light = sin(share * core::f64::consts::PI);
                    pen.rect((x, -5.0 - 34.0 * share, 2.0, 2.0), c(0xB9A6FF).alpha(light));
                }
            });
            return;
        }
        let shade = Shade {
            kind: Shadow::Echo,
            chases: false,
            facing: cub.facing,
            walks: cub.stride > 0.0,
            stunned: false,
            frozen: false,
            phase: age + cub.stride,
            life: 1.0,
            called: false,
            listens: cub.yawn > 0.0,
            scarf: None,
        };
        // Поза котика нужна только двойнику, а она — эхо.
        let pose = Pose {
            facing: cub.facing,
            walk: 0.0,
            breath: age,
            speed: 0.0,
            air: false,
            work: false,
            crouch: false,
            stance: Stance::Free,
        };
        canvas.aside(at, |canvas| {
            canvas.enlarged(SMALL, |canvas| {
                shades::draw(canvas, &shade, Biome::Forest, (Look(0), &pose));
            });
            if cub.yawn > 0.0 {
                Pen(canvas).rect(
                    (f64::from(cub.facing) * 2.0 - 1.0, -3.0, 2.0, 3.0),
                    c(0xB9A6FF),
                );
            }
        });
    }

    /// Костёр у лежанки и искорки там, где хихикают.
    pub(super) fn brood_lights(&self, canvas: &mut Canvas) {
        let age = self.age;
        canvas.aside(self.ground(CAMPFIRE), |canvas| {
            halo(canvas, Vec2::new(0.0, -8.0), 64.0, WARM.alpha(0.2));
            let mut pen = Pen(canvas);
            for x in [-13.0, 9.0] {
                pen.rect((x, -3.0, 5.0, 3.0), c(0x8A8F9C));
            }
            campfire(&mut pen, age);
        });
        if self.mission.has(Station::Litter) || !self.mission.is_running() {
            return;
        }
        for (which, aside) in HIDES.into_iter().enumerate() {
            if self.mission.act.brood.has(which) {
                continue;
            }
            canvas.aside(self.ground(aside), |canvas| {
                let mut pen = Pen(canvas);
                for i in 0..3 {
                    let share = (age * 0.6 + f64::from(i) * 0.33 + which as f64 * 0.21) % 1.0;
                    let x = 13.0 * sin(f64::from(i) * 2.3 + which as f64);
                    let y = -PEEKS[which] - 8.0 - 14.0 * share;
                    let light = sin(share * core::f64::consts::PI);
                    pen.rect((x - 2.0, y, 5.0, 1.0), AMBER.alpha(light));
                    pen.rect((x, y - 2.0, 1.0, 5.0), AMBER.alpha(light));
                }
            });
        }
    }

    /// Вожак зевает сам, а потом мурлычет.
    pub(super) fn brood_paw(&self, canvas: &mut Canvas) {
        let (hero, act) = (&self.world.hero, &self.mission.act);
        let way = f64::from(hero.facing);
        canvas.aside(hero.position, |canvas| {
            let mut pen = Pen(canvas);
            if act.brood.yawn() > 0.0 {
                yawn(&mut pen, way);
            }
            if act.held > 0.0 && self.mission.is_open(Station::Lull) {
                purr(&mut pen, self.age, WARM);
            }
        });
    }
}

/// Открытый рот взрослого котика.
fn yawn(pen: &mut Pen, way: f64) {
    pen.rect((way * 3.0 - 2.0, -4.0, 4.0, 4.0), OUTLINE);
    pen.rect((way * 3.0 - 1.0, -3.0, 2.0, 3.0), c(0xFF8FA8));
}

/// Лежанка помещается на сцене между укрытиями.
const _: () = assert!(HIDES[2] < -4 && HIDES[3] > 4);
