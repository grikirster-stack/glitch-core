//! Записки картинками (docs/adr/0039-answer-me.md, семьдесят второй проход): на листочке то же, о чём в записке сказано словами, а
//! мордочки — того, кто её писал, и того, о ком она. Рисунок вдвое крупнее мира, как и картинки глав.

use super::{
    blinks, c,
    diary::ARCS,
    guess::{BEATS, ROUND},
    letter::seat,
    Shot, AMBER, COAL, EARTH, EVENING, HEART, LIGHT, NIGHT, OUTLINE, WARM, WHITE, WOOD, WOOD_DARK,
};
use crate::{
    catalog::Rgba,
    letters::Envelope,
    lore::{twin_land, Gist},
    math::{round, sin, sqrt, Vec2},
    seven::{head, Friend, LANDS},
    telescope::clearing::member,
};
use core::f64::consts::{PI, TAU};

/// Размер картинки: за него она не выходит.
pub const SCRAP: (i32, i32) = (96, 48);
const WIDE: f64 = 48.0;
const TALL: f64 = 24.0;
const INK: Rgba = c(0x33242E);
const PALE: Rgba = c(0xD8C7A2);
const PAPER: Rgba = c(0xF6E9C8);
const RED: Rgba = c(0xE0504A);
const BLUE: Rgba = c(0x5C8BFF);
const LEAF: Rgba = c(0x5E9A4E);
const STEEL: Rgba = c(0x8C98A8);
const SHADE: Rgba = c(0x4A3E6E);
const CRYSTAL: Rgba = c(0x5CE0E6);
const WORM: Rgba = c(0xE79A86);
const FISH: Rgba = c(0xF2A65A);

/// Что на листочке.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Scrap {
    /// Записка. О чём она, у записок старых версий уже не узнать.
    Note(Option<Gist>),
    /// Писем и глав ещё нет: их ищут там, где прыгает конверт.
    NoLetters,
    /// Записок ещё нет: их носят тени.
    NoNotes,
}

impl Shot<'_, '_> {
    pub(super) fn draw_scrap(&mut self, scrap: Scrap, home: i64) {
        let gist = match scrap {
            Scrap::Note(Some(gist)) => gist,
            Scrap::Note(None) => return self.scribbles(),
            Scrap::NoLetters => return self.envelope_above(),
            Scrap::NoNotes => return self.box_of_a_shadow(),
        };
        let [author, hero] = [gist.author, gist.hero].map(|role| Friend::with_role(home, role));
        match gist.words {
            0 => self.footsteps(author, hero),
            1 => self.lost_yarn(hero),
            2 => self.ringing_crystals(hero),
            3 => self.moon_of_milk(author),
            4 => self.spare_lantern(author),
            5 => self.sunset(),
            6 => self.own_knock(author),
            7 => self.on_duty(hero),
            8 => self.lost_count(author),
            9 => self.four_beacons(),
            10 => self.big_snore(hero),
            11 => self.light_for_home(hero),
            12 => self.note_in_the_sky(),
            13 => self.one_too_many(home),
            14 => self.hidden_coal(),
            15 => self.copying(author),
            16 => self.drawn_whiskers(),
            17 => self.tasty_pie(hero),
            18 => self.cherry_or_bed(author),
            19 => self.rainbow_walk(),
            20 => self.forgotten_name(),
            21 => self.fish_thief(),
            22 => self.three_cones(),
            23 => self.half_the_fish(),
            24 => self.sent_rocket(hero),
            25 => self.whole_chain(),
            _ => self.scribbles(),
        }
    }

    // ---------------------------------------------------------------- РЕКВИЗИТ

    fn face(&mut self, friend: Friend, (x, y): (f64, f64), sings: bool) {
        let at = Vec2::new(x, y).rounded();
        let draw = |canvas: &mut _| friend.draw_face(canvas, sings, 1.0);
        self.pen.0.aside(at, draw);
    }

    fn asleep(&mut self, friend: Friend, (x, y): (f64, f64)) {
        let at = Vec2::new(x, y);
        self.pen.0.aside(at, |canvas| friend.draw_asleep(canvas));
    }

    /// Мордочка тени: одни глаза.
    fn shadow(&mut self, (x, y): (f64, f64)) {
        let eyes = if self.time % 2.7 < 0.14 { SHADE } else { LIGHT };
        self.tiny((x, y), SHADE, eyes, SHADE);
    }

    /// «z» одна за другой всплывают и тают.
    fn snore(&mut self, (x, y): (f64, f64), ink: Rgba) {
        for i in 0..2 {
            let share = (self.time * 0.5 + f64::from(i) * 0.5) % 1.0;
            let x = x + f64::from(round(3.0 * share));
            let y = y - f64::from(round(6.0 * share));
            let ink = ink.alpha((3.0 * (1.0 - share)).min(1.0));
            for (left, down, wide) in [(0.0, 0.0, 4.0), (2.0, 1.0, 1.0), (1.0, 2.0, 1.0)] {
                self.pen.rect((x + left, y + down, wide, 1.0), ink);
            }
            self.pen.rect((x, y + 3.0, 4.0, 1.0), ink);
        }
    }

    /// Нотка: `x`, `y` — её левый верхний угол.
    fn quaver(&mut self, (x, y): (f64, f64), ink: Rgba) {
        self.pen.rect((x, y + 4.0, 3.0, 2.0), ink);
        self.pen.rect((x + 2.0, y, 1.0, 5.0), ink);
        self.pen.rect((x + 3.0, y, 2.0, 2.0), ink);
    }

    /// Ночное небо на весь листочек.
    fn night(&mut self) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), NIGHT[1]);
        self.pen.rect((0.0, TALL / 2.0, WIDE, TALL / 2.0), NIGHT[2]);
        for (i, (x, y)) in [
            (4.0, 4.0),
            (17.0, 3.0),
            (22.0, 9.0),
            (43.0, 5.0),
            (45.0, 13.0),
        ]
        .into_iter()
        .enumerate()
        {
            let light = 0.6 + 0.4 * sin(self.time * 2.0 + i as f64 * 1.9);
            self.pen.rect((x, y, 1.0, 1.0), WHITE.alpha(light));
        }
    }

    /// Фонарь: точка — его середина.
    fn lamp(&mut self, (x, y): (f64, f64)) {
        self.pen.rect((x - 2.0, y - 6.0, 4.0, 2.0), OUTLINE);
        self.pen.rect((x - 4.0, y - 5.0, 8.0, 10.0), OUTLINE);
        self.pen.rect((x - 3.0, y - 4.0, 6.0, 8.0), WARM);
        self.pen.rect((x - 1.0, y - 2.0, 2.0, 4.0), WHITE);
    }

    fn cherry(&mut self, (x, y): (f64, f64)) {
        self.pen.rect((x, y - 6.0, 1.0, 4.0), LEAF);
        self.pen.rect((x + 1.0, y - 6.0, 3.0, 2.0), LEAF);
        self.ball((x, y), 3.0, OUTLINE);
        self.ball((x, y), 2.0, RED);
        self.pen.rect((x - 1.0, y - 1.0, 1.0, 1.0), WHITE);
    }

    /// Рыбка плывёт: `way` — куда.
    fn fish(&mut self, (x, y): (f64, f64), way: f64, ink: Rgba) {
        let tail = x - way * 4.0;
        for (left, down, wide, tall) in [
            (x - 3.0, y - 2.0, 6.0, 4.0),
            (x - 2.0, y - 3.0, 4.0, 6.0),
            (tail - 1.0, y - 2.0, 2.0, 4.0),
        ] {
            self.pen.rect((left, down, wide, tall), ink);
        }
        let eye = if way > 0.0 { x + 1.0 } else { x - 2.0 };
        self.pen.rect((eye, y - 1.0, 1.0, 1.0), INK);
    }

    /// Червяк ползёт. Точка — середина первого звена, остальные справа, а мордочка — на последнем.
    fn crawler(&mut self, (x, y): (f64, f64), links: i32) {
        let spots = (0..links).map(f64::from).map(|i| {
            let wave = f64::from(round(1.4 * sin(self.time * 4.0 - i * 0.9)));
            (x + 3.0 * i, y - wave)
        });
        let spots: alloc::vec::Vec<_> = spots.collect();
        for (grow, ink) in [(1.0, OUTLINE), (0.0, WORM)] {
            for &(x, y) in &spots {
                let side = 4.0 + 2.0 * grow;
                self.pen
                    .rect((x - 2.0 - grow, y - 2.0 - grow, side, side), ink);
            }
        }
        if let Some(&(x, y)) = spots.last() {
            self.pen.rect((x, y - 1.0, 1.0, 1.0), INK);
        }
    }

    /// Стрелка вправо: точка — её левый край.
    fn onward(&mut self, (x, y): (f64, f64), ink: Rgba) {
        self.pen.rect((x, y - 1.0, 4.0, 2.0), ink);
        for (left, half) in [(3.0, 3.0), (4.0, 2.0), (5.0, 1.0)] {
            self.pen.rect((x + left, y - half, 1.0, 2.0 * half), ink);
        }
    }

    // ---------------------------------------------------------------- ЗАПИСКИ

    /// Шаги за спиной. Скажешь «мяу» — и свой ответит.
    fn footsteps(&mut self, author: Friend, hero: Friend) {
        let turn = self.time % 3.6;
        for i in 0..4 {
            let i = f64::from(i);
            if turn > 0.25 * i {
                let y = 21.0 - 3.0 * (i % 2.0);
                self.pen.rect((14.0 + 4.0 * i, y, 2.0, 2.0), INK);
            }
        }
        let calls = (1.2..1.9).contains(&turn);
        let answers = (2.2..2.9).contains(&turn);
        self.face(author, (37.0, 17.0), calls);
        self.face(hero, (6.0, 17.0), answers);
        if calls {
            self.quaver((42.0, 4.0), INK);
        }
        if answers {
            self.quaver((11.0, 4.0), INK);
        }
    }

    /// Клубок, а нитка от него ведёт прямо к тому, на кого думают.
    fn lost_yarn(&mut self, hero: Friend) {
        let (x, y) = (11.0 + f64::from(round(2.0 * sin(self.time * 1.6))), 14.0);
        self.pen.path(
            &[(x, 20.5), (24.0, 20.5), (29.0, 18.5), (35.0, 20.5)],
            1.0,
            RED,
        );
        self.ball((x, y), 8.0, OUTLINE);
        self.ball((x, y), 7.0, RED);
        for (left, down, wide) in [(-4.0, -4.0, 6.0), (-2.0, -1.0, 7.0), (-5.0, 2.0, 7.0)] {
            self.pen.rect((x + left, y + down, wide, 1.0), c(0xF7A79C));
        }
        self.face(hero, (39.0, 16.0), false);
    }

    /// Он мурлычет — и кристаллы звенят.
    fn ringing_crystals(&mut self, hero: Friend) {
        let turn = self.time % 2.4;
        let is_ringing = turn < 1.5;
        for (i, (x, tall)) in [(5.0, 11.0), (12.0, 17.0), (19.0, 9.0)]
            .into_iter()
            .enumerate()
        {
            let high = 22.0 - tall;
            let is_lit = is_ringing && (turn * 6.0) as usize % 3 == i;
            let ink = if is_lit { WHITE } else { CRYSTAL };
            // Остриё и грани: левая светлее, правая темнее.
            self.peak((x, high - 1.0), (4.0, 5.0), OUTLINE);
            self.pen
                .rect((x - 4.0, high + 4.0, 8.0, tall - 3.0), OUTLINE);
            self.peak((x, high), (3.0, 4.0), ink);
            self.pen.rect((x - 3.0, high + 4.0, 6.0, tall - 4.0), ink);
            self.pen.rect((x - 2.0, high + 3.0, 1.0, tall - 4.0), WHITE);
            let edge = ink.darkened(0.25);
            self.pen.rect((x + 1.0, high + 3.0, 2.0, tall - 3.0), edge);
        }
        self.face(hero, (41.0, 17.0), is_ringing);
        if is_ringing {
            let up = f64::from(round(4.0 * turn / 1.5));
            self.quaver((27.0, 9.0 - up), INK);
            self.quaver((34.0, 5.0 - up), INK);
        }
    }

    /// Луна — миска молока, а до неё не допрыгнуть.
    fn moon_of_milk(&mut self, author: Friend) {
        self.night();
        let (x, y) = (34.0, 9.0);
        self.glow((x, y), 9.0, LIGHT, 0.5);
        self.ball((x, y), 7.0, LIGHT);
        for (left, down, side) in [(-4.0, -3.0, 2.0), (1.0, -5.0, 1.0), (2.0, -2.0, 3.0)] {
            self.pen.rect((x + left, y + down, side, side), c(0xE3CF9A));
        }
        // Миска, а в ней молоко до краёв.
        self.pen.rect((x - 10.0, y + 3.0, 20.0, 2.0), WHITE);
        for (row, half) in [9.0, 9.0, 8.0, 7.0, 5.0].into_iter().enumerate() {
            let y = y + 5.0 + row as f64;
            self.pen.rect((x - half, y, 2.0 * half, 1.0), c(0xD9776A));
        }
        let hop = 6.0 * sin(self.time * 2.6).max(0.0);
        self.face(author, (12.0, 18.0 - hop), hop > 3.0);
    }

    /// Под землёй темно, а с фонарём видно и руду.
    fn spare_lantern(&mut self, author: Friend) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), c(0x17131C));
        self.glow((26.0, 12.0), 12.0, WARM, 0.5 + 0.08 * sin(self.time * 3.0));
        for (i, (x, y)) in [(39.0, 5.0), (42.0, 15.0), (3.0, 5.0), (36.0, 19.0)]
            .into_iter()
            .enumerate()
        {
            let hue = if i % 2 == 0 { CRYSTAL } else { FISH };
            let light = 0.6 + 0.4 * sin(self.time * 2.4 + i as f64 * 1.7);
            self.pen.rect((x, y, 3.0, 2.0), hue.alpha(light));
        }
        self.lamp((27.0, 12.0));
        self.face(author, (15.0, 15.0), false);
    }

    /// Солнце село, у входа загорелся фонарь — и спим спокойно.
    fn sunset(&mut self) {
        const LAND: f64 = 18.0;
        let turn = self.time % 5.0;
        let is_dark = turn > 2.0;
        let sky = if is_dark { NIGHT[1] } else { EVENING[3] };
        self.pen.rect((0.0, 0.0, 22.0, LAND), sky);
        let high = 7.0 + f64::from(round(16.0 * (turn / 2.0).min(1.0)));
        for row in -5..5 {
            let down = f64::from(row) + 0.5;
            let half = f64::from(round(sqrt(25.0 - down * down)));
            let y = high + f64::from(row);
            if y < LAND {
                self.pen.rect((11.0 - half, y, 2.0 * half, 1.0), RED);
            }
        }
        if is_dark {
            for (x, y) in [(5.0, 4.0), (14.0, 7.0), (9.0, 12.0)] {
                self.pen.rect((x, y, 1.0, 1.0), WHITE);
            }
        }
        self.pen.rect((0.0, LAND, 22.0, 4.0), LEAF);
        self.pen.rect((32.0, 4.0, 13.0, 18.0), OUTLINE);
        self.pen.rect((33.0, 5.0, 11.0, 17.0), WOOD);
        for x in [36.0, 40.0] {
            self.pen.rect((x, 5.0, 1.0, 17.0), WOOD_DARK);
        }
        self.pen.rect((34.0, 13.0, 1.0, 2.0), AMBER);
        if is_dark {
            self.ball((28.0, 10.0), 5.0, AMBER.alpha(0.5));
        }
        self.pen.rect((26.0, 7.0, 4.0, 6.0), OUTLINE);
        let light = if is_dark { WARM } else { STEEL };
        self.pen.rect((27.0, 8.0, 2.0, 4.0), light);
        self.pen.rect((24.0, 22.0, 24.0, 1.0), OUTLINE);
    }

    /// Два коротких и длинный — дверь открывается, а за ней свой.
    fn own_knock(&mut self, author: Friend) {
        let turn = self.time % ROUND;
        for (at, (left, wide)) in BEATS
            .into_iter()
            .zip([(2.0, 4.0), (9.0, 4.0), (16.0, 11.0)])
        {
            self.pen.rect((left - 1.0, 9.0, wide + 2.0, 6.0), OUTLINE);
            let ink = if turn >= at { AMBER } else { PALE };
            self.pen.rect((left, 10.0, wide, 4.0), ink);
        }
        self.pen.rect((32.0, 2.0, 15.0, 21.0), OUTLINE);
        if turn > 1.5 {
            self.pen.rect((33.0, 3.0, 13.0, 20.0), WARM);
            self.face(author, (39.0, 17.0), turn < 2.1);
            self.pen.rect((29.0, 2.0, 4.0, 21.0), OUTLINE);
            self.pen.rect((30.0, 3.0, 2.0, 19.0), WOOD);
            return;
        }
        self.pen.rect((33.0, 3.0, 13.0, 19.0), WOOD);
        for x in [37.0, 42.0] {
            self.pen.rect((x, 3.0, 1.0, 19.0), WOOD_DARK);
        }
        self.pen.rect((34.0, 12.0, 2.0, 2.0), AMBER);
    }

    /// Дежурный у маяка караулит с закрытыми глазами.
    fn on_duty(&mut self, hero: Friend) {
        if blinks(self.time) {
            self.pen.shape(
                &[(16.0, 5.0), (30.0, 1.0), (30.0, 10.0), (16.0, 8.0)],
                AMBER.alpha(0.7),
            );
        }
        self.pen.rect((5.0, 9.0, 11.0, 14.0), OUTLINE);
        for (row, ink) in [WHITE, RED, WHITE, RED].into_iter().enumerate() {
            self.pen.rect((6.0, 10.0 + 3.0 * row as f64, 9.0, 3.0), ink);
        }
        self.pen.rect((4.0, 3.0, 13.0, 7.0), OUTLINE);
        let light = if blinks(self.time) { WHITE } else { WARM };
        self.pen.rect((5.0, 4.0, 11.0, 5.0), light);
        self.pen.rect((7.0, 1.0, 7.0, 2.0), RED);
        self.asleep(hero, (32.0, 18.0));
        self.snore((39.0, 11.0), INK);
    }

    /// Звёзды не сосчитать, а вишен три.
    fn lost_count(&mut self, author: Friend) {
        self.pen.rect((0.0, 0.0, 18.0, TALL), NIGHT[1]);
        for i in 0..9 {
            let i = f64::from(i);
            let (x, y) = (2.0 + (i * 7.0) % 15.0, 2.0 + (i * 5.0) % 20.0);
            let light = 0.5 + 0.5 * sin(self.time * 3.0 + i * 2.1);
            self.pen.rect((x, y, 2.0, 1.0), WHITE.alpha(light));
        }
        self.face(author, (24.0, 17.0), false);
        let counted = (self.time * 1.4) as usize % 5;
        for (i, at) in [(34.0, 10.0), (42.0, 14.0), (35.0, 20.0)]
            .into_iter()
            .enumerate()
        {
            if i < counted {
                self.cherry(at);
            }
        }
    }

    /// Четыре маяка горят по очереди, каждый своим светом.
    fn four_beacons(&mut self) {
        let now = (self.time * 1.1) as usize % 4;
        for (i, hue) in [RED, AMBER, BLUE, WHITE].into_iter().enumerate() {
            let x = 6.0 + 12.0 * i as f64;
            if i == now {
                let halo = if hue == WHITE { LIGHT } else { hue };
                self.ball((x, 9.0), 6.0, halo.alpha(0.6));
            }
            self.pen.rect((x - 2.0, 13.0, 4.0, 9.0), OUTLINE);
            self.pen.rect((x - 1.0, 13.0, 2.0, 8.0), STEEL);
            self.pen.rect((x - 4.0, 5.0, 8.0, 9.0), OUTLINE);
            let ink = if i == now { hue } else { hue.darkened(0.45) };
            self.pen.rect((x - 3.0, 6.0, 6.0, 7.0), ink);
        }
    }

    /// «Это просто ветер». А в темноте похрапывает кто-то большой.
    fn big_snore(&mut self, hero: Friend) {
        const BIG: Rgba = c(0x3B334D);
        self.pen.rect((0.0, 0.0, WIDE, TALL), c(0x1B1724));
        let high = 9.0 + f64::from(round(1.2 * sin(self.time * 1.6)));
        self.pen.rect((18.0, high, 26.0, TALL - high), BIG);
        for x in [22.0, 40.0] {
            self.peak((x, high - 6.0), (4.0, 7.0), BIG);
        }
        for x in [23.0, 34.0] {
            self.pen.rect((x, high + 6.0, 5.0, 1.0), AMBER);
            self.pen.rect((x - 1.0, high + 5.0, 1.0, 1.0), AMBER);
            self.pen.rect((x + 5.0, high + 5.0, 1.0, 1.0), AMBER);
        }
        self.pen.rect((30.0, high + 9.0, 2.0, 1.0), HEART);
        self.face(hero, (8.0, 18.0), false);
        self.snore((40.0, 7.0), LIGHT);
    }

    /// Фонарь горит, и на его огонёк кто-то идёт домой.
    fn light_for_home(&mut self, hero: Friend) {
        self.night();
        self.pen.rect((0.0, 21.0, WIDE, 3.0), EARTH);
        self.glow((8.0, 8.0), 8.0, WARM, 0.6 + 0.08 * sin(self.time * 3.0));
        self.pen.rect((7.0, 12.0, 2.0, 9.0), WOOD);
        self.lamp((8.0, 8.0));
        let way = (self.time * 0.22) % 1.0;
        let x = 43.0 - 23.0 * way;
        for i in 0..6 {
            let dot = 18.0 + 5.0 * f64::from(i);
            let light = if dot > x { 0.9 } else { 0.35 };
            self.pen.rect((dot, 22.0, 2.0, 1.0), AMBER.alpha(light));
        }
        let step = sin(self.time * 9.0).max(0.0);
        self.face(hero, (x, 16.0 - step), false);
    }

    /// Ещё одна записка спрятана на облаке. Достанешь?
    fn note_in_the_sky(&mut self) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), c(0x86AEDB));
        self.pen
            .rect((0.0, TALL / 2.0, WIDE, TALL / 2.0), c(0xA3C5E6));
        let sway = f64::from(round(sin(self.time * 1.5)));
        self.cloud((34.0, 15.0 + sway), 5.0);
        self.pen.rect((29.0, 2.0 + sway, 10.0, 9.0), OUTLINE);
        self.pen.rect((30.0, 3.0 + sway, 8.0, 7.0), PAPER);
        for (down, wide) in [(5.0, 6.0), (7.0, 4.0)] {
            self.pen.rect((31.0, down + sway, wide, 1.0), INK);
        }
        let hop = f64::from(round(5.0 * sin(self.time * 2.6).max(0.0)));
        let (look, _) = self.you;
        self.tiny((11.0, 18.0 - hop), look.fur(), OUTLINE, RED);
    }

    /// Семеро отзываются по очереди. А восьмой откуда?
    fn one_too_many(&mut self, home: i64) {
        let now = (self.time * 2.6) as usize % 10;
        let spot = |i: usize| (6.0 + 12.0 * (i % 4) as f64, 6.0 + 12.0 * (i / 4) as f64);
        for i in 0..LANDS.len() {
            self.face(Friend::at_seat(home, i), spot(i), i == now);
        }
        let (x, y) = spot(LANDS.len());
        let fur = member(home, seat((twin_land(home), home))).fur();
        let light = 0.7 + 0.3 * sin(self.time * 7.0);
        let inks = [fur, RED, SHADE];
        self.pen.0.aside(Vec2::new(x, y), |canvas| {
            head(canvas, inks, now == LANDS.len(), light)
        });
    }

    /// Чёрные крапинки в камне — это уголь.
    fn hidden_coal(&mut self) {
        let turn = (self.time * 1.4) % 1.0;
        let hits = turn < 0.25;
        self.pen.rect((27.0, 3.0, 19.0, 19.0), OUTLINE);
        self.pen.rect((28.0, 4.0, 17.0, 17.0), STEEL);
        self.pen.rect((28.0, 19.0, 17.0, 2.0), c(0x6E7886));
        for (x, y) in [
            (30.0, 7.0),
            (37.0, 5.0),
            (41.0, 11.0),
            (33.0, 13.0),
            (38.0, 16.0),
        ] {
            self.pen.rect((x, y, 3.0, 3.0), COAL);
            self.pen.rect((x, y, 1.0, 1.0), c(0x5A5666));
        }
        let (right, down) = if hits { (2.0, 2.0) } else { (0.0, 0.0) };
        self.pick((15.0 + right, 20.0 + down));
        if hits {
            for (x, y) in [(25.0, 6.0), (24.0, 3.0), (26.0, 15.0)] {
                self.pen.rect((x, y, 1.0, 2.0), AMBER);
            }
        }
    }

    /// Котик подпрыгнул — и тень за ним, чуть позже.
    fn copying(&mut self, author: Friend) {
        let jump = |time: f64| f64::from(round(8.0 * sin(time * 3.2).max(0.0)));
        let (now, late) = (jump(self.time), jump(self.time - 0.5));
        self.pen.rect((2.0, 23.0, 44.0, 1.0), INK.alpha(0.5));
        self.face(author, (13.0, 17.0 - now), now > 4.0);
        self.shadow((35.0, 17.0 - late));
    }

    /// На чертеже сами собой появляются усы.
    fn drawn_whiskers(&mut self) {
        const LINE: Rgba = c(0xE8F2FF);
        self.pen.rect((2.0, 0.0, 44.0, TALL), OUTLINE);
        self.pen.rect((3.0, 1.0, 42.0, 22.0), c(0x2F5C8F));
        for i in 1..7 {
            let x = 3.0 + 6.0 * f64::from(i);
            self.pen.rect((x, 1.0, 1.0, 22.0), c(0x3C6BA0));
        }
        for i in 1..4 {
            let y = 1.0 + 6.0 * f64::from(i);
            self.pen.rect((3.0, y, 42.0, 1.0), c(0x3C6BA0));
        }
        let (x, y) = (24.0, 12.0);
        self.pen.arc((x, y), 7.0, (0.0, TAU), 20, 1.5, LINE);
        for left in [-4.0, 2.0] {
            self.pen.rect((x + left, y - 3.0, 2.0, 2.0), LINE);
        }
        self.pen.rect((x - 1.0, y + 1.0, 2.0, 1.0), LINE);
        let drawn = (self.time % 5.0 * 2.5) as usize;
        let hairs = [-1.0, 1.0]
            .into_iter()
            .flat_map(|way| [0.0, 2.0, 4.0].map(|down| (way, down)));
        for (way, down) in hairs.take(drawn) {
            self.pen.line(
                (x + way * 4.0, y + 1.0 + down * 0.6),
                (x + way * 15.0, y - 1.0 + down * 1.6),
                1.3,
                AMBER,
            );
        }
    }

    /// Пирог ещё дымится.
    fn tasty_pie(&mut self, hero: Friend) {
        for i in 0..3 {
            let share = (self.time * 0.5 + f64::from(i) / 3.0) % 1.0;
            let x = 7.0 + 5.0 * f64::from(i) + f64::from(round(sin(share * TAU)));
            let y = 11.0 - f64::from(round(9.0 * share));
            self.pen
                .rect((x, y, 2.0, 2.0), STEEL.alpha(0.8 * (1.0 - share)));
        }
        self.pen.rect((2.0, 13.0, 21.0, 6.0), OUTLINE);
        self.pen.rect((4.0, 18.0, 17.0, 5.0), OUTLINE);
        self.pen.rect((3.0, 14.0, 19.0, 4.0), c(0xE8AE60));
        for i in 0..5 {
            self.pen
                .rect((4.0 + 4.0 * f64::from(i), 15.0, 2.0, 2.0), RED);
        }
        self.pen.rect((5.0, 18.0, 15.0, 4.0), c(0xB9773F));
        self.face(hero, (39.0, 17.0), self.time % 1.2 < 0.5);
        let grown = i32::from(self.time % 1.2 < 0.3);
        self.heart((29.0, 3.0), grown, HEART);
    }

    /// Тяжело копать — вот вишня, а вот и лежанка.
    fn cherry_or_bed(&mut self, author: Friend) {
        self.cherry((5.0, 18.0));
        self.cherry((12.0, 15.0));
        self.pen.rect((20.0, 10.0, 3.0, 13.0), OUTLINE);
        self.pen.rect((20.0, 17.0, 27.0, 5.0), OUTLINE);
        self.pen.rect((21.0, 18.0, 25.0, 3.0), WOOD);
        self.pen.rect((44.0, 14.0, 3.0, 9.0), OUTLINE);
        self.pen.rect((23.0, 15.0, 9.0, 3.0), WHITE);
        self.asleep(author, (28.0, 13.0));
        let breath = f64::from(round(0.6 + 0.6 * sin(self.time * 1.8)));
        self.pen
            .rect((32.0, 13.0 - breath, 13.0, 6.0 + breath), OUTLINE);
        self.pen
            .rect((33.0, 14.0 - breath, 11.0, 4.0 + breath), BLUE);
        self.snore((35.0, 7.0), INK);
    }

    /// Загорелись все дуги — и выходит Радужный кот.
    fn rainbow_walk(&mut self) {
        let hues = ARCS;
        let turn = self.time % 5.0;
        let lit = (turn * 3.0) as usize;
        for (i, hue) in hues.into_iter().enumerate() {
            let ink = if i < lit { hue } else { PALE };
            let radius = 22.0 - 2.0 * i as f64;
            self.pen.arc((24.0, 23.0), radius, (PI, TAU), 28, 2.0, ink);
        }
        if lit > hues.len() {
            let hue = hues[(self.time * 6.0) as usize % hues.len()];
            self.tiny((24.0, 18.0), hue, OUTLINE, WHITE);
        }
    }

    /// Под маской — заигравшийся котик. Отбил звёздочку — вспомнил, как его зовут.
    fn forgotten_name(&mut self) {
        let turn = self.time % 4.0;
        let (look, _) = self.you;
        self.tiny((7.0, 17.0), look.fur(), OUTLINE, RED);
        let at = (38.0, 17.0);
        if turn < 1.6 {
            self.tiny(at, COAL, WHITE, COAL);
            self.pen.rect((35.0, 14.0, 7.0, 1.0), RED);
            let (x, y) = (14.0 + 17.0 * turn / 1.6, 14.0);
            let x = f64::from(round(x));
            if (self.time * 9.0) as usize % 2 == 0 {
                self.pen.rect((x, y + 2.0, 5.0, 1.0), INK);
                self.pen.rect((x + 2.0, y, 1.0, 5.0), INK);
            } else {
                for i in 0..5 {
                    let i = f64::from(i);
                    self.pen.rect((x + i, y + i, 1.0, 1.0), INK);
                    self.pen.rect((x + 4.0 - i, y + i, 1.0, 1.0), INK);
                }
            }
        } else {
            self.tiny(at, FISH, OUTLINE, BLUE);
            let grown = i32::from(turn % 0.8 < 0.3);
            self.heart((26.0, 5.0), grown, HEART);
        }
    }

    /// Тень несла рыбку, звякнул колокольчик — и она её выронила.
    fn fish_thief(&mut self) {
        let turn = self.time % 4.4;
        let rings = (1.6..2.6).contains(&turn);
        let swing = if rings { sin(self.time * 22.0) } else { 0.0 };
        self.bell((40.0 + f64::from(round(1.4 * swing)), 2.0));
        let x = if turn < 1.6 {
            6.0 + 12.0 * turn / 1.6
        } else {
            18.0 - 13.0 * ((turn - 1.6) / 1.2).min(1.0)
        };
        let x = f64::from(round(x));
        let fish = if turn < 1.6 {
            (x + 9.0, 17.0)
        } else {
            (27.0, 20.0)
        };
        self.fish(fish, 1.0, FISH);
        self.shadow((x, 17.0));
        self.pen.rect((2.0, 23.0, 44.0, 1.0), INK.alpha(0.5));
    }

    /// Три шишки — и червяк наш.
    fn three_cones(&mut self) {
        const CONE: Rgba = c(0x9A6340);
        self.pen.rect((0.0, 18.0, WIDE, 6.0), EARTH);
        self.pen.rect((0.0, 18.0, WIDE, 1.0), LEAF);
        let eaten = (self.time * 0.9) as usize % 5;
        for i in eaten.min(3)..3 {
            let (x, y) = (29.0 + 7.0 * i as f64, 13.0);
            self.pen.rect((x, y - 6.0, 1.0, 3.0), LEAF);
            self.ball((x, y), 4.0, OUTLINE);
            self.ball((x, y), 3.0, CONE);
            for (left, down) in [(-2.0, -1.0), (0.0, -1.0), (-1.0, 1.0), (1.0, 1.0)] {
                self.pen
                    .rect((x + left, y + down, 1.0, 1.0), CONE.lightened(0.4));
            }
        }
        self.crawler((6.0, 14.0), 5);
        if eaten > 2 {
            self.heart((34.0, 6.0), i32::from(eaten == 3), HEART);
        }
    }

    /// Двух рыбок поймали, две остались — а назавтра их снова четыре.
    fn half_the_fish(&mut self) {
        self.pen.rect((0.0, 3.0, WIDE, 21.0), c(0x4E9CC4));
        for i in 0..6 {
            let x = 8.0 * f64::from(i) + f64::from(round(2.0 + 2.0 * sin(self.time * 2.0)));
            self.pen.rect((x, 3.0, 4.0, 1.0), c(0xBFE3F2));
        }
        let turn = self.time % 5.0;
        for (i, (x, y, way)) in [
            (12.0, 10.0, 1.0),
            (35.0, 9.0, -1.0),
            (16.0, 19.0, 1.0),
            (37.0, 18.0, -1.0),
        ]
        .into_iter()
        .enumerate()
        {
            let sway = f64::from(round(1.5 * sin(self.time * 1.7 + i as f64)));
            // Вторые две: была, поймали, наутро вернулась.
            let light = match i {
                0 | 1 => 1.0,
                _ if turn < 1.5 => 1.0,
                _ if turn < 3.0 => 0.15,
                _ => ((turn - 3.0) / 0.8).clamp(0.15, 1.0),
            };
            let ink = if i % 2 == 0 { FISH } else { WARM };
            self.fish((x + sway, y), way, ink.alpha(light));
        }
    }

    /// Ракета улетает с фонарями, а прилетают рыбка и письмо.
    fn sent_rocket(&mut self, hero: Friend) {
        let turn = self.time % 4.4;
        self.face(hero, (6.0, 17.0), turn > 2.4);
        let high = 3.0 - f64::from(round(3.0 * (turn / 1.4).min(1.0)));
        let x = 20.0;
        self.pen.rect((x - 4.0, high + 1.0, 8.0, 14.0), OUTLINE);
        self.pen.rect((x - 6.0, high + 9.0, 12.0, 6.0), OUTLINE);
        self.pen.rect((x - 2.0, high, 4.0, 2.0), OUTLINE);
        self.pen.rect((x - 5.0, high + 10.0, 10.0, 4.0), RED);
        self.pen.rect((x - 3.0, high + 2.0, 6.0, 12.0), FISH);
        self.pen.rect((x - 1.0, high + 1.0, 2.0, 1.0), RED);
        self.pen.rect((x - 1.0, high + 5.0, 2.0, 3.0), WARM);
        let long = 3.0 + f64::from(round(1.5 + 1.5 * sin(self.time * 17.0)));
        self.pen.rect((x - 1.0, high + 15.0, 2.0, long), AMBER);
        if turn > 2.0 {
            let at = Vec2::new(31.0, 0.0);
            self.pen.0.aside(at, |canvas| Envelope::Lore.icon(canvas));
            self.fish((38.0, 19.0), -1.0, FISH);
        }
    }

    /// Сад, червяк и печка: одно греет другое.
    fn whole_chain(&mut self) {
        let now = (self.time * 1.6) as usize % 3;
        self.pen.rect((5.0, 13.0, 4.0, 10.0), OUTLINE);
        self.pen.rect((6.0, 13.0, 2.0, 9.0), WOOD);
        self.ball((7.0, 8.0), 7.0, OUTLINE);
        self.ball((7.0, 8.0), 6.0, LEAF);
        for (x, y) in [(4.0, 6.0), (9.0, 5.0), (7.0, 10.0)] {
            self.pen.rect((x, y, 2.0, 2.0), RED);
        }
        self.crawler((23.0, 16.0), 3);
        self.pen.rect((39.0, 7.0, 9.0, 16.0), OUTLINE);
        self.pen.rect((40.0, 8.0, 7.0, 14.0), c(0x9E5A52));
        let fire = if self.time % 0.4 < 0.2 { AMBER } else { FISH };
        self.pen.rect((41.0, 15.0, 5.0, 5.0), OUTLINE);
        self.pen.rect((42.0, 16.0, 3.0, 4.0), fire);
        for (i, x) in [14.0, 32.0].into_iter().enumerate() {
            let ink = if i < now { RED } else { PALE };
            self.onward((x, 12.0), ink);
        }
    }

    /// Каракули: о чём эта записка, расскажут только слова.
    fn scribbles(&mut self) {
        for (row, wide) in [36.0, 30.0, 38.0, 20.0].into_iter().enumerate() {
            let y = 4.0 + 5.0 * row as f64;
            for i in 0..(wide / 3.0) as i32 {
                let i = f64::from(i);
                let up = f64::from(round(sin(self.time * 2.0 + i * 1.3 + row as f64)));
                self.pen.rect((5.0 + 3.0 * i, y - up, 3.0, 1.0), INK);
            }
        }
    }

    // ---------------------------------------------------------------- ГДЕ ИСКАТЬ

    /// Над терминалом прыгает конверт.
    fn envelope_above(&mut self) {
        self.pen.rect((14.0, 13.0, 20.0, 11.0), OUTLINE);
        self.pen.rect((15.0, 14.0, 18.0, 9.0), STEEL);
        self.pen.rect((17.0, 15.0, 14.0, 6.0), c(0x12302C));
        let wide = 2.0 + f64::from(round(4.0 * (self.time * 0.7 % 1.0)));
        self.pen.rect((18.0, 16.0, wide * 2.0, 1.0), CRYSTAL);
        self.pen.rect((18.0, 18.0, wide, 1.0), CRYSTAL);
        let hop = f64::from(round(1.0 + sin(self.time * 4.0)));
        self.pen.0.aside(Vec2::new(17.0, hop - 2.0), |canvas| {
            Envelope::Lore.icon(canvas)
        });
    }

    /// У тени — шкатулка, а в ней листочек.
    fn box_of_a_shadow(&mut self) {
        let hop = f64::from(round(1.0 + sin(self.time * 3.0)));
        self.shadow((10.0, 17.0 - hop));
        self.pen.rect((27.0, 2.0 + hop, 11.0, 12.0), OUTLINE);
        self.pen.rect((28.0, 3.0 + hop, 9.0, 11.0), PAPER);
        for down in [5.0, 7.0] {
            self.pen.rect((30.0, down + hop, 5.0, 1.0), INK);
        }
        self.pen.rect((23.0, 12.0, 19.0, 11.0), OUTLINE);
        self.pen.rect((24.0, 13.0, 17.0, 9.0), SHADE);
        self.pen.rect((24.0, 15.0, 17.0, 1.0), OUTLINE);
        self.pen.rect((31.0, 14.0, 3.0, 4.0), AMBER);
    }
}

#[cfg(test)]
mod tests {
    use super::super::draw_scrap;
    use super::*;
    use crate::{canvas::Canvas, cat::Look, lore::NOTE_KINDS, pixels::Image};
    use alloc::{collections::BTreeSet, vec::Vec};

    /// Вокруг листочка столько пустых точек: если рисунок вылезет, краска окажется там.
    const AROUND: i32 = 12;

    fn image(scrap: Scrap, time: f64) -> Image {
        let mut canvas = Canvas::default();
        draw_scrap(&mut canvas, scrap, 7, (Look(4214), None), time);
        let mut image = Image::new(SCRAP.0 + 2 * AROUND, SCRAP.1 + 2 * AROUND);
        image.play(&canvas.list, AROUND);
        image
    }

    fn all() -> impl Iterator<Item = Scrap> {
        let notes = (0..NOTE_KINDS).map(|words| {
            Scrap::Note(Some(Gist {
                words,
                author: words % 7,
                hero: (words + 3) % 7,
            }))
        });
        notes.chain([Scrap::Note(None), Scrap::NoLetters, Scrap::NoNotes])
    }

    /// У каждой записки свой рисунок, живой и не больше листочка. Написали новую записку — к ней нужен и новый рисунок.
    #[test]
    fn every_note_has_its_own_picture() {
        let mut seen = BTreeSet::new();
        for scrap in all() {
            let frames: Vec<Image> = (0..50)
                .map(|step| image(scrap, f64::from(step) * 0.1))
                .collect();
            for (step, picture) in frames.iter().enumerate() {
                let pixels = picture.pixels.iter().enumerate();
                let painted = pixels.filter(|(_, [.., light])| *light > 0);
                let out: Vec<(i32, i32)> = painted
                    .map(|(i, _)| (i as i32 % picture.width, i as i32 / picture.width))
                    .map(|(x, y)| (x - AROUND, y - AROUND))
                    .filter(|&(x, y)| !(0..SCRAP.0).contains(&x) || !(0..SCRAP.1).contains(&y))
                    .collect();
                let few = &out[..out.len().min(4)];
                assert!(out.is_empty(), "{scrap:?}, {step}: {few:?}");
            }
            let pairs = frames.windows(2);
            let moves = pairs.filter(|pair| pair[0].pixels != pair[1].pixels);
            assert!(moves.count() > 4, "{scrap:?}: стоит");
            let first = frames[0].pixels.clone();
            assert!(seen.insert(first), "{scrap:?}: такой уже был");
        }
    }
}
