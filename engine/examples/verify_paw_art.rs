//! Сверка рисунков у озера со свежей выгрузкой tools/paw_art_reference.gd: лапа, головы, зайчик, Гость и всё, что
//! вырастает за озером.
#[path = "common/mod.rs"]
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::Canvas,
    echo::{
        art::{draw_fall, star, Paw},
        choir::Choice,
        glint::{Glint, Hunt},
        horizon::Panorama,
        song::{compose, Shape, Song},
        Art,
    },
    math::Vec2,
};
use std::rc::Rc;

/// Числа позы в том порядке, в каком их бросил инструмент.
struct Pose<'a>(&'a mut Recording);

impl Pose<'_> {
    fn number(&mut self) -> f64 {
        self.0.f64()
    }

    fn whole(&mut self) -> u8 {
        self.0.u8()
    }

    fn flag(&mut self) -> bool {
        self.whole() == 1
    }

    fn maybe(&mut self) -> f64 {
        if self.flag() {
            self.number()
        } else {
            0.0
        }
    }

    fn point(&mut self) -> Vec2 {
        let (x, y) = (self.number(), self.number());
        Vec2::new(x, y)
    }

    fn song(&mut self) -> Song {
        let mut song = Song::default();
        (song.color, song.beats) = (self.whole(), self.whole());
        for shape in Shape::ALL {
            song.remember(shape);
        }
        for _ in 0..self.whole() {
            let shape = Shape::ALL[usize::from(self.whole())];
            let color = self.whole();
            assert!(song.learn(shape, color, &compose(color, song.color, 3)));
        }
        song
    }
}

fn main() {
    let mut recording = Recording::open();
    recording.slack = 1e-4;
    // `Color.TRANSPARENT` — прозрачный белый: у миниатюры над лапой такая вся пустота.
    for image in &mut recording.images {
        for dot in &mut Rc::make_mut(image).pixels {
            if dot[3] == 0 {
                *dot = [0; 4];
            }
        }
    }
    let art = Art::default();
    let mut commands = 0;
    for i in 0..80 {
        let mut pose = Pose(&mut recording);
        let look = Paw {
            time: pose.number(),
            pulse: pose.maybe(),
            color: pose.whole(),
            is_solo: pose.flag(),
            is_named: pose.flag(),
            lean: pose.maybe(),
            dip: pose.maybe(),
        };
        let mut canvas = Canvas::default();
        art.draw_paw(&mut canvas, look);
        commands += recording.check(&canvas, format!("Лапа {i}, {look:?}"));
    }
    for i in 0..30 {
        let mut pose = Pose(&mut recording);
        let time = pose.number();
        let (count, keys, color) = (pose.whole(), pose.whole(), pose.whole());
        let pulse = pose.maybe();
        let mut canvas = Canvas::default();
        let keys = (keys.into(), count.into());
        art.draw_keys(&mut canvas, keys, color, (time, pulse));
        commands += recording.check(&canvas, format!("Песенка {i}"));
    }
    for i in 0..60 {
        let mut pose = Pose(&mut recording);
        let time = pose.number();
        let mut glint = Glint::default();
        glint.color = pose.whole();
        glint.spot = Vec2::new(f64::from(pose.whole()) * 16.0 - 128.0, 0.0);
        glint.at = pose.point();
        glint.hunt = [Hunt::Aim, Hunt::Up, Hunt::Top, Hunt::Down][usize::from(pose.whole())];
        glint.time = pose.number();
        let mut canvas = Canvas::default();
        art.draw_glint(&mut canvas, &glint, time);
        commands += recording.check(&canvas, format!("Зайчик {i}, {glint:?}"));
    }
    for i in 0..40 {
        let mut pose = Pose(&mut recording);
        let (at, time, pulse) = (pose.point(), pose.number(), pose.maybe());
        let (color, flowers) = (pose.whole(), pose.whole());
        let mut canvas = Canvas::default();
        art.draw_guest(&mut canvas, at, (time, pulse), color);
        art.draw_flowers(&mut canvas, at, time, flowers == 2);
        commands += recording.check(&canvas, format!("Гость {i}, секунда {time}"));
    }
    for i in 0..60 {
        let mut pose = Pose(&mut recording);
        let song = pose.song();
        let time = pose.number();
        let is_trial = pose.flag() && !song.is_whole();
        let color = (1..=7).find(|&color| song.shape_of(color).is_none());
        let trial = color.filter(|_| is_trial).map(|color| {
            let shape = song.next_shape(Shape::Grove).unwrap();
            let last = song.words.last().map_or(song.color, |word| word.color);
            let second = if pose.flag() { color } else { last };
            let has_more = song.next_shape(shape) != Some(shape);
            Choice {
                shape,
                color,
                second,
                has_more,
            }
        });
        let sound = (pose.whole(), pose.maybe());
        let voices: Vec<u8> = song
            .voices()
            .chain(trial.map(|trial| trial.color))
            .collect();
        let mut canvas = Canvas::default();
        art.draw_choir(&mut canvas, &voices, trial, time, sound);
        commands += recording.check(&canvas, format!("Хор {i}, {voices:?}, {trial:?}"));
    }
    for i in 0..20 {
        let mut pose = Pose(&mut recording);
        let (at, size) = (pose.point(), pose.number());
        let mut canvas = Canvas::default();
        star(&mut canvas, at, size);
        commands += recording.check(&canvas, format!("Звёздочка {i}, {size}"));
        let from = Pose(&mut recording).point();
        let mut canvas = Canvas::default();
        draw_fall(&mut canvas, at, from);
        commands += recording.check(&canvas, format!("Полёт {i}"));
    }
    let mut dots = 0;
    for i in 0..30 {
        let song = Pose(&mut recording).song();
        let picture = Panorama::of(&song).unwrap();
        dots += compare(&mut recording, &picture, &format!("Горизонт {i}, {song:?}"));
    }
    for shape in &Shape::ALL[1..] {
        for color in 1..=7 {
            let picture = Panorama::icon(*shape, color);
            dots += compare(
                &mut recording,
                &picture,
                &format!("{shape:?} цвета {color}"),
            );
        }
    }
    println!("Рисунки у озера совпали: команд {commands}, точек горизонта {dots}");
}

/// Непрозрачная точка островка хранит в альфе, чья она: 255 − номер места, а у глазка ещё минус 16.
fn compare(recording: &mut Recording, picture: &Panorama, what: &str) -> usize {
    let size = (i32::from(recording.u16()), i32::from(recording.u16()));
    let image = &picture.image;
    assert_eq!((image.width, image.height), size, "{what}, размер");
    let mut drawn = 0;
    for y in 0..size.1 {
        for x in 0..size.0 {
            let [r, g, b, a] = recording.bytes::<4>();
            let when = || format!("{what}, точка {x}, {y}");
            let Some((_, owner, is_eye)) = picture.dot(x, y) else {
                assert_eq!(a, 0, "{}", when());
                continue;
            };
            let (alpha, mark) = if a > 227 { (255, 255 - a) } else { (a, 0) };
            let rust = image.pixels[(y * size.0 + x) as usize];
            assert_eq!(rust, [r, g, b, alpha], "{}", when());
            assert_eq!((owner, is_eye), (mark & 15, mark > 15), "{}", when());
            drawn += 1;
        }
    }
    drawn
}
