//! Рисунок котика-работника (`Workplace._draw_worker` и `Workers.draw_cat`). Это тот же котик, что был
//! ниндзя, с той же повязкой клана, только шубка побелела, маски нет, а на нём фартук.

use crate::{
    canvas::{Canvas, Rect},
    cat::{self, patch::Stitch, Gesture, Look, Mood, Outfit, Pose, Stance},
    catalog::Rgba,
    dna::PALETTE,
    hero,
    math::{round, sin, Vec2},
    ninja::Clan,
};

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// Фартуки по номеру имени: своих работников видно издали.
const APRONS: [Rgba; 5] = [
    c(0xE8954A),
    c(0x5CC870),
    c(0x4A90E8),
    c(0xE05A7A),
    c(0xB48CFF),
];
/// Белая шубка, обычные ушки, ни шарфика, ни рюкзака.
const LOOK: Look = Look(5 | 4 << 4 | 2 << 8 | 3 << 12);
const OUT: Rgba = c(0x2A1E24);
const HEART: Rgba = c(0xFF6A8A);
const FISH: Rgba = c(0x6FB8E8);
const FISH_DARK: Rgba = c(0x4E8FC0);
const PUZZLE: Rgba = Rgba::rgb(1.0, 0.86, 0.4);
const SNORE: Rgba = Rgba::rgb(0.8, 0.9, 1.0);
const SHADOW: Rgba = Rgba {
    r: 0.0,
    g: 0.0,
    b: 0.0,
    a: 0.28,
};
const SMOKE: Rgba = Rgba::rgb(0.82, 0.84, 0.92);
const SMOKE_TOP: Rgba = Rgba::rgb(0.95, 0.96, 1.0);
/// Быстро ли он перебирает лапками.
const PACE: f64 = 12.0;

/// Чем он занят.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Act {
    Stands,
    Walks,
    /// Спит клубочком в фартуке.
    Sleeps,
    /// Ждёт рыбку за смену: над головой рыбка и вопрос.
    Hungry,
    /// Дела нет: мигает вопрос.
    Puzzled,
}

/// Каким котика видно в этом кадре.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Worker {
    /// Номер имени: от него цвет фартука.
    pub name: u8,
    pub facing: i32,
    pub act: Act,
    /// Цвет ноши в лапках.
    pub cargo: Option<Rgba>,
    /// Толкает тележку.
    pub pushes: bool,
    /// Сколько секунд ещё висит сердечко.
    pub joy: f64,
}

fn apron(name: u8) -> Rgba {
    APRONS[usize::from(name) % APRONS.len()]
}

/// Плоская тень котика, который всегда стоит на полу. Начало координат — середина тела.
pub fn shadow(canvas: &mut Canvas) {
    const FEET: f32 = hero::SIZE.y * 0.5;
    canvas.rect(Rect::new(-7.0, FEET, 14.0, 1.0), SHADOW);
    canvas.rect(Rect::new(-5.0, FEET + 1.0, 10.0, 1.0), SHADOW);
}

/// Котик в фартуке с вышивкой хозяина. Повязка клана поверх всех слоёв.
pub fn cat_stitched(
    canvas: &mut Canvas,
    pose: &Pose,
    name: u8,
    clan: Option<&Clan>,
    cloth: Option<Stitch<'_>>,
    flash: f64,
) {
    shadow(canvas);
    let outfit = Outfit {
        apron: Some(apron(name)),
        ..Outfit::default()
    };
    let mood = Mood {
        hurt: flash,
        ..Mood::default()
    };
    let sewn = (None, cloth);
    cat::draw_clothed(canvas, LOOK, pose, &mood, &outfit, sewn, Gesture::None);
    if let Some(clan) = clan {
        clan.tie(canvas, pose);
    }
}

/// Рисует работника, `at` — его лапки. `time` — часы рисунка.
pub fn draw(canvas: &mut Canvas, at: Vec2, worker: &Worker, clan: &Clan, time: f64) {
    draw_stitched(canvas, at, worker, clan, time, None);
}

/// У свернувшегося клубочком котика вышивку не видно.
pub fn draw_stitched(
    canvas: &mut Canvas,
    at: Vec2,
    worker: &Worker,
    clan: &Clan,
    time: f64,
    cloth: Option<Stitch<'_>>,
) {
    if worker.act == Act::Sleeps {
        return curl(canvas, at, worker, time);
    }
    let walks = worker.act == Act::Walks;
    let pose = Pose {
        facing: worker.facing,
        walk: if walks { time * PACE } else { 0.0 },
        breath: time,
        speed: if walks { 1.0 } else { 0.0 },
        air: false,
        work: worker.cargo.is_some() || worker.pushes && walks,
        crouch: false,
        stance: Stance::Free,
    };
    let middle = at.offset(0.0, hero::SIZE.y() * -0.5).rounded();
    canvas.aside(middle, |canvas| {
        cat_stitched(canvas, &pose, worker.name, Some(clan), cloth, 0.0);
        if let Some(color) = worker.cargo {
            carry(canvas, &pose, color);
        }
    });
    let mut brush = Brush { canvas };
    // Значки — перед мордочкой, за краем головы.
    let x = at.x() + if worker.facing > 0 { 13.0 } else { -19.0 };
    match worker.act {
        Act::Hungry => {
            let y = at.y() - 22.0 + f64::from(round(sin(time * 3.0)));
            brush.rect(x - 3.0, y, 6, 3, FISH);
            brush.rect(x + 3.0, y - 1.0, 2, 5, FISH_DARK);
            brush.question(x + 7.0, y - 1.0, Rgba::WHITE.alpha(0.9));
        }
        Act::Puzzled if time % 1.6 < 1.2 => brush.question(x + 3.0, at.y() - 24.0, PUZZLE),
        _ => {}
    }
    if worker.joy > 0.0 {
        brush.heart(at.x(), at.y() - 49.0 - (1.6 - worker.joy) * 5.0);
    }
}

/// Блок этого цвета в вытянутых лапках. Начало координат — середина тела.
pub fn carry(canvas: &mut Canvas, pose: &Pose, color: Rgba) {
    let glove = cat::glove(pose);
    let ahead = pose.facing as f32 * 2.0 - 2.0;
    let (x, y) = (glove.x + glove.w * 0.5 + ahead, glove.y - 1.0);
    let (x, y) = (round(x.into()) as f32, round(y.into()) as f32);
    canvas.rect(Rect::new(x - 1.0, y - 1.0, 6.0, 6.0), OUT);
    canvas.rect(Rect::new(x, y, 4.0, 4.0), color);
    canvas.rect(Rect::new(x, y, 4.0, 1.0), color.lightened(0.3));
}

/// Флажок от середины клетки копилки (FishPail.draw_flag). На полотне
/// видны все стежки наряда, без блеска и свечения.
pub fn flag(canvas: &mut Canvas, cloth: Stitch<'_>) {
    let mut runs = cloth.runs().peekable();
    if runs.peek().is_none() {
        return;
    }
    canvas.rect(Rect::new(7., -18., 1., 26.), c(0x8E623E));
    canvas.rect(Rect::new(7., -19., 1., 1.), c(0xFFD24A));
    canvas.rect(Rect::new(8., -17., 9., 9.), OUT);
    canvas.rect(Rect::new(8., -16., 8., 7.), c(0xF4F0E6));
    for r in runs {
        let rect = Rect::new(
            8. + f32::from(r.x),
            -16. + f32::from(r.y),
            f32::from(r.len),
            1.,
        );
        canvas.rect(rect, PALETTE[usize::from(r.color)]);
    }
}

fn curl(canvas: &mut Canvas, at: Vec2, worker: &Worker, time: f64) {
    let mut brush = Brush { canvas };
    let (x, y) = (at.x(), at.y());
    let ahead = x + if worker.facing < 0 { -3.0 } else { 3.0 };
    let coat = LOOK.fur();
    brush.rect(x - 6.0, y - 5.0, 12, 5, OUT);
    brush.rect(ahead - 2.0, y - 7.0, 5, 3, OUT);
    brush.rect(x - 5.0, y - 4.0, 10, 4, coat);
    brush.rect(ahead - 1.0, y - 6.0, 3, 2, coat);
    brush.rect(x - 2.0, y - 4.0, 4, 4, apron(worker.name));
    let top = y - 9.0 - time * 2.0 % 4.0;
    let snore = SNORE.alpha(0.8);
    brush.rect(x + 5.0, top, 3, 1, snore);
    brush.rect(x + 6.0, top + 1.0, 1, 1, snore);
    brush.rect(x + 5.0, top + 2.0, 3, 1, snore);
}

/// Прямоугольники от точки, посчитанной точно: дробные места округляются один раз, как в игре.
struct Brush<'a> {
    canvas: &'a mut Canvas,
}

impl Brush<'_> {
    fn rect(&mut self, x: f64, y: f64, w: u8, h: u8, color: Rgba) {
        let place = Rect::new(x as f32, y as f32, w.into(), h.into());
        self.canvas.rect(place, color);
    }

    fn question(&mut self, x: f64, y: f64, color: Rgba) {
        self.rect(x, y, 2, 1, color);
        self.rect(x + 1.0, y + 1.0, 1, 2, color);
        self.rect(x, y + 4.0, 1, 1, color);
    }

    fn heart(&mut self, x: f64, y: f64) {
        self.rect(x - 2.0, y, 2, 2, HEART);
        self.rect(x + 1.0, y, 2, 2, HEART);
        self.rect(x - 1.0, y + 2.0, 3, 1, HEART);
        self.rect(x, y + 3.0, 1, 1, HEART);
    }
}

/// «Дымовой шаг»: котик идёт сквозь стену, и вместо него видно три клубка дыма.
pub fn smoke(canvas: &mut Canvas, at: Vec2, time: f64) {
    let rise = time * 2.5 % 1.0;
    for i in 0..3 {
        let (x, y) = (
            f64::from(i - 1) * 4.0,
            -5.0 - f64::from(i) * 4.0 - rise * 3.0,
        );
        let alpha = (0.6 - 0.15 * f64::from(i)) * (1.0 - rise * 0.5);
        let puff = at + Vec2::new(x, y);
        let (ball, top) = (
            (puff - Vec2::new(3.0, 3.0)).rounded(),
            (puff - Vec2::new(2.0, 4.0)).rounded(),
        );
        canvas.rect(Rect::new(ball.x, ball.y, 6.0, 6.0), SMOKE.alpha(alpha));
        canvas.rect(Rect::new(top.x, top.y, 4.0, 1.0), SMOKE_TOP.alpha(alpha));
    }
}
