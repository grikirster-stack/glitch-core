//! Роща за озером и островки вокруг неё (scripts/ui/echo_horizon.gd и `SkyBackdrop._bake_grove`). Островки
//! занимают места по очереди, поэтому знакомые крыши не переезжают, когда появляется новое имя. Как всё это
//! встаёт на небо, решает [`crate::sky`]. Двум последним местам имена дают уже в новом мире: до них далеко, и стоят они по
//! краям гряды, вдвое меньше остальных. В Godot их нет.

use super::{
    song::{Shape, Song, Word},
    tone,
};
use crate::{catalog::Rgba, math::sqrt, pixels::Image};
use alloc::{vec, vec::Vec};

/// Размер рощи и всей гряды.
const GROVE: (i32, i32) = (73, 51);
const WHOLE: (i32, i32) = (193, 91);
/// Куда в гряде встаёт роща и островки: середина нижнего ряда рисунка.
const CENTER: (i32, i32) = (60, 37);
const PLACES: [(i32, i32); 6] = [
    (41, 71),
    (151, 77),
    (71, 30),
    (121, 33),
    (18, 34),
    (174, 37),
];
/// А эти — два дальних. Рисунок одного в полный размер и точка в нём, которая встаёт на своё место в гряде.
const FAR: [(i32, i32); 2] = [(11, 66), (182, 68)];
const LATE: (i32, i32) = (38, 42);
const FOOT: (i32, i32) = (18, 28);
/// Размер места без земли под ним.
const ICON: (i32, i32) = (33, 29);
const GLINT: Rgba = Rgba::opaque(0xfff7d6);
const GOLD: Rgba = Rgba::opaque(0xffca72);
const INK: Rgba = Rgba::opaque(0x3e3157);

/// Слог имени, который только что спела музыка: чьё оно, который это слог и насколько он ещё звучит, от единицы до нуля.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Lit {
    pub shape: Shape,
    pub syllable: usize,
    pub left: f64,
}

/// Рисунок гряды. У каждой точки есть хозяин: поёт он — светится она.
#[derive(Clone, Debug, PartialEq)]
pub struct Panorama {
    pub image: Image,
    /// Номер [`Shape`] и признак глазка по точкам.
    owners: Vec<(u8, bool)>,
}

impl Panorama {
    fn new((width, height): (i32, i32)) -> Self {
        Self {
            image: Image::new(width, height),
            owners: vec![(0, false); (width * height) as usize],
        }
    }

    /// Роща и всё, что выросло вокруг неё. `None` — у неё ещё нет имени.
    pub fn of(song: &Song) -> Option<Self> {
        if song.color == 0 {
            return None;
        }
        let grove = grove(tone(song.color));
        if song.words.is_empty() {
            return Some(grove);
        }
        let mut whole = Self::new(WHOLE);
        for y in 0..GROVE.1 {
            for x in 0..GROVE.0 {
                let color = grove.image.get(x, y);
                whole.image.set(CENTER.0 + x, CENTER.1 + y, color);
            }
        }
        for (word, at) in song.words.iter().zip(PLACES) {
            let mut brush = Brush::new(&mut whole, at, tone(word.color));
            brush.owner = word.shape;
            brush.island();
            brush.paint(word.shape);
        }
        for (word, at) in song.late.iter().zip(FAR) {
            whole.add_far(word, at);
        }
        Some(whole)
    }

    /// Дальний островок: каждая его точка — четыре точки обычного. Глазок среди них важнее остальных.
    fn add_far(&mut self, word: &Word, at: (i32, i32)) {
        let mut near = Self::new(LATE);
        let mut brush = Brush::new(&mut near, FOOT, tone(word.color));
        brush.owner = word.shape;
        brush.island();
        brush.paint(word.shape);
        for (down, right) in (0..LATE.1 / 2).flat_map(|y| (0..LATE.0 / 2).map(move |x| (y, x))) {
            let four = [(0, 0), (1, 0), (0, 1), (1, 1)];
            let dots = four.map(|(x, y)| near.dot(2 * right + x, 2 * down + y));
            let Some((color, owner, is_eye)) = dots.into_iter().flatten().max_by_key(|dot| dot.2)
            else {
                continue;
            };
            let place = (at.0 + right - FOOT.0 / 2, at.1 + down - FOOT.1 / 2);
            self.fill(place, (1, 1), color, (owner, is_eye));
        }
    }

    /// Место за озером без земли под ним: таким его видно над лапой.
    pub fn icon(shape: Shape, color: u8) -> Self {
        let mut picture = Self::new(ICON);
        Brush::new(&mut picture, (16, 28), tone(color)).paint(shape);
        picture
    }

    /// Есть ли вокруг рощи островки.
    pub fn is_wide(&self) -> bool {
        self.image.width > GROVE.0
    }

    /// Точка рисунка: цвет, чья она и глазок ли это. `None` — за краем или пусто.
    pub fn dot(&self, x: i32, y: i32) -> Option<(Rgba, u8, bool)> {
        let Image { width, height, .. } = self.image;
        if !(0..width).contains(&x) || !(0..height).contains(&y) {
            return None;
        }
        let color = self.image.get(x, y);
        let (owner, is_eye) = self.owners[(y * width + x) as usize];
        (color.a > 0.0).then_some((color, owner, is_eye))
    }

    /// Макушка места: откуда взлетает нотка, когда поют его имя.
    pub fn top_of(&self, shape: Shape) -> Option<(i32, i32)> {
        let Image { width, height, .. } = self.image;
        let own = |x: &i32, y: i32| matches!(self.dot(*x, y), Some((_, owner, _)) if owner == shape as u8);
        let top = (0..height).find(|&y| (0..width).any(|x| own(&x, y)))?;
        let left = (0..width).find(|x| own(x, top))?;
        let right = (0..width).rev().find(|x| own(x, top))?;
        Some(((left + right) / 2, top))
    }

    fn fill(&mut self, (x, y): (i32, i32), (w, h): (i32, i32), color: Rgba, owner: (u8, bool)) {
        let Image { width, height, .. } = self.image;
        for y in y.max(0)..(y + h).min(height) {
            for x in x.max(0)..(x + w).min(width) {
                self.image.set(x, y, color);
                self.owners[(y * width + x) as usize] = owner;
            }
        }
    }
}

/// Парящий кусочек земли, три дерева цвета лепестка и та самая звезда над макушкой.
fn grove(tint: Rgba) -> Panorama {
    let mut picture = Panorama::new(GROVE);
    let bark = Rgba::opaque(0x544063).lerp(tint, 0.18);
    let shade = bark.lerp(tint, 0.48);
    let light = tint.lerp(Rgba::opaque(0xfff3ca), 0.60);
    let star = Rgba::opaque(0xfff9da);
    let mut fill = |x, y, w, h, color| picture.fill((x, y), (w, h), color, (0, false));
    // Низ островка обломан ступеньками, по краям висят корешки.
    for (x, y, w, h) in [
        (7, 35, 59, 3),
        (12, 38, 48, 3),
        (22, 41, 32, 3),
        (31, 44, 13, 3),
        (33, 47, 6, 2),
    ] {
        fill(x, y, w, h, bark);
    }
    for (x, y, w, h) in [
        (16, 40, 2, 5),
        (56, 40, 1, 3),
        (20, 38, 19, 3),
        (28, 41, 7, 3),
    ] {
        fill(x, y, w, h, shade);
    }
    for row in 0..4 {
        let share = f64::from(row) / 4.0;
        let half = (31.0 * sqrt(1.0 - share * share)) as i32;
        fill(36 - half, 35 - row, half * 2, 1, shade);
    }
    fill(5, 35, 62, 1, light);
    let disc = |fill: &mut dyn FnMut(i32, i32, i32, i32, Rgba), x: i32, y: i32, r: i32, color| {
        for dy in -r..=r {
            let half = sqrt((r * r - dy * dy).into()) as i32;
            fill(x - half, y + dy, half * 2 + 1, 1, color);
        }
    };
    for (x, y, r) in [(16, 25, 6), (56, 23, 7), (36, 19, 10)] {
        fill(x - 1, y, 3, 35 - y, bark);
        fill(x - 1, y, 1, 34 - y, light);
        disc(&mut fill, x, y, r, shade);
        disc(&mut fill, x - r * 3 / 4, y + 2, r * 2 / 3, tint);
        disc(&mut fill, x + r * 3 / 4, y + 1, r * 2 / 3, shade);
        disc(&mut fill, x, y - 2, r - 2, tint);
        disc(&mut fill, x - r / 3, y - r / 2, r / 3, light);
        fill(x + 2, y + 1, 2, 2, star);
        fill(x - r, y + 2, 1, 1, star);
    }
    disc(&mut fill, 36, 5, 5, tint.alpha(0.25));
    disc(&mut fill, 36, 5, 2, light);
    for (x, y, arm) in [(36, 5, 4), (11, 14, 1), (63, 11, 1), (49, 47, 1)] {
        fill(x - arm, y, 2 * arm + 1, 1, star);
        fill(x, y - arm, 1, 2 * arm + 1, star);
    }
    picture
}

/// Кисть у одного места: высота считается от земли, а точка отсчёта — середина нижнего ряда.
struct Brush<'a> {
    picture: &'a mut Panorama,
    at: (i32, i32),
    owner: Shape,
    is_eye: bool,
    tint: Rgba,
    shade: Rgba,
    light: Rgba,
    dark: Rgba,
}

impl<'a> Brush<'a> {
    fn new(picture: &'a mut Panorama, at: (i32, i32), tint: Rgba) -> Self {
        let dark = INK.lerp(tint, 0.16);
        Self {
            picture,
            at,
            owner: Shape::Grove,
            is_eye: false,
            tint,
            shade: dark.lerp(tint, 0.53),
            light: tint.lerp(GLINT, 0.62),
            dark,
        }
    }

    /// Прямоугольник: от середины вправо, от земли вверх, ширина и высота.
    fn r(&mut self, x: i32, up: i32, w: i32, h: i32, color: Rgba) {
        let corner = (self.at.0 + x, self.at.1 - up - h + 1);
        let owner = (self.owner as u8, self.is_eye);
        self.picture.fill(corner, (w, h), color, owner);
    }

    fn star(&mut self, x: i32, up: i32) {
        self.r(x - 1, up, 3, 1, GLINT);
        self.r(x, up - 2, 1, 5, GLINT);
    }

    /// Обломанный уступ, две жилки цвета лепестка и свисающие корешки.
    fn island(&mut self) {
        let Self {
            tint,
            shade,
            light,
            dark,
            ..
        } = *self;
        for i in 0..5 {
            let half = [17, 14, 10, 6, 2][i as usize];
            self.r(-half, -2 - 2 * i, half * 2 + 1, 2, dark);
        }
        self.r(-15, -3, 7, 2, shade);
        self.r(-11, -5, 4, 2, shade);
        self.r(9, -8, 2, 5, shade);
        self.r(12, -6, 1, 3, shade);
        self.r(-3, -9, 3, 2, shade);
        self.r(-18, -1, 37, 1, light);
        self.r(-14, 0, 29, 1, tint);
        self.is_eye = true;
        self.r(-5, -5, 2, 3, INK);
        self.r(4, -5, 2, 3, INK);
        self.is_eye = false;
        self.r(-1, -6, 3, 1, light);
        self.r(-12, -8, 1, 2, light);
        self.r(10, -11, 1, 1, GLINT);
    }

    fn paint(&mut self, shape: Shape) {
        match shape {
            Shape::Grove => (),
            Shape::Lake => self.lake(),
            Shape::Cottage => self.cottage(),
            Shape::Market => self.market(),
            Shape::Mountain => self.mountain(),
            Shape::Bridge => self.bridge(),
            Shape::Gate => self.gate(),
            Shape::Beacon => self.beacon(),
            Shape::Mill => self.mill(),
        }
    }

    /// Камыши и маленький парус на зеркальной воде.
    fn lake(&mut self) {
        let (tint, shade, light, dark) = (self.tint, self.shade, self.light, self.dark);
        for (x, up) in [(-13, 10), (-10, 14), (12, 12)] {
            self.r(x, 3, 1, up - 3, dark);
            self.r(x - 1, up, 3, 4, shade);
            self.r(x - 1, up + 2, 1, 2, light);
        }
        self.r(-14, 1, 29, 7, dark);
        self.r(-16, 3, 33, 3, shade);
        self.r(-13, 2, 27, 5, tint);
        self.r(-9, 6, 19, 2, light);
        self.r(-11, 4, 8, 1, GLINT);
        self.r(1, 3, 7, 1, light);
        self.r(-3, 6, 10, 2, dark);
        self.r(-5, 8, 14, 1, INK);
        self.r(1, 9, 1, 15, dark);
        self.r(2, 22, 5, 2, GOLD);
        for i in 0..6 {
            self.r(-1 - i, 9 + (5 - i) * 2, i + 2, 2, GLINT);
            self.r(2, 9 + (5 - i) * 2, i + 1, 2, shade);
        }
        self.star(11, 21);
    }

    /// Резные края кровли, круглое окошко и три клубка дыма из трубы.
    fn cottage(&mut self) {
        let (tint, shade, light, dark) = (self.tint, self.shade, self.light, self.dark);
        self.r(-11, 0, 23, 12, dark);
        self.r(-10, 0, 16, 10, light);
        self.r(6, 0, 5, 10, shade);
        self.r(-2, 0, 5, 7, dark);
        self.r(-1, 7, 3, 1, dark);
        self.r(1, 3, 1, 1, GOLD);
        for x in [-9, 4] {
            self.r(x, 3, 5, 5, dark);
            self.r(x + 1, 4, 3, 3, GOLD);
            self.r(x + 1, 5, 1, 2, GLINT);
        }
        self.r(6, 13, 4, 8, dark);
        self.r(5, 20, 6, 2, shade);
        self.r(7, 23, 3, 2, light);
        self.r(10, 25, 4, 2, GLINT);
        self.r(14, 28, 2, 1, light);
        for i in 0..7 {
            let half = 14 - 2 * i;
            self.r(-half, 10 + 2 * i, 2 * half + 1, 2, dark);
            self.r(-half + 1, 11 + 2 * i, half, 2, tint);
            self.r(1, 11 + 2 * i, half, 2, shade);
            self.r(-half + 1, 12 + 2 * i, 2, 1, light);
        }
        self.r(-1, 14, 3, 4, GLINT);
        self.r(-2, 15, 5, 2, GOLD);
        self.star(-10, 21);
    }

    /// Полосатый шатёр, гирлянда фонариков и горки фруктов на прилавке.
    fn market(&mut self) {
        let (tint, shade, light, dark) = (self.tint, self.shade, self.light, self.dark);
        for side in [-1, 1] {
            self.r(11 * side - 1, 0, 2, 15, dark);
            self.r(14 * side, 9, 1, 5, dark);
            self.r(14 * side - 1, 6, 3, 4, GOLD);
            self.r(14 * side, 7, 1, 2, GLINT);
        }
        self.r(-10, 0, 21, 5, shade);
        self.r(-12, 4, 25, 2, dark);
        for i in 0..5 {
            let is_even = i % 2 == 0;
            self.r(-9 + i * 4, 6, 3, 2, if is_even { GOLD } else { tint });
            self.r(-8 + i * 4, 8, 1, 1, light);
            self.r(-12 + i * 5, 11, 5, 4, if is_even { tint } else { light });
            self.r(-11 + i * 5, 10, 3, 1, shade);
        }
        for i in 0..5 {
            let w = 13 - i * 2;
            self.r(-w, 15 + i, 2 * w + 1, 1, shade);
            self.r(-w / 2, 15 + i, w, 1, light);
            self.r(-w / 4, 15 + i, w / 2 + 1, 1, tint);
        }
        self.r(0, 20, 1, 7, dark);
        self.r(1, 23, 5, 4, tint);
        self.r(6, 24, 2, 2, shade);
        self.star(-10, 23);
    }

    /// Два разных по высоте перевала с ломаной снеговой линией.
    fn mountain(&mut self) {
        let (tint, shade, light, dark) = (self.tint, self.shade, self.light, self.dark);
        for (x, tall) in [(7, 8), (-4, 12)] {
            for i in 0..tall {
                let up = (tall - i - 1) * 2;
                let is_snow = i < 4;
                self.r(x - i, up, i + 1, 2, if is_snow { GLINT } else { tint });
                self.r(x + 1, up, i + 1, 2, if is_snow { light } else { shade });
                self.r(x + i + 1, up, 1, 2, dark);
            }
            self.r(x - 2, tall * 2 - 11, 2, 3, GLINT);
            self.r(x + 2, tall * 2 - 10, 2, 2, light);
        }
        self.r(-13, 2, 7, 2, light);
        self.r(-15, 1, 5, 2, shade);
        self.star(4, 24);
    }

    /// Два пилона и провисающие канаты с вертикальными подвесами.
    fn bridge(&mut self) {
        let (tint, shade, light, dark) = (self.tint, self.shade, self.light, self.dark);
        self.r(-15, 0, 31, 2, shade);
        self.r(-8, 1, 7, 1, light);
        self.r(3, 0, 6, 1, tint);
        for side in [-1, 1] {
            self.r(side * 10 - 2, 1, 5, 20, dark);
            self.r(side * 10 - 1, 1, 2, 20, tint);
            self.r(side * 10 - 2, 20, 5, 2, light);
            self.r(side * 10 - 1, 22, 3, 2, GOLD);
            for i in 0..6 {
                let up = 13 + i * i / 4;
                self.r(side * i * 2 - 1, up, 3, 1, dark);
                self.r(side * i * 2, 9, 1, up - 9, shade);
                self.r(side * (10 + i), 18 - 2 * i, 1, 2, dark);
            }
        }
        self.r(-16, 6, 33, 3, dark);
        self.r(-16, 8, 33, 1, light);
        self.r(-14, 7, 29, 1, tint);
        self.star(0, 21);
    }

    /// В проёме на фоне неба висит четырёхлучевая звезда.
    fn gate(&mut self) {
        let (tint, shade, light, dark) = (self.tint, self.shade, self.light, self.dark);
        for side in [-1, 1] {
            self.r(10 * side - 3, 0, 7, 19, dark);
            self.r(10 * side - 2, 2, 4, 17, shade);
            self.r(10 * side - 2, 3, 1, 15, light);
            self.r(10 * side - 4, 0, 9, 3, tint);
            self.r(10 * side - 4, 16, 9, 3, tint);
            self.r(10 * side - 1, 19, 3, 5, GOLD);
            self.r(10 * side, 23, 1, 3, GLINT);
        }
        self.r(-9, 16, 19, 5, dark);
        self.r(-7, 19, 15, 4, shade);
        self.r(-4, 22, 9, 3, tint);
        self.r(-1, 20, 3, 6, light);
        self.r(-5, 8, 11, 1, tint);
        self.r(0, 2, 1, 13, tint);
        self.r(-1, 7, 3, 3, GOLD);
        self.star(0, 8);
    }

    /// Свет из фонарной комнаты ложится двумя ступенчатыми полосками.
    fn beacon(&mut self) {
        let (tint, shade, light, dark) = (self.tint, self.shade, self.light, self.dark);
        for i in 0..5 {
            let w = 7 - i;
            self.r(-w, 3 * i, 2 * w + 1, 3, dark);
            self.r(
                1 - w,
                3 * i,
                w + 1,
                3,
                if i % 2 == 1 { light } else { tint },
            );
            self.r(2, 3 * i, w - 2, 3, shade);
        }
        self.r(-6, 15, 13, 2, dark);
        self.r(-4, 17, 9, 6, dark);
        self.r(-3, 17, 7, 5, GOLD);
        self.r(-1, 18, 3, 4, GLINT);
        self.r(-6, 23, 13, 2, shade);
        self.r(-3, 25, 7, 2, tint);
        self.r(-1, 27, 3, 2, light);
        for side in [-1, 1] {
            for i in 0..3 {
                self.r((7 + 4 * i) * side - 1, 19 - i, 3, 1 + 2 * i, light);
            }
        }
        self.star(-11, 9);
    }

    /// Четыре лопасти, загнутые в одну сторону.
    fn mill(&mut self) {
        let (tint, shade, light, dark) = (self.tint, self.shade, self.light, self.dark);
        self.r(-8, 0, 17, 11, dark);
        self.r(-7, 1, 11, 9, light);
        self.r(4, 1, 3, 9, shade);
        self.r(-2, 0, 5, 6, dark);
        self.r(-1, 1, 2, 3, GOLD);
        for i in 0..5 {
            self.r(-8 + i, 11 + i, 17 - i * 2, 1, shade);
        }
        for side in [-1, 1] {
            for i in 1..12 {
                let x = side * i;
                self.r(x - 1, 15 + x, 3, 2, dark);
                self.r(x - 1, 15 - x, 3, 2, dark);
                if i >= 5 {
                    self.r(x + side - 1, 15 + x, 4, 2, tint);
                    self.r(x + side, 15 + x, 2, 1, light);
                    self.r(x - side - 2, 15 - x, 4, 2, tint);
                    self.r(x - side, 15 - x, 2, 1, light);
                }
            }
        }
        self.r(-3, 13, 7, 5, dark);
        self.r(-2, 14, 5, 3, GOLD);
        self.r(-1, 15, 2, 2, GLINT);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::echo::song::SCALE;

    #[test]
    fn a_new_name_grows_beside_the_grove_and_moves_nothing() {
        let mut song = Song::default();
        assert!(Panorama::of(&song).is_none());
        (song.color, song.beats) = (1, 2);
        let alone = Panorama::of(&song).unwrap();
        assert!(!alone.is_wide());
        for shape in Shape::ALL {
            song.remember(shape);
        }
        assert!(song.learn(Shape::Lake, 2, &[2, 1]));
        let first = Panorama::of(&song).unwrap();
        assert!(first.is_wide());
        assert!(song.learn(Shape::Mill, 4, &[4, 1]));
        let second = Panorama::of(&song).unwrap();
        // Озеро осталось на месте, а мельница встала справа.
        let owners = |picture: &Panorama, shape: Shape| {
            let dots = picture.owners.iter().enumerate();
            let own = dots.filter(|(_, (owner, _))| *owner == shape as u8);
            own.map(|(i, _)| i).collect::<Vec<_>>()
        };
        assert_eq!(owners(&first, Shape::Lake), owners(&second, Shape::Lake));
        assert!(owners(&first, Shape::Mill).is_empty());
        assert!(owners(&second, Shape::Mill).len() > 300);
        assert_eq!(
            second.owners.iter().filter(|(_, is_eye)| *is_eye).count(),
            24
        );
    }

    /// Имена, данные уже в новом мире, видно и дома: вдали, по краям, и соседей они не теснят.
    #[test]
    fn the_last_two_names_stand_far_away_and_hide_nobody() {
        let mut song = Song::default();
        (song.color, song.beats) = (1, 2);
        for shape in Shape::ALL {
            song.remember(shape);
        }
        for (shape, color) in Shape::ALL
            .into_iter()
            .skip(1)
            .zip(SCALE.into_iter().skip(1))
        {
            assert!(song.learn(shape, color, &[color, 1]));
        }
        let before = Panorama::of(&song).unwrap();
        assert!(song.plant(SCALE[2]));
        assert!(song.finish(Shape::Beacon, &[1, 3]) && song.finish(Shape::Mill, &[2, 3]));
        let after = Panorama::of(&song).unwrap();
        for (old, new) in before.owners.iter().zip(&after.owners) {
            assert!(old == new || old.0 == 0, "{old:?} → {new:?}");
        }
        for shape in [Shape::Beacon, Shape::Mill] {
            let count = |is_eye: bool| {
                let own = after.owners.iter();
                own.filter(|&&dot| dot == (shape as u8, is_eye)).count()
            };
            let (eyes, rest) = (count(true), count(false));
            assert!(eyes >= 2 && rest > 80, "{shape:?}: {eyes} {rest}");
            let (x, y) = after.top_of(shape).unwrap();
            assert!(
                !(25..168).contains(&x) && (48..70).contains(&y),
                "{shape:?}: {x} {y}"
            );
        }
    }

    #[test]
    fn every_place_fits_its_picture() {
        for shape in &Shape::ALL[1..] {
            let picture = Panorama::icon(*shape, 3);
            let drawn = picture.image.pixels.iter().filter(|dot| dot[3] > 0).count();
            assert!(drawn > 200, "{shape:?}: {drawn}");
        }
    }
}
