//! Роща за озером на небе: стоит между деревьями и спорами, на той половине, где берег, чтобы сама лапа её не
//! закрывала. Рисунок меняется только с именами, а отзывается один островок — тот, чьё имя поют. Поёт музыка — над ним ещё и
//! взлетают нотки.

use super::paint::over;
use crate::{
    catalog::Rgba,
    echo::{
        horizon::{Lit, Panorama},
        song::{Shape, Song, Word},
        tone,
    },
    math::{floor, smooth},
    world::GameWorld,
};
use alloc::vec::Vec;

/// Половина неба: доли его ширины.
const LEFT: f32 = 0.28;
const RIGHT: f32 = 0.72;
/// Свет, который заливает поющий островок, и огонёк в его глазках.
const SHINE: Rgba = Rgba::rgb(1., 0.97, 0.83);
const SPARK: Rgba = Rgba::rgb(1., 0.96, 0.65);
/// Нотка, контур вокруг неё, на сколько точек она взлетает и насколько каждая вторая — в стороне.
const NOTE: [&str; 9] = [
    "...##..", "...###.", "...#.##", "...#..#", "...#...", "...#...", "####...", "####...",
    ".##....",
];
const INK: Rgba = Rgba::opaque(0x3e3157);
const RISE: f32 = 16.;
const ASIDE: i32 = 6;

pub struct Grove {
    /// Имена, с которыми она нарисована.
    color: u8,
    words: Vec<Word>,
    picture: Panorama,
    is_right: bool,
    /// Чей островок отзывается и насколько громко.
    echo: (Shape, f32),
    /// Макушки мест и их цвета: оттуда взлетают нотки.
    tops: Vec<(Shape, (i32, i32), Rgba)>,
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
        let song = world.far_grove().or(own.filter(|own| own.color != 0));
        let song = song.filter(|_| !world.is_cradle())?;
        // Живой голос у озера громче музыки.
        let live = world.singer.echo();
        let sings = sung.last().map(|lit| (lit.shape, lit.left));
        let (voice, pulse) = sings.filter(|sung| sung.1 > live.1).unwrap_or(live);
        let is_right = world.echo.shore.is_some_and(|shore| shore.is_right());
        let names = || song.words.iter().chain(&song.late);
        let old = old.filter(|old| old.color == song.color && old.words.iter().eq(names()));
        let mut grove = old.or_else(|| Self::paint(song))?;
        (grove.is_right, grove.echo) = (is_right, (voice, pulse as f32));
        grove.notes.clear();
        grove.notes.extend(sung);
        Some(grove)
    }

    fn paint(song: &Song) -> Option<Self> {
        let picture = Panorama::of(song)?;
        let names = song.words.iter().chain(&song.late);
        let words = names.clone().map(|word| (word.shape, word.color));
        let places = [(Shape::Grove, song.color)].into_iter().chain(words);
        let top = |(shape, color)| Some((shape, picture.top_of(shape)?, tone(color)));
        Some(Self {
            color: song.color,
            words: names.cloned().collect(),
            tops: places.filter_map(top).collect(),
            picture,
            is_right: false,
            echo: (Shape::Grove, 0.),
            notes: Vec::new(),
        })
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
        let half = if self.is_right { RIGHT } else { LEFT };
        let center = [view * half, middle - lift * scale].map(|at| floor(at.into()));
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
        for note in &self.notes {
            let Some(&(_, top, color)) = self.tops.iter().find(|top| top.0 == note.shape) else {
                continue;
            };
            let [x, y] = on_screen(top);
            let left = note.left as f32;
            let aside = [-ASIDE, ASIDE][note.syllable % 2];
            let y = y - NOTE.len() as i32 - floor(((1. - left) * RISE).into());
            let mut dot = |x: i32, y: i32, ink: Rgba, share: f32| {
                if (0..width).contains(&x) && (0..rows).contains(&y) {
                    over(&mut pixels[(y * width + x) as usize], ink, share);
                }
            };
            draw_note((x + aside - 3, y), color, (2. * left).min(1.), &mut dot);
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

/// Нотка с тёмным контуром: её видно и днём, и ночью.
fn draw_note(
    (left, top): (i32, i32),
    color: Rgba,
    share: f32,
    dot: &mut dyn FnMut(i32, i32, Rgba, f32),
) {
    let is_drawn = |x: i32, y: i32| {
        let row = usize::try_from(y).ok().and_then(|y| NOTE.get(y));
        let cell = usize::try_from(x).ok().and_then(|x| row?.as_bytes().get(x));
        cell == Some(&b'#')
    };
    let light = color.lerp(SPARK, 0.45);
    for y in -1..=NOTE.len() as i32 {
        for x in -1..=NOTE[0].len() as i32 {
            if is_drawn(x, y) {
                dot(left + x, top + y, light, share);
            } else if is_drawn(x - 1, y)
                || is_drawn(x + 1, y)
                || is_drawn(x, y - 1)
                || is_drawn(x, y + 1)
            {
                dot(left + x, top + y, INK, 0.7 * share);
            }
        }
    }
}
