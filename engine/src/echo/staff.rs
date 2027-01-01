//! Нотный лист: песня, которую складывают имена, записана так, как её записал бы музыкант (docs/adr/0039-answer-me.md,
//! сорок первый проход). На имя — такт, на слог — нота. Чем выше голос, тем выше она стоит: «до» — на добавочной линейке, «си» —
//! на средней. Цвет у ноты — того лепестка, которым её поют. Слова под ноты подписывает экран. Тактов бывает больше, чем имён:
//! в пустом стоит пауза — место для следующего.

use super::tone;
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::song::SCALE,
    math::Vec2,
    sound::tune::Name,
};

/// Между линейками столько точек, а нижняя стоит на столько ниже верха ряда.
const GAP: f64 = 8.0;
const FOOT: f64 = 56.0;
/// Слева от первого такта ряда — ключ, а в первом ряду ещё и размер.
const CLEF: f64 = 30.0;
const METER: f64 = 16.0;
/// Головка ноты по строкам: сколько точек в каждой.
const HEAD: [i32; 7] = [5, 7, 9, 9, 9, 7, 5];
const STEM: f64 = 24.0;
/// Столько имён влезает в ряд: коротким песням просторнее.
const ROOMY: usize = 4;
const TIGHT: usize = 6;
const ROWS: usize = 3;
const INK: Rgba = Rgba::opaque(0x3a2a33);
const LINE: Rgba = Rgba::opaque(0xa08c78);
const PAPER: Rgba = Rgba::opaque(0xf6e9c8);
/// Скрипичный ключ одним росчерком, от завитка вокруг «соль» до точки внизу.
const SWIRL: [(f64, f64); 22] = [
    (2.0, 3.0),
    (-2.0, 4.0),
    (-5.0, 1.0),
    (-4.0, -4.0),
    (1.0, -6.0),
    (6.0, -3.0),
    (7.0, 3.0),
    (3.0, 8.0),
    (-4.0, 9.0),
    (-9.0, 5.0),
    (-10.0, -2.0),
    (-7.0, -9.0),
    (-1.0, -15.0),
    (3.0, -21.0),
    (3.0, -28.0),
    (0.0, -31.0),
    (-2.0, -27.0),
    (-2.0, -20.0),
    (0.0, -8.0),
    (3.0, 12.0),
    (1.0, 17.0),
    (-3.0, 17.0),
];

/// Стан под столько имён в окне такого размера.
#[derive(Clone, Copy, Debug)]
pub struct Staff {
    count: usize,
    columns: usize,
    bar: f64,
    row: f64,
}

/// Слог, который сейчас звучит: имя, который это слог и насколько громко, от единицы до нуля.
pub type Sung = (usize, usize, f64);

impl Staff {
    /// Столько имён помещается на листе.
    pub const MOST: usize = TIGHT * ROWS;

    pub fn new(count: usize, (wide, tall): (f64, f64)) -> Self {
        let count = count.min(Self::MOST);
        let columns = if count > ROOMY * ROWS { TIGHT } else { ROOMY };
        let rows = count.div_ceil(columns).max(1);
        Self {
            count,
            columns,
            bar: (wide - CLEF - METER) / columns as f64,
            row: (tall / rows as f64).min(FOOT + 40.0),
        }
    }

    pub fn rows(&self) -> usize {
        self.count.div_ceil(self.columns)
    }

    /// Сколько места занимают все ряды.
    pub fn tall(&self) -> f64 {
        self.row * self.rows() as f64
    }

    /// Такт этого имени вместе с подписями: над станом и под ним.
    pub fn bar(&self, i: usize) -> Rect {
        let (column, row) = (i % self.columns, i / self.columns);
        let x = CLEF + METER + self.bar * column as f64;
        let y = self.row * row as f64;
        Rect::new(x as f32, y as f32, self.bar as f32, self.row as f32)
    }

    /// Ниже стана и добавочной линейки — место для слогов.
    pub fn words(&self, i: usize) -> f64 {
        f64::from(self.bar(i).y) + FOOT + GAP + 7.0
    }

    /// Середина головки ноты. Сколько нота тянется, видно по ней самой, а стоят они поровну: слогам под ними не тесно.
    pub fn note(&self, i: usize, name: &Name, syllable: usize) -> Vec2 {
        let (bar, sung) = (self.bar(i), name.steps());
        let share = (syllable as f64 + 0.5) / sung.len() as f64;
        let x = f64::from(bar.x) + f64::from(bar.w) * share;
        let step = sung[syllable].0 as f64;
        let y = f64::from(bar.y) + FOOT + GAP - step * GAP / 2.0;
        Vec2::new(x, y).rounded()
    }

    /// Линейки, ключ, тактовые черты и ноты. Та, что звучит, светится и подпрыгивает.
    pub fn draw(&self, canvas: &mut Canvas, names: &[Name], sung: Option<Sung>, is_calm: bool) {
        for row in 0..self.rows() {
            let first = row * self.columns;
            let bars = self.columns.min(self.count - first);
            let foot = self.row * row as f64 + FOOT;
            let end = CLEF + METER + self.bar * bars as f64;
            for line in 0..5 {
                let y = (foot - GAP * f64::from(line)) as f32;
                canvas.rect(Rect::new(0.0, y, end as f32, 1.0), LINE);
            }
            clef(canvas, Vec2::new(13.0, foot - GAP));
            let mut post = |x: f64, wide: f32| {
                let top = (foot - 4.0 * GAP) as f32;
                canvas.rect(Rect::new(x as f32, top, wide, 4.0 * GAP as f32 + 1.0), LINE);
            };
            for bar in 1..=bars {
                post(CLEF + METER + self.bar * bar as f64 - 1.0, 1.0);
            }
            if first + bars == self.count {
                post(end - 5.0, 1.0);
                post(end - 2.0, 3.0);
            }
        }
        for (i, name) in names.iter().take(self.count).enumerate() {
            for (syllable, &(step, long)) in name.steps().iter().enumerate() {
                let loud = sung.filter(|&(bar, now, _)| (bar, now) == (i, syllable));
                let loud = loud.map_or(0.0, |(.., loud)| loud);
                let lift = if is_calm { 0.0 } else { 4.0 * loud };
                let at = self.note(i, name, syllable);
                let color = tone(SCALE[step]);
                if step == 0 {
                    let line = Rect::new(-8.0, 0.0, 17.0, 1.0);
                    canvas.rect(line.moved(at), LINE.darkened(0.2));
                }
                if loud > 0.0 {
                    canvas.disk(
                        at.offset(0.0, -lift),
                        9.0 + 5.0 * loud,
                        color.alpha(0.5 * loud),
                    );
                }
                note(canvas, at.offset(0.0, -lift).rounded(), long, color);
            }
        }
        for i in names.len()..self.count {
            let bar = self.bar(i);
            let middle = Vec2::new((bar.x + bar.w / 2.0).into(), bar.y.into()).rounded();
            let hangs = Rect::new(-6.0, (FOOT - 3.0 * GAP) as f32 + 1.0, 13.0, 4.0);
            canvas.rect(hangs.moved(middle), LINE);
        }
    }
}

fn clef(canvas: &mut Canvas, at: Vec2) {
    for pair in SWIRL.windows(2) {
        let point = |(x, y): (f64, f64)| at.offset(0.8 * x, y);
        canvas.stroke(point(pair[0]), point(pair[1]), 2.0, INK);
    }
    canvas.disk(at.offset(-3.0, 15.0), 2.5, INK);
}

/// Нота без палочки: ею подписывают, каким цветом какой слог.
pub fn head(canvas: &mut Canvas, at: Vec2, color: Rgba) {
    let mut row = |y: i32, wide: i32, ink: Rgba| {
        let half = (wide / 2) as f32;
        canvas.rect(Rect::new(-half, y as f32, wide as f32, 1.0).moved(at), ink);
    };
    for (y, wide) in (-3..).zip(HEAD) {
        row(y, wide + 2, INK);
    }
    row(-4, 5, INK);
    row(4, 5, INK);
    for (y, wide) in (-3..).zip(HEAD) {
        row(y, wide, color);
    }
    row(-2, 3, color.lightened(0.5));
}

/// Нота такой длины, в восьмых: половинка — с просветом, восьмушка — с хвостиком, с точкой — в полтора раза дольше.
fn note(canvas: &mut Canvas, at: Vec2, long: u8, color: Rgba) {
    let (is_open, has_tail, has_dot) = (long >= 4, long == 1, matches!(long, 3 | 6));
    let stem = Rect::new(3.0, -(STEM as f32), 2.0, STEM as f32);
    canvas.rect(stem.moved(at), INK);
    if has_tail {
        // Хвостик восьмушки загибается, как кошачий.
        for (x, y, tall) in [
            (5.0, -24.0, 4.0),
            (6.0, -22.0, 4.0),
            (7.0, -20.0, 5.0),
            (8.0, -17.0, 5.0),
        ] {
            canvas.rect(Rect::new(x, y, 1.0, tall).moved(at), INK);
        }
        canvas.rect(Rect::new(7.0, -13.0, 1.0, 2.0).moved(at), INK);
    }
    head(canvas, at, color);
    if is_open {
        canvas.rect(Rect::new(-2.0, -1.0, 5.0, 3.0).moved(at), PAPER);
    }
    if has_dot {
        canvas.rect(Rect::new(8.0, -1.0, 3.0, 3.0).moved(at), INK);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::canvas::Draw;
    use alloc::vec::Vec;

    fn names(count: usize) -> Vec<Name> {
        let notes = |i: usize| [SCALE[i % 7], SCALE[(i * 3 + 1) % 7], SCALE[i % 7]];
        let name = |i: usize| Name::sung(&notes(i)[..2 + i % 2]).unwrap();
        (0..count).map(name).collect()
    }

    /// Каждая нота — в своём такте, выше та, что звенит выше, и слоги идут слева направо.
    #[test]
    fn every_note_stands_in_its_bar_and_the_higher_voice_stands_higher() {
        for (count, room) in [
            (1, (608.0, 250.0)),
            (7, (608.0, 250.0)),
            (16, (608.0, 250.0)),
            (9, (500.0, 250.0)),
        ] {
            let (staff, names) = (Staff::new(count, room), names(count));
            for (i, name) in names.iter().enumerate() {
                let bar = staff.bar(i);
                assert!(
                    f64::from(bar.right()) <= room.0 && f64::from(bar.bottom()) <= room.1 + 0.1,
                    "{count}: {bar:?}"
                );
                let notes: Vec<Vec2> = (0..name.steps().len())
                    .map(|n| staff.note(i, name, n))
                    .collect();
                assert!(
                    notes.iter().all(|at| bar.grow(-8.0).contains(at.x, at.y)),
                    "{count}: {notes:?}"
                );
                assert!(
                    notes.windows(2).all(|pair| pair[1].x - pair[0].x >= 12.0),
                    "{count}: {notes:?}"
                );
                for (pair, steps) in notes.windows(2).zip(name.steps().windows(2)) {
                    assert_eq!(pair[0].y > pair[1].y, steps[0].0 < steps[1].0);
                }
                assert!(
                    staff.words(i) + 7.0 <= f64::from(bar.bottom()),
                    "слогам хватает места"
                );
            }
        }
        assert_eq!(Staff::new(40, (600.0, 240.0)).count, Staff::MOST);
    }

    /// Светится только та нота, что звучит.
    #[test]
    fn only_the_sung_note_shines() {
        let (staff, names) = (Staff::new(3, (608.0, 250.0)), names(3));
        let drawn = |sung| {
            let mut canvas = Canvas::default();
            staff.draw(&mut canvas, &names, sung, true);
            canvas.list.len()
        };
        assert_eq!(drawn(Some((1, 0, 0.6))), drawn(None) + 1);
        assert_eq!(drawn(Some((7, 0, 0.6))), drawn(None));
    }

    /// Имён пока три, а тактов семь: в пустых висят паузы, и видно, сколько ещё тут места.
    #[test]
    fn an_empty_bar_keeps_a_place_for_a_name() {
        let staff = Staff::new(7, (608.0, 250.0));
        let mut canvas = Canvas::default();
        staff.draw(&mut canvas, &names(3), None, false);
        let rests = canvas.list.iter().filter_map(|shape| match shape {
            Draw::Rect(rect, color) if (rect.w, rect.h) == (13.0, 4.0) && *color == LINE => {
                Some(*rect)
            }
            _ => None,
        });
        let rests: Vec<Rect> = rests.collect();
        assert_eq!(rests.len(), 4);
        for (i, rest) in (3..).zip(rests) {
            assert!(staff.bar(i).encloses(rest), "{i}: {rest:?}");
        }
    }
}
