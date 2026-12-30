//! Пульт на экране телефона: джойстик слева, кнопки справа. Места, размеры и жесты —
//! scripts/ui/touch_controls.gd. Две точки её холста — одна точка кадра.
use crate::{
    render::{blend, Canvas},
    screen::Frame,
    text,
    title::BACKGROUND as SHADE,
};
use mur_glitch_core::math::Vec2;
use std::{f32::consts::TAU, ops::Range};

/// Кнопка ловит палец чуть шире своего круга, а джойстик — заметно шире.
const KEY_GRAB: f64 = 1.12;
const STICK_GRAB: f64 = 1.3;
/// Быстрому ряду между джойстиком и кнопками нужно столько места: шесть ячеек под палец.
const BELT: usize = 180;
const WHITE: u32 = 0xffffff;
/// При нажатии круг голубеет. У копки тёплый оттенок, у «Забрать» жёлтый.
const PRESSED: u32 = 0x3b8fb8;
const WARM: u32 = 0xa8661a;
const TAKE: u32 = 0x8f7416;
const KNOB: u32 = 0xbfe6ff;
const CHARGE: u32 = 0x66e6ff;
/// Чем обведена клетка под пальцем: копка, стройка, удар.
pub(crate) const DIG: u32 = 0xffb852;
pub(crate) const BUILD: u32 = 0x73e6ff;
pub(crate) const FOE: u32 = 0xff6666;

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
    /// Журнал.
    Diary,
    /// Пауза.
    Menu,
    /// Взлететь или опуститься в мастерской.
    Fly,
    /// Пустить фейерверк. Видна только с ним в рюкзаке.
    Rocket,
    /// Перекличка и чат. Видны, когда есть с кем.
    Call,
    Chat,
}

impl Key {
    pub const ALL: [Self; 13] = [
        Self::Jump,
        Self::Run,
        Self::Use,
        Self::Build,
        Self::Take,
        Self::Pulse,
        Self::Bag,
        Self::Diary,
        Self::Menu,
        Self::Fly,
        Self::Rocket,
        Self::Call,
        Self::Chat,
    ];

    /// Открывает окно или переключает. Остальные жмут всю игру.
    pub fn is_switch(self) -> bool {
        use Key::*;
        !matches!(self, Jump | Use | Take | Pulse | Rocket)
    }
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
    /// Пульт под этот кадр. Кнопки меню стоят под миникартой, её низ — `under`. На мелком
    /// экране кнопки уступают быстрому ряду и друг другу, но не меньше обычных.
    pub fn new(frame: Frame, under: i32) -> Self {
        let mut pad = Self::sized(frame, under, frame.thumb);
        while pad.scale > 1. && !pad.fits() {
            pad = Self::sized(frame, under, (pad.scale - 0.05).max(1.));
        }
        pad
    }

    fn fits(&self) -> bool {
        let [pulse, jump] = [Key::Pulse, Key::Jump].map(|key| self.key(key));
        self.belt.len() >= BELT && pulse.y + pulse.r < jump.y - jump.r
    }

    fn sized(frame: Frame, under: i32, scale: f64) -> Self {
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
        let pulse = round(bag.x, bag.y + step, small);
        // В полёте большой палец у прыжка, и «ракета» стоит над ним. На низком экране там
        // «импульс», тогда она встаёт с ним в ряд, а «полёт» отходит дальше.
        let over = round(jump.x, jump.y - big - gap - small, small);
        let is_crowded = over.y - small < pulse.y + small + gap / 2;
        let rocket = if is_crowded {
            round(pulse.x - step, pulse.y, small)
        } else {
            over
        };
        let row = if is_crowded { rocket.x } else { pulse.x };
        let keys = Key::ALL.map(|key| match key {
            Key::Jump => jump,
            Key::Run => run,
            Key::Use => hand,
            Key::Build => build,
            Key::Take => take,
            Key::Bag => bag,
            Key::Diary => round(bag.x - step, bag.y, small),
            Key::Menu => round(bag.x - 2 * step, bag.y, small),
            Key::Pulse => pulse,
            Key::Rocket => rocket,
            // Мастерскую с друзьями не делят, и место у них одно.
            Key::Fly | Key::Call => round(row - step, pulse.y, small),
            Key::Chat => round(row - 2 * step, pulse.y, small),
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

    /// Не закрыл бы этот прямоугольник видные кнопки и джойстик. Они ловят палец и чуть мимо себя.
    pub fn leaves(&self, [x, y, wide, tall]: [i32; 4], shown: impl Fn(Key) -> bool) -> bool {
        let keys = Key::ALL.into_iter().filter(|&key| shown(key));
        let keys = keys.map(|key| (self.key(key), KEY_GRAB));
        keys.chain([(self.stick, STICK_GRAB)]).all(|(round, grab)| {
            let near = (round.x.clamp(x, x + wide), round.y.clamp(y, y + tall));
            round.away(near) >= f64::from(round.r) * grab
        })
    }

    /// Куда и насколько отклонён джойстик под пальцем. Край — единица.
    pub fn tilt(&self, (x, y): (i32, i32)) -> Vec2 {
        let away = Vec2::new((x - self.stick.x).into(), (y - self.stick.y).into());
        (away / f64::from(self.stick.r)).limit_length(1.)
    }

    /// Джойстик. `alpha` — не погас ли пульт.
    pub fn draw_stick(&self, canvas: &mut Canvas, tilt: Vec2, held: bool, alpha: f32) {
        let Round { x, y, r } = self.stick;
        canvas.circle(self.stick, (SHADE, 0.24 * alpha), (WHITE, 0.55 * alpha));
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
            _ if look.on => (PRESSED, 0.62),
            Key::Build => (WARM, 0.56),
            Key::Take => (TAKE, 0.62),
            _ => (SHADE, 0.38),
        };
        let edge = if look.on { 0.7 } else { 0.42 };
        canvas.circle(round, (fill, share * alpha), (WHITE, edge * alpha));
        if let Some(done) = look.done {
            canvas.arc(round, done as f32, (CHARGE, 0.9 * alpha));
        }
        if alpha < 0.5 {
            return; // Кнопка гаснет: знак с подписью пропадают раньше круга.
        }
        let low = y + r * 55 / 100;
        let middle = (y - r + low - 8) / 2 + 2;
        match key {
            Key::Use => canvas.label(x - 7, middle - 10, 3, "E", WHITE),
            Key::Call => canvas.label(x - 7, middle - 10, 3, "G", WHITE),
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
        canvas.label(left, low - 7, 1, look.words, WHITE);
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
        // Раскрытая книжка.
        Key::Diary => &[
            ".####.####.",
            "#....#....#",
            "#.##.#.##.#",
            "#....#....#",
            "#.##.#.##.#",
            "#....#....#",
            "#####.#####",
            ".....#.....",
        ],
        // Две полосы.
        Key::Menu => &[
            "###..###", "###..###", "###..###", "###..###", "###..###", "###..###", "###..###",
            "###..###",
        ],
        // Два крыла от спинки вверх и в стороны.
        Key::Fly => &[
            "##.........##",
            ".###.....###.",
            "..###...###..",
            "##.##...##.##",
            ".#####.#####.",
            "...#######...",
            ".....###.....",
        ],
        // Ракета салюта и искры вокруг.
        Key::Rocket => &[
            "#....#....#",
            "....###....",
            ".#.#####.#.",
            "....###....",
            "....###....",
            "....###....",
            "#....#....#",
            ".....#.....",
        ],
        // Облачко с тремя точками.
        Key::Chat => &[
            ".#########.",
            "###########",
            "##.##.##.##",
            "###########",
            ".#########.",
            "..###......",
            "..##.......",
            "..#........",
        ],
        // У них знак свой: буквы и волны.
        Key::Use | Key::Call | Key::Pulse => &[],
    }
}

/// Половина хорды круга такого радиуса, целыми точками. `down` — насколько она от середины.
fn half(reach: f32, down: f32) -> Option<i32> {
    let is_inside = down.abs() < reach;
    is_inside.then(|| (reach * reach - down * down).sqrt() as i32)
}

impl Canvas<'_> {
    /// Круг со сглаженным краем: чем залит и чем обведён, цвет и непрозрачность.
    pub(crate) fn circle(&mut self, Round { x, y, r }: Round, fill: (u32, f32), edge: (u32, f32)) {
        const WIDTH: f32 = 1.4;
        let (wide, tall) = self.size;
        // Четверти круга одинаковы: край считаем в одной, а кладём во все четыре. Середина ложится рядами целиком.
        for down in 0..=r {
            let dy = down as f32 + 0.5;
            let Some(outer) = half(r as f32 + 0.5, dy) else {
                break;
            };
            let inner = half(r as f32 - WIDTH - 0.5, dy).unwrap_or(0);
            let rows = [y + down, y - 1 - down].map(|v| (0..tall).contains(&v).then_some(v));
            for v in rows.into_iter().flatten().filter(|_| fill.1 > 0.) {
                let (from, to) = ((x - inner).clamp(0, wide), (x + inner).clamp(0, wide));
                for dot in &mut self.row(v)[from as usize..to as usize] {
                    *dot = 0xff000000 | blend(*dot, fill.0, (fill.1 * 256.) as i32);
                }
            }
            for aside in inner..=outer {
                let dx = aside as f32 + 0.5;
                let away = (dx * dx + dy * dy).sqrt();
                let inside = (r as f32 - away + 0.5).clamp(0., 1.);
                let rim = (away - r as f32 + WIDTH + 0.5).clamp(0., 1.);
                let color = blend(fill.0, edge.0, (rim * 256.) as i32);
                let share = (fill.1 + (edge.1 - fill.1) * rim) * inside;
                if share <= 0. {
                    continue;
                }
                for v in rows.into_iter().flatten() {
                    let row = self.row(v);
                    for u in [x + aside, x - 1 - aside] {
                        if let Some(dot) = usize::try_from(u).ok().and_then(|u| row.get_mut(u)) {
                            *dot = 0xff000000 | blend(*dot, color, (share * 256.) as i32);
                        }
                    }
                }
            }
        }
    }

    /// Тонкое кольцо: докуда достаёт лапа.
    pub fn ring(&mut self, (x, y): (i32, i32), r: i32, color: u32, alpha: f32) {
        self.circle(Round { x, y, r }, (color, 0.), (color, alpha));
    }

    /// Стрелка из середины клетки: куда встанет постройка. Полный круг — единица, ноль — вправо.
    pub fn pointer(&mut self, (x, y): (i32, i32), turn: f32, color: u32) {
        let (dy, dx) = (turn * TAU).sin_cos();
        self.near(Round { x, y, r: 7 }, (0., (color, 0.)), |u, v| {
            let (along, across) = (u * dx + v * dy, (v * dx - u * dy).abs());
            let shaft = (-5. ..2.).contains(&along) && across <= 1.;
            let head = (1. ..7.).contains(&along) && across <= (7. - along) * 0.7;
            (color, if shaft || head { 1. } else { 0. })
        });
    }

    /// Часть обводки от верха по часовой стрелке.
    fn arc(&mut self, round: Round, share: f32, (color, alpha): (u32, f32)) {
        let (outer, inner) = (round.r as f32 - 0.5, round.r as f32 - 3.);
        self.near(round, (inner - 0.5, (color, 0.)), |dx, dy| {
            let away = (dx * dx + dy * dy).sqrt();
            let rim = (outer - away + 0.5).clamp(0., 1.) * (away - inner + 0.5).clamp(0., 1.);
            let turn = dx.atan2(-dy).rem_euclid(TAU) / TAU;
            (color, if turn <= share { rim * alpha } else { 0. })
        });
    }

    /// Перекрасить точки круга. `ink` видит, где точка от его середины, но зовём его только у края. Ближе `reach`
    /// к середине цвет один на всех, `plain`, и эта часть ряда ложится целиком, а за краем красить нечего.
    fn near(
        &mut self,
        Round { x, y, r }: Round,
        (reach, plain): (f32, (u32, f32)),
        ink: impl Fn(f32, f32) -> (u32, f32),
    ) {
        let wide = self.size.0;
        let around = |half: i32| ((x - half).clamp(0, wide), (x + half).clamp(0, wide));
        for v in (y - r - 1).max(0)..(y + r + 1).min(self.size.1) {
            let down = (v - y) as f32 + 0.5;
            let Some(outer) = half(r as f32 + 0.5, down) else {
                continue;
            };
            let (left, right) = around(outer + 1);
            let (from, to) = around(half(reach, down).unwrap_or(0));
            let row = self.row(v);
            for u in (left..from).chain(to..right) {
                let (color, alpha) = ink((u - x) as f32 + 0.5, down);
                if alpha > 0. {
                    let dot = &mut row[u as usize];
                    *dot = 0xff000000 | blend(*dot, color, (alpha * 256.) as i32);
                }
            }
            let (color, alpha) = plain;
            if alpha > 0. {
                let share = (alpha * 256.) as i32;
                for dot in &mut row[from as usize..to as usize] {
                    *dot = 0xff000000 | blend(*dot, color, share);
                }
            }
        }
    }

    /// Полупрозрачный прямоугольник: угол, размер, цвет и непрозрачность.
    pub(crate) fn tint(&mut self, (x, y): (i32, i32), (w, h): (i32, i32), color: u32, alpha: f32) {
        let across = x.max(0)..(x + w).min(self.size.0);
        for v in y.max(0)..(y + h).min(self.size.1) {
            let row = self.row(v);
            for u in across.clone() {
                let dot = &mut row[u as usize];
                *dot = 0xff000000 | blend(*dot, color, (alpha * 256.) as i32);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{scene, screen::Screen};

    const PHONE: Screen = Screen {
        size: (2400, 1080),
        dpi: 420,
        insets: [96, 0, 0, 0],
    };

    #[test]
    fn keys_fit_any_screen_and_leave_room_for_the_belt() {
        let screens = [
            // Обычный телефон, вырез слева и справа.
            ((2400, 1080), 420, [96, 0, 0, 0]),
            ((2400, 1080), 420, [0, 0, 96, 0]),
            // Мелкие и очень плотные: кнопки в миллиметрах заняли бы весь кадр.
            ((1920, 1080), 480, [0; 4]),
            ((1280, 720), 320, [0; 4]),
            ((3088, 1440), 640, [0, 0, 120, 60]),
            // Планшеты.
            ((2048, 1536), 264, [0; 4]),
            ((2560, 1600), 320, [0, 40, 0, 40]),
        ];
        for (size, dpi, insets) in screens {
            let frame = Screen { size, dpi, insets }.frame();
            let pad = scene::pad(frame);
            // Летают в мастерской, а окликают друзей в мире: это место у двух кнопок одно.
            assert_eq!(pad.key(Key::Call), pad.key(Key::Fly));
            let keys = Key::ALL.into_iter().filter(|&key| key != Key::Call);
            let keys = keys.map(|key| pad.key(key));
            let rounds: Vec<_> = keys.chain([pad.stick]).collect();
            let (wide, tall) = frame.size;
            let [left, top, right, bottom] = frame.insets;
            for (i, a) in rounds.iter().enumerate() {
                let inside = a.x - a.r >= left && a.x + a.r <= wide - right;
                let inside = inside && a.y - a.r >= top && a.y + a.r <= tall - bottom;
                assert!(inside, "{size:?}: {a:?} за краем");
                for b in &rounds[..i] {
                    let apart = a.away((b.x, b.y)) > f64::from(a.r + b.r);
                    assert!(apart, "{size:?}: {a:?} на {b:?}");
                }
            }
            assert!(pad.belt.len() >= BELT, "{size:?}: ряду {:?}", pad.belt);
        }
    }

    /// Середина круга ложится рядами, и всё же точка в точку так, как вышло бы по формуле.
    #[test]
    fn a_circle_laid_in_rows_is_the_same_as_dot_by_dot() {
        const SIZE: (i32, i32) = (96, 80);
        let noise = |i: i32| 0xff000000 | (i as u32).wrapping_mul(2_654_435_761) >> 8;
        let paper: Vec<u32> = (0..SIZE.0 * SIZE.1).map(noise).collect();
        let looks = [
            ((SHADE, 0.38), (WHITE, 0.42)),
            ((WHITE, 0.), (WHITE, 0.6)),
            ((KNOB, 1.), (WARM, 1.)),
        ];
        let middles = (0..40).map(|r| (48, 40, r));
        let cut = [(2, 3, 20), (95, 79, 25), (-9, 40, 12), (60, -30, 33)];
        for ((x, y, r), (fill, edge)) in middles
            .chain(cut)
            .flat_map(|round| looks.map(|look| (round, look)))
        {
            let mut dots = paper.clone();
            for (place, dot) in (0..).zip(&mut dots) {
                let (dx, dy) = (place % SIZE.0 - x, place / SIZE.0 - y);
                let (dx, dy) = (dx as f32 + 0.5, dy as f32 + 0.5);
                let away = (dx * dx + dy * dy).sqrt();
                let inside = (r as f32 - away + 0.5).clamp(0., 1.);
                let rim = (away - r as f32 + 1.4 + 0.5).clamp(0., 1.);
                let color = blend(fill.0, edge.0, (rim * 256.) as i32);
                let share = (fill.1 + (edge.1 - fill.1) * rim) * inside;
                if share > 0. {
                    *dot = 0xff000000 | blend(*dot, color, (share * 256.) as i32);
                }
            }
            let mut rows = paper.clone();
            Canvas::new(&mut rows, SIZE).circle(Round { x, y, r }, fill, edge);
            assert!(rows == dots, "круг {r} в ({x}, {y})");
        }
    }

    #[test]
    fn a_finger_beside_the_circle_still_finds_it() {
        let pad = scene::pad(PHONE.frame());
        let spot = |x, y| pad.spot((x, y), |key| key != Key::Take);
        let Round { x, y, r } = pad.key(Key::Run);
        assert_eq!(spot(x, y - r - 2), Some(Spot::Key(Key::Run)));
        assert_eq!(spot(x, y - r - 8), None);
        // Между двумя кнопками — та, что ближе.
        let use_key = pad.key(Key::Use);
        let gap = (x - r + use_key.x + use_key.r) / 2;
        assert_eq!(spot(gap + 2, y), Some(Spot::Key(Key::Run)));
        assert_eq!(spot(gap - 2, y), Some(Spot::Key(Key::Use)));
        // Спрятанная кнопка палец не ловит.
        let take = pad.key(Key::Take);
        assert_eq!(spot(take.x, take.y), None);

        let Round { x, y, r } = pad.stick;
        assert_eq!(spot(x + r * 5 / 4, y), Some(Spot::Stick));
        assert_eq!(pad.tilt((x + r / 2, y)).y, 0.);
        assert!((pad.tilt((x + r / 2, y)).x() - 0.5).abs() < 0.02);
        assert_eq!(pad.tilt((x, y - 3 * r)), Vec2::new(0., -1.));
    }
}
