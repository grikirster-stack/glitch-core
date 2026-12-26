//! Пульт на экране телефона: джойстик слева, кнопки справа. Места, размеры и цвета —
//! scripts/ui/touch_controls.gd. Две точки её холста — одна точка кадра.
use crate::{
    render::{blend, Canvas},
    screen::Frame,
    text,
};
use mur_glitch_core::math::Vec2;
use std::{f32::consts::TAU, ops::Range};

/// Кнопка ловит палец чуть шире своего круга, а джойстик — заметно шире.
const KEY_GRAB: f64 = 1.12;
const STICK_GRAB: f64 = 1.3;
const WHITE: u32 = 0xffffff;
/// Нажатая кнопка и ручка джойстика голубеют.
const PRESSED: u32 = 0x8cd9ff;
const KNOB: u32 = 0xbfe6ff;
const CHARGE: u32 = 0x66e6ff;
/// Копка — тёплая, стройка — голубая, «забрать» — жёлтая, как рамка его плашки.
pub(crate) const DIG: u32 = 0xffb852;
pub(crate) const BUILD: u32 = 0x73e6ff;
pub(crate) const FOE: u32 = 0xff6666;
const TAKE: u32 = 0xffd65c;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Key {
    Jump,
    Run,
    /// Клавиша E.
    Use,
    /// Копать или строить.
    Build,
    /// Забрать постройку. Видна только у своей.
    Take,
    Pulse,
    Bag,
    /// Назад, к списку миров.
    Worlds,
}

impl Key {
    pub const ALL: [Self; 8] = [
        Self::Jump,
        Self::Run,
        Self::Use,
        Self::Build,
        Self::Take,
        Self::Pulse,
        Self::Bag,
        Self::Worlds,
    ];
}

/// Круг пульта.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(crate) struct Round {
    pub x: i32,
    pub y: i32,
    pub r: i32,
}

impl Round {
    fn away(self, (x, y): (i32, i32)) -> f64 {
        f64::from(x - self.x).hypot(f64::from(y - self.y))
    }
}

/// Что под пальцем.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Spot {
    Stick,
    Key(Key),
}

/// Как кнопка выглядит сейчас.
pub(crate) struct Look {
    pub on: bool,
    pub words: &'static str,
    /// Дуга по краю: сколько заряжено или уже продержано.
    pub done: Option<f64>,
}

#[derive(Clone, Debug)]
pub(crate) struct Pad {
    scale: f64,
    pub stick: Round,
    keys: [Round; Key::ALL.len()],
    /// Место быстрого ряда: между джойстиком и кнопками.
    pub belt: Range<i32>,
}

impl Pad {
    /// Пульт под этот кадр. Кнопки меню стоят под миникартой, её низ — `under`.
    pub fn new(frame: Frame, under: i32) -> Self {
        let scale = frame.thumb;
        let part = |size: f64| (size * scale).round() as i32;
        let (margin, gap, small, big) = (part(12.), part(7.), part(24.), part(29.));
        let (wide, tall) = frame.size;
        let [left, _, right, bottom] = frame.insets;
        let (edge, low) = (wide - right - margin, tall - bottom - margin);
        let stick = part(50.);
        let stick = Round {
            x: left + margin + part(5.) + stick,
            y: low - stick,
            r: stick,
        };
        let round = |x, y, r| Round { x, y, r };
        let step = 2 * small + gap;
        let jump = round(edge - big, low - big, big);
        let run = round(jump.x - big - gap - small, low - small, small);
        let hand = round(run.x - step, run.y, small);
        let build = round(hand.x - small - gap - big, hand.y, big);
        let bag = round(edge - small, under + gap + small, small);
        // Рядом с кнопками боя места нет: «забрать» стоит над джойстиком.
        let clear = f64::from(stick.r) * STICK_GRAB + f64::from(small) * KEY_GRAB;
        let take = round(stick.x, stick.y - clear.ceil() as i32 - part(2.), small);
        let keys = Key::ALL.map(|key| match key {
            Key::Jump => jump,
            Key::Run => run,
            Key::Use => hand,
            Key::Build => build,
            Key::Take => take,
            Key::Bag => bag,
            Key::Worlds => round(bag.x - step, bag.y, small),
            Key::Pulse => round(bag.x, bag.y + step, small),
        });
        let from = stick.x + (f64::from(stick.r) * STICK_GRAB).ceil() as i32;
        let to = build.x - (f64::from(big) * KEY_GRAB).ceil() as i32;
        Self {
            scale,
            stick,
            keys,
            belt: from + 4..to - 4,
        }
    }

    /// Все круги словами, для проверок.
    pub fn places(&self) -> String {
        let place = |name: &str, Round { x, y, r }: Round| format!("{name}={x},{y},{r}");
        let keys = Key::ALL.map(|key| place(&format!("{key:?}").to_lowercase(), self.key(key)));
        [place("stick", self.stick), keys.join(" ")].join(" ")
    }

    pub fn key(&self, key: Key) -> Round {
        self.keys[key as usize]
    }

    /// Что под пальцем, если видны только эти кнопки. Из двух берём ту, к чьей середине ближе.
    pub fn spot(&self, at: (i32, i32), shown: impl Fn(Key) -> bool) -> Option<Spot> {
        let keys = Key::ALL.into_iter().filter(|&key| shown(key));
        let near = keys.map(|key| (self.key(key).away(at), key));
        let near = near.filter(|&(away, key)| away <= f64::from(self.key(key).r) * KEY_GRAB);
        if let Some((_, key)) = near.min_by(|a, b| a.0.total_cmp(&b.0)) {
            return Some(Spot::Key(key));
        }
        let grab = f64::from(self.stick.r) * STICK_GRAB;
        (self.stick.away(at) <= grab).then_some(Spot::Stick)
    }

    /// Куда и насколько отклонён джойстик под пальцем. Край — единица.
    pub fn tilt(&self, (x, y): (i32, i32)) -> Vec2 {
        let away = Vec2::new((x - self.stick.x).into(), (y - self.stick.y).into());
        (away / f64::from(self.stick.r)).limit_length(1.)
    }

    /// Джойстик. `alpha` — не погас ли пульт.
    pub fn draw_stick(&self, canvas: &mut Canvas, tilt: Vec2, held: bool, alpha: f32) {
        let Round { x, y, r } = self.stick;
        canvas.circle(self.stick, (WHITE, 0.16 * alpha), (WHITE, 0.55 * alpha));
        let arrow = blend(0, WHITE, 256);
        for (dx, dy) in [(-1, 0), (1, 0), (0, -1)] {
            let tip = (x + dx * (r - 5), y + dy * (r - 5));
            for back in 0..5 {
                let (u, v) = (tip.0 - dx * back, tip.1 - dy * back);
                canvas.tint(
                    (u - back * dy.abs(), v - back * dx.abs()),
                    (1 + 2 * back * dy.abs(), 1 + 2 * back * dx.abs()),
                    arrow,
                    0.45 * alpha,
                );
            }
        }
        let knob = (21. * self.scale).round() as i32;
        let reach = f64::from(r) - f64::from(knob) * 0.5;
        let knob = Round {
            x: x + (tilt.x() * reach).round() as i32,
            y: y + (tilt.y() * reach).round() as i32,
            r: knob,
        };
        let share = if held { 0.78 } else { 0.4 };
        canvas.circle(knob, (KNOB, share * alpha), (WHITE, 0.55 * alpha));
    }

    pub fn draw_key(&self, canvas: &mut Canvas, key: Key, look: &Look, alpha: f32) {
        let round @ Round { x, y, r } = self.key(key);
        let (fill, share) = match key {
            _ if look.on => (PRESSED, 0.42),
            Key::Build => (DIG, 0.34),
            Key::Take => (TAKE, 0.34),
            _ => (WHITE, 0.14),
        };
        let edge = if look.on { 0.7 } else { 0.42 };
        canvas.circle(round, (fill, share * alpha), (WHITE, edge * alpha));
        if let Some(done) = look.done {
            canvas.arc(round, done as f32, (CHARGE, 0.9 * alpha));
        }
        if alpha < 0.5 {
            return; // Кнопка гаснет: знак с подписью пропадают раньше круга.
        }
        let low = y + r * 62 / 100;
        let middle = (y - r + low - 8) / 2 + 2;
        match key {
            Key::Use => canvas.label(x - 7, middle - 10, 3, "E", WHITE),
            Key::Pulse => {
                let ring = |r| Round { x, y: middle, r };
                canvas.circle(ring(3), (WHITE, 1.), (WHITE, 1.));
                canvas.circle(ring(7), (WHITE, 0.), (WHITE, 1.));
                canvas.circle(ring(11), (WHITE, 0.), (WHITE, 0.6));
            }
            _ => {
                let icon = icon(key, look.on);
                let (wide, tall) = (icon[0].len() as i32, icon.len() as i32);
                for (row, dots) in (0..).zip(icon) {
                    for (column, _) in (0..).zip(dots.bytes()).filter(|(_, dot)| *dot == b'#') {
                        canvas.rect(x - wide + column * 2, middle - tall + row * 2, 2, 2, WHITE);
                    }
                }
            }
        }
        let left = x - text::width(look.words, 1) / 2;
        canvas.shaded(left, low - 7, look.words, WHITE);
    }
}

/// Знак на кнопке, точка — две точки кадра.
fn icon(key: Key, on: bool) -> &'static [&'static str] {
    match key {
        Key::Jump => &[
            ".....#.....",
            "....###....",
            "...#####...",
            "..#######..",
            ".#########.",
            "###########",
        ],
        Key::Run => &[
            "##...##....",
            ".##...##...",
            "..##...##..",
            "...##...##.",
            "..##...##..",
            ".##...##...",
            "##...##....",
        ],
        // Четыре блока.
        Key::Build if on => &[
            "####.####",
            "####.####",
            "####.####",
            ".........",
            "####.####",
            "####.####",
            "####.####",
        ],
        // Луч из лапы и вспышка на конце.
        Key::Build => &[
            ".......###",
            ".......###",
            ".......###",
            ".....##...",
            ".....##...",
            "...##.....",
            "...##.....",
            ".##.......",
        ],
        // Стрелка вверх из лотка.
        Key::Take => &[
            "....#....",
            "...###...",
            "..#####..",
            ".#######.",
            "...###...",
            "...###...",
            ".........",
            "#########",
        ],
        Key::Bag => &[
            "...###...",
            "..#...#..",
            ".#######.",
            ".#######.",
            ".........",
            ".#######.",
            ".##...##.",
            ".##...##.",
            ".#######.",
        ],
        // Глобус.
        Key::Worlds => &[
            "..#####..",
            ".#..#..#.",
            "#...#...#",
            "#########",
            "#...#...#",
            "#########",
            "#...#...#",
            ".#..#..#.",
            "..#####..",
        ],
        // У них знак свой: буква и волны.
        Key::Use | Key::Pulse => &[],
    }
}

impl Canvas<'_> {
    /// Круг со сглаженным краем: чем залит и чем обведён, цвет и непрозрачность.
    fn circle(&mut self, round: Round, fill: (u32, f32), edge: (u32, f32)) {
        const WIDTH: f32 = 1.4;
        self.near(round, |dx, dy| {
            let away = (dx * dx + dy * dy).sqrt();
            let inside = (round.r as f32 - away + 0.5).clamp(0., 1.);
            let rim = (away - round.r as f32 + WIDTH + 0.5).clamp(0., 1.);
            let (share, color) = if rim > 0. {
                let share = fill.1 + (edge.1 - fill.1) * rim;
                (share, blend(fill.0, edge.0, (rim * 256.) as i32))
            } else {
                (fill.1, fill.0)
            };
            (color, share * inside)
        });
    }

    /// Тонкое кольцо: докуда достаёт лапа.
    pub fn ring(&mut self, (x, y): (i32, i32), r: i32, color: u32, alpha: f32) {
        self.circle(Round { x, y, r }, (color, 0.), (color, alpha));
    }

    /// Стрелка из середины клетки: куда встанет постройка. Полный круг — единица, ноль — вправо.
    pub fn pointer(&mut self, (x, y): (i32, i32), turn: f32, color: u32) {
        let (dy, dx) = (turn * TAU).sin_cos();
        self.near(Round { x, y, r: 7 }, |u, v| {
            let (along, across) = (u * dx + v * dy, (v * dx - u * dy).abs());
            let shaft = (-5. ..2.).contains(&along) && across <= 1.;
            let head = (1. ..7.).contains(&along) && across <= (7. - along) * 0.7;
            (color, if shaft || head { 1. } else { 0. })
        });
    }

    /// Часть обводки от верха по часовой стрелке.
    fn arc(&mut self, round: Round, share: f32, (color, alpha): (u32, f32)) {
        let (outer, inner) = (round.r as f32 - 0.5, round.r as f32 - 3.);
        self.near(round, |dx, dy| {
            let away = (dx * dx + dy * dy).sqrt();
            let rim = (outer - away + 0.5).clamp(0., 1.) * (away - inner + 0.5).clamp(0., 1.);
            let turn = dx.atan2(-dy).rem_euclid(TAU) / TAU;
            (color, if turn <= share { rim * alpha } else { 0. })
        });
    }

    /// Перекрасить точки круга. `ink` видит, где точка от его середины.
    fn near(&mut self, Round { x, y, r }: Round, ink: impl Fn(f32, f32) -> (u32, f32)) {
        let across = (x - r - 1).max(0)..(x + r + 1).min(self.size.0);
        for v in (y - r - 1).max(0)..(y + r + 1).min(self.size.1) {
            let row = self.row(v);
            for u in across.clone() {
                let (color, alpha) = ink((u - x) as f32 + 0.5, (v - y) as f32 + 0.5);
                if alpha > 0. {
                    let dot = &mut row[u as usize];
                    *dot = 0xff000000 | blend(*dot, color, (alpha * 256.) as i32);
                }
            }
        }
    }

    /// Полупрозрачный прямоугольник: угол, размер, цвет и непрозрачность.
    fn tint(&mut self, (x, y): (i32, i32), (w, h): (i32, i32), color: u32, alpha: f32) {
        let across = x.max(0)..(x + w).min(self.size.0);
        for v in y.max(0)..(y + h).min(self.size.1) {
            let row = self.row(v);
            for u in across.clone() {
                let dot = &mut row[u as usize];
                *dot = 0xff000000 | blend(*dot, color, (alpha * 256.) as i32);
            }
        }
    }

    /// Мелкая надпись с тенью: читается и на снегу.
    fn shaded(&mut self, x: i32, y: i32, text: &str, color: u32) {
        self.label(x + 1, y + 1, 1, text, 0x2a2438);
        self.label(x, y, 1, text, color);
    }
}
