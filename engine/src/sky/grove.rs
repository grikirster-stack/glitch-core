//! Роща за озером на небе: стоит между деревьями и спорами, на той половине, где берег, чтобы сама лапа её не
//! закрывала. Рисунок меняется только с именами, а отзывается один островок — тот, чьё имя поют. Поёт музыка — над ним ещё и
//! взлетают нотки.

use super::paint::over;
use crate::{
    catalog::Rgba,
    echo::{
        horizon::{Lit, Panorama},
        note,
        song::{Shape, Song, Word},
    },
    math::{floor, smooth},
    world::GameWorld,
};
use alloc::vec::Vec;

/// Середина левой половины неба, доля его ширины. Справа — то же в зеркале.
const LEFT: f32 = 0.28;
/// Своя роща видна и в гостях, но оттуда до неё далеко: она вот во сколько раз меньше и стоит у самого края, чтобы над чужим
/// миром хватило места его созвездиям.
const FAR: f32 = 0.62;
const EDGE: f32 = 0.115;
/// Свет, который заливает поющий островок, и огонёк в его глазках.
const SHINE: Rgba = Rgba::rgb(1., 0.97, 0.83);
const SPARK: Rgba = Rgba::rgb(1., 0.96, 0.65);
/// На сколько точек взлетает нотка и насколько каждая вторая — в стороне.
const RISE: f32 = 16.;
const ASIDE: i32 = 6;

/// Где на небе роща: [картинки слов](super::word) встают туда, где её нет.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Stand {
    pub is_right: bool,
    /// Это своя роща гостя: она стоит у самого края.
    pub is_far: bool,
}

pub struct Grove {
    /// Имена, с которыми она нарисована.
    color: u8,
    words: Vec<Word>,
    picture: Panorama,
    pub(super) stand: Stand,
    /// Чей островок отзывается и насколько громко.
    echo: (Shape, f32),
    /// Макушки мест и их голоса: оттуда взлетают нотки.
    tops: Vec<(Shape, (i32, i32), u8)>,
    /// Нотки над теми, кого поёт музыка.
    notes: Vec<Lit>,
}

impl Grove {
    /// Роща этого мира, а если её нет — своя роща гостя. Прежний рисунок годится, пока имена те же. Кто в неё прилетел,
    /// тому на небе она ни к чему.
    pub(super) fn of(
        world: &GameWorld,
        own: Option<&Song>,
        sung: &[Lit],
        old: Option<Self>,
    ) -> Option<Self> {
        let here = world.far_grove();
        let is_far = here.is_none();
        let song = here.or(own.filter(|own| own.color != 0));
        let song = song.filter(|_| !world.is_cradle())?;
        // Живой голос у озера громче музыки.
        let live = world.singer.echo();
        let sings = sung.last().map(|lit| (lit.shape, lit.left));
        let (voice, pulse) = sings.filter(|sung| sung.1 > live.1).unwrap_or(live);
        let is_right = world.echo.shore.is_some_and(|shore| shore.is_right());
        let names = || song.words.iter().chain(&song.late);
        let old = old.filter(|old| old.color == song.color && old.words.iter().eq(names()));
        let mut grove = old.or_else(|| Self::paint(song))?;
        grove.stand = Stand { is_right, is_far };
        grove.echo = (voice, pulse as f32);
        grove.notes.clear();
        grove.notes.extend(sung);
        Some(grove)
    }

    fn paint(song: &Song) -> Option<Self> {
        let picture = Panorama::of(song)?;
        let names = song.words.iter().chain(&song.late);
        let words = names.clone().map(|word| (word.shape, word.color));
        let places = [(Shape::Grove, song.color)].into_iter().chain(words);
        let top = |(shape, color)| Some((shape, picture.top_of(shape)?, color));
        Some(Self {
            color: song.color,
            words: names.cloned().collect(),
            tops: places.filter_map(top).collect(),
            picture,
            stand: Stand {
                is_right: false,
                is_far: false,
            },
            echo: (Shape::Grove, 0.),
            notes: Vec::new(),
        })
    }

    /// Во сколько раз рисунок крупнее обычного и где его середина. `horizon` — ряд кадра, где кончается небо.
    fn place(&self, (width, height): (i32, i32), horizon: i32) -> (f32, [i32; 2]) {
        let (wide, tall) = (self.picture.image.width, self.picture.image.height);
        let (view, anchor) = (width as f32, height as f32 * 0.5);
        // При крупном зуме остаётся место между карточкой «Сейчас» и котиком.
        let middle = horizon as f32 - (anchor * 0.36).min(110.);
        let middle = middle.clamp(anchor * 0.60, anchor * 0.74);
        // Роща в гряде на семнадцать точек ниже середины. Узкий кадр — вся гряда помещается на своей половине.
        let (scale, lift) = if self.picture.is_wide() {
            let scale = (view * 0.45 / wide as f32).min(anchor * 0.65 / tall as f32);
            (scale.clamp(0.01, 1.), 17.)
        } else {
            (1., 0.)
        };
        let Stand { is_right, is_far } = self.stand;
        let scale = if is_far { scale * FAR } else { scale };
        let left = if is_far { EDGE } else { LEFT };
        let half = if is_right { 1. - left } else { left };
        let center = [view * half, middle - lift * scale].map(|at| floor(at.into()));
        (scale, center)
    }

    /// Рисует рощу в верхних `rows` рядах кадра такого размера. `horizon` — его ряд, где кончается небо.
    pub(super) fn draw(
        &self,
        pixels: &mut [u32],
        rows: i32,
        (width, height): (i32, i32),
        horizon: i32,
    ) {
        let (wide, tall) = (self.picture.image.width, self.picture.image.height);
        let (scale, center) = self.place((width, height), horizon);
        let reach = |size: i32| (size as f32 * 0.5 * scale) as i32 + 1;
        let span = |at: i32, size: i32, end: i32| {
            (at - reach(size)).max(0)..(at + reach(size) + 1).min(end)
        };
        let place = |at: i32, center: i32, size: i32| {
            let away = (at - center) as f32 + 0.5;
            floor((away / scale).into()) + size / 2
        };
        for y in span(center[1], tall, rows) {
            for x in span(center[0], wide, width) {
                let spot = (place(x, center[0], wide), place(y, center[1], tall));
                if let Some((ink, share)) = self.ink(spot) {
                    over(&mut pixels[(y * width + x) as usize], ink, share);
                }
            }
        }
        let on_screen = |(x, y): (i32, i32)| {
            let away = |at: i32, size: i32| floor(((at - size / 2) as f32 * scale).into());
            [center[0] + away(x, wide), center[1] + away(y, tall)]
        };
        for lit in &self.notes {
            let Some(&(_, top, voice)) = self.tops.iter().find(|top| top.0 == lit.shape) else {
                continue;
            };
            let [x, y] = on_screen(top);
            let left = lit.left as f32;
            let x = x + [-ASIDE, ASIDE][lit.syllable % 2] - note::SIZE.0 / 2;
            let y = y - note::SIZE.1 - floor(((1. - left) * RISE).into());
            note::draw(voice, (2. * left).min(1.), &mut |dx, dy, ink, share| {
                let (x, y) = (x + dx, y + dy);
                if (0..width).contains(&x) && (0..rows).contains(&y) {
                    over(&mut pixels[(y * width + x) as usize], ink, share);
                }
            });
        }
    }

    /// Цвет точки рисунка и какой долей она ложится на небо.
    fn ink(&self, (x, y): (i32, i32)) -> Option<(Rgba, f32)> {
        let (mut ink, owner, is_eye) = self.picture.dot(x, y)?;
        let (voice, pulse) = self.echo;
        let pulse = if owner == voice as u8 { pulse } else { 0. };
        let alpha = ink.a;
        if is_eye {
            ink = ink.lerp(SPARK, smooth(0., 0.35, pulse).into());
        }
        let lit = ink.lerp(SHINE, (0.48 * pulse).into());
        Some((lit, alpha * (0.86 + 0.14 * pulse)))
    }
}

#[cfg(test)]
impl Grove {
    /// Большая роща: имена есть у всех мест, что стоят у озера.
    pub(super) fn whole(stand: Stand) -> Self {
        use crate::echo::song::SCALE;
        let mut song = Song::default();
        (song.color, song.beats) = (SCALE[0], 2);
        let word = |(i, &shape): (usize, &Shape)| Word {
            shape,
            color: SCALE[i],
            notes: [SCALE[i]; 3].into(),
        };
        song.words = Shape::ALL
            .iter()
            .enumerate()
            .take(7)
            .skip(1)
            .map(word)
            .collect();
        Self {
            stand,
            ..Self::paint(&song).unwrap()
        }
    }

    /// Какой кусок кадра она занимает: левый верхний и правый нижний углы.
    pub(super) fn area(&self, size: (i32, i32), horizon: i32) -> [i32; 4] {
        let (scale, [x, y]) = self.place(size, horizon);
        let half = |side: i32| (side as f32 * 0.5 * scale) as i32;
        let (wide, tall) = (
            half(self.picture.image.width),
            half(self.picture.image.height),
        );
        [x - wide, y - tall, x + wide, y + tall]
    }
}
