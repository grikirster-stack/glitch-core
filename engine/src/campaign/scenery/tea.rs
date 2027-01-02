//! Письмо лекаря: стол-пенёк на поляне, чайник на костре, травы — и тень, которая зашла на чай.

use super::{blink::campfire, Site, FRAME, TIMBER, WARM};
use crate::{
    campaign::{sketch::Pen, Station},
    canvas::Canvas,
    cat::{Look, Pose, Stance},
    catalog::Rgba,
    knock::halo,
    math::{sin, Vec2},
    night::Shadow,
    shades::{self, Shade},
    terrain::Biome,
    world::{Visitor, HERBS, KETTLE, TABLE},
};

const BARK: Rgba = Rgba::opaque(0x6B4A34);
const WOOD: Rgba = Rgba::opaque(0xC99A62);
const RING: Rgba = Rgba::opaque(0xA97C4C);
const CAP: Rgba = Rgba::opaque(0xD9534A);
const CAP_SPOT: Rgba = Rgba::opaque(0xFFF2E2);
const STEM: Rgba = Rgba::opaque(0xF0E2C8);
const TIN: Rgba = Rgba::opaque(0x7E8A98);
const TIN_LIGHT: Rgba = Rgba::opaque(0xB4C0CC);
const CUP: Rgba = Rgba::opaque(0xFFF8EC);
const CUP_MARK: [Rgba; 2] = [Rgba::opaque(0x4FB286), Rgba::opaque(0x8B6BD6)];
const LEAF: Rgba = Rgba::opaque(0x6FD08A);
const GLOW: Rgba = Rgba::rgb(0.72, 1.0, 0.78);
/// Лепестки трёх трав: ромашки, мяты и земляники.
const PETALS: [Rgba; 3] = [
    Rgba::opaque(0xFFFBEA),
    Rgba::opaque(0x9FF0D0),
    Rgba::opaque(0xFF8FA0),
];
/// Пенёк: половина ширины и высота. Чашки стоят по краям, стульчики-грибы — дальше.
const STUMP: (f64, f64) = (17.0, 14.0);
const CUPS: f64 = 9.0;
const STOOL: f64 = 31.0;

/// Чашка: начало координат — её донышко.
fn cup(pen: &mut Pen, mark: Rgba) {
    pen.rect((-3.5, -6.0, 7.0, 6.0), CUP);
    pen.rect((3.5, -5.0, 2.0, 3.0), CUP);
    pen.rect((-3.5, -3.0, 7.0, 1.0), mark);
}

/// Стульчик-гриб.
fn stool(pen: &mut Pen) {
    pen.rect((-3.0, -5.0, 6.0, 5.0), STEM);
    pen.shape(
        &[(-9.0, -5.0), (-6.0, -9.0), (6.0, -9.0), (9.0, -5.0)],
        CAP,
    );
    pen.rect((-5.0, -8.0, 2.0, 2.0), CAP_SPOT);
    pen.rect((2.0, -7.0, 2.0, 1.0), CAP_SPOT);
}

/// Пар над тем, где налит чай.
fn steam(pen: &mut Pen, age: f64) {
    for i in 0..3 {
        let phase = (age * 0.5 + f64::from(i) * 0.33) % 1.0;
        let x = sin(age * 1.7 + f64::from(i) * 2.0) * 2.0;
        pen.rect(
            (x, -8.0 - phase * 12.0, 2.0, 2.0),
            Rgba::WHITE.alpha(0.5 * (1.0 - phase)),
        );
    }
}

/// Чашка у мордочки: её наклоняют, пока пьют.
fn sip(canvas: &mut Canvas, at: Vec2, facing: i32, mark: Rgba) {
    let paw = at.offset(f64::from(facing) * 8.0, -1.0);
    canvas.aside(paw, |canvas| cup(&mut Pen(canvas), mark));
}

impl Site<'_> {
    /// Деревянная табличка лекаря и его сумка: они за клетками мира.
    pub(super) fn tea(&self, canvas: &mut Canvas) {
        canvas.aside(self.ground(TABLE - 9), |canvas| {
            let mut pen = Pen(canvas);
            pen.rect((-1.5, -26.0, 3.0, 26.0), TIMBER);
            pen.rect((-13.0, -34.0, 26.0, 14.0), WOOD);
            pen.frame((-13.0, -34.0, 26.0, 14.0), 1.0, BARK);
            // Зелёный крест лекаря.
            pen.rect((-1.5, -31.0, 3.0, 8.0), LEAF);
            pen.rect((-4.0, -28.5, 8.0, 3.0), LEAF);
        });
    }

    /// Стол, чайник и гостья.
    pub(super) fn tea_table(&self, canvas: &mut Canvas) {
        let party = &self.mission.act.tea;
        let is_ready = self.mission.has(Station::Kettle) || !self.mission.is_running();
        let (table, age) = (self.ground(TABLE), self.age);
        canvas.aside(table, |canvas| {
            for way in [-1.0, 1.0] {
                canvas.aside(Vec2::new(way * STOOL, 0.0), |canvas| stool(&mut Pen(canvas)));
            }
            let mut pen = Pen(canvas);
            let (half, tall) = STUMP;
            pen.rect((-half + 2.0, -tall, 2.0 * half - 4.0, tall), BARK);
            pen.rect((-half, -tall - 3.0, 2.0 * half, 4.0), WOOD);
            pen.rect((-half + 5.0, -tall - 2.0, 2.0 * half - 10.0, 1.0), RING);
            let shade = party.shade.map_or(0.0, |shade| shade.cup);
            // Ту чашку, из которой пьют, держат в лапе.
            for (way, mark, held) in [(-1.0, CUP_MARK[0], party.cup), (1.0, CUP_MARK[1], shade)] {
                if !is_ready || held > 0.0 {
                    continue;
                }
                canvas.aside(Vec2::new(way * CUPS, -tall - 3.0), |canvas| {
                    let mut pen = Pen(canvas);
                    cup(&mut pen, mark);
                    steam(&mut pen, age + way);
                });
            }
        });
        canvas.aside(self.ground(KETTLE), |canvas| {
            let mut pen = Pen(canvas);
            for way in [-1.0, 1.0] {
                pen.line((way * 15.0, 0.0), (0.0, -34.0), 2.0, TIMBER);
            }
            pen.line((0.0, -34.0), (0.0, -24.0), 1.0, FRAME);
        });
        if let Some(shade) = &party.shade {
            self.draw_visitor(canvas, shade);
            if shade.cup > 0.0 {
                sip(canvas, shade.at, shade.facing, CUP_MARK[1]);
            }
        }
    }

    /// Чашка в лапе самого котика: она поверх него.
    pub(super) fn tea_cup(&self, canvas: &mut Canvas) {
        let hero = &self.world.hero;
        if self.mission.act.tea.cup > 0.0 {
            sip(canvas, hero.position, hero.facing, CUP_MARK[0]);
        }
    }

    /// Гостья в грибной шляпке: такие тени ходят по этому лесу и в игре.
    fn draw_visitor(&self, canvas: &mut Canvas, visitor: &Visitor) {
        let shade = Shade {
            kind: Shadow::Echo,
            chases: false,
            facing: visitor.facing,
            walks: visitor.stride != 0.0,
            stunned: false,
            frozen: false,
            phase: self.age + visitor.stride,
            life: 1.0,
            called: false,
            listens: visitor.cup > 0.0,
            scarf: None,
        };
        // Поза котика нужна только двойнику, а она — эхо.
        let pose = Pose {
            facing: visitor.facing,
            walk: 0.0,
            breath: self.age,
            speed: 0.0,
            air: visitor.is_flying,
            work: false,
            crouch: false,
            stance: Stance::Free,
        };
        canvas.aside(visitor.at, |canvas| {
            shades::draw(canvas, &shade, Biome::Mushroom, (Look(0), &pose));
        });
    }

    /// Костёр под чайником, травы и фонарик над столом.
    pub(super) fn tea_lights(&self, canvas: &mut Canvas) {
        let age = self.age;
        canvas.aside(self.ground(KETTLE), |canvas| {
            halo(canvas, Vec2::new(0.0, -8.0), 46.0, WARM.alpha(0.2));
            let mut pen = Pen(canvas);
            campfire(&mut pen, age);
            pen.rect((-7.0, -25.0, 14.0, 9.0), TIN);
            pen.rect((-7.0, -25.0, 14.0, 2.0), TIN_LIGHT);
            pen.rect((7.0, -22.0, 4.0, 2.0), TIN);
            pen.frame((-4.0, -29.0, 8.0, 5.0), 1.0, TIN);
            canvas.aside(Vec2::new(0.0, -20.0), |canvas| steam(&mut Pen(canvas), age));
        });
        if self.mission.has(Station::Herbs) || !self.mission.is_running() {
            return;
        }
        for (herb, (aside, petal)) in HERBS.into_iter().zip(PETALS).enumerate() {
            if self.mission.act.tea.has(herb) {
                continue;
            }
            canvas.aside(self.ground(aside), |canvas| {
                let sway = sin(age * 1.6 + herb as f64) * 1.2;
                halo(canvas, Vec2::new(0.0, -9.0), 22.0, GLOW.alpha(0.35));
                let mut pen = Pen(canvas);
                for (x, tall) in [(-4.0, 9.0), (0.0, 13.0), (4.0, 10.0)] {
                    let tip = (x + sway, -tall);
                    pen.line((x * 0.4, 0.0), tip, 1.0, LEAF);
                    pen.disk(tip, 2.5, petal);
                    pen.rect((tip.0 - 0.5, tip.1 - 0.5, 1.0, 1.0), WARM);
                }
            });
        }
    }
}
