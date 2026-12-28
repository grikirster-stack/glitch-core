//! Лапа из озера, звёзды и поющие головы (scripts/world/star_echo_art.gd). Начало координат — поверхность воды
//! под ладонью. У лапы звёздный мех, у головы — цвет лепестка.

use super::{glint::Glint, guest::Guest, horizon::Panorama, song::Shape, tone};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{pow, round, sin, sqrt, Vec2},
    pixels::Image,
};
use alloc::rc::Rc;
use core::cell::OnceCell;

pub const INK: Rgba = Rgba::opaque(0x1e2440);
pub const LIGHT: Rgba = Rgba::opaque(0xfff4be);
pub const PAD: Rgba = Rgba::opaque(0xffaec9);
const FUR: Rgba = Rgba::opaque(0x4a5c96);
/// Пальцы стоят выше воды на столько пикселей.
const TALL: f64 = 66.0;
/// Левые половины рисунков. У лап середина проходит между столбцами, у мордочек — по последнему.
const PAW: [&str; 35] = [
    ".........oooo.",
    "........ohhhho",
    ".......ohbbbbd",
    ".......ohhppbd",
    "..ooo..ohplppb",
    ".ohhho.ohppppb",
    "ohbbbboobppppb",
    "ohhppbbobuppub",
    "ohplppbbbbuubb",
    "ohppppbbbbbbbb",
    "ohuppubbbbhhpp",
    ".ohuubbbhhplpp",
    ".ohbbbbhplpppp",
    "..ohbbhplppppp",
    "..ohbhplpppppp",
    "..ohbhpppppppp",
    "..ohbbpppppppp",
    "...ohbuppppppu",
    "...ohbbuuuuubb",
    "....ohbbbbbbbb",
    "....ohbbbbbbbb",
    ".....ohbbbbbbb",
    ".....ohbbbbbbb",
    "......ohbbbbbb",
    "......ohbbbbbb",
    "......ohbbbbbb",
    "......ohbbbbbb",
    "......ohbbddbb",
    "......ohbddddb",
    "......ohdddddd",
    "......ohdddddd",
    "......ohdddddd",
    "......ohdddddd",
    "......ohdddddd",
    "......ohdddddd",
];
const HEAD: [&str; 18] = [
    ".oo........",
    ".oho.......",
    ".ohho......",
    "ohbbho..ooo",
    "ohppbhoohhh",
    "ohpppbhbbbb",
    "ohbbbbbbbbb",
    "ohbbbbbbbbb",
    "ohbbbbbbbbb",
    "ohbbbbbbbbb",
    "ohbbbbbbbbb",
    "ohbbbbbbbbb",
    "ohbbbbbbbbb",
    ".ohbbbbbbbb",
    "..ohbbbhhhh",
    "...odddhhhh",
    "....oooohhh",
    "........ooo",
];
const HARE: [&str; 15] = [
    "..oo...", ".ohho..", ".ohpho.", ".ohpho.", "..ohho.", "..ohhhh", ".ohhhhh", "ohhkhhh",
    "ohhkhhh", "ohpphhp", ".ohhhhk", "..obbbb", ".ohhhhh", ".ohhhoh", "..ooo.o",
];

/// Мех лапы.
fn fur(mark: u8) -> Rgba {
    match mark {
        b'h' => Rgba::opaque(0x849be0),
        b'b' => FUR,
        b'd' => Rgba::opaque(0x354474),
        b'p' => PAD,
        b'l' => Rgba::opaque(0xffe1ec),
        b'u' => Rgba::opaque(0xd8809e),
        _ => INK,
    }
}

/// Белая мордочка: её красит цвет лепестка.
fn face(mark: u8) -> Rgba {
    match mark {
        b'h' => Rgba::WHITE,
        b'b' => Rgba::opaque(0xdbe6ff),
        b'd' => Rgba::opaque(0x97a4cc),
        b'p' => PAD,
        _ => INK,
    }
}

/// Зайчик тоже белый: цвет даёт луч.
fn coat(mark: u8) -> Rgba {
    match mark {
        b'o' => Rgba::opaque(0x6b74a8),
        b'h' => Rgba::WHITE,
        b'b' => Rgba::opaque(0xe4eaff),
        b'p' => PAD,
        _ => INK,
    }
}

/// Рисунок из левой половины. `is_odd` — последний столбец стоит посередине и не повторяется.
pub(super) fn bake(rows: &[&str], ink: impl Fn(u8) -> Rgba, is_odd: bool) -> Rc<Image> {
    let width = rows[0].len() as i32 * 2 - i32::from(is_odd);
    let mut image = Image::new(width, rows.len() as i32);
    for (y, row) in (0..).zip(rows) {
        for x in 0..width {
            let mark = match row.as_bytes()[x.min(width - x - 1) as usize] {
                b'.' => continue,
                // Свет падает слева: правый край лапы в тени.
                b'h' if x * 2 > width && !is_odd => b'd',
                mark => mark,
            };
            image.set(x, y, ink(mark));
        }
    }
    Rc::new(image)
}

/// Прямоугольник, отмеренный от точки: `x`, `y`, ширина и высота.
pub(super) fn block(canvas: &mut Canvas, at: Vec2, area: [f32; 4], color: Rgba) {
    let [x, y, w, h] = area;
    canvas.rect(Rect::new(at.x + x, at.y + y, w, h), color);
}

fn whole(x: f64) -> f64 {
    round(x).into()
}

/// Кончики пальцев над водой: на каждый слог они чуть приподнимаются. `dip` — ладонь хлопнула по зайчику.
pub(super) fn tips(time: f64, pulse: f64, dip: f64) -> f64 {
    whole(22.0 * dip + 1.5 * sin(time * 2.0) - 2.0 * pulse) - TALL
}

/// Ладонь тянется вбок на `lean`: запястье стоит в воде, дальше всех уходят пальцы. Сдвиг на высоте `y`.
pub fn bend(lean: f64, y: f64) -> f64 {
    if lean == 0.0 {
        return 0.0;
    }
    let share = (-y / TALL).clamp(0.0, 1.0);
    2.0 * whole(lean * pow(share, 1.6) * 0.5)
}

/// Как лапа выглядит сейчас.
#[derive(Clone, Copy, Debug)]
pub struct Paw {
    pub time: f64,
    /// Голос, который звучит: единица — только что начался.
    pub pulse: f64,
    /// Цвет, которым она светится. Ноль — ей ещё ничего не показали.
    pub color: u8,
    /// Поёт одна: голова рядом с ней.
    pub is_solo: bool,
    /// Роща уже выросла, и на ладони росток.
    pub is_named: bool,
    pub lean: f64,
    pub dip: f64,
}

/// Все рисунки у озера, запечённые один раз.
pub struct Art {
    paw: Rc<Image>,
    head: Rc<Image>,
    hare: Rc<Image>,
    pub(super) guest: Guest,
    /// Места за озером каждого цвета, пока без земли под ними.
    icons: [[OnceCell<Rc<Image>>; 7]; Shape::ALL.len()],
}

impl Default for Art {
    fn default() -> Self {
        Self {
            paw: bake(&PAW, fur, false),
            head: bake(&HEAD, face, true),
            hare: bake(&HARE, coat, true),
            guest: Guest::default(),
            icons: Default::default(),
        }
    }
}

impl Art {
    /// Та же ладошка в середине переклички через телескоп. Фактура общая с берегом.
    pub(crate) fn palm(&self) -> &Rc<Image> {
        &self.paw
    }

    /// Что вырастет за озером, если назвать его этим лепестком.
    pub fn icon(&self, shape: Shape, color: u8) -> &Rc<Image> {
        let color = color.clamp(1, 7);
        let icon = &self.icons[shape as usize][usize::from(color) - 1];
        icon.get_or_init(|| Rc::new(Panorama::icon(shape, color).image))
    }

    pub fn draw_paw(&self, canvas: &mut Canvas, look: Paw) {
        let Paw {
            time,
            pulse,
            lean,
            dip,
            ..
        } = look;
        let is_shown = look.color != 0;
        let tint = tone(look.color);
        let glow = if is_shown && look.is_solo {
            tint.lightened(0.35)
        } else {
            LIGHT
        };
        water(canvas, glow, time, pulse);
        // Запястье остаётся в воде. Ладонь гнётся рядами пикселей, одинаковый сдвиг — одним куском.
        let top = tips(time, pulse, dip);
        let rows = -top * 0.5;
        let side = |row: f64| bend(lean, top + row * 2.0);
        let mut row = 0.0;
        while row < rows {
            let shift = side(row);
            let mut till = row + 1.0;
            while till < rows && side(till) == shift {
                till += 1.0;
            }
            let count = till.min(rows) - row;
            let to = [shift - 28.0, top + row * 2.0, 56.0, count * 2.0];
            let [x, y, w, h] = to.map(|part| part as f32);
            let from = Rect::new(0.0, row as f32, 28.0, count as f32);
            canvas.region(&self.paw, Rect::new(x, y, w, h), from, Rgba::WHITE);
            row = till;
        }
        canvas.rect(Rect::new(-15.0, -1.0, 31.0, 2.0), Rgba::hex(0xb5e5_ffd1));
        // Родинка-созвездие на запястье. Хлопнула — оно ушло под воду.
        for (x, down) in [(-5.0, 44.0), (7.0, 49.0), (-1.0, 54.0)] {
            let y = top + down;
            if y >= -2.0 {
                continue;
            }
            let dot = Vec2::new(x + bend(lean, y), y);
            if down == 44.0 {
                spark(canvas, dot, 2.0, LIGHT);
            } else {
                block(canvas, dot, [0.0, 0.0, 2.0, 2.0], LIGHT);
            }
        }
        let seed = Vec2::new(bend(lean, top + 28.0), top + 28.0);
        canvas.disk(seed, 13.0 + 5.0 * pulse, glow.alpha(0.24));
        if look.is_named {
            block(
                canvas,
                seed,
                [-1.0, -12.0, 2.0, 8.0],
                Rgba::opaque(0x69c798),
            );
            block(
                canvas,
                seed,
                [-6.0, -13.0, 5.0, 3.0],
                Rgba::opaque(0xa5f6b4),
            );
            block(canvas, seed, [1.0, -15.0, 6.0, 4.0], Rgba::opaque(0x69e4bd));
            block(canvas, seed, [4.0, -16.0, 4.0, 2.0], Rgba::opaque(0xd5ffd9));
        }
        let size = 0.78 + 0.09 * sin(time * 3.0) + 0.32 * pulse;
        star(canvas, seed, size);
        if is_shown && look.is_solo {
            let head = Vec2::new(40.0 + bend(lean, -44.0), -44.0);
            self.draw_singer(canvas, head, look.color, time, pulse);
        }
    }

    /// Певец над лапой или над клавишами. `pulse` — его слог звучит.
    pub fn draw_singer(&self, canvas: &mut Canvas, at: Vec2, color: u8, time: f64, pulse: f64) {
        let tint = tone(color);
        let at = at.offset(0.0, whole(2.0 * sin(time * 2.6) - 6.0 * pulse));
        let is_singing = pulse > 0.35;
        canvas.disk(at, 14.0 + pulse * 4.0, tint.alpha(0.19 + pulse * 0.26));
        canvas.picture(&self.head, at.offset(-10.0, -10.0), tint.lightened(0.28));
        for side in [-5.0, 5.0] {
            let eye = at.offset(side, 0.0);
            if is_singing || time % 3.7 < 0.12 {
                block(canvas, eye, [-2.0, 0.0, 5.0, 1.0], INK);
                block(canvas, eye, [-1.0, -1.0, 3.0, 1.0], INK);
            } else {
                block(canvas, eye, [-1.0, -2.0, 3.0, 4.0], INK);
                block(canvas, eye, [-1.0, -2.0, 1.0, 1.0], Rgba::WHITE);
            }
            block(canvas, eye, [-1.0, 2.0, 3.0, 1.0], PAD);
        }
        block(canvas, at, [-1.0, 1.0, 3.0, 1.0], INK);
        if is_singing {
            block(canvas, at, [-2.0, 2.0, 5.0, 4.0], INK);
            block(canvas, at, [-1.0, 4.0, 3.0, 2.0], PAD);
            spark(canvas, at.offset(14.0, -5.0), 3.0, LIGHT);
        } else {
            block(canvas, at, [0.0, 2.0, 1.0, 1.0], INK);
            block(canvas, at, [-2.0, 3.0, 2.0, 1.0], INK);
            block(canvas, at, [1.0, 3.0, 2.0, 1.0], INK);
        }
    }

    /// Песенка над пианино: `keys` нот из `count` уже сыграны. Даже без звука видно, что из звёзд над клавишами
    /// выглянул тот же певец.
    pub fn draw_keys(
        &self,
        canvas: &mut Canvas,
        (keys, count): (usize, usize),
        color: u8,
        (time, pulse): (f64, f64),
    ) {
        for i in 0..count {
            let dot = Vec2::new((i as f64 - (count as f64 - 1.0) * 0.5) * 12.0, -30.0);
            if i < keys {
                star(canvas, dot, 0.32);
            } else {
                spark(canvas, dot, 2.0, INK);
            }
        }
        if pulse > 0.0 {
            self.draw_singer(canvas, Vec2::new(0.0, -46.0), color, time, pulse);
        }
    }

    /// Гость в кресле: сколько секунд он здесь и насколько громко поёт. `color` — цвет рощи.
    pub fn draw_guest(&self, canvas: &mut Canvas, at: Vec2, (time, pulse): (f64, f64), color: u8) {
        self.guest.draw(canvas, at, time, pulse, tone(color));
    }

    pub fn draw_flowers(&self, canvas: &mut Canvas, at: Vec2, time: f64, has_rose: bool) {
        self.guest.draw_flowers(canvas, at, time, has_rose);
    }

    /// Зайчик на воде или на пальцах и круг от хлопка.
    pub fn draw_glint(&self, canvas: &mut Canvas, glint: &Glint, time: f64) {
        if glint.color == 0 {
            return;
        }
        let tint = tone(glint.color);
        let pale = tint.lightened(0.55);
        for i in 0..3 {
            let step = f64::from(i);
            let x = glint.spot.x() + whole(sin(time * 3.0 + step * 1.7));
            let at = Vec2::new(x - 6.0 + step * 2.0, 2.0 + step * 2.0);
            let long = 13.0 - 4.0 * i as f32;
            block(
                canvas,
                at,
                [0.0, 0.0, long, 1.0],
                pale.alpha(0.85 - 0.2 * step),
            );
        }
        if let Some(age) = glint.ripple() {
            canvas.aside(Vec2::new(glint.spot.x(), 0.0), |canvas| {
                ring(canvas, 8.0 + whole(34.0 * age), pale.alpha(1.0 - age / 0.6));
            });
        }
        canvas.disk(glint.at.offset(0.0, -7.0), 11.0, tint.alpha(0.28));
        canvas.picture(&self.hare, glint.at.offset(-6.0, -14.0).rounded(), pale);
    }
}

/// Отражение и круги на воде.
fn water(canvas: &mut Canvas, glow: Rgba, time: f64, pulse: f64) {
    // Короткие полоски отражения сдвигаются вместе с волной.
    for i in 0..6 {
        let step = f64::from(i);
        let x = whole(3.0 * sin(time * 3.0 + step * 1.7)) as f32;
        let y = 2.0 + 2.0 * step as f32;
        let share = 0.52 - step * 0.075;
        canvas.rect(Rect::new(x - 13.0, y, 26.0, 1.0), FUR.alpha(share));
        canvas.rect(
            Rect::new(x - 5.0, y, 10.0, 1.0),
            glow.alpha(share + 0.3 * pulse),
        );
    }
    let wide = 21.0 + whole(2.0 * sin(time * 2.0));
    ring(canvas, wide, Rgba::hex(0xbced_ffa6));
    if pulse > 0.0 {
        ring(
            canvas,
            23.0 + whole(24.0 * (1.0 - pulse)),
            glow.alpha(pulse),
        );
    }
}

/// Лежачее кольцо из отрезков в пиксель.
fn ring(canvas: &mut Canvas, radius: f64, color: Rgba) {
    let mut row = |x: f64, y: f64, w: f64, h: f32| {
        canvas.rect(Rect::new(x as f32, y as f32, w as f32, h), color);
    };
    let mut half = whole(radius * 0.6);
    let depth = whole(radius * 0.17);
    row(-half, depth, half * 2.0, 1.0);
    row(-half, -depth, half * 2.0, 1.0);
    for i in (1..depth as i32).rev() {
        let y = f64::from(i);
        let span = whole(radius * sqrt(1.0 - 0.64 * (y / depth) * (y / depth)));
        for y in [y, -y] {
            row(-span, y, span - half, 1.0);
            row(half, y, span - half, 1.0);
        }
        half = span;
    }
    row(-radius, -1.0, 2.0, 3.0);
    row(radius - 2.0, -1.0, 2.0, 3.0);
}

/// Крестик с лучами такой длины.
fn spark(canvas: &mut Canvas, at: Vec2, arm: f32, color: Rgba) {
    let long = arm * 2.0 + 1.0;
    block(canvas, at, [-arm, 0.0, long, 1.0], color);
    block(canvas, at, [0.0, -arm, 1.0, long], color);
}

/// Звёздочка. Размер единица — восемь пикселей от середины до края.
pub fn star(canvas: &mut Canvas, at: Vec2, size: f64) {
    if size <= 0.0 {
        return;
    }
    let at = at.rounded();
    let r = whole(8.0 * size).max(1.0);
    canvas.disk(at, r * 2.0, Rgba::hex(0xffdb_7024));
    canvas.disk(at, r * 1.2, Rgba::hex(0xffb4_4159));
    spark(canvas, at, r as f32 + 2.0, Rgba::opaque(0xffe083));
    let (thin, middle) = (whole(r * 0.2) as f32, whole(r * 0.52) as f32);
    let far = r as f32;
    let box_of = |x: f32, y: f32| [-x, -y, x * 2.0 + 1.0, y * 2.0 + 1.0];
    block(canvas, at, box_of(far, thin), LIGHT);
    block(canvas, at, box_of(middle, middle), LIGHT);
    block(canvas, at, box_of(thin, far), LIGHT);
    spark(canvas, at, whole(r * 0.68) as f32, Rgba::WHITE);
}

/// Падающая звёздочка и её след: сейчас она в точке `at`, а летит от `from`.
pub fn draw_fall(canvas: &mut Canvas, at: Vec2, from: Vec2) {
    let tail = at + from.normalized() * 58.0;
    canvas.stroke(at, tail, 2.0, Rgba::hex(0xfff3_a994));
    star(canvas, at, 1.2);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_wrist_stays_in_the_water_while_the_fingers_lean() {
        assert_eq!((bend(26.0, 0.0), bend(0.0, -66.0)), (0.0, 0.0));
        assert_eq!(bend(26.0, -66.0), 26.0);
        assert_eq!(bend(-26.0, -66.0), -26.0);
        let middle = bend(26.0, -33.0);
        assert!((6.0..=12.0).contains(&middle), "{middle}");
        assert_eq!(tips(0.0, 0.0, 0.0), -66.0);
        assert_eq!(tips(0.0, 1.0, 1.0), -46.0);
    }

    #[test]
    fn pictures_are_whole_and_symmetrical() {
        for (rows, is_odd) in [(&PAW[..], false), (&HEAD[..], true), (&HARE[..], true)] {
            assert!(rows.iter().all(|row| row.len() == rows[0].len()));
            let image = bake(rows, face, is_odd);
            for y in 0..image.height {
                for x in 0..image.width {
                    let pair = [x, image.width - 1 - x].map(|x| image.get(x, y).a > 0.0);
                    assert_eq!(pair[0], pair[1]);
                }
            }
        }
    }
}
