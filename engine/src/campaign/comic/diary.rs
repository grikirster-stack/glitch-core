//! Дневник Первой семёрки картинками (docs/adr/0039-answer-me.md, шестьдесят седьмой проход): по одной на главу. Текст главы сид дома
//! выбирает из трёх, а картинка годится для любого: на ней то, о чём говорят все три.
//!
//! Котики те же, что и в [письмах](super::letter), а двойник — у того, у кого он в этом доме и завёлся.

use super::{
    c,
    letter::{reach, seat, Who},
    stands, Note, Shot, AMBER, EARTH, EVENING, FRAME, GROUND, KNOCKS, LIGHT, NIGHT, OUTLINE, PAWS,
    TALL, WARM, WHITE, WIDE, WOOD, WOOD_DARK,
};
use crate::{
    cat::{self, Gesture, Mood, Outfit, Pose},
    catalog::Rgba,
    echo::{song::SCALE, tone},
    lore::twin_land,
    math::{ease_out, round, sin, Vec2},
    rainbow,
    reactions::Face,
    seven::{BELL_DO, LANDS},
    sound::Sound,
    telescope::clearing::{badge, member},
};
use core::f64::consts::{FRAC_PI_2, PI, TAU};

/// Чьё письмо кто напишет: так в семёрке находят, кто есть кто.
const LAMPLIGHTER: u8 = 0;
const HEALER: u8 = 1;
const MAKER: u8 = 2;
const RINGER: u8 = 4;
const LEADER: u8 = 5;
const MINER: u8 = 6;

const ROSY: [Rgba; 4] = [c(0xD48FA4), c(0xDFA3AD), c(0xEBBBB5), c(0xF4D3BF)];
const DAWN: [Rgba; 4] = [c(0x3A3560), c(0x7A5480), c(0xD98A78), c(0xF3C48C)];
const MEADOW: Rgba = c(0x86A955);
const SOIL: Rgba = c(0x8A6050);
const PINK: Rgba = c(0xF2A9C0);
const MINT: Rgba = c(0x76F1CF);
const RED: Rgba = c(0xE0504A);
const ARCS: [Rgba; 6] = [
    c(0xFF5A5A),
    c(0xFFD24A),
    c(0x6BE07A),
    c(0x5CE0E6),
    c(0x5C8BFF),
    c(0xD873F0),
];

/// Сигнал семёрки: когда звенит каждый звоночек и когда отвечают. Два коротких и длинный.
const CALL: [f64; 3] = [0.3, 0.8, 1.3];
const REPLY: f64 = 2.1;
const BELLS: [Note; 6] = [
    (CALL[0], Sound::KnockDing, -9.0, BELL_DO),
    (CALL[1], Sound::KnockDing, -9.0, BELL_DO),
    (CALL[2], Sound::KnockDong, -9.0, BELL_DO),
    (CALL[0] + REPLY, Sound::KnockDing, -12.0, BELL_DO * 1.5),
    (CALL[1] + REPLY, Sound::KnockDing, -12.0, BELL_DO * 1.5),
    (CALL[2] + REPLY, Sound::KnockDong, -12.0, BELL_DO * 1.5),
];

/// Что слышно у картинки этой главы. Пусто — она молчит.
pub(super) fn notes(chapter: u8) -> &'static [Note] {
    match chapter {
        1 => &BELLS,
        2 | 6 => &[(0.5, Sound::DoppelWhisper, -14.0, 1.0)],
        3 => &[
            (0.3, Sound::CatMeow, -14.0, 1.0),
            (0.3 + LATE, Sound::CatMeow, -18.0, 0.8),
        ],
        7 => &[(0.2, Sound::Power, -14.0, 1.0)],
        8 => &KNOCKS,
        _ => &[],
    }
}

/// На сколько двойник опаздывает.
const LATE: f64 = 0.5;

impl Shot<'_, '_> {
    pub(super) fn draw_diary(&mut self, chapter: u8, home: i64) {
        match chapter {
            0 => self.camp(home),
            1 => self.signal(home),
            2 => self.first_night(home),
            3 => self.eighth(home),
            4 => self.quarrel(home),
            5 => self.blueprint(home),
            6 => self.vents(home),
            7 => self.rainbow_night(home),
            _ => self.farewell(home),
        }
    }

    /// Луг и дерево в цвету.
    fn meadow(&mut self) {
        self.ground(GROUND, SOIL, MEADOW);
    }

    /// Фонарь на столбе: `low` — где столб стоит.
    fn lantern(&mut self, (x, low): (f64, f64), radius: f64) {
        let light = 0.55 + 0.06 * sin(self.time * 3.0);
        self.glow((x + 0.5, low - 23.0), radius, c(0xFFC36B), light);
        self.pen.rect((x - 1.0, low - 20.0, 3.0, 20.0), OUTLINE);
        self.pen.rect((x, low - 20.0, 1.0, 20.0), WOOD);
        self.pen.rect((x - 4.0, low - 28.0, 9.0, 10.0), OUTLINE);
        self.pen.rect((x - 3.0, low - 27.0, 7.0, 8.0), WARM);
        self.pen.rect((x - 1.0, low - 25.0, 3.0, 4.0), WHITE);
        self.pen.rect((x - 3.0, low - 30.0, 7.0, 2.0), OUTLINE);
    }

    // ---------------------------------------------------------------- ГЛАВЫ

    /// Розовое небо, полосатая луна, фонарь — и семь лежанок в ряд.
    fn camp(&mut self, home: i64) {
        self.sky(ROSY);
        let moon = (80.0, 13.0);
        self.ball(moon, 9.0, c(0xF0D6BC));
        for (y, half) in [(-5.0, 7.0), (0.0, 9.0), (5.0, 7.0)] {
            self.pen
                .rect((moon.0 - half, moon.1 + y, half * 2.0, 2.0), c(0xCF9392));
        }
        for (x, radius) in [(44.0, 16.0), (74.0, 20.0)] {
            self.ball((x, 56.0), radius, c(0xCF9AA0));
        }
        self.meadow();
        // Сакура осыпается.
        self.pen.rect((11.0, 24.0, 5.0, 27.0), WOOD_DARK);
        self.pen.rect((8.0, 47.0, 11.0, 4.0), WOOD_DARK);
        for (x, y, radius) in [(5.0, 18.0, 9.0), (22.0, 17.0, 9.0), (13.0, 10.0, 10.0)] {
            self.ball((x, y + 2.0), radius, c(0xD9839F));
            self.ball((x - 1.0, y), radius - 1.0, PINK);
        }
        for i in 0..7 {
            let i = f64::from(i);
            let fall = (i * 9.0 + self.time * 7.0) % 32.0;
            let x = 4.0 + (i * 11.0) % 34.0 + 3.0 * sin(self.time * 1.5 + i);
            self.pen.rect((x, 20.0 + fall, 2.0, 1.0), c(0xFCE1E8));
        }
        self.lantern((60.0, 42.0), 22.0);
        for seat in 0..LANDS.len() {
            let i = seat as f64;
            let x = 31.0 + 10.0 * i;
            let hue = tone(SCALE[seat]);
            let hop = f64::from(round(sin(self.time * 4.0 - i * 0.9).max(0.0) * 2.0));
            self.tiny((x, 43.0 - hop), member(home, seat).fur(), OUTLINE, hue);
            self.pen.rect((x - 5.0, 47.0, 11.0, 5.0), OUTLINE);
            self.pen.rect((x - 4.0, 48.0, 9.0, 3.0), hue.darkened(0.2));
            self.pen.rect((x - 4.0, 48.0, 9.0, 1.0), hue.lightened(0.3));
        }
    }

    /// «Я здесь, отзовись!» Один звенит два раза коротко и один раз длинно, а с другого холма отвечают.
    fn signal(&mut self, home: i64) {
        self.sky(EVENING);
        self.stars();
        self.ball((14.0, 68.0), 24.0, c(0x5E6B4E));
        self.ball((83.0, 68.0), 24.0, c(0x5E6B4E));
        self.ball((48.0, 92.0), 42.0, c(0x4B5744));
        let beat = self.time % 5.4;
        let is_reply = beat >= CALL[0] + REPLY - 0.1;
        let since = if is_reply { beat - REPLY } else { beat };
        let hue = if is_reply { MINT } else { AMBER };
        // Сигнал по полоскам: короткая, короткая, длинная.
        for (at, (left, wide)) in CALL
            .into_iter()
            .zip([(25.0, 7.0), (37.0, 7.0), (49.0, 24.0)])
        {
            self.pen.rect((left - 1.0, 7.0, wide + 2.0, 8.0), OUTLINE);
            self.pen.rect((left, 8.0, wide, 6.0), c(0x3A3556));
            if since >= at {
                self.pen.rect((left, 8.0, wide, 6.0), hue);
                self.pen.rect((left, 8.0, wide, 2.0), WHITE.alpha(0.5));
            }
        }
        for (land, x, way, rings) in [(RINGER, 15.0, 1, !is_reply), (MAKER, 82.0, -1, is_reply)] {
            let hit = CALL.into_iter().rev().find(|&at| since >= at);
            let age = hit.map_or(9.0, |at| since - at);
            let sway = if rings && age < 0.4 { 1.0 } else { 0.0 };
            let bell = (x + 12.0 * f64::from(way) + sway, 24.0);
            if rings && age < 0.5 {
                let radius = 7.0 + 14.0 * age;
                let light = 0.8 - age * 1.5;
                self.pen.arc(
                    (bell.0 + 0.5, 28.0),
                    radius,
                    (0.0, TAU),
                    20,
                    1.5,
                    hue.alpha(light),
                );
            }
            let face = rings.then_some(Face::Sing);
            let pose = stands(way, self.time);
            self.seeker((land, home), (x, 47.0), &pose, reach(9.0, -9.0), face);
            self.bell(bell);
        }
    }

    /// Темно, а у фонаря светло. Тени смотрят, но ближе не идут.
    fn first_night(&mut self, home: i64) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), c(0x0F1226));
        self.stars();
        self.ground(GROUND, c(0x1B1D2C), c(0x2C3B36));
        self.lantern((48.0, GROUND), 40.0);
        self.pen.rect((18.0, GROUND, 60.0, 2.0), c(0x6E8A52));
        for (i, (x, way)) in [(6.0, 1.0), (91.0, -1.0), (80.0, -1.0)]
            .into_iter()
            .enumerate()
        {
            let i = i as f64;
            // Подойдёт — и тут же назад.
            let steps = (sin(self.time * 1.1 + i * 2.0)).max(0.0) * 4.0;
            let x = x + way * f64::from(round(steps));
            let low = GROUND + 1.0 - if i > 1.0 { 7.0 } else { 0.0 };
            self.shade((x, low), (self.time + i * 1.3) % 3.3 < 0.14);
        }
        let time = self.time;
        self.seeker(
            (HEALER, home),
            (33.0, GROUND + 1.0),
            &stands(-1, time),
            Gesture::None,
            Some(Face::Wow),
        );
        let pose = stands(1, time);
        let wave = reach(9.0, -6.0 - sin(time * 6.0));
        self.seeker((LAMPLIGHTER, home), (64.0, GROUND + 1.0), &pose, wave, None);
    }

    /// Нас семеро, а отозвались восемь. Двойник повторяет за своим котиком и опаздывает.
    fn eighth(&mut self, home: i64) {
        self.sky(ROSY);
        for (x, radius) in [(20.0, 18.0), (78.0, 22.0)] {
            self.ball((x, 58.0), radius, c(0xCF9AA0));
        }
        self.meadow();
        // Семь звоночков — и ещё один.
        for i in 0..8 {
            let x = 15.0 + 9.0 * f64::from(i);
            let is_extra = i == 7;
            let hue = if is_extra {
                c(0x4A3E6E)
            } else {
                tone(SCALE[i as usize])
            };
            let low = if is_extra && self.time % 1.0 < 0.5 {
                1.0
            } else {
                0.0
            };
            self.pen.rect((x - 3.0, 4.0 + low, 7.0, 7.0), OUTLINE);
            self.pen.rect((x - 2.0, 5.0 + low, 5.0, 5.0), hue);
            self.pen.rect((x - 2.0, 5.0 + low, 2.0, 1.0), WHITE);
            if is_extra {
                self.pen.rect((x - 1.0, 7.0 + low, 1.0, 1.0), RED);
                self.pen.rect((x + 1.0, 7.0 + low, 1.0, 1.0), RED);
            }
        }
        let who = (twin_land(home), home);
        let raises = |time: f64| match time % 2.4 {
            turn if turn < 1.3 => reach(9.0, -6.0 - sin(turn * 9.0)),
            _ => Gesture::None,
        };
        let now = self.time;
        let low = GROUND + 1.0;
        let face = Some(Face::Wow);
        self.seeker(who, (31.0, low), &stands(1, now), raises(now), face);
        let late = (now - LATE).max(0.0);
        self.double(who, (66.0, low), &stands(-1, now), raises(late));
        self.question((49.0, 29.0), AMBER);
    }

    /// Двойник: та же шёрстка и одёжка, а глаза красные.
    fn double(&mut self, who: Who, (x, low): (f64, f64), pose: &Pose, gesture: Gesture) {
        let seat = seat(who);
        let (look, hue) = (member(who.1, seat), tone(SCALE[seat]));
        let mood = Mood {
            tint: Some((c(0x2A2146), 0.25)),
            impostor: Some(sin(self.time * 5.0) > -0.3),
            ..Mood::default()
        };
        let outfit = Outfit::of(LANDS[seat]);
        self.pen.0.aside(Vec2::new(x, low - PAWS), |canvas| {
            cat::draw_clothed(canvas, look, pose, &mood, &outfit, (None, None), gesture);
            badge(canvas, pose, hue.darkened(0.3));
        });
    }

    /// У костра двое на двое: сперва сердятся, потом мирятся.
    fn quarrel(&mut self, home: i64) {
        self.sky(NIGHT);
        self.stars();
        self.ground(GROUND, c(0x2C2A33), c(0x4C6B4A));
        let light = 0.6 + 0.08 * sin(self.time * 9.0);
        self.glow((48.5, 44.0), 34.0, c(0xFFA24D), light);
        let makes_up = self.time % 6.0 >= 2.0;
        let places = [
            (LEADER, 11.0, 1),
            (MINER, 86.0, -1),
            (HEALER, 28.0, 1),
            (MAKER, 69.0, -1),
        ];
        for (land, x, way) in places {
            let face = makes_up.then_some(Face::Happy);
            let pose = stands(way, self.time + f64::from(land));
            let arm = if makes_up {
                Gesture::None
            } else {
                reach(9.0, -4.0 - 1.5 * sin(self.time * 12.0 + x))
            };
            self.seeker((land, home), (x, GROUND + 1.0), &pose, arm, face);
        }
        // Поленья и огонь.
        self.pen.rect((39.0, 47.0, 20.0, 4.0), OUTLINE);
        self.pen.rect((40.0, 48.0, 18.0, 2.0), WOOD_DARK);
        for (i, ink) in [c(0xE0662E), SPARK, WHITE].into_iter().enumerate() {
            let i = i as f64;
            let high = 16.0 - i * 4.5 + f64::from(round(1.5 * sin(self.time * 11.0 + i * 2.0)));
            let half = 7.0 - i * 2.0;
            self.peak((48.5, 48.0 - high), (half, high), ink);
        }
        if makes_up {
            for (i, x) in [20.0, 76.0].into_iter().enumerate() {
                let rise = f64::from(round(sin(self.time * 2.5 + i as f64 * 1.5) * 1.5));
                self.heart((x, 11.0 - rise));
            }
            return;
        }
        for (x, way) in [(20.0, 1.0), (76.0, -1.0)] {
            self.scribble((x, 9.0), way);
        }
    }

    fn heart(&mut self, (x, y): (f64, f64)) {
        for (grow, ink) in [(1.0, OUTLINE), (0.0, c(0xFF7A95))] {
            for (left, down, wide, tall) in [
                (-5.0, 0.0, 4.0, 4.0),
                (1.0, 0.0, 4.0, 4.0),
                (-5.0, 2.0, 10.0, 3.0),
                (-3.0, 5.0, 6.0, 2.0),
                (-1.0, 7.0, 2.0, 1.0),
            ] {
                self.pen.rect(
                    (
                        x + left - grow,
                        y + down - grow,
                        wide + 2.0 * grow,
                        tall + 2.0 * grow,
                    ),
                    ink,
                );
            }
        }
    }

    /// Каракули вместо сердитых слов.
    fn scribble(&mut self, (x, y): (f64, f64), way: f64) {
        let shake = f64::from(round(sin(self.time * 21.0)));
        let points = [
            (x - 8.0, y + 5.0),
            (x - 5.0, y - 3.0),
            (x - 1.0, y + 5.0),
            (x + 3.0, y - 3.0),
            (x + 7.0, y + 5.0),
        ];
        let points = points.map(|(x, y)| (x + shake * way, y));
        self.pen.path(&points, 4.0, OUTLINE);
        self.pen.path(&points, 2.0, RED);
    }

    /// Чертёж ядра — с усами и хвостом, чтобы было понятнее. Дуги на нём загораются по одной.
    fn blueprint(&mut self, home: i64) {
        self.boards((0.0, 0.0, WIDE, TALL), c(0x7A5040), c(0x664235));
        self.pen.rect((0.0, GROUND, WIDE, TALL), c(0x4E332B));
        self.pen.rect((3.0, 2.0, 66.0, 46.0), OUTLINE);
        self.pen.rect((4.0, 3.0, 64.0, 44.0), c(0x2F5C8F));
        for i in 1..8 {
            self.pen
                .rect((4.0 + 8.0 * f64::from(i), 3.0, 1.0, 44.0), c(0x3C6BA0));
        }
        for i in 1..6 {
            self.pen
                .rect((4.0, 3.0 + 8.0 * f64::from(i), 64.0, 1.0), c(0x3C6BA0));
        }
        let (x, y) = (36.0, 31.0);
        for (i, ink) in ARCS.into_iter().enumerate() {
            let lit = self.time > 0.35 * (i as f64 + 1.0);
            let radius = 13.0 + 2.6 * i as f64;
            let ink = if lit { ink } else { c(0x6E97C4) };
            let wide = if lit { 2.2 } else { 0.8 };
            self.pen
                .arc((x, y), radius, (PI * 1.06, PI * 1.94), 26, wide, ink);
        }
        let line = c(0xE8F2FF);
        self.pen.arc((x, y), 8.0, (0.0, TAU), 24, 1.5, line);
        for way in [-1.0, 1.0] {
            self.pen.path(
                &[
                    (x + way * 7.0, y - 4.0),
                    (x + way * 7.0, y - 10.0),
                    (x + way * 2.5, y - 7.5),
                ],
                1.5,
                line,
            );
            for down in [0.0, 3.0] {
                self.pen.line(
                    (x + way * 4.0, y + 1.0 + down),
                    (x + way * 13.0, y + down * 1.6),
                    1.0,
                    line,
                );
            }
            self.pen
                .rect((x + way * 3.0 - 1.0, y - 2.0, 2.0, 2.0), line);
        }
        self.pen.path(
            &[
                (x + 6.0, y + 6.0),
                (x + 13.0, y + 11.0),
                (x + 20.0, y + 10.0),
                (x + 22.0, y + 5.0),
            ],
            1.5,
            line,
        );
        let sway = sin(self.time * 3.0);
        let pose = stands(-1, self.time);
        self.seeker(
            (MAKER, home),
            (85.0, GROUND + 1.0),
            &pose,
            reach(9.0, -6.0 - sway),
            Some(Face::Happy),
        );
        // Мелок.
        let (x, y) = (72.0, 32.0 - f64::from(round(sway)));
        self.pen.rect((x - 1.0, y - 4.0, 4.0, 9.0), OUTLINE);
        self.pen.rect((x, y - 3.0, 2.0, 7.0), WHITE);
    }

    /// Под лугом вентиляция ведёт к Ядру. Из открытой трубы лезет тень, а закрытую держит решётка.
    fn vents(&mut self, home: i64) {
        const GRASS: f64 = 31.0;
        self.sky([c(0x2B2748), c(0x4A3F6B), c(0x5E4E7A), c(0x7A5480)]);
        self.stars();
        self.pen.rect((0.0, GRASS, WIDE, TALL), EARTH);
        self.pen.rect((0.0, GRASS, WIDE, 2.0), c(0x4C6B4A));
        let breath = 0.55 + 0.16 * sin(self.time * 1.6);
        self.glow((45.0, 60.0), 18.0, c(0xFFB06A), breath);
        const METAL: Rgba = c(0x7C8796);
        const DARK: Rgba = c(0x17141F);
        // Из левой трубы сперва пар, потом ушки.
        let turn = self.time % 4.6;
        let up = f64::from(round(ease_out(((turn - 1.0) / 1.2).clamp(0.0, 1.0)) * 22.0));
        let down = f64::from(round(((turn - 3.8) / 0.6).clamp(0.0, 1.0) * 22.0));
        let is_shut = (2.6..2.75).contains(&turn);
        self.shade((22.0, GRASS + 24.0 - up + down), is_shut);
        for x in [22.0, 64.0] {
            self.pen.rect((x - 9.0, GRASS - 4.0, 18.0, TALL), OUTLINE);
            self.pen.rect((x - 8.0, GRASS - 3.0, 16.0, TALL), METAL);
            self.pen.rect((x - 6.0, GRASS - 3.0, 12.0, TALL), DARK);
            for row in 0..3 {
                let y = GRASS + 4.0 + 9.0 * f64::from(row);
                self.pen.rect((x - 8.0, y, 2.0, 1.0), OUTLINE);
                self.pen.rect((x + 6.0, y, 2.0, 1.0), OUTLINE);
            }
        }
        for i in 0..3 {
            let share = (self.time * 0.6 + f64::from(i) / 3.0) % 1.0;
            let x = 22.0 + 4.0 * sin(share * 5.0 + f64::from(i) * 2.0);
            let ink = WHITE.alpha(0.45 * (1.0 - share));
            self.ball((x, GRASS - 4.0 - 20.0 * share), 2.0 + 3.0 * share, ink);
        }
        // На правой решётка, за ней только глаза.
        for x in [59.0, 67.0] {
            let high = if self.time % 2.9 < 0.14 { 1.0 } else { 4.0 };
            self.pen.rect((x, GRASS - 1.0, 3.0, high), LIGHT);
        }
        for x in [58.0, 62.0, 66.0, 70.0] {
            self.pen.rect((x, GRASS - 3.0, 1.0, 11.0), c(0xC9D3DD));
        }
        for y in [GRASS - 3.0, GRASS + 3.0] {
            self.pen.rect((56.0, y, 16.0, 1.0), c(0xC9D3DD));
        }
        let pose = stands(-1, self.time);
        self.seeker(
            (MINER, home),
            (84.0, GRASS + 1.0),
            &pose,
            reach(9.0, 1.0),
            Some(Face::Happy),
        );
    }

    /// Ядро горит, и вылетел Радужный кот. Тени — врассыпную.
    fn rainbow_night(&mut self, home: i64) {
        self.sky(NIGHT);
        self.stars();
        self.ground(GROUND, c(0x2C2A33), c(0x4C6B4A));
        let core = (48.0, 41.0);
        self.glow(core, 26.0, c(0xFFE0A0), 0.6 + 0.06 * sin(self.time * 4.0));
        for (i, ink) in ARCS.into_iter().enumerate() {
            let way = if i < 3 { -1.0 } else { 1.0 };
            let far = 15.0 + 8.0 * (i % 3) as f64;
            for step in 0..14 {
                let share = f64::from(step) / 13.0;
                let x = core.0 + way * (far * share + 5.0);
                let y = 47.0 - far * 1.7 * share * (1.0 - share) - 4.0 * (1.0 - share);
                let lit = 0.65 + 0.35 * sin(self.time * 5.0 - share * 8.0 + i as f64);
                self.pen.rect((x, y, 2.0, 2.0), ink.alpha(lit));
            }
        }
        self.pen.rect((43.0, 46.0, 11.0, 5.0), OUTLINE);
        self.pen.rect((44.0, 47.0, 9.0, 3.0), c(0x6E7684));
        self.ball(core, 6.0, OUTLINE);
        self.ball(core, 5.0, c(0xFFE9B0));
        self.ball(core, 3.0, WHITE);
        // Тени убегают и тают.
        for (i, (x, way)) in [(20.0, -1.0), (78.0, 1.0)].into_iter().enumerate() {
            let run = (self.time * 0.35 + i as f64 * 0.4) % 1.0;
            let x = x + way * 24.0 * run;
            let hop = (sin(self.time * 9.0 + i as f64)).max(0.0) * 2.0;
            self.shade((x, GROUND + 1.0 - hop), false);
        }
        // Кот летит дугой, за ним шесть цветных полос.
        let spot = |time: f64| {
            let turn = time * 1.3 - 0.6;
            Vec2::new(
                48.0 + 30.0 * sin(turn),
                17.0 - 8.0 * sin(turn * 2.0 + FRAC_PI_2),
            )
        };
        let trail = (0..16).rev().map(|back| {
            let ago = f64::from(back) * 0.07;
            (spot(self.time - ago), ago * 0.6)
        });
        rainbow::trail(self.pen.0, trail);
        let at = spot(self.time).rounded();
        let way = if spot(self.time + 0.05).x() >= spot(self.time).x() {
            1
        } else {
            -1
        };
        let time = self.time;
        self.pen
            .0
            .aside(at, |canvas| rainbow::cat(canvas, way, time));
        // Двое смотрят снизу.
        for (land, x) in [(LEADER, 36.0), (LAMPLIGHTER, 60.0)] {
            let seat = seat((land, home));
            let fur = member(home, seat).fur();
            self.tiny((x, 46.0), fur, OUTLINE, tone(SCALE[seat]));
        }
    }

    /// На рассвете семеро улетают искать, кто стучит. Дневник остаётся тебе, а двойник машет им вслед.
    fn farewell(&mut self, home: i64) {
        self.sky(DAWN);
        self.stars();
        self.glow((48.0, 50.0), 26.0, c(0xFFE0A0), 0.5);
        self.ground(40.0, c(0x4B3640), c(0x6A7F52));
        let warm = 0.5 + 0.14 * sin(self.time * 1.6);
        self.glow((48.0, 62.0), 15.0, c(0xFFB06A), warm);
        self.knocks((48.0, 60.0), 7.0, AMBER);
        for seat in 0..LANDS.len() {
            let aside = (seat as f64 - 3.0) / 3.0;
            let hue = tone(SCALE[seat]);
            let share = ease_out(((self.time - 0.12 * seat as f64) / 2.4).clamp(0.0, 1.0));
            let spot = |share: f64| {
                let (x, y) = (44.0 + aside * 31.0 * share, 36.0 - 29.0 * share);
                (x, y + 9.0 * aside * aside * share)
            };
            for dot in 0..9 {
                let (x, y) = spot(share * f64::from(dot) / 9.0);
                self.pen
                    .rect((x, y, 2.0, 2.0), hue.alpha(0.15 + 0.08 * f64::from(dot)));
            }
            let (x, y) = spot(share);
            let bob = sin(self.time * 2.2 + seat as f64);
            self.tiny((x, y + bob), member(home, seat).fur(), OUTLINE, hue);
        }
        // Терминал с дневником.
        self.pen.rect((6.0, 24.0, 21.0, 17.0), OUTLINE);
        self.pen.rect((7.0, 25.0, 19.0, 15.0), c(0x4A5566));
        self.pen.rect((9.0, 27.0, 15.0, 9.0), c(0x1F3B3A));
        self.pen.rect((10.0, 20.0, 15.0, 10.0), OUTLINE);
        self.pen.rect((11.0, 21.0, 13.0, 8.0), c(0xF6E9C8));
        self.pen.rect((17.0, 21.0, 1.0, 8.0), c(0xB59F78));
        self.pen.rect((12.0, 23.0, 4.0, 1.0), FRAME);
        self.pen.rect((12.0, 25.0, 3.0, 1.0), FRAME);
        self.pen.rect((19.0, 23.0, 2.0, 2.0), RED);
        self.pen.rect((21.0, 23.0, 2.0, 2.0), RED);
        self.pen.rect((20.0, 25.0, 2.0, 1.0), RED);
        let who = (twin_land(home), home);
        let wave = reach(9.0, -7.0 - sin(self.time * 7.0));
        self.double(who, (87.0, 41.0), &stands(-1, self.time), wave);
    }
}

const SPARK: Rgba = c(0xFFC24D);

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lore::{letter_author, Lore, LETTER_COUNT};

    /// Двойник на картинках — у того же котика, что и в самом дневнике.
    #[test]
    fn the_double_follows_its_own_cat() {
        for home in 0..40 {
            let owner = Lore::generate(home, home).impostor;
            assert_eq!(letter_author(twin_land(home)), owner, "{home}");
        }
        assert!((0..40).map(twin_land).all(|land| land < LETTER_COUNT));
    }

    /// Звоночки звенят тем же ритмом, каким стучат снизу.
    #[test]
    fn the_signal_is_two_short_and_one_long() {
        let sounds = notes(1).iter().map(|&(_, sound, ..)| sound);
        let call = [Sound::KnockDing, Sound::KnockDing, Sound::KnockDong];
        assert!(sounds.eq(call.into_iter().chain(call)));
        let gaps = |times: [f64; 3]| [times[1] - times[0], times[2] - times[1]];
        let knocks = KNOCKS.map(|(at, ..)| at);
        for (gap, knock) in gaps(CALL).into_iter().zip(gaps(knocks)) {
            assert!((gap - knock).abs() < 0.01, "{gap} и {knock}");
        }
    }
}
