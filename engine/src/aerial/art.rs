//! Рисунок радистов: антенна «рыбий скелет», ящик с трансивером, кабель и сами котики. Начало координат —
//! земля под мачтой. Размеры и тона — из шортсов (`_paint_yagi`, `_paint_rig`, `_paint_fox`), только ручка
//! настройки слева: до неё дотягивается Тим.

use super::{look, Act, Site, Voice, KIR, RIG, STEP, TIM};
use crate::{
    art::pal::{FRAME, HAZARD, METAL, METAL_D, METAL_HI, SCREEN},
    canvas::{Canvas, Rect},
    cat::{self, Gesture, Mood, Outfit, Pose, Stance, OUTLINE},
    catalog::Rgba,
    machines::DIGITS,
    math::{round, sin, Vec2},
    reactions::{draw_face, Face},
    theater::Booth,
    worker,
};
use core::f64::consts::PI;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

const STEEL: Rgba = c(0xC8CED8);
const STEEL_D: Rgba = c(0x7A8290);
const CREAM: Rgba = c(0xFFF4EA);
const AMBER: Rgba = c(0xFFC48A);
/// Свет, доска и тень ящика.
const WOOD: [Rgba; 3] = [c(0xC08A55), c(0xA0703F), c(0x7A5232)];
const COAX: Rgba = c(0x4E5464);
const RECORDS: Rgba = c(0xFF5A4A);
const HEARS: Rgba = c(0x6FE38A);
const DARK_LAMP: Rgba = c(0x5A3A40);
const FOX: [Rgba; 3] = [c(0xFFB066), c(0xE8743B), c(0xB8521E)];
const FOX_EAR: Rgba = c(0xFFC2A8);
const PHONES: [Rgba; 2] = [c(0xF48A7A), c(0xD9483B)];
/// Накидка сказочника и её золотая кайма. Рыжая она, как «Лиса».
const ROBE: [Rgba; 3] = FOX;
const TRIM: Rgba = c(0xE3B341);
const WAVE: Rgba = c(0xB8FFF0);
/// Тень под точками волн: видно их и на светлом небе.
const WAVE_RIM: Rgba = c(0x2F7E86);

/// Высота траверсы над ровной землёй. Длинный рефлектор не достаёт до трансивера.
const HIGH: f32 = 44.0;
/// Планки антенны: где на траверсе и на сколько торчит вверх и вниз. Сзади самая длинная, впереди — директоры.
const YAGI: [(f32, f32); 6] = [
    (-24.0, 13.0),
    (-14.0, 12.0),
    (-4.0, 11.0),
    (6.0, 10.0),
    (15.0, 9.0),
    (23.0, 8.0),
];
/// Низ трансивера: он стоит на ящике.
const DESK: f32 = -10.0;
/// Делений в шкале сигнала. Два последних — красные.
const BARS: usize = 8;
/// Дужек, до какой дали и какой раствор.
const WAVES: (i32, f64, f64) = (3, 42.0, 0.55);
/// Лиса сидит в рюкзаке за спиной Кира: насколько сбоку, на сколько точек высовывается, через сколько секунд и
/// как быстро.
const FOX_ASIDE: f64 = 12.0;
const FOX_RISES: (f64, f64, f64) = (15.0, 0.7, 0.35);

/// Что видно в этом кадре.
#[derive(Clone, Copy, Debug)]
pub struct Show {
    pub site: Site,
    /// Часы рисунка, секунды: котики дышат, шкала прыгает, волны бегут.
    pub time: f64,
    /// Чья сейчас реплика, что при ней делают и сколько секунд она уже висит.
    pub line: Option<(Voice, Act, f64)>,
    /// На сколько точек правее мачты стоит котик игрока, если он рядом: Кир повернётся к нему.
    pub guest: Option<f64>,
    /// Балаганчик, которым накрыли антенну: сегодня здесь театр.
    pub stage: Option<Booth>,
    /// Насколько выехал рупор на мачте: ноль — молчит. `None` — друзей со звёзд ещё нет, и рупора тоже.
    pub horn: Option<f64>,
    /// «Меньше глитча»: ничего не мелькает и не скачет.
    pub calm: bool,
}

impl Show {
    /// Что делает этот котик и сколько секунд. `None` — слушает.
    pub(super) fn role(&self, who: Voice) -> Option<(Act, f64)> {
        let (voice, act, age) = self.line?;
        (voice == who).then_some((act, age))
    }

    /// Высота траверсы над землёй под мачтой.
    fn boom(&self) -> f32 {
        HIGH + STEP as f32 * self.site.raise() as f32
    }

    /// Нарисовать что-то на земле, которая на столько клеток выше.
    fn lifted(&self, canvas: &mut Canvas, up: i32, draw: impl FnOnce(&mut Canvas)) {
        canvas.aside(Vec2::new(0.0, -STEP * f64::from(up)), draw);
    }

    /// Антенна, трансивер и оба котика, а в день театра — балаганчик между ними.
    pub fn draw(&self, canvas: &mut Canvas) {
        let Site { desk, kir, .. } = self.site;
        if let Some(stage) = &self.stage {
            stage.draw(canvas);
        } else {
            self.aerial(canvas);
            self.lifted(canvas, desk, |canvas| self.desk(canvas));
            self.cable(canvas);
            self.draw_horn(canvas);
        }
        self.lifted(canvas, desk, |canvas| self.cat(canvas, Voice::Tim));
        self.lifted(canvas, kir, |canvas| self.cat(canvas, Voice::Kir));
    }

    /// Что светится и ночью: цифры, лампочки, волны и круги у рупора, а у театра — огни рампы.
    pub fn shine(&self, canvas: &mut Canvas) {
        if let Some(stage) = &self.stage {
            return stage.shine(canvas);
        }
        self.lifted(canvas, self.site.desk, |canvas| self.screen(canvas, true));
        self.shine_horn(canvas);
        let (inward, k) = match self.line {
            Some((Voice::Air, _, age)) => (true, age),
            Some((_, Act::Calls, age)) => (false, age),
            _ => return,
        };
        let fades = (k * 4.0).min(1.0) * ((3.0 - k) * 2.0).clamp(0.0, 1.0);
        self.waves(canvas, inward, fades);
    }

    fn aerial(&self, canvas: &mut Canvas) {
        let high = self.boom();
        part(canvas, &[Rect::new(-4.0, -2.0, 8.0, 2.0)], WOOD[1]);
        part(canvas, &[Rect::new(-1.0, -high, 2.0, high - 2.0)], STEEL_D);
        let boom = Rect::new(-26.0, -high - 1.0, 51.0, 2.0);
        let rods = YAGI.map(|(x, half)| Rect::new(x, -high - half, 1.0, half * 2.0));
        for rod in rods.iter().chain([&boom]) {
            canvas.rect(rod.grow(1.0), OUTLINE);
        }
        for rod in rods.iter().chain([&boom]) {
            canvas.rect(*rod, STEEL);
        }
        canvas.rect(Rect { h: 1.0, ..boom }, CREAM);
        let (driven, _) = YAGI[1];
        part(
            canvas,
            &[Rect::new(driven - 1.0, -high - 2.0, 3.0, 4.0)],
            FRAME,
        );
        part(canvas, &[Rect::new(-2.0, -high - 2.0, 4.0, 4.0)], STEEL_D);
    }

    /// Ящик и трансивер на нём.
    fn desk(&self, canvas: &mut Canvas) {
        let x = RIG as f32;
        let chest = Rect::new(x - 15.0, -9.0, 30.0, 9.0);
        part(canvas, &[chest], WOOD[1]);
        canvas.rect(Rect { h: 1.0, ..chest }, WOOD[0]);
        canvas.rect(Rect::new(chest.x, -1.0, chest.w, 1.0), WOOD[2]);
        for seam in [-5.0, 4.0] {
            canvas.rect(Rect::new(x + seam, -8.0, 1.0, 7.0), WOOD[2]);
        }
        let case = Rect::new(x - 13.0, DESK - 13.0, 26.0, 13.0);
        part(canvas, &[case], METAL);
        canvas.rect(Rect { h: 1.0, ..case }, METAL_HI);
        canvas.rect(Rect::new(case.x, DESK - 1.0, case.w, 1.0), METAL_D);
        let glass = Rect::new(x - 5.0, DESK - 12.0, 17.0, 9.0);
        canvas.rect(glass.grow(1.0), FRAME);
        canvas.rect(glass, SCREEN);
        self.screen(canvas, false);
        // Ручка настройки. Метка на ней ходит за лапкой.
        let (kx, ky) = (x - 9.0, DESK - 5.0);
        for (half, color) in [(4.0, OUTLINE), (3.0, FRAME)] {
            canvas.rect(
                Rect::new(kx - half, ky - half + 1.0, half * 2.0, half * 2.0 - 2.0),
                color,
            );
            canvas.rect(
                Rect::new(kx - half + 1.0, ky - half, half * 2.0 - 2.0, half * 2.0),
                color,
            );
        }
        canvas.rect(
            Rect::new(kx - 2.0, ky - 2.0, 2.0, 1.0),
            FRAME.lightened(0.35),
        );
        let mark = Vec2::new(f64::from(kx), f64::from(ky))
            + Vec2::from_angle(self.tuning() * 0.5 - PI * 0.5) * 2.0;
        canvas.rect(
            Rect::new(round(mark.x()) as f32, round(mark.y()) as f32, 1.0, 1.0),
            METAL_HI,
        );
        canvas.rect(Rect::new(x + 9.0, DESK - 2.0, 3.0, 1.0), HAZARD);
    }

    /// Тим подкручивает ручку раз в несколько секунд: сколько раз уже.
    fn tuning(&self) -> f64 {
        f64::from((self.time * 0.4) as i32)
    }

    /// Цифры, шкала и лампочки. `lit` — поверх темноты: светится только зажжённое.
    fn screen(&self, canvas: &mut Canvas, lit: bool) {
        let x = RIG as f32;
        let hears = matches!(self.line, Some((Voice::Air, ..)));
        let calls = matches!(self.line, Some((_, Act::Calls, _)));
        // Частота: у далёкой станции всегда одна и та же, а без неё Тим ищет рядом.
        let tail = if hears || calls {
            7
        } else {
            (self.tuning() as usize) % 10
        };
        let ink = if lit { AMBER } else { AMBER.darkened(0.25) };
        let (left, top) = (x - 3.0, DESK - 11.0);
        for (place, digit) in [(0.0, 7), (6.0, 0), (10.0, tail)] {
            for (row, bits) in (0_u8..).zip(DIGITS[digit]) {
                for column in (0_u8..3).filter(|column| bits >> (2 - column) & 1 == 1) {
                    let at = (left + place + f32::from(column), top + f32::from(row));
                    canvas.rect(Rect::new(at.0, at.1, 1.0, 1.0), ink);
                }
            }
        }
        canvas.rect(Rect::new(left + 4.0, top + 4.0, 1.0, 1.0), ink);
        let noise = if self.calm {
            1
        } else {
            (sin(self.time * 7.0) + sin(self.time * 11.3) + 2.0) as usize
        };
        let level = if hears || calls { 5 + noise } else { noise };
        for bar in 0..BARS {
            let color = match bar < level {
                true if bar < BARS - 2 => HEARS,
                true => RECORDS,
                false if lit => continue,
                false => SCREEN.lightened(0.12),
            };
            let at = Rect::new(x - 3.0 + 2.0 * bar as f32, DESK - 5.0, 1.0, 1.0);
            canvas.rect(at, color);
        }
        for (shift, is_on, color) in [(-12.0, calls, RECORDS), (-9.0, hears, HEARS)] {
            if is_on || !lit {
                let color = if is_on { color } else { DARK_LAMP };
                canvas.rect(Rect::new(x + shift, DESK - 12.0, 2.0, 1.0), color);
            }
            if is_on && lit {
                let halo = Rect::new(x + shift - 1.0, DESK - 13.0, 4.0, 3.0);
                canvas.rect(halo, color.alpha(0.35));
            }
        }
    }

    /// Кабель от антенны провисает к трансиверу.
    fn cable(&self, canvas: &mut Canvas) {
        let from = Vec2::new(-2.0, f64::from(-self.boom()) + 6.0);
        let up = STEP * f64::from(self.site.desk);
        let to = Vec2::new(RIG + 13.0, f64::from(DESK) - 6.0 - up);
        let steps = round(from.distance_to(to) * 0.8);
        let dots = (0..=steps).map(|i| {
            let share = f64::from(i) / f64::from(steps);
            let sag = 20.0 * share * (1.0 - share);
            from.lerp(to, share).offset(0.0, sag).rounded()
        });
        for Vec2 { x, y } in dots.clone() {
            canvas.rect(Rect::new(x - 1.0, y - 1.0, 3.0, 3.0), OUTLINE);
        }
        for Vec2 { x, y } in dots {
            canvas.rect(Rect::new(x, y, 1.0, 1.0), COAX);
        }
    }

    fn cat(&self, canvas: &mut Canvas, who: Voice) {
        let role = self.role(who);
        let (act, age) = role.unwrap_or((Act::Talks, 0.0));
        let is_tim = who == Voice::Tim;
        let phase = if is_tim { 0.0 } else { 1.7 };
        // Тим смотрит на трансивер, Кир — на антенну, а гостю кивает: пока говорят, не до него.
        let home = if is_tim { 1 } else { -1 };
        let guest = self.guest.filter(|_| self.line.is_none() && !is_tim);
        let mut facing = guest.map_or(home, |x| if x > KIR { 1 } else { -1 });
        let hop = match act {
            _ if role.is_none() || self.calm => 0.0,
            Act::Cheers if age < 1.1 => 3.0 * sin(PI * age / 0.36).abs(),
            Act::Gasps if age < 0.2 => 4.0 * sin(PI * age / 0.2),
            Act::Dances => {
                if (age / 0.45) as i32 % 2 == 1 {
                    facing = -facing;
                }
                2.0 * sin(PI * age / 0.225).abs()
            }
            _ => 0.0,
        };
        let pose = Pose {
            facing,
            walk: 0.0,
            breath: if self.calm { 0.0 } else { self.time + phase },
            speed: 0.0,
            air: false,
            work: false,
            crouch: false,
            stance: Stance::Free,
        };
        let torso = f64::from(cat::tops(&pose).1);
        let gesture = match (act, role.is_some()) {
            (Act::Cheers, true) if age < 1.6 => Gesture::Cheer(if hop > 1.5 { 1.0 } else { 0.0 }),
            (Act::Dances, true) => Gesture::Cheer(if hop > 1.0 { 1.0 } else { 0.0 }),
            (Act::Gasps | Act::Fox, true) if age < 1.4 => Gesture::Gasp,
            // Лапка Тима на ручке настройки. В театре её нет.
            _ if is_tim && self.stage.is_none() => Gesture::Reach {
                from: Vec2::new(3.0, torso + 1.0),
                to: Vec2::new(10.0, -4.0),
            },
            _ => Gesture::None,
        };
        let face = match act {
            _ if role.is_none() => None,
            Act::Cheers | Act::Dances => Some(Face::Shine),
            Act::Gasps => Some(Face::Wow),
            Act::Fox if age < 1.4 => Some(Face::Wow),
            _ => self.speaks(age).then_some(Face::Sing),
        };
        let blinks = !self.calm && (self.time + phase) % 4.7 < 0.12;
        let face = face.or(blinks.then_some(Face::Blink));
        let x = if is_tim { TIM } else { KIR };
        let look = look(who);
        canvas.aside(Vec2::new(x, -11.0), |canvas| {
            worker::shadow(canvas);
            if act == Act::Fox && role.is_some() {
                self.fox(canvas, f64::from(-facing) * FOX_ASIDE, age);
            }
            canvas.aside(Vec2::new(0.0, -f64::from(round(hop))), |canvas| {
                let (mood, outfit) = (Mood::default(), Outfit::default());
                cat::draw_clothed(canvas, look, &pose, &mood, &outfit, (None, None), gesture);
                if let Some(face) = face {
                    draw_face(canvas, face, &pose, look.fur(), false);
                }
                if self.stage.is_some() {
                    robe(canvas, &pose, look.fur());
                } else if is_tim {
                    phones(canvas, &pose);
                }
            });
        });
    }

    /// Рот открывается и закрывается, пока говорят. С «меньше глитча» он просто закрыт.
    fn speaks(&self, age: f64) -> bool {
        !self.calm && age < 2.2 && (age * 6.0) as i32 % 2 == 0
    }

    /// «Лиса» — рыжий передатчик с ушками. Она поднимается из-за спины Кира и мигает лампочкой.
    fn fox(&self, canvas: &mut Canvas, x: f64, age: f64) {
        let (height, waits, takes) = FOX_RISES;
        let share = ((age - waits) / takes).clamp(0.0, 1.0);
        let up = round(height * if self.calm { 1.0 } else { share });
        canvas.aside(Vec2::new(x, 2.0 - f64::from(up)), |canvas| {
            let rod = [
                Rect::new(4.0, -16.0, 1.0, 9.0),
                Rect::new(3.0, -18.0, 3.0, 2.0),
            ];
            part(canvas, &rod, STEEL);
            let head = Rect::new(-5.0, -7.0, 10.0, 7.0);
            let ears = [
                Rect::new(-5.0, -9.0, 3.0, 2.0),
                Rect::new(-5.0, -11.0, 1.0, 2.0),
                Rect::new(2.0, -9.0, 3.0, 2.0),
                Rect::new(4.0, -11.0, 1.0, 2.0),
            ];
            let [left, left_tip, right, right_tip] = ears;
            part(canvas, &[left, left_tip, right, right_tip, head], FOX[1]);
            for x in [-4.0, 3.0] {
                canvas.rect(Rect::new(x, -9.0, 1.0, 1.0), FOX_EAR);
            }
            canvas.rect(Rect { h: 1.0, ..head }, FOX[0]);
            canvas.rect(Rect::new(-5.0, -1.0, 10.0, 1.0), FOX[2]);
            canvas.rect(Rect::new(-2.0, -3.0, 4.0, 2.0), CREAM);
            for (x, y) in [(-3.0, -5.0), (2.0, -5.0), (0.0, -3.0)] {
                canvas.rect(Rect::new(x, y, 1.0, 1.0), OUTLINE);
            }
            let is_lit = self.calm || (age * 3.0) as i32 % 2 == 0;
            let lamp = if is_lit { RECORDS } else { DARK_LAMP };
            canvas.rect(Rect::new(-1.0, -8.0, 2.0, 1.0), lamp);
        });
    }

    /// Дужки из точек перед антенной: бегут к ней или от неё.
    fn waves(&self, canvas: &mut Canvas, inward: bool, power: f64) {
        let (count, reach, spread) = WAVES;
        let middle = Vec2::new(26.0, f64::from(-self.boom()));
        for i in 0..count {
            let shift = f64::from(i) / f64::from(count);
            let run = if self.calm {
                0.4
            } else {
                self.time * 1.4 % 1.0
            };
            let k = (run + shift) % 1.0;
            let k = if inward { 1.0 - k } else { k };
            let radius = 4.0 + reach * k;
            let steps = ((radius * spread * 1.4) as i32).max(3);
            let ink = (power * (1.0 - k * k)) as f32;
            for j in 0..=steps {
                let angle = spread * (2.0 * f64::from(j) / f64::from(steps) - 1.0) - 0.25;
                let Vec2 { x, y } = (middle + Vec2::from_angle(angle) * radius).rounded();
                canvas.rect(
                    Rect::new(x, y + 1.0, 1.0, 1.0),
                    WAVE_RIM.alpha((ink * 0.8).into()),
                );
                canvas.rect(Rect::new(x, y, 1.0, 1.0), WAVE.alpha(ink.into()));
            }
        }
    }
}

/// Рисунок котика — лицом вправо. Смотрит влево — отражаем.
fn mirrored(rect: Rect, facing: i32) -> Rect {
    let x = if facing < 0 { -rect.right() } else { rect.x };
    Rect { x, ..rect }
}

/// Оранжевая накидка до пят: в ней Тим и Кир ходят в «Звёздном зёрнышке», а здесь надевают её в день театра.
fn robe(canvas: &mut Canvas, pose: &Pose, fur: Rgba) {
    let (_, neck) = cat::tops(pose);
    let flip = |x, y, w, h| mirrored(Rect::new(x, neck + y, w, h), pose.facing);
    let cloth = [flip(-5.0, 2.0, 10.0, 7.0), flip(-6.0, 8.0, 12.0, 5.0)];
    part(canvas, &cloth, ROBE[1]);
    for (rect, color) in [
        (flip(-5.0, 2.0, 2.0, 6.0), ROBE[2]),
        (flip(-6.0, 8.0, 2.0, 5.0), ROBE[2]),
        (flip(0.0, 6.0, 1.0, 6.0), ROBE[2]),
        (flip(-6.0, 12.0, 12.0, 1.0), TRIM),
        (flip(-4.0, 2.0, 9.0, 1.0), TRIM),
    ] {
        canvas.rect(rect, color);
    }
    part(canvas, &[flip(2.0, 8.0, 3.0, 2.0)], fur);
    part(canvas, &[flip(2.0, 4.0, 3.0, 4.0)], ROBE[0]);
}

/// Наушники Тима: дужка за ушами и чашка.
fn phones(canvas: &mut Canvas, pose: &Pose) {
    let (head, _) = cat::tops(pose);
    let flip = |rect: Rect| mirrored(rect, pose.facing);
    let band = [
        Rect::new(-1.0, head - 1.0, 2.0, 2.0),
        Rect::new(-3.0, head, 2.0, 2.0),
        Rect::new(-5.0, head + 1.0, 2.0, 3.0),
    ];
    part(canvas, &band.map(flip), PHONES[1]);
    let cup = flip(Rect::new(-7.0, head + 3.0, 4.0, 5.0));
    part(canvas, &[cup], PHONES[1]);
    canvas.rect(Rect { h: 1.0, ..cup }, PHONES[0]);
}

/// Контур в точку вокруг всех прямоугольников, потом заливка: выходит один силуэт (`_part`).
pub(super) fn part(canvas: &mut Canvas, rects: &[Rect], color: Rgba) {
    for rect in rects {
        canvas.rect(rect.grow(1.0), OUTLINE);
    }
    for &rect in rects {
        canvas.rect(rect, color);
    }
}

/// Рамка всего рисунка вокруг земли под мачтой, вместе с тем, что вылетает из неё в шутках.
pub const FRAME_AROUND: Rect = Rect::new(-72.0, -100.0, 148.0, 124.0);

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{aerial::SKITS, worldgen::Cell};

    const FLAT: Site = Site {
        mast: Cell { x: 0, y: 0 },
        desk: 0,
        kir: 0,
    };

    /// Земля, рамка и порядок: рисунок не выходит за рамку, по которой клиент решает, виден ли он.
    #[test]
    fn the_picture_stays_in_its_frame() {
        for skit in SKITS {
            for line in skit {
                for step in 0..60 {
                    let time = f64::from(step) * 0.11;
                    for (calm, desk, kir) in [(false, 0, 0), (true, 1, -1), (false, -1, 1)] {
                        let site = Site { desk, kir, ..FLAT };
                        let show = Show {
                            site,
                            time,
                            line: Some((line.who, line.act, time)),
                            guest: None,
                            stage: None,
                            horn: Some(1.0),
                            calm,
                        };
                        let mut canvas = Canvas::default();
                        show.draw(&mut canvas);
                        show.shine(&mut canvas);
                        for draw in &canvas.list {
                            let around = draw.bounds();
                            assert!(
                                FRAME_AROUND.encloses(around),
                                "{around:?} в «{}»",
                                line.words
                            );
                        }
                    }
                }
            }
        }
    }

    /// «Меньше глитча»: картинка от времени не меняется, пока говорят одно и то же.
    #[test]
    fn a_calm_picture_stands_still() {
        let picture = |time| {
            let show = Show {
                site: FLAT,
                time,
                line: Some((Voice::Air, Act::Talks, 1.0)),
                guest: None,
                stage: None,
                horn: Some(1.0),
                calm: true,
            };
            let mut canvas = Canvas::default();
            show.draw(&mut canvas);
            show.shine(&mut canvas);
            canvas
        };
        assert_eq!(picture(0.0), picture(0.3));
    }
}
