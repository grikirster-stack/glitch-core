//! Рисунок котёнка звезды и того, где он живёт: когтеточка со спиралью у верхолаза, коробка у домоседа, мешок у
//! сластёны, глаза в темноте у молчуна. Реквизит и тона — из шортсов студии (docs/video_lenin_shorts.md,
//! `_paint_spiral`, `_paint_carton`, `_paint_sack`, `_paint_eyes`, `_paint_kitten`). Начало координат — точка под
//! лапками котёнка, а у дома — земля под ним.

use super::{Name, Temper};
use crate::{
    canvas::{Canvas, Rect},
    cat::OUTLINE,
    catalog::Rgba,
    echo::tone,
    math::{round, sin, sqrt, Vec2},
    worldgen::star::{HALF_TURN, HALF_TURNS, PERCH, PERCH_HALF, RING},
};
use core::f64::consts::TAU;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

const CREAM: Rgba = c(0xFFF4EA);
const PAD: Rgba = c(0xFFAEC9);
const TWINE: Rgba = c(0xC9A86A);
/// Свет, середина и тень дерева, дорожки, картона и мешковины.
const WOOD: [Rgba; 3] = [c(0xD8A66C), c(0xB07A48), c(0x7A5230)];
const RUNNER: [Rgba; 3] = [c(0xF48A7A), c(0xD9483B), c(0xA8322A)];
const CARTON: [Rgba; 3] = [c(0xE6C592), c(0xC8A06A), c(0x9A7444)];
const CARTON_IN: Rgba = c(0x4E3A26);
const BURLAP: [Rgba; 3] = [c(0xDDB882), c(0xBC9058), c(0x8E663A)];
const HEART: Rgba = c(0xFF6F91);
/// Глаза — под третий слог, но всегда добрые: янтарные вместо красных и синие вместо белых.
const IRIS: [Rgba; 7] = [
    c(0xE59A32),
    c(0x49B06C),
    c(0x4C8DF0),
    c(0xD2B02C),
    c(0x33B3B8),
    c(0xA868DE),
    c(0x6F9BD8),
];

/// Коробка: ширина и высота. Котёнок стоит в ней на донышке, повыше.
const BOX: (f32, f32) = (34.0, 18.0);
const FLOOR_IN: f32 = 5.0;
/// Мешок стоит за спиной сластёны, на столько точек в стороне.
const SACK_ASIDE: f32 = 22.0;
/// Круг стука расходится за столько секунд на столько точек.
const RINGS: (f64, f64) = (1.1, 64.0);
/// А из-за края кадра волна видна столько секунд и заходит на столько точек.
const ECHO: (f64, f64) = (1.1, 160.0);
/// Столько секунд он прыгает от радости.
const JOY: f64 = 3.0;
/// Середина его тела над точкой под лапками.
const MIDDLE: Vec2 = Vec2 { x: 0.0, y: -8.0 };

/// Шубка: цвета слогов его имени, только мягче.
#[derive(Clone, Copy, Debug)]
struct Coat {
    base: Rgba,
    spot: Rgba,
    belly: Rgba,
    iris: Rgba,
}

impl Coat {
    fn of(name: Name) -> Self {
        let [first, second, _] = name.notes().map(tone);
        Self {
            base: CREAM.lerp(first, 0.42),
            spot: first.lerp(second, 0.5).lerp(CREAM, 0.15).darkened(0.12),
            belly: Rgba::WHITE.lerp(first, 0.12),
            iris: IRIS[name.steps()[2]],
        }
    }
}

/// Котёнок в этом кадре.
#[derive(Clone, Copy, Debug)]
pub struct Portrait {
    pub name: Name,
    pub temper: Temper,
    /// Часы рисунка, секунды.
    pub time: f64,
    /// 1 — смотрит вправо, −1 — влево.
    pub facing: i32,
    pub runs: bool,
    /// Говорит: рот открывается.
    pub speaks: bool,
    pub is_friend: bool,
    /// Молчуну светло: видно его всего, а не одни глаза.
    pub is_lit: bool,
    /// Над коробкой есть крыша, а гость далеко: крышка закрыта.
    pub is_shut: bool,
    /// Сколько секунд назад он стукнул и подружился.
    pub struck: f64,
    pub cheer: f64,
    /// «Меньше глитча»: ничего не мигает и не скачет.
    pub calm: bool,
}

impl Portrait {
    fn coat(&self) -> Coat {
        Coat::of(self.name)
    }

    /// На сколько точек он подпрыгнул.
    fn hop(&self) -> f64 {
        if self.calm {
            0.0
        } else if self.runs {
            6.0 * sin(self.time * 15.0).abs()
        } else if self.cheer < JOY {
            7.0 * sin(self.cheer * 7.0).abs()
        } else {
            0.0
        }
    }

    /// Прячется ли он в темноте: видно одни глаза.
    pub fn hides(&self) -> bool {
        self.temper == Temper::Silent && !self.is_lit && !self.is_friend
    }

    // ------------------------------------------------------------------ ДОМ

    /// Его дом: начало координат — земля под ним. Котёнок и котики игроков — поверх.
    pub fn draw_home(&self, canvas: &mut Canvas) {
        match self.temper {
            Temper::Climber => draw_post(canvas),
            Temper::Homebody => draw_box_back(canvas),
            Temper::Sweet => self.draw_sack(canvas),
            _ => {}
        }
    }

    /// То, что закрывает котёнка спереди: стенка коробки.
    pub fn draw_front(&self, canvas: &mut Canvas) {
        if self.temper == Temper::Homebody {
            draw_box_front(canvas, self.is_shut);
        }
    }

    /// Мешок гостинцев: пустой, пока сластёну не угостили.
    fn draw_sack(&self, canvas: &mut Canvas) {
        let left = SACK_ASIDE * if self.facing > 0 { -1.0 } else { 1.0 };
        let (wide, tall) = if self.is_friend {
            (13.0, 20.0)
        } else {
            (12.0, 11.0)
        };
        canvas.aside(Vec2 { x: left, y: 0.0 }, |canvas| {
            let rows = (0..tall as i32 / 2).map(|row| {
                // Мешок к верху уже: половинка овала, строка за строкой.
                let up = (row as f32 * 2.0 + 1.0) / tall;
                let half = round(wide * sqrt(1.0 - f64::from(up * up) * 0.75)) as f32;
                Rect::new(-half, -(row as f32 * 2.0 + 2.0), half * 2.0, 2.0)
            });
            let rows: alloc::vec::Vec<Rect> = rows.collect();
            part(canvas, &rows, BURLAP[1]);
            for rect in &rows {
                canvas.rect(Rect { w: 2.0, ..*rect }, BURLAP[0]);
                let shade = Rect::new(rect.right() - 2.0, rect.y, 2.0, rect.h);
                canvas.rect(shade, BURLAP[2]);
            }
            let neck = Rect::new(-5.0, -tall - 3.0, 10.0, 3.0);
            part(canvas, &[neck], BURLAP[0]);
            canvas.rect(Rect::new(-5.0, -tall, 10.0, 1.0), TWINE.darkened(0.35));
            canvas.rect(Rect::new(2.0, -tall * 0.5, 5.0, 5.0), RUNNER[2]);
            canvas.rect(Rect::new(3.0, -tall * 0.5 + 1.0, 3.0, 3.0), RUNNER[0]);
        });
    }

    // ------------------------------------------------------------------ КОТЁНОК

    /// Сам котёнок: начало координат — точка под лапками.
    pub fn draw(&self, canvas: &mut Canvas) {
        if self.hides() || self.is_shut {
            return;
        }
        let lift = if self.temper == Temper::Homebody {
            FLOOR_IN
        } else {
            0.0
        };
        let up = Vec2::new(0.0, -f64::from(round(self.hop())) - f64::from(lift));
        canvas.aside(up, |canvas| self.kitten(canvas));
    }

    fn kitten(&self, canvas: &mut Canvas) {
        let coat = self.coat();
        let flip = |rect: Rect| mirrored(rect, self.facing);
        let one = |canvas: &mut Canvas, x: f32, y: f32, w: f32, h: f32, color: Rgba| {
            canvas.rect(flip(Rect::new(x, y, w, h)), color);
        };
        let moves = !self.calm;
        let nod = if moves && self.time % 1.6 < 0.8 {
            0.0
        } else {
            -1.0
        };
        let wag = if moves {
            round(sin(self.time * 3.2) * 1.5) as f32
        } else {
            0.0
        };
        // Хвост, тело и голова — одним контуром.
        let tail = [
            Rect::new(-6.0, -2.0, 3.0, 1.0),
            Rect::new(-7.0, -5.0 - wag, 1.0, 4.0 + wag),
        ];
        part(canvas, &tail.map(flip), coat.spot);
        part(canvas, &[flip(Rect::new(-3.0, -6.0, 7.0, 6.0))], coat.base);
        one(canvas, -3.0, -6.0, 2.0, 3.0, coat.spot);
        one(canvas, 1.0, -5.0, 3.0, 3.0, coat.belly);
        if self.runs && moves {
            // Лапки мелькают.
            let step = if self.time % 0.16 < 0.08 { 1.0 } else { 0.0 };
            one(canvas, -3.0 - step, -1.0, 2.0, 1.0, coat.spot);
            one(canvas, 2.0 + step, -1.0, 2.0, 1.0, coat.belly);
        } else {
            one(canvas, 0.0, -1.0, 4.0, 1.0, coat.belly);
        }
        let head = [
            Rect::new(-4.0, -14.0 + nod, 10.0, 8.0),
            Rect::new(-4.0, -17.0 + nod, 3.0, 3.0),
            Rect::new(3.0, -17.0 + nod, 3.0, 3.0),
        ];
        part(canvas, &head.map(flip), coat.base);
        one(canvas, -3.0, -16.0 + nod, 1.0, 2.0, PAD);
        one(canvas, 4.0, -16.0 + nod, 1.0, 2.0, PAD);
        one(canvas, -4.0, -14.0 + nod, 3.0, 2.0, coat.spot);
        one(canvas, 0.0, -9.0 + nod, 5.0, 3.0, coat.belly);
        self.face(canvas, nod, coat);
    }

    fn face(&self, canvas: &mut Canvas, nod: f32, coat: Coat) {
        let flip = |rect: Rect| mirrored(rect, self.facing);
        let one = |canvas: &mut Canvas, x: f32, y: f32, w: f32, h: f32, color: Rgba| {
            canvas.rect(flip(Rect::new(x, y, w, h)), color);
        };
        let y = -12.0 + nod;
        let is_happy = self.is_friend && self.cheer < JOY;
        let blinks = !self.calm && self.time % 3.1 < 0.12;
        for x in [-2.0, 3.0] {
            if is_happy {
                // Глаза-дужки.
                one(canvas, x, y + 1.0, 1.0, 1.0, OUTLINE);
                one(canvas, x + 1.0, y, 1.0, 1.0, OUTLINE);
                one(canvas, x + 2.0, y + 1.0, 1.0, 1.0, OUTLINE);
            } else if blinks {
                one(canvas, x, y + 1.0, 2.0, 1.0, OUTLINE);
            } else {
                one(canvas, x, y, 2.0, 3.0, coat.iris);
                one(canvas, x + 1.0, y, 1.0, 3.0, OUTLINE);
                one(canvas, x, y, 1.0, 1.0, Rgba::WHITE);
            }
        }
        one(canvas, 2.0, y + 3.0, 1.0, 1.0, PAD);
        if self.speaks && (self.calm || self.time % 0.3 < 0.15) {
            one(canvas, 1.0, y + 4.0, 3.0, 2.0, OUTLINE);
            one(canvas, 2.0, y + 5.0, 1.0, 1.0, PAD);
        }
    }

    // ------------------------------------------------------------------ СВЕТ

    /// Круги расходятся от каждого стука, и сквозь землю тоже: по ним видно, где копать.
    pub fn rings(&self, canvas: &mut Canvas) {
        let (lasts, wide) = RINGS;
        if self.struck >= lasts {
            return;
        }
        let [first, second, _] = self.name.notes().map(tone);
        let share = self.struck / lasts;
        let fades = (1.0 - share) * 0.8;
        let share = if self.calm { 0.5 } else { share };
        for (i, color) in [first, second].into_iter().enumerate() {
            let reach = share - 0.18 * i as f64;
            if reach > 0.0 {
                let radius = 8.0 + wide * reach;
                canvas.arc(MIDDLE, radius, (0.0, TAU), 33, 1.5, color.alpha(fades));
            }
        }
    }

    /// Котёнок за краем кадра, и волна его стука идёт с той стороны, где он: без звука иначе не узнать, куда идти.
    /// Чем он ближе, тем она ярче, `loud` — от нуля до единицы. Начало координат — на самом краю.
    pub fn echo(&self, canvas: &mut Canvas, loud: f64) {
        let (lasts, wide) = ECHO;
        if self.struck >= lasts {
            return;
        }
        let [first, second, _] = self.name.notes().map(tone);
        let share = self.struck / lasts;
        let fades = (1.0 - share) * (0.45 + 0.45 * loud);
        let share = if self.calm { 0.6 } else { share };
        for (i, color) in [first, second, first].into_iter().enumerate() {
            let reach = share - 0.17 * i as f64;
            if reach > 0.0 {
                let radius = 12.0 + wide * reach;
                canvas.arc(
                    Vec2::default(),
                    radius,
                    (0.0, TAU),
                    49,
                    2.5,
                    color.alpha(fades),
                );
            }
        }
    }

    /// Что видно и в темноте: глаза молчуна, ореол и сердечки.
    pub fn shine(&self, canvas: &mut Canvas) {
        let first = tone(self.name.notes()[0]);
        if self.hides() {
            self.eyes(canvas, self.coat().iris.lightened(0.3));
        } else if !self.is_shut {
            let breath = if self.calm { 0.0 } else { sin(self.time * 1.7) };
            let radius = 15.0 + 1.5 * breath;
            canvas.disk(MIDDLE, radius, first.alpha(0.07));
            canvas.disk(MIDDLE, radius * 0.65, first.alpha(0.08));
        }
        if self.cheer < JOY {
            for i in 0..3 {
                let age = self.cheer - 0.35 * f64::from(i);
                if (0.0..1.8).contains(&age) {
                    let aside = (f64::from(i) - 1.0) * 11.0 + 2.0 * sin(age * 4.0);
                    let at = Vec2::new(aside, -20.0 - 14.0 * age).rounded();
                    let fades = (1.8 - age).min(1.0);
                    canvas.aside(at, |canvas| heart(canvas, HEART.alpha(fades)));
                }
            }
        }
    }

    /// Два глаза в темноте. Мигают они в такт стуку.
    fn eyes(&self, canvas: &mut Canvas, iris: Rgba) {
        let flash = if self.struck < 0.35 { 1.0 } else { 0.55 };
        if !self.calm && self.time % 2.9 < 0.12 {
            return;
        }
        for x in [-6.0, 2.0] {
            let halo = iris.alpha(0.16 * flash);
            canvas.rect(Rect::new(x - 1.0, -13.0, 7.0, 3.0), halo);
            canvas.rect(Rect::new(x + 1.0, -15.0, 3.0, 7.0), halo);
            let color = iris.alpha(0.45 + 0.55 * flash);
            canvas.rect(Rect::new(x + 1.0, -14.0, 3.0, 5.0), color);
            canvas.rect(Rect::new(x, -13.0, 5.0, 3.0), color);
            canvas.rect(Rect::new(x + 2.0, -13.0, 1.0, 4.0), OUTLINE);
            canvas.rect(Rect::new(x + 1.0, -13.0, 1.0, 1.0), Rgba::WHITE);
        }
    }
}

/// Рамка, в которую влезает и котёнок с сердечками, и круги, и когтеточка под ним.
pub const FRAME_AROUND: Rect = Rect::new(-80.0, -90.0, 160.0, 190.0);

fn mirrored(rect: Rect, facing: i32) -> Rect {
    if facing < 0 {
        Rect {
            x: -rect.right() + 1.0,
            ..rect
        }
    } else {
        rect
    }
}

/// Сердечко пять на четыре: углы по точке.
fn heart(canvas: &mut Canvas, color: Rgba) {
    for (x, y, w, h) in [
        (-3.0, 0.0, 3.0, 2.0),
        (1.0, 0.0, 3.0, 2.0),
        (-3.0, 1.0, 7.0, 2.0),
        (-2.0, 3.0, 5.0, 1.0),
        (-1.0, 4.0, 3.0, 1.0),
        (0.0, 5.0, 1.0, 1.0),
    ] {
        canvas.rect(Rect::new(x, y, w, h), color);
    }
}

/// Когтеточка: столб, обмотанный верёвкой, красная дорожка вокруг него и площадка. Верх дорожки — ровно там, где
/// по ней ступают лапы.
fn draw_post(canvas: &mut Canvas) {
    let high = HALF_TURN * f64::from(HALF_TURNS);
    ribbon(canvas, false);
    let post = Rect::new(-4.0, -high as f32, 8.0, high as f32);
    part(canvas, &[post], TWINE);
    let mut y = -high as f32 + 1.0;
    while y < -3.0 {
        canvas.rect(Rect::new(-4.0, y, 4.0, 1.0), TWINE.darkened(0.24));
        canvas.rect(Rect::new(0.0, y - 1.0, 4.0, 1.0), TWINE.darkened(0.24));
        y += 3.0;
    }
    canvas.rect(Rect { w: 1.0, ..post }, TWINE.lightened(0.3));
    let foot = Rect::new(-11.0, -3.0, 22.0, 3.0);
    part(canvas, &[foot], WOOD[1]);
    canvas.rect(Rect { h: 1.0, ..foot }, WOOD[0]);
    ribbon(canvas, true);
    let half = PERCH_HALF as f32;
    let perch = Rect::new(-half, -PERCH as f32, half * 2.0, 4.0);
    part(canvas, &[perch], WOOD[1]);
    canvas.rect(Rect { h: 1.0, ..perch }, RUNNER[1]);
    let under = Rect::new(-half, perch.bottom() - 1.0, half * 2.0, 1.0);
    canvas.rect(under, WOOD[2]);
}

/// Половинки кругов дорожки: передние идут вверх справа налево, задние — слева направо.
fn ribbon(canvas: &mut Canvas, is_front: bool) {
    let turns = (0..HALF_TURNS).filter(|i| (i % 2 == 0) == is_front);
    let steps = 2 * RING as i32;
    let height = |turn: i32, x: i32| {
        let passed = f64::from(if is_front { steps - x } else { x }) / f64::from(steps);
        -round(HALF_TURN * (f64::from(turn) + passed)) as f32
    };
    let left = -RING as f32;
    let (wood, cloth) = if is_front {
        (WOOD[1], RUNNER[1])
    } else {
        (WOOD[2], RUNNER[2])
    };
    for turn in turns {
        let column = |x: i32, up: f32, tall: f32, grow: f32| {
            let at = left + x as f32 - grow;
            Rect::new(at, height(turn, x) + up, 1.0 + 2.0 * grow, tall)
        };
        for x in 0..=steps {
            canvas.rect(column(x, -1.0, 6.0, 1.0), OUTLINE);
        }
        for x in 0..=steps {
            canvas.rect(column(x, 2.0, 2.0, 0.0), wood);
            canvas.rect(column(x, 0.0, 2.0, 0.0), cloth);
        }
    }
}

fn draw_box_back(canvas: &mut Canvas) {
    let (wide, tall) = BOX;
    let left = -wide * 0.5;
    part(
        canvas,
        &[Rect::new(left + 1.0, -tall - 2.0, wide - 2.0, tall)],
        CARTON_IN,
    );
}

/// Передняя стенка с рыбкой-штампом. Открыта — клапаны в стороны, закрыта — крышка сверху.
fn draw_box_front(canvas: &mut Canvas, is_shut: bool) {
    let (wide, tall) = BOX;
    let left = -wide * 0.5;
    let front = Rect::new(left, -tall * 0.62, wide, tall * 0.62);
    part(canvas, &[front], CARTON[1]);
    canvas.rect(Rect { h: 1.0, ..front }, CARTON[0]);
    canvas.rect(Rect { w: 1.0, ..front }, CARTON[0]);
    canvas.rect(Rect::new(left, -1.0, wide, 1.0), CARTON[2]);
    let fish = [
        (-5.0, -8.0, 8.0, 4.0),
        (-3.0, -9.0, 5.0, 6.0),
        (-8.0, -9.0, 2.0, 2.0),
        (-7.0, -7.0, 2.0, 2.0),
        (-8.0, -5.0, 2.0, 2.0),
    ];
    for (x, y, w, h) in fish {
        canvas.rect(Rect::new(x, y, w, h), CARTON[2]);
    }
    canvas.rect(Rect::new(1.0, -7.0, 1.0, 1.0), CARTON[0]);
    if is_shut {
        let side = Rect::new(left, -tall, wide, tall * 0.4);
        part(canvas, &[side], CARTON[1]);
        let lid = Rect::new(left - 1.0, -tall - 3.0, wide + 2.0, 3.0);
        part(canvas, &[lid], CARTON[1]);
        canvas.rect(Rect { h: 1.0, ..lid }, CARTON[0]);
        canvas.rect(Rect::new(-1.0, -tall - 3.0, 2.0, 3.0), CARTON[2]);
        return;
    }
    let edge = front.y;
    for (x, w) in [(left - 6.0, 6.0), (-left, 6.0)] {
        part(canvas, &[Rect::new(x, edge - 1.0, w, 2.0)], CARTON[0]);
    }
}

/// Контур в точку вокруг всех прямоугольников, потом заливка: выходит один силуэт.
fn part(canvas: &mut Canvas, rects: &[Rect], color: Rgba) {
    for rect in rects {
        canvas.rect(rect.grow(1.0), OUTLINE);
    }
    for &rect in rects {
        canvas.rect(rect, color);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::canvas::Draw;

    fn portrait(temper: Temper) -> Portrait {
        Portrait {
            name: Name::new([4, 6, 0]).unwrap(),
            temper,
            time: 1.0,
            facing: 1,
            runs: false,
            speaks: false,
            is_friend: false,
            is_lit: true,
            is_shut: false,
            struck: 1e6,
            cheer: 1e6,
            calm: false,
        }
    }

    fn drawn(paint: impl FnOnce(&mut Canvas)) -> Canvas {
        let mut canvas = Canvas::default();
        paint(&mut canvas);
        canvas
    }

    fn bounds(canvas: &Canvas) -> Rect {
        let mut all = canvas.list.iter().map(Draw::bounds);
        let first = all.next().expect("что-то нарисовано");
        all.fold(first, |a, b| {
            let (x, y) = (a.x.min(b.x), a.y.min(b.y));
            Rect::new(
                x,
                y,
                a.right().max(b.right()) - x,
                a.bottom().max(b.bottom()) - y,
            )
        })
    }

    #[test]
    fn everything_fits_its_frame() {
        for temper in Temper::ALL {
            for (struck, cheer) in [(0.0, 1e6), (0.5, 1e6), (1e6, 0.4), (1e6, 2.0)] {
                let show = Portrait {
                    struck,
                    cheer,
                    is_friend: cheer < JOY,
                    ..portrait(temper)
                };
                let canvas = drawn(|canvas| {
                    show.draw(canvas);
                    show.rings(canvas);
                    show.shine(canvas);
                });
                assert!(FRAME_AROUND.encloses(bounds(&canvas)), "{temper:?}");
            }
        }
    }

    /// В темноте от молчуна видны только глаза, а посветили — он весь.
    #[test]
    fn only_eyes_are_seen_in_the_dark() {
        let dark = Portrait {
            is_lit: false,
            ..portrait(Temper::Silent)
        };
        assert!(drawn(|canvas| dark.draw(canvas)).list.is_empty());
        assert!(!drawn(|canvas| dark.shine(canvas)).list.is_empty());
        let lit = portrait(Temper::Silent);
        assert!(!drawn(|canvas| lit.draw(canvas)).list.is_empty());
    }

    /// Дорожка когтеточки нарисована там, где по ней ходят.
    #[test]
    fn the_ribbon_lies_under_the_paws() {
        let den = crate::worldgen::Den {
            temper: Temper::Climber,
            cell: crate::worldgen::Cell { x: 0, y: 0 },
        };
        let floor = den.floor();
        let canvas = drawn(draw_post);
        let cloth = |x: f64, y: f64| {
            canvas.list.iter().any(|draw| match draw {
                Draw::Rect(rect, color) => {
                    let is_cloth = RUNNER.contains(color);
                    is_cloth && rect.contains(x as f32, y as f32)
                }
                _ => false,
            })
        };
        for ledge in den.shelves() {
            for share in [0.1, 0.5, 0.9] {
                let at = ledge.line[0].lerp(ledge.line[1], share) - floor;
                assert!(cloth(at.x() + 0.5, at.y() + 0.6), "{at:?}");
            }
        }
    }

    /// Влево он — зеркало себя же.
    #[test]
    fn he_looks_both_ways() {
        let [right, left] = [1, -1].map(|facing| {
            let show = Portrait {
                facing,
                ..portrait(Temper::Rascal)
            };
            bounds(&drawn(|canvas| show.draw(canvas)))
        });
        assert_eq!((right.w, right.y), (left.w, left.y));
        assert_eq!(right.x + right.w, 1.0 - left.x);
    }

    #[test]
    fn a_calm_kitten_never_jumps() {
        let show = Portrait {
            calm: true,
            runs: true,
            cheer: 0.2,
            ..portrait(Temper::Rascal)
        };
        assert_eq!(show.hop(), 0.0);
    }
}
