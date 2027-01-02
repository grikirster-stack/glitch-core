//! Дело по сказке звёзд в окне: карта неба на пробке. Друг, который свою строчку рассказал, — портрет в кружке, и от
//! одного к другому тянется красная нитка. Семеро рассказали — нитка нарисовала картинку сказки, ту же, что на небе.
//!
//! Посередине висит снимок со сцены: строчка того, кого выбрали. Так сказку разглядывают по кадрам. А досмотрели её в театре — на
//! снимке кнопка, и её покажут ещё раз.

use super::{
    art::{c, cork, dot, round_of, BOARD, CREAM, GOLD, NIGHT, PAPER, THREAD},
    star_case,
};
use crate::{
    afar::{art::Portrait, tales::tale, Name, Temper, ROUND},
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::tone,
    math::Vec2,
    theater::{snapshot, Show, SNAPSHOT},
};

/// Лист карты на доске и поля вокруг картинки: кружки за них не выходят.
const SHEET: Rect = Rect::new(14.0, 14.0, 316.0, 272.0);
const ROOM: (f64, f64) = (266.0, 220.0);
/// Радиус кружка и места для пальца. У звезды, которая ещё не стучала, он меньше.
const BADGE: f64 = 15.0;
const BLANK: f64 = 8.0;
/// Снимок: во сколько раз крупнее сцены, белые поля по бокам и сверху и поле снизу, где подпись.
const LARGER: f32 = 2.0;
const EDGE: f32 = 4.0;
const CAPTION: f32 = 12.0;
/// Во сколько раз шаг в одну сторону бывает больше, чем в другую: иначе картинку не узнать.
const STRETCH: f64 = 1.4;
const SKY: [Rgba; 2] = [c(0x1E2458), c(0x2B3270)];
/// Треугольник кнопки «показать»: столбцы слева направо и половина высоты каждого.
const ARROW: [f32; 8] = [5.0, 5.0, 4.0, 3.0, 3.0, 2.0, 1.0, 0.0];
/// Весёлый он всегда: столько секунд назад подружились.
const LONG_AGO: f64 = 1e6;

/// Карта неба. Начало координат — левый верхний угол доски.
#[derive(Clone, Copy, Debug)]
pub struct Skyboard<'a> {
    /// Который это хоровод.
    pub round: usize,
    /// Кто свою строчку уже рассказал: имя звезды и нрав котёнка.
    pub friends: &'a [(Name, Temper)],
    /// Чью строчку читают.
    pub chosen: usize,
    /// Сказку досмотрели в театре.
    pub is_closed: bool,
    pub time: f64,
    /// Мех котика: в одной из сказок есть и он.
    pub fur: Rgba,
    pub calm: bool,
}

impl Skyboard<'_> {
    /// Где на доске звезда с этим номером: картинка занимает весь лист.
    fn knot(round: usize, i: usize) -> Vec2 {
        let picture = &tale(round).picture;
        let side = |axis: fn(&(i8, i8)) -> i8, room: f64| {
            let all = || picture.iter().map(axis).map(f64::from);
            let (low, high) = (all().fold(9.9, f64::min), all().fold(-9.9, f64::max));
            ((low + high) * 0.5, room / (high - low))
        };
        let (across, right) = side(|&(x, _)| x, ROOM.0);
        let (down, below) = side(|&(_, y)| y, ROOM.1);
        let (x, y) = picture[i];
        let step = (right.min(below * STRETCH), below.min(right * STRETCH));
        let middle = Vec2::new(f64::from(BOARD.0) * 0.5, f64::from(BOARD.1) * 0.5);
        let away = (f64::from(x) - across, f64::from(y) - down);
        middle.offset(away.0 * step.0, away.1 * step.1).rounded()
    }

    /// Место кружка: горит он или ещё нет.
    pub fn badge(round: usize, i: usize) -> Rect {
        let Vec2 { x, y } = Self::knot(round, i);
        let half = BADGE as f32;
        Rect::new(x - half, y - half, half * 2.0 + 1.0, half * 2.0 + 1.0)
    }

    /// Снимок вместе с полями.
    pub fn proof(round: usize) -> Rect {
        let (_, (x, y)) = star_case(round).proof;
        let (wide, tall) = (LARGER * SNAPSHOT.0, LARGER * SNAPSHOT.1);
        let (wide, tall) = (wide + 2.0 * EDGE, tall + EDGE + CAPTION);
        Rect::new(x - wide * 0.5, y - tall * 0.5, wide, tall)
    }

    pub fn draw(&self, canvas: &mut Canvas) {
        cork(canvas);
        canvas.rect(SHEET.moved(Vec2::new(2.0, 3.0)), c(0x3A2418).alpha(0.35));
        canvas.rect(SHEET, NIGHT);
        canvas.rect(SHEET.grow(-2.0), SKY[0]);
        self.sparkles(canvas);
        let knot = |i: usize| Self::knot(self.round, i);
        let told = self.friends.len().min(ROUND);
        let strand = |canvas: &mut Canvas, a: Vec2, b: Vec2| {
            canvas.stroke(a, b, 2.0, THREAD[1]);
        };
        for i in 1..told {
            strand(canvas, knot(i - 1), knot(i));
        }
        if told == ROUND {
            strand(canvas, knot(ROUND - 1), knot(0));
        }
        if let Some(line) = self.shown() {
            self.photo(canvas, line);
        }
        for i in 0..ROUND {
            canvas.aside(knot(i), |canvas| {
                if i == self.chosen {
                    let around = if i < told { BADGE } else { BLANK };
                    round_of(canvas, (0.0, 0.0), around + 2.0, GOLD);
                }
                match self.friends.get(i) {
                    Some(&friend) => self.portrait(canvas, friend, i),
                    None => blank(canvas),
                }
            });
        }
        // Кнопки держат лист за углы.
        for (x, y) in [(20.0, 20.0), (323.0, 20.0), (20.0, 279.0), (323.0, 279.0)] {
            round_of(canvas, (x, y), 3.0, THREAD[2]);
            round_of(canvas, (x, y), 2.0, THREAD[1]);
            dot(canvas, x - 1.0, y - 1.0, THREAD[0]);
        }
    }

    /// Чья строчка на снимке: того, кого выбрали. Он ещё не стучал — висит ответ, если сказку досмотрели.
    fn shown(&self) -> Option<usize> {
        let is_told = self.chosen < self.friends.len().min(ROUND);
        let answer = self.is_closed.then(|| star_case(self.round).proof.0);
        is_told.then_some(self.chosen).or(answer)
    }

    /// Снимок со сцены на кнопке: куклы играют на нём эту строчку.
    fn photo(&self, canvas: &mut Canvas, line: usize) {
        let paper = Self::proof(self.round);
        canvas.rect(paper.moved(Vec2::new(2.0, 3.0)), NIGHT.alpha(0.6));
        canvas.rect(paper, PAPER[0]);
        let below = Rect::new(paper.x, paper.bottom() - 1.0, paper.w, 1.0);
        canvas.rect(below, PAPER[1]);
        for (x, wide) in [(12.0, 24.0), (42.0, 12.0), (60.0, 22.0)] {
            let line = Rect::new(paper.x + x, paper.bottom() - 7.0, wide, 2.0);
            canvas.rect(line, PAPER[1]);
        }
        let time = if self.calm { 1.0 } else { self.time };
        let corner = Vec2 {
            x: paper.x + EDGE,
            y: paper.y + EDGE,
        };
        canvas.aside(corner, |canvas| {
            let show = Show::Stars(self.round);
            snapshot(canvas, (show, line), LARGER, time, self.fur);
        });
        let pin = (paper.x + paper.w * 0.5, paper.y);
        round_of(canvas, pin, 3.0, THREAD[2]);
        round_of(canvas, pin, 2.0, THREAD[1]);
        dot(canvas, pin.0 - 1.0, pin.1 - 1.0, THREAD[0]);
        if self.is_closed {
            self.play_button(canvas, (paper.right() - 13.0, paper.bottom() - 15.0));
        }
    }

    /// Сказку можно попросить ещё раз. Кнопку с треугольником знают и те, кто ещё не читает.
    fn play_button(&self, canvas: &mut Canvas, (x, y): (f32, f32)) {
        let is_big = !self.calm && self.time * 1.6 % 1.0 < 0.5;
        let radius = if is_big { 11.0 } else { 10.0 };
        round_of(canvas, (x, y), radius + 1.0, NIGHT);
        round_of(canvas, (x, y), radius, GOLD);
        for (i, half) in (0..).zip(ARROW) {
            let left = x - 3.0 + i as f32;
            canvas.rect(Rect::new(left, y - half, 1.0, half * 2.0 + 1.0), NIGHT);
        }
    }

    /// Мелкие звёзды листа: всегда на одних местах, а мигают по очереди.
    fn sparkles(&self, canvas: &mut Canvas) {
        let (across, down) = (SHEET.w as u32 - 8, SHEET.h as u32 - 8);
        let mut seed = 11_u32.wrapping_add(self.round as u32);
        for i in 0..90 {
            seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12_345);
            let (x, y) = ((seed >> 8) % across, (seed >> 16) % down);
            let is_dim = !self.calm && (self.time * 0.7) as u32 % 9 == i % 9;
            let share = if is_dim { 0.15 } else { 0.45 };
            dot(
                canvas,
                SHEET.x + 4.0 + x as f32,
                SHEET.y + 4.0 + y as f32,
                CREAM.alpha(share),
            );
        }
    }

    /// Друг в кружке цвета своей звезды.
    fn portrait(&self, canvas: &mut Canvas, (name, temper): (Name, Temper), i: usize) {
        round_of(canvas, (0.0, 0.0), BADGE, tone(name.notes()[0]));
        round_of(canvas, (0.0, 0.0), BADGE - 2.0, SKY[1]);
        let portrait = Portrait {
            name,
            temper,
            // Кивают и моргают вразнобой.
            time: self.time + i as f64 * 0.7,
            facing: if i % 2 == 0 { 1 } else { -1 },
            runs: false,
            speaks: i == self.chosen,
            is_friend: true,
            is_lit: true,
            is_shut: false,
            struck: LONG_AGO,
            cheer: LONG_AGO,
            calm: self.calm,
        };
        canvas.aside(Vec2::new(0.0, 9.0), |canvas| portrait.draw(canvas));
    }
}

/// Звезда ещё не стучала: на её месте пустой кружок.
fn blank(canvas: &mut Canvas) {
    round_of(canvas, (0.0, 0.0), BLANK, SKY[0]);
    round_of(canvas, (0.0, 0.0), BLANK, CREAM.alpha(0.18));
    round_of(canvas, (0.0, 0.0), BLANK - 2.0, SKY[0]);
    dot(canvas, 0.0, 0.0, CREAM.alpha(0.5));
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{afar::tales::TALES, canvas::Draw};
    use alloc::vec::Vec;

    /// Кружки ни одной картинки не налезают друг на друга и не выходят с листа.
    #[test]
    fn badges_stand_apart_on_every_map() {
        for round in 0..TALES.len() {
            let badges: [Rect; ROUND] = core::array::from_fn(|i| Skyboard::badge(round, i));
            for (i, badge) in badges.iter().enumerate() {
                assert!(SHEET.encloses(badge.grow(2.0)), "{round}: {badge:?}");
                let others = badges[..i].iter();
                assert!(
                    !others.clone().any(|other| other.intersects(*badge)),
                    "{round}: {i}"
                );
            }
            // Снимок ответа висит посередине картинки и никого не закрывает.
            let proof = Skyboard::proof(round).grow(4.0);
            assert!(SHEET.encloses(proof), "{round}: {proof:?}");
            assert!(
                !badges.iter().any(|badge| badge.intersects(proof)),
                "{round}"
            );
        }
    }

    /// На каждом снимке есть куклы, и за его края они не выходят: он обрезан со всех сторон.
    #[test]
    fn every_line_is_a_whole_photo() {
        let window = Rect::new(0.0, 0.0, LARGER * SNAPSHOT.0, LARGER * SNAPSHOT.1);
        for (round, line) in (0..TALES.len()).flat_map(|round| (0..ROUND).map(move |i| (round, i)))
        {
            for tenth in 0..40 {
                let mut photo = Canvas::default();
                let time = 0.1 * f64::from(tenth);
                snapshot(&mut photo, (Show::Stars(round), line), LARGER, time, CREAM);
                assert!(photo.list.len() > 12, "{round}, {line}: сцена пуста");
                assert!(photo.list.iter().all(|draw| window.encloses(draw.bounds())));
            }
        }
    }

    /// Выбрал друга — на снимке его сцена. Кто ещё не стучал, у того снимка нет, а кнопка на нём — у досмотренной сказки.
    #[test]
    fn the_photo_follows_the_chosen_friend() {
        let friends = [(Name::new([0, 1, 2]).unwrap(), Temper::Digger); ROUND];
        let place = Skyboard::proof(0);
        let image = |told: usize, chosen: usize, is_closed: bool| {
            let mut canvas = Canvas::default();
            let board = Skyboard {
                round: 0,
                friends: &friends[..told],
                chosen,
                is_closed,
                time: 1.0,
                fur: CREAM,
                calm: true,
            };
            board.draw(&mut canvas);
            let inside = canvas.list.into_iter();
            let inside = inside.filter(|draw| place.encloses(draw.bounds()));
            inside.collect::<Vec<Draw>>()
        };
        let shown: Vec<_> = (0..ROUND).map(|i| image(ROUND, i, false)).collect();
        for (i, photo) in shown.iter().enumerate() {
            assert!(photo.len() > 12, "{i}");
            assert!(!shown[..i].contains(photo), "{i}: такой снимок уже был");
        }
        let has_photo = |draws: &[Draw]| draws.iter().any(|draw| draw.bounds() == place);
        assert!(has_photo(&image(3, 2, false)));
        assert!(!has_photo(&image(3, 5, false)), "ещё не стучал");
        assert!(image(ROUND, 2, true).len() > shown[2].len(), "кнопка");
    }
}
