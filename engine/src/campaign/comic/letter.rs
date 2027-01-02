//! Письма Первой семёрки картинками (docs/adr/0039-answer-me.md, шестьдесят пятый проход). Письмо порвано на три кусочка, и у каждого
//! своя картинка. Нового в ней ничего: то же, что написано, только понятно и тому, кто не читает.
//!
//! Рисуют их про того, кто письмо написал: шёрстка, одёжка и цвет голоса у него те же, что у рощи и в новом мире. Третий кусочек
//! зовёт дальше, и на третьей картинке уже следующий край и тот, кто там ждёт.

use super::{
    blinks, c, curl, page, stands, Note, Shot, AMBER, EARTH, FRAME, FROST, FUR, GROUND, KNOCKS,
    LIGHT, NIGHT, OUTLINE, PAWS, SNOW, TALL, WARM, WHITE, WIDE, WOOD, WOOD_DARK,
};
use crate::{
    canvas::Rect,
    cat::{self, Gesture, Mood, Outfit, Pose, Stance},
    catalog::Rgba,
    echo::{song::SCALE, tone},
    globe,
    math::{ease_out, round, sin, sqrt, Vec2},
    reactions::{draw_face, Face},
    seven::LANDS,
    sound::Sound,
    telescope::clearing::{badge, member},
    terrain::Biome,
};
use alloc::rc::Rc;
use core::f64::consts::{FRAC_PI_2, PI, TAU};

const DUSK: [Rgba; 4] = [c(0x5B4A8A), c(0x7360A3), c(0x917CBD), c(0xB39BD3)];
const NOON: [Rgba; 4] = [c(0xD3A9A4), c(0xDBB6A6), c(0xE3C3A9), c(0xEACFAE)];
const HIGH: [Rgba; 4] = [c(0x4C79B8), c(0x6491CB), c(0x86AEDB), c(0xB0CFE8)];
const HEAT: [Rgba; 4] = [c(0x1C0F14), c(0x33171A), c(0x55251C), c(0x8A431E)];
const WOODS: [Rgba; 4] = [c(0x2C5A57), c(0x3E756B), c(0x5C9483), c(0x8CB99F)];
const SANDS: [Rgba; 4] = [c(0x4E3B30), c(0x6E5440), c(0x9A7A58), c(0xCDA875)];
const BONE: Rgba = c(0xE9DFC6);
const BONE_SHADE: Rgba = c(0xBFAE8C);
const SHADE: Rgba = c(0x2A2146);
const PAPER: Rgba = c(0xF6E9C8);
const INK: Rgba = c(0x33242E);
const LAVA: Rgba = c(0xF07A2E);
const SPARK: Rgba = c(0xFFC24D);

/// Строки под картинками.
pub(super) const WORDS: [[&str; 3]; 7] = [
    [
        "Кто стучит? Летим искать, по котику на край!",
        "Маяк мигает, и кто-то отвечает из-под снега!",
        "Он нас слышит! Дальше — в Грибной лес, к лекарю",
    ],
    [
        "На чай зашла тень. Берёт чашку точь-в-точь как я",
        "«Как тебя зовут?» — «Как тебя зовут?» Повторяет!",
        "Может, ему нужен дом? В Городе котиков его строят",
    ],
    [
        "Вот домик, второй, третий… А гость так и не пришёл",
        "Он ищет дверь со своим именем. А какое оно?",
        "Снизу не разглядеть. Посмотрим с высокой горы!",
    ],
    [
        "Сверху Мурра — будто кто-то свернулся клубком",
        "Ветра нет, а гора вверх-вниз. Мурра дышит!",
        "Послушать бы её снизу, у самого Ядра",
    ],
    [
        "Все говорят: Ядро сломалось. А оно целое!",
        "Прикладываю ухо, а внутри кто-то живой. Стучит!",
        "Кто он? Спросим того, кто вырастил шестерых котят",
    ],
    [
        "Я зеваю — и тень зевает. Я чешу ухо — и она",
        "Так учатся котята! Он спит, а тени — его сны",
        "Ему нужно имя. А чей он? Ответ в Костяном краю",
    ],
    [
        "Копаю глубже, а там тёплое и мурлычет. Это бок!",
        "Мурра — кошка, а в серединке спит её котёнок",
        "Имя ему дашь ты! Ждём тебя на краю карты",
    ],
];

/// Тот, кто ждёт дальше, зовёт.
const CALL: [Note; 1] = [(0.1, Sound::CatMeow, -14.0, 1.1)];
/// Семеро отзываются по гамме.
const SEVEN: [Note; 7] = [
    (0.0, Sound::Pickup, -14.0, 1.0),
    (0.12, Sound::Pickup, -14.0, 1.12),
    (0.24, Sound::Pickup, -14.0, 1.26),
    (0.36, Sound::Pickup, -14.0, 1.33),
    (0.48, Sound::Pickup, -14.0, 1.5),
    (0.6, Sound::Pickup, -14.0, 1.68),
    (0.72, Sound::Pickup, -14.0, 1.89),
];

pub(super) fn notes(land: u8, frame: usize) -> &'static [Note] {
    match sounds(land, frame) {
        [] => page(frame),
        own => own,
    }
}

/// Свой звук картинки. Пусто — у неё только звук страницы.
pub(super) fn sounds(land: u8, frame: usize) -> &'static [Note] {
    match (land, frame) {
        (0, 0 | 1) | (4, 1) | (6, 1) => &KNOCKS,
        (1, 1) => &[
            (0.0, Sound::CatMeow, -14.0, 1.0),
            (ECHOES, Sound::DoppelWhisper, -12.0, 1.0),
        ],
        (2, 0) => &[
            (0.0, Sound::Place, -12.0, 1.0),
            (BUILDS, Sound::Place, -12.0, 1.1),
            (BUILDS * 2.0, Sound::Place, -12.0, 1.2),
        ],
        (4, 0) => &[(0.0, Sound::Power, -14.0, 1.0)],
        (5, 0) => &[(ECHOES, Sound::DoppelWhisper, -12.0, 1.0)],
        (5, 1) => &[(0.1, Sound::CatMeow, -14.0, 1.5)],
        (6, 0) => &[(0.0, Sound::KnockPurr, -6.0, 1.0)],
        (6, _) => &SEVEN,
        (_, 2) => &CALL,
        _ => &[],
    }
}

/// Через столько секунд тень повторяет, встаёт следующий домик и занимают пустое место.
const ECHOES: f64 = 0.9;
const BUILDS: f64 = 0.6;
const COMES: f64 = 1.5;

/// Кто из семёрки: чьё письмо и из какого дома игра.
pub(super) type Who = (u8, i64);

/// Место автора письма в гамме.
pub(super) fn seat((land, _): Who) -> usize {
    let home = Biome::ALL[usize::from(land) + 1];
    let seats = LANDS.iter().position(|&seat| seat == home);
    seats.unwrap_or(0)
}

/// Лапка тянется сюда от середины котика, лицом вправо.
pub(super) fn reach(x: f64, y: f64) -> Gesture {
    Gesture::Reach {
        from: Vec2::new(3.0, -4.0),
        to: Vec2::new(x, y),
    }
}

impl Shot<'_, '_> {
    pub(super) fn draw_letter(&mut self, land: u8, home: i64, frame: usize) {
        let land = land % WORDS.len() as u8;
        let who = (land, home);
        match (land, frame) {
            (0, 0) => self.scatter(home),
            (0, 1) => self.lighthouse(who),
            (1, 0) => self.tea(who),
            (1, 1) => self.same_question(who),
            (2, 0) => self.houses(who),
            (2, 1) => self.name_plate(who),
            (3, 0) => self.above_the_clouds(who),
            (3, 1) => self.breathing_hill(who),
            (4, 0) => self.whole_core(who),
            (4, 1) => self.ear_to_core(who),
            (5, 0) => self.copycat(who),
            (5, 1) => self.dreams(),
            (6, 0) => self.warm_side(who),
            (6, 1) => self.inside_her(),
            (6, _) => self.waiting(home),
            _ => self.invites((land + 1, home)),
        }
    }

    // ---------------------------------------------------------------- КОТИКИ

    /// Один из семёрки. Лапка делает то, что велит `gesture`.
    pub(super) fn seeker(
        &mut self,
        who: Who,
        (x, low): (f64, f64),
        pose: &Pose,
        gesture: Gesture,
        face: Option<Face>,
    ) {
        let seat = seat(who);
        let (look, hue) = (member(who.1, seat), tone(SCALE[seat]));
        let outfit = Outfit::of(LANDS[seat]);
        let mood = Mood {
            tint: Some((hue, 0.15)),
            ..Mood::default()
        };
        self.pen.0.aside(Vec2::new(x, low - PAWS), |canvas| {
            cat::draw_clothed(canvas, look, pose, &mood, &outfit, (None, None), gesture);
            badge(canvas, pose, hue);
            if let Some(face) = face {
                let fur = look.fur().lerp(hue, 0.15);
                draw_face(canvas, face, pose, fur, outfit.respirator);
            }
        });
    }

    /// Тень, которая за ним повторяет: тот же котик, только тёмный, а глаза светятся.
    fn shadow_of(
        &mut self,
        who: Who,
        (x, low): (f64, f64),
        pose: &Pose,
        gesture: Gesture,
        is_shut: bool,
    ) {
        let seat = seat(who);
        let (look, outfit) = (member(who.1, seat), Outfit::of(LANDS[seat]));
        let mood = Mood {
            tint: Some((SHADE, 0.86)),
            ..Mood::default()
        };
        let side = |part: Rect| match pose.facing < 0 {
            true => Rect::new(-(part.x + part.w), part.y, part.w, part.h),
            false => part,
        };
        self.pen.0.aside(Vec2::new(x, low - PAWS), |canvas| {
            cat::draw_clothed(canvas, look, pose, &mood, &outfit, (None, None), gesture);
            let (head, _) = cat::tops(pose);
            // Ни носа, ни щёк у неё не разглядеть.
            canvas.rect(side(Rect::new(-4.0, head + 3.0, 11.0, 6.0)), SHADE);
            for eye in cat::eyes_under(head) {
                let eye = if is_shut {
                    Rect::new(eye.x, eye.y + 2.0, eye.w, 1.0)
                } else {
                    eye
                };
                canvas.rect(side(eye), LIGHT);
            }
        });
    }

    /// Мордочка издалека: ушки, глазки и шарфик своего цвета.
    pub(super) fn tiny(&mut self, (x, y): (f64, f64), fur: Rgba, eyes: Rgba, scarf: Rgba) {
        let (x, y): (f64, f64) = (round(x).into(), round(y).into());
        for (left, down, wide, tall) in [
            (-4.0, -4.0, 9.0, 9.0),
            (-4.0, -6.0, 3.0, 2.0),
            (2.0, -6.0, 3.0, 2.0),
        ] {
            self.pen.rect((x + left, y + down, wide, tall), OUTLINE);
        }
        self.pen.rect((x - 3.0, y - 3.0, 7.0, 5.0), fur);
        self.pen.rect((x - 3.0, y - 5.0, 1.0, 2.0), fur);
        self.pen.rect((x + 3.0, y - 5.0, 1.0, 2.0), fur);
        self.pen.rect((x - 2.0, y - 1.0, 1.0, 2.0), eyes);
        self.pen.rect((x + 2.0, y - 1.0, 1.0, 2.0), eyes);
        self.pen.rect((x - 3.0, y + 2.0, 7.0, 2.0), scarf);
    }

    // ---------------------------------------------------------------- КРАЯ

    /// Гриб: ножка и шляпка в крапинку. `low` — где он растёт.
    fn mushroom(&mut self, (x, low): (f64, f64), (half, tall): (f64, f64), cap: Rgba, leg: Rgba) {
        self.pen.rect((x - 2.0, low - tall, 4.0, tall), leg);
        self.pen
            .rect((x + 1.0, low - tall, 1.0, tall), leg.darkened(0.15));
        let high = f64::from(round(half * 0.8));
        for row in 0..high as i32 {
            let up = 1.0 - (f64::from(row) + 1.0) / high;
            let wide = f64::from(round(half * sqrt(1.0 - up * up)));
            let y = low - tall - high + f64::from(row) + 2.0;
            self.pen.rect((x - wide, y, wide * 2.0, 1.0), cap);
        }
        let edge = low - tall + 1.0;
        self.pen
            .rect((x - half, edge, half * 2.0, 1.0), cap.darkened(0.25));
        for (right, up) in [(-0.45, 2.0), (0.1, 4.0), (0.5, 3.0)] {
            self.pen.rect(
                (x + f64::from(round(half * right)), edge - up, 2.0, 1.0),
                cap.lightened(0.55),
            );
        }
    }

    /// Ёлка без снега.
    fn spruce(&mut self, x: f64, low: f64, tall: f64, ink: Rgba) {
        self.pen.rect((x - 1.0, low - 4.0, 2.0, 4.0), WOOD_DARK);
        let step = (tall - 4.0) / 3.0;
        for tier in [2.0, 1.0, 0.0] {
            let high = low - tall + step * tier;
            let half = 4.0 + tier * 2.5;
            self.peak((x, high), (half, step + 3.0), ink);
            self.peak(
                (x - 1.0, high),
                (half * 0.5, (step + 3.0) * 0.5),
                ink.lightened(0.16),
            );
        }
    }

    /// Домик: стены, крыша, окно и дверь. `x` — его левый край.
    fn house(&mut self, x: f64, low: f64, walls: Rgba, roof: Rgba) {
        self.boards((x, low - 15.0, 18.0, 15.0), walls, walls.darkened(0.15));
        for (step, wide) in [(0.0, 22.0), (3.0, 16.0), (6.0, 10.0)] {
            let left = x + 9.0 - wide / 2.0;
            self.pen.rect((left, low - 18.0 - step, wide, 3.0), roof);
            self.pen
                .rect((left, low - 18.0 - step, wide, 1.0), roof.lightened(0.25));
        }
        self.pen.rect((x + 3.0, low - 12.0, 5.0, 5.0), FRAME);
        self.pen.rect((x + 4.0, low - 11.0, 3.0, 3.0), WARM);
        self.pen.rect((x + 10.0, low - 10.0, 6.0, 10.0), FRAME);
        self.pen
            .rect((x + 11.0, low - 9.0, 4.0, 9.0), roof.darkened(0.3));
    }

    /// Рёбра и хребет мурозавра: `x` — где у него грудь.
    fn ribs(&mut self, x: f64, high: f64) {
        self.pen.rect((x - 6.0, high, 40.0, 3.0), BONE);
        self.pen.rect((x - 6.0, high + 2.0, 40.0, 1.0), BONE_SHADE);
        for i in 0..5 {
            let left = x + f64::from(i) * 7.0;
            let long = 15.0 - f64::from(i32::abs(i - 2)) * 2.0;
            self.pen.path(
                &[
                    (left, high + 2.0),
                    (left - 3.0, high + long * 0.5),
                    (left - 1.0, high + long),
                ],
                2.0,
                BONE,
            );
        }
    }

    /// Череп мурозавра: ушки у него как у котика.
    fn skull(&mut self, (x, y): (f64, f64)) {
        for (left, down, wide, tall) in [
            (0.0, 0.0, 15.0, 9.0),
            (-3.0, 4.0, 5.0, 5.0),
            (3.0, -3.0, 3.0, 3.0),
            (4.0, -5.0, 1.0, 2.0),
            (11.0, -3.0, 3.0, 3.0),
            (12.0, -5.0, 1.0, 2.0),
        ] {
            self.pen.rect((x + left, y + down, wide, tall), BONE);
        }
        self.pen.rect((x + 4.0, y + 3.0, 4.0, 4.0), INK);
        self.pen.rect((x - 2.0, y + 5.0, 1.0, 1.0), INK);
        for i in 0..4 {
            self.pen
                .rect((x - 2.0 + f64::from(i) * 2.0, y + 9.0, 1.0, 2.0), BONE);
        }
    }

    /// Небо, даль и земля этого края.
    fn scenery(&mut self, land: Biome) {
        match land {
            Biome::Mushroom => {
                self.sky(DUSK);
                let far = c(0x7A66A8);
                for (x, half, tall) in [(8.0, 11.0, 17.0), (47.0, 9.0, 13.0), (90.0, 13.0, 22.0)] {
                    self.pen.rect((x - 2.0, GROUND - tall, 4.0, tall), far);
                    self.ball((x, GROUND - tall + 3.0), half * 0.8, far);
                    self.pen
                        .rect((x - half, GROUND - tall, half * 2.0, 3.0), far);
                }
                self.ground(GROUND, c(0x513A6B), c(0x8A5FB0));
            }
            Biome::City => {
                self.sky(NOON);
                let far = c(0xC79A9C);
                for (x, wide, tall) in [(0.0, 16.0, 16.0), (22.0, 14.0, 12.0), (74.0, 20.0, 18.0)] {
                    self.pen.rect((x, GROUND - tall, wide, tall), far);
                    self.peak(
                        (x + wide / 2.0, GROUND - tall - 7.0),
                        (wide / 2.0 + 2.0, 7.0),
                        far,
                    );
                }
                self.ground(GROUND, c(0x8A6050), c(0xB98A55));
            }
            Biome::Mountains => {
                self.sky(HIGH);
                for (x, high, half) in [(12.0, 24.0, 22.0), (40.0, 30.0, 18.0)] {
                    self.peak((x, high), (half, GROUND - high), c(0x6F8FB5));
                    self.peak((x, high), (half * 0.3, 6.0), SNOW);
                }
                self.ground(GROUND, c(0x7A6152), c(0xA2826A));
            }
            Biome::Hell => {
                self.sky(HEAT);
                let far = c(0x2A1416);
                for (x, high, wide) in [(10.0, 30.0, 18.0), (34.0, 35.0, 13.0), (90.0, 28.0, 20.0)]
                {
                    self.pen.rect((x - 1.0, high, 2.0, GROUND - high), far);
                    self.pen.rect((x - wide / 2.0, high, wide, 2.0), far);
                    self.pen
                        .rect((x - wide / 2.0 + 2.0, high - 2.0, wide - 4.0, 2.0), far);
                }
                self.ground(GROUND, c(0x3A1D20), c(0x6B302A));
                self.embers();
            }
            Biome::Forest => {
                self.sky(WOODS);
                for (x, tall) in [(6.0, 30.0), (24.0, 24.0), (52.0, 27.0), (91.0, 34.0)] {
                    self.spruce(x, GROUND, tall, c(0x3F7A66));
                }
                self.ground(GROUND, c(0x4A3A34), c(0x6A9A4E));
            }
            _ => {
                self.sky(SANDS);
                for (x, radius) in [(10.0, 20.0), (50.0, 15.0), (88.0, 24.0)] {
                    self.ball((x, 58.0), radius, c(0xB38E62));
                }
                self.ground(GROUND, c(0x7A5B41), c(0xC69D6A));
            }
        }
    }

    /// Искры над лавой.
    fn embers(&mut self) {
        for i in 0..12 {
            let i = f64::from(i);
            let y = GROUND - (i * 7.3 + self.time * (4.0 + i % 3.0)) % GROUND;
            let x = (i * 23.7 + sin(self.time + i) * 2.0) % WIDE;
            self.pen.rect((x, y, 1.0, 1.0), SPARK.alpha(y / GROUND));
        }
    }

    // ---------------------------------------------------------------- ДАЛЬШЕ — В СЛЕДУЮЩИЙ КРАЙ

    /// Котолёт летит в следующий край, а там уже ждут и машут лапкой.
    fn invites(&mut self, who: Who) {
        let land = LANDS[seat(who)];
        self.scenery(land);
        let mut at = (72.0, GROUND + 1.0);
        match land {
            Biome::Mushroom => {
                self.mushroom((90.0, GROUND), (11.0, 21.0), c(0xC4453E), c(0xE9DCC3));
                self.table(50.0);
            }
            Biome::City => {
                self.house(78.0, GROUND, c(0xD9A05E), c(0xA8483F));
                at.0 = 64.0;
            }
            Biome::Mountains => {
                self.peak((72.0, 31.0), (34.0, 27.0), c(0x8D6F5C));
                self.peak((72.0, 31.0), (9.0, 7.0), SNOW);
                self.pen.rect((67.0, 32.0, 10.0, 2.0), SNOW);
                at.1 = 33.0;
            }
            Biome::Hell => {
                self.lava((40.0, 51.0), 22.0);
                self.gallows(52.0);
            }
            Biome::Forest => {
                self.spruce(94.0, GROUND, 38.0, c(0x2F6B4A));
                at.0 = 82.0;
                self.kittens();
            }
            _ => {
                self.skull((40.0, 41.0));
                self.ribs(58.0, 33.0);
                at.0 = 80.0;
            }
        }
        let pose = stands(-1, self.time + 2.0);
        let wave = reach(9.0, -6.0 - sin(self.time * 7.0));
        self.seeker(who, at, &pose, wave, Some(Face::Happy));
        match land {
            Biome::City => self.hammer((54.0, 31.0 - sin(self.time * 7.0))),
            Biome::Bones => self.pick((70.0, 34.0 - sin(self.time * 7.0))),
            _ => {}
        }
        self.arrival();
    }

    /// Котолёт с дымком: из угла картинки — к земле.
    fn arrival(&mut self) {
        let share = ease_out((self.time / 2.6).min(1.0));
        let way = |share: f64| (22.0 * share - 2.0, 5.0 + 15.0 * share * share);
        for dot in 0..9 {
            let back = share - f64::from(dot) * 0.11 - 0.2;
            if back > 0.0 {
                let (x, y) = way(back);
                let light = 0.75 - f64::from(dot) * 0.07;
                self.pen.rect((x, y, 2.0, 2.0), WHITE.alpha(light));
            }
        }
        let (x, y) = way(share);
        let bob = f64::from(round(sin(self.time * 2.5)));
        self.shuttle((x, y + bob));
    }

    /// Котолёт издалека: нос с ушками, бак с окошком и огонёк.
    fn shuttle(&mut self, (x, y): (f64, f64)) {
        let (x, y): (f64, f64) = (round(x).into(), round(y).into());
        let fire = 2.0 + f64::from(round(1.0 + sin(self.time * 19.0)));
        self.pen.rect((x - 1.0, y + 9.0, 3.0, fire), SPARK);
        let parts = [
            (-3.0, -3.0, 7.0, 3.0, 0xD2433A),
            (-3.0, -5.0, 2.0, 2.0, 0xD2433A),
            (2.0, -5.0, 2.0, 2.0, 0xD2433A),
            (-4.0, 0.0, 9.0, 9.0, 0xE8863C),
            (-6.0, 5.0, 2.0, 5.0, 0xD2433A),
            (5.0, 5.0, 2.0, 5.0, 0xD2433A),
        ];
        for (left, down, wide, tall, _) in parts {
            self.pen.rect(
                (x + left - 1.0, y + down - 1.0, wide + 2.0, tall + 2.0),
                OUTLINE,
            );
        }
        for (left, down, wide, tall, ink) in parts {
            self.pen.rect((x + left, y + down, wide, tall), c(ink));
        }
        self.pen.rect((x - 2.0, y + 1.0, 5.0, 5.0), OUTLINE);
        self.pen.rect((x - 1.0, y + 2.0, 3.0, 3.0), c(0x7FC7E8));
    }

    /// Пенёк вместо стола, на нём чайник. Чай горячий.
    fn table(&mut self, x: f64) {
        let low = GROUND + 1.0;
        self.pen.rect((x - 12.0, low - 10.0, 24.0, 10.0), OUTLINE);
        self.pen.rect((x - 11.0, low - 9.0, 22.0, 9.0), WOOD_DARK);
        self.pen.rect((x - 12.0, low - 12.0, 24.0, 4.0), OUTLINE);
        self.pen.rect((x - 11.0, low - 11.0, 22.0, 2.0), WOOD);
        let high = low - 20.0;
        for part in [
            (x - 6.0, high, 12.0, 9.0),
            (x - 2.0, high - 3.0, 4.0, 4.0),
            (x + 5.0, high + 1.0, 5.0, 4.0),
            (x - 9.0, high + 1.0, 4.0, 6.0),
        ] {
            self.pen.rect(part, OUTLINE);
        }
        self.pen.rect((x - 5.0, high + 1.0, 10.0, 7.0), c(0x5FA8A0));
        self.pen.rect((x - 5.0, high + 1.0, 10.0, 2.0), c(0x8CCDC2));
        self.pen.rect((x - 1.0, high - 2.0, 2.0, 2.0), SPARK);
        self.pen.rect((x + 5.0, high + 2.0, 4.0, 2.0), c(0x5FA8A0));
        self.pen.rect((x - 8.0, high + 2.0, 2.0, 4.0), c(0x3B2C40));
        self.steam((x + 8.0, high - 1.0));
    }

    /// Парок: три завитка один за другим.
    fn steam(&mut self, (x, low): (f64, f64)) {
        for i in 0..3 {
            let share = (self.time * 0.45 + f64::from(i) / 3.0) % 1.0;
            let sway = f64::from(round(1.5 * sin(share * TAU)));
            let (x, y) = (x + sway, low - f64::from(round(12.0 * share)));
            self.pen
                .rect((x, y, 2.0, 2.0), WHITE.alpha(0.7 * (1.0 - share)));
        }
    }

    /// Озерцо лавы.
    fn lava(&mut self, (x, y): (f64, f64), wide: f64) {
        self.glow((x + wide / 2.0, y + 2.0), 14.0, LAVA, 0.5);
        self.pen.rect((x, y, wide, TALL), LAVA);
        self.pen.rect((x, y, wide, 1.0), SPARK);
        let bubble = (self.time * 5.0) % wide;
        self.pen.rect((x + bubble, y + 2.0, 2.0, 1.0), SPARK);
    }

    /// Звонница: два столба и большой колокол.
    fn gallows(&mut self, x: f64) {
        for left in [-10.0, 8.0] {
            self.pen
                .rect((x + left - 1.0, 24.0, 4.0, GROUND - 24.0), OUTLINE);
            self.pen.rect((x + left, 24.0, 2.0, GROUND - 24.0), WOOD);
        }
        self.pen.rect((x - 13.0, 21.0, 26.0, 4.0), OUTLINE);
        self.pen.rect((x - 12.0, 22.0, 24.0, 2.0), WOOD);
        let swing = f64::from(round(1.6 * sin(self.time * 4.0)));
        self.gong((x + swing, 25.0));
    }

    /// Большой колокол: `at` — за что он подвешен.
    fn gong(&mut self, (x, high): (f64, f64)) {
        const GOLD: Rgba = c(0xFFC94D);
        let parts = [
            (x - 3.0, high + 1.0, 6.0, 3.0),
            (x - 4.0, high + 4.0, 8.0, 5.0),
            (x - 6.0, high + 9.0, 12.0, 2.0),
        ];
        for (x, y, wide, tall) in parts {
            self.pen
                .rect((x - 1.0, y - 1.0, wide + 2.0, tall + 2.0), OUTLINE);
        }
        for part in parts {
            self.pen.rect(part, GOLD);
        }
        self.pen.rect((x - 2.0, high + 3.0, 1.0, 6.0), LIGHT);
        self.pen.rect((x - 1.0, high + 11.0, 2.0, 3.0), OUTLINE);
    }

    /// Шестеро котят в ряд подпрыгивают по очереди.
    fn kittens(&mut self) {
        const FURS: [u32; 6] = [0xF0A04B, 0xFFFFFF, 0x6E6A78, 0xD9B38C, 0x4A4450, 0xE8D2B0];
        for (i, fur) in FURS.into_iter().enumerate() {
            let i = i as f64;
            let hop = (sin(self.time * 5.0 - i * 1.1)).max(0.0) * 3.0;
            let (x, y) = (15.0 + i * 10.0, 46.0 - hop);
            self.tiny((x, y), c(fur), INK, tone(SCALE[i as usize]));
        }
    }

    /// Молоток и кирка: держат их за низ ручки.
    fn hammer(&mut self, (x, low): (f64, f64)) {
        self.pen.rect((x - 1.0, low - 10.0, 3.0, 11.0), OUTLINE);
        self.pen.rect((x, low - 9.0, 1.0, 10.0), WOOD);
        self.pen.rect((x - 4.0, low - 13.0, 9.0, 5.0), OUTLINE);
        self.pen.rect((x - 3.0, low - 12.0, 7.0, 3.0), c(0xAEB8C4));
    }

    fn pick(&mut self, (x, low): (f64, f64)) {
        self.pen.rect((x - 1.0, low - 11.0, 3.0, 12.0), OUTLINE);
        self.pen.rect((x, low - 10.0, 1.0, 11.0), WOOD);
        self.pen.path(
            &[
                (x - 7.0, low - 8.0),
                (x - 3.0, low - 12.0),
                (x + 4.0, low - 12.0),
                (x + 8.0, low - 8.0),
            ],
            4.0,
            OUTLINE,
        );
        self.pen.path(
            &[
                (x - 6.0, low - 9.0),
                (x - 3.0, low - 12.0),
                (x + 4.0, low - 12.0),
                (x + 7.0, low - 9.0),
            ],
            2.0,
            c(0xAEB8C4),
        );
    }

    // ---------------------------------------------------------------- СНЕГ

    /// Снизу стучат, и семеро разлетаются от Мурры: по котику на край.
    fn scatter(&mut self, home: i64) {
        const MIDDLE: (f64, f64) = (48.0, 30.0);
        self.pen.rect((0.0, 0.0, WIDE, TALL), c(0x0B0D1E));
        self.stars();
        for (seat, hue) in SCALE.map(tone).into_iter().enumerate() {
            let turn = TAU * (seat as f64 + 0.25) / 7.0;
            let way = (sin(turn), -sin(turn + FRAC_PI_2));
            let share = ease_out(((self.time - 0.1 * seat as f64) / 2.0).clamp(0.0, 1.0));
            let spot = |share: f64| {
                let (wide, tall) = (12.0 + 28.0 * share, 12.0 + 8.0 * share);
                (MIDDLE.0 + way.0 * wide, MIDDLE.1 + way.1 * tall)
            };
            for dot in 0..8 {
                let (x, y) = spot(share * f64::from(dot) / 8.0);
                let light = 0.2 + 0.09 * f64::from(dot);
                self.pen.rect((x, y, 2.0, 2.0), hue.alpha(light));
            }
            let bob = sin(self.time * 2.2 + seat as f64);
            let (x, y) = spot(share);
            self.tiny((x, y + bob), member(home, seat).fur(), INK, hue);
        }
        self.ball(MIDDLE, 13.0, FUR[0]);
        self.ball((47.0, 29.0), 11.0, FUR[1]);
        for i in 0..14 {
            let i = f64::from(i);
            let (x, y) = (39.0 + (i * 7.0) % 17.0, 22.0 + (i * 5.0) % 15.0);
            self.pen
                .rect((x, y, 2.0, 1.0), FUR[[0, 2, 3][i as usize % 3]]);
        }
        self.knocks((47.0, 34.0), 3.0, AMBER);
    }

    /// Маяк мигает, а из-под снега ему отвечают.
    fn lighthouse(&mut self, who: Who) {
        const SURFACE: f64 = 37.0;
        self.sky(FROST);
        self.stars();
        self.peak((84.0, 16.0), (26.0, 24.0), c(0x2F456B));
        self.peak((84.0, 16.0), (6.0, 6.0), SNOW);
        let is_lit = blinks(self.time);
        if is_lit {
            let beam = [(20.0, 6.0), (WIDE, 0.0), (WIDE, 20.0), (20.0, 10.0)];
            self.pen.shape(&beam, LIGHT.alpha(0.4));
            self.glow((15.0, 8.0), 13.0, LIGHT, 0.8);
        }
        // Башня в полоску, наверху фонарь.
        for (i, high) in [12.0, 18.0, 24.0, 30.0].into_iter().enumerate() {
            let wide = 9.0 + i as f64 * 2.0;
            let ink = if i % 2 == 0 { c(0xE9E4DC) } else { c(0xC9504A) };
            self.pen
                .rect((15.0 - wide / 2.0 - 1.0, high, wide + 2.0, 7.0), OUTLINE);
            self.pen.rect((15.0 - wide / 2.0, high, wide, 6.0), ink);
        }
        self.pen.rect((8.0, 11.0, 14.0, 2.0), OUTLINE);
        self.pen.rect((10.0, 4.0, 10.0, 8.0), OUTLINE);
        self.pen.rect(
            (11.0, 5.0, 8.0, 6.0),
            if is_lit { WHITE } else { c(0x3D4F66) },
        );
        self.pen.rect((9.0, 2.0, 12.0, 3.0), c(0xC9504A));
        self.pen.rect((13.0, 0.0, 4.0, 2.0), c(0xC9504A));
        // Снег и то, что под ним.
        self.pen.rect((0.0, SURFACE, WIDE, TALL), c(0x8FA6C4));
        self.pen.rect((0.0, SURFACE, WIDE, 3.0), SNOW);
        self.pen.rect((0.0, 47.0, WIDE, TALL), EARTH);
        let warm = 0.5 + 0.14 * sin(self.time * 1.6);
        self.glow((68.0, 59.0), 17.0, c(0xFFB06A), warm);
        self.knocks((68.0, 58.0), 7.0, AMBER);
        let pose = stands(1, self.time);
        self.seeker(
            who,
            (47.0, SURFACE + 1.0),
            &pose,
            Gesture::None,
            Some(Face::Wow),
        );
        self.snowfall(SURFACE);
    }

    // ---------------------------------------------------------------- ГРИБНОЙ ЛЕС

    /// Чашка с чаем.
    fn cup(&mut self, (x, y): (f64, f64), ink: Rgba) {
        self.pen.rect((x - 3.0, y - 1.0, 7.0, 6.0), OUTLINE);
        self.pen.rect((x - 2.0, y, 5.0, 4.0), ink);
        self.pen.rect((x - 2.0, y, 5.0, 1.0), c(0xA9663A));
    }

    /// Чай на двоих: тень берёт чашку так же, а чай льётся мимо.
    fn tea(&mut self, who: Who) {
        self.scenery(Biome::Mushroom);
        self.mushroom((7.0, GROUND), (12.0, 25.0), c(0xC4453E), c(0xE9DCC3));
        self.mushroom((91.0, GROUND), (11.0, 20.0), c(0xD98A3A), c(0xE9DCC3));
        self.table(49.0);
        let low = GROUND + 1.0;
        let lift = f64::from(round(1.5 * sin(self.time * 2.2)));
        let arm = reach(9.0, -5.0 - lift);
        let time = self.time;
        self.seeker(who, (25.0, low), &stands(1, time), arm, Some(Face::Happy));
        self.cup((36.0, 32.0 - lift), c(0xF6EEE2));
        let shut = time % 3.1 < 0.14;
        self.shadow_of(who, (74.0, low), &stands(-1, time), arm, shut);
        self.cup((63.0, 32.0 - lift), c(0xC9BDE6));
        // Чай проходит сквозь неё.
        for i in 0..4 {
            let share = (time * 0.8 + f64::from(i) / 4.0) % 1.0;
            let y = 38.0 + 12.0 * share;
            self.pen
                .rect((72.0 + f64::from(i % 2) * 3.0, y, 1.0, 2.0), c(0xD08A52));
        }
        self.pen.rect((68.0, 51.0, 12.0, 2.0), c(0xA9663A));
    }

    /// Облачко с вопросом: `way` — куда показывает хвостик.
    fn bubble(&mut self, (x, y): (f64, f64), way: f64, paper: Rgba) {
        self.pen.rect((x - 9.0, y - 7.0, 18.0, 15.0), OUTLINE);
        self.pen.rect((x - 8.0, y - 6.0, 16.0, 13.0), paper);
        self.pen
            .rect((x + way * 5.0 - 1.0, y + 7.0, 3.0, 3.0), OUTLINE);
        self.pen.rect((x + way * 5.0, y + 6.0, 1.0, 3.0), paper);
        self.what((x, y), INK);
    }

    /// Знак вопроса чернилами: `y` — его середина.
    fn what(&mut self, (x, y): (f64, f64), ink: Rgba) {
        for (left, down, wide, tall) in [
            (-3.0, -4.0, 6.0, 2.0),
            (2.0, -2.0, 2.0, 3.0),
            (-1.0, 0.0, 3.0, 2.0),
            (-1.0, 4.0, 2.0, 2.0),
        ] {
            self.pen.rect((x + left, y + down, wide, tall), ink);
        }
    }

    /// «Как тебя зовут?» — спрашивает один, и то же самое спрашивает другая.
    fn same_question(&mut self, who: Who) {
        self.scenery(Biome::Mushroom);
        self.mushroom((49.0, GROUND), (15.0, 15.0), c(0x8F5FC9), c(0xE9DCC3));
        let low = GROUND + 1.0;
        let arm = reach(7.0, -3.0);
        let time = self.time;
        let turn = time % 5.0;
        let asks = (turn < 4.6).then_some(Face::Sing);
        self.seeker(
            who,
            (22.0, low),
            &stands(1, time),
            arm,
            asks.filter(|_| turn < ECHOES),
        );
        self.shadow_of(who, (75.0, low), &stands(-1, time), arm, turn % 2.9 < 0.12);
        if asks.is_some() {
            self.bubble((36.0, 12.0), -1.0, WHITE);
        }
        if (ECHOES..4.8).contains(&turn) {
            self.bubble((61.0, 12.0), 1.0, c(0xC9BDE6));
        }
    }

    // ---------------------------------------------------------------- ГОРОД КОТИКОВ

    /// Домик за домиком, а тот, для кого они, всё стучит снизу.
    fn houses(&mut self, who: Who) {
        const LOW: f64 = 45.0;
        self.sky(NOON);
        self.ball((84.0, 9.0), 5.0, c(0xFFF0C0));
        for (x, radius) in [(18.0, 15.0), (60.0, 18.0)] {
            self.ball((x, 47.0), radius, c(0xC79A9C));
        }
        self.pen.rect((0.0, LOW, WIDE, TALL), c(0x6B4A40));
        self.pen.rect((0.0, LOW, WIDE, 2.0), c(0xB98A55));
        for (i, (walls, roof)) in [
            (0xD9A05E, 0xA8483F),
            (0xCFCBB4, 0x4F7FA8),
            (0xC98A9A, 0x6E8F4E),
        ]
        .into_iter()
        .enumerate()
        {
            let age = self.time - BUILDS * i as f64;
            if age < 0.0 {
                continue;
            }
            // Встаёт с разбегу, как блок.
            let drop = f64::from(round((1.0 - age / 0.2).max(0.0) * -6.0));
            let x = 3.0 + 24.0 * i as f64;
            self.house(x, LOW + drop, c(walls), c(roof));
        }
        self.glow((38.0, 60.0), 12.0, c(0xFFB06A), 0.5);
        self.knocks((38.0, 58.0), 3.0, AMBER);
        let swing = sin(self.time * 7.0);
        let pose = stands(-1, self.time);
        self.seeker(
            who,
            (87.0, LOW + 1.0),
            &pose,
            reach(9.0, -6.0 - swing),
            Some(Face::Happy),
        );
        self.hammer((77.0, 27.0 - swing));
    }

    /// Дверь, а над ней пустая табличка: имени ещё никто не знает.
    fn name_plate(&mut self, who: Who) {
        self.boards((0.0, 0.0, WIDE, TALL), c(0xB98A5A), c(0xA2764A));
        self.pen.rect((0.0, GROUND, WIDE, TALL), c(0x7A5B41));
        self.pen.rect((0.0, GROUND, WIDE, 2.0), c(0xA2826A));
        self.pen.rect((55.0, 23.0, 24.0, 28.0), OUTLINE);
        self.pen.rect((57.0, 25.0, 20.0, 25.0), c(0x4F7FA8));
        self.pen.rect((57.0, 25.0, 20.0, 1.0), c(0x7FA9CC));
        self.pen.rect((60.0, 29.0, 14.0, 7.0), c(0x3E6889));
        self.pen.rect((60.0, 40.0, 14.0, 7.0), c(0x3E6889));
        self.pen.rect((73.0, 37.0, 2.0, 2.0), SPARK);
        // Табличка: рамка готова, краска тоже, а писать нечего.
        self.pen.rect((45.0, 1.0, 44.0, 20.0), OUTLINE);
        self.pen.rect((46.0, 2.0, 42.0, 18.0), WOOD);
        self.pen.rect((48.0, 4.0, 38.0, 14.0), PAPER);
        for x in [51.0, 76.0] {
            self.pen.rect((x, 14.0, 7.0, 1.0), c(0xB59F78));
        }
        let light = 0.65 + 0.35 * sin(self.time * 3.0 + 3.64);
        self.what((67.0, 10.0), INK.alpha(light));
        let sway = sin(self.time * 2.0);
        let pose = stands(1, self.time);
        self.seeker(
            who,
            (34.0, GROUND + 1.0),
            &pose,
            reach(8.0, -9.0 - sway),
            Some(Face::Wow),
        );
        // Кисточка ждёт.
        let (x, y) = (45.0, 27.0 - f64::from(round(sway)));
        self.pen.rect((x - 1.0, y - 5.0, 3.0, 12.0), OUTLINE);
        self.pen.rect((x, y - 1.0, 1.0, 7.0), WOOD);
        self.pen.rect((x, y - 4.0, 1.0, 3.0), c(0xC9504A));
        // Ведёрко с краской.
        self.pen.rect((11.0, 43.0, 11.0, 9.0), OUTLINE);
        self.pen.rect((12.0, 44.0, 9.0, 7.0), c(0xAEB8C4));
        self.pen.rect((12.0, 44.0, 9.0, 2.0), c(0xC9504A));
    }

    // ---------------------------------------------------------------- ГОРЫ

    /// Выше облаков. Внизу Мурра: круглая, мохнатая, и две горы торчат, как ушки.
    fn above_the_clouds(&mut self, who: Who) {
        const MIDDLE: (f64, f64) = (64.0, 66.0);
        self.sky([c(0x2E4F8A), c(0x4470AC), c(0x6A97CB), c(0x9CC0E2)]);
        for (x, top) in [(41.0, 36.0), (87.0, 92.0)] {
            self.pen
                .shape(&[(x - 9.0, 52.0), (top, 21.0), (x + 9.0, 52.0)], FUR[0]);
            self.pen
                .shape(&[(x - 6.0, 52.0), (top, 26.0), (x + 6.0, 52.0)], FUR[1]);
        }
        self.ball(MIDDLE, 36.0, FUR[0]);
        self.ball((63.0, 65.0), 34.0, FUR[1]);
        // Леса закручены, как шёрстка.
        for (radius, ink) in [(27.0, FUR[2]), (19.0, FUR[0]), (11.0, FUR[2])] {
            self.pen
                .arc((63.0, 66.0), radius, (PI * 1.04, PI * 1.92), 24, 3.0, ink);
        }
        for i in 0..30 {
            let i = f64::from(i);
            let (x, y) = (38.0 + (i * 17.0) % 52.0, 37.0 + (i * 7.0) % 20.0);
            self.pen
                .rect((x, y, 2.0, 1.0), FUR[[0, 3, 2][i as usize % 3]]);
        }
        for (i, (from, y, size)) in [(10.0, 50.0, 7.0), (74.0, 45.0, 4.0), (60.0, 12.0, 5.0)]
            .into_iter()
            .enumerate()
        {
            let way = self.time * (1.5 + i as f64 * 0.7);
            self.cloud(((from + way) % (WIDE + 24.0) - 12.0, y), size);
        }
        let hover = f64::from(round(1.6 * sin(self.time * 2.4)));
        self.wings((18.0, 21.0 + hover));
        let pose = Pose {
            air: true,
            ..stands(1, self.time)
        };
        self.seeker(
            who,
            (19.0, 33.0 + hover),
            &pose,
            reach(9.0, 0.0),
            Some(Face::Wow),
        );
    }

    fn cloud(&mut self, (x, y): (f64, f64), size: f64) {
        for (lower, ink) in [(1.0, c(0xC3D6EA)), (0.0, WHITE)] {
            for (right, down, share) in [(-1.1, 0.2, 0.7), (0.0, 0.0, 1.0), (1.1, 0.25, 0.75)] {
                let at = (x + size * right, y + size * down + lower);
                self.ball(at, size * share, ink);
            }
        }
    }

    /// Крылья за спиной машут.
    fn wings(&mut self, (x, y): (f64, f64)) {
        let flap = 5.0 * sin(self.time * 6.0);
        for (ink, grow) in [(OUTLINE, 1.0), (WHITE, 0.0)] {
            self.pen.shape(
                &[
                    (x + 1.0, y - 1.0 - grow),
                    (x - 15.0 - grow, y - 8.0 - flap - grow),
                    (x - 12.0 - grow, y + 1.0 - flap * 0.5),
                    (x, y + 5.0 + grow),
                ],
                ink,
            );
        }
        self.pen.line(
            (x - 2.0, y + 1.0),
            (x - 12.0, y - 5.0 - flap),
            1.0,
            c(0xB9C9DA),
        );
    }

    /// Флажок висит: ветра нет. А гора поднимается и опускается.
    fn breathing_hill(&mut self, who: Who) {
        self.sky(HIGH);
        self.cloud((16.0, 9.0), 5.0);
        self.cloud((84.0, 15.0), 6.0);
        for (x, high, half) in [(6.0, 30.0, 20.0), (93.0, 27.0, 22.0)] {
            self.peak((x, high), (half, TALL - high), c(0x6F8FB5));
            self.peak((x, high), (half * 0.3, 6.0), SNOW);
        }
        let rise = 2.0 - 2.0 * sin(self.time * 1.5 + FRAC_PI_2);
        let top = 33.0 - f64::from(round(rise));
        self.peak((48.0, top), (36.0, 30.0), c(0x6E5546));
        self.peak((46.0, top), (32.0, 30.0), c(0x8D6F5C));
        self.peak((48.0, top), (11.0, 8.0), SNOW);
        self.pen.rect((39.0, top + 1.0, 18.0, 2.0), SNOW);
        self.pen.rect((60.0, top - 18.0, 2.0, 20.0), OUTLINE);
        self.pen.rect((56.0, top - 17.0, 5.0, 9.0), c(0xC9504A));
        self.pen.rect((58.0, top - 17.0, 1.0, 9.0), c(0x9A3A38));
        let pose = Pose {
            stance: Stance::Sit,
            ..stands(-1, self.time)
        };
        self.seeker(
            who,
            (47.0, top + 2.0),
            &pose,
            Gesture::None,
            Some(Face::Wow),
        );
        // Вверх-вниз.
        for x in [21.0, 76.0] {
            let y = 24.0 - f64::from(round(rise));
            self.arrow((x, y), true);
            self.pen.rect((x - 1.0, y + 4.0, 2.0, 6.0), AMBER);
            self.arrow((x, y + 10.0), false);
        }
    }

    /// Стрелка вверх или вниз.
    fn arrow(&mut self, (x, y): (f64, f64), is_up: bool) {
        for row in 0..4 {
            let wide = f64::from(if is_up { row + 1 } else { 4 - row });
            let row = y + f64::from(row);
            self.pen.rect((x - wide, row, wide * 2.0, 1.0), AMBER);
        }
    }

    // ---------------------------------------------------------------- АДСКИЙ КРАЙ

    /// Пещера у самого Ядра: темно, жарко, внизу лава.
    fn cave(&mut self) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), c(0x24110F));
        self.pen.rect((0.0, 20.0, WIDE, TALL), c(0x341813));
        self.pen.rect((0.0, 38.0, WIDE, TALL), c(0x4A2117));
        for (x, tall) in [
            (6.0, 12.0),
            (19.0, 7.0),
            (36.0, 10.0),
            (58.0, 6.0),
            (88.0, 11.0),
        ] {
            for row in 0..tall as i32 {
                let row = f64::from(row);
                let wide = f64::from(round(4.0 * (1.0 - row / tall))).max(1.0);
                self.pen.rect((x - wide, row, wide * 2.0, 1.0), c(0x170B0A));
            }
        }
        self.embers();
    }

    /// Ядро: слой за слоем всех цветов, а в серединке свет.
    fn core(&mut self, (x, y): (f64, f64), radius: f64) {
        const LAYERS: [u32; 6] = [0xE0504A, 0xF0A03C, 0xF2DC5E, 0x6CC46A, 0x4FA8D8, 0x9A6CD0];
        self.glow((x, y), radius * 1.35, c(0xFFB35C), 0.5);
        self.ball((x, y), radius + 1.0, OUTLINE);
        for (i, ink) in LAYERS.into_iter().enumerate() {
            let share = 1.0 - 0.1 * i as f64;
            self.ball((x, y), radius * share, c(ink));
        }
        let warm = 0.5 + 0.5 * sin(self.time * 1.8);
        self.ball((x, y), radius * 0.4, c(0xFFE9B0));
        self.ball((x, y), radius * (0.2 + 0.08 * warm), WHITE);
    }

    /// Лупа ходит по Ядру: ни одной трещинки.
    fn whole_core(&mut self, who: Who) {
        self.cave();
        self.pen.rect((0.0, GROUND, WIDE, TALL), c(0x24110F));
        self.pen.rect((0.0, GROUND, WIDE, 2.0), c(0x6B302A));
        self.lava((40.0, 52.0), 50.0);
        self.core((67.0, 26.0), 19.0);
        let sway = 3.0 * sin(self.time * 1.6);
        let pose = stands(1, self.time);
        self.seeker(
            who,
            (27.0, GROUND + 1.0),
            &pose,
            reach(9.0, -5.0 - sway * 0.5),
            Some(Face::Wow),
        );
        let (x, y) = (47.0, 27.0 - f64::from(round(sway)));
        self.pen
            .line((37.0, 35.0), (x - 4.0, y + 4.0), 3.0, OUTLINE);
        self.ball((x, y), 7.0, OUTLINE);
        self.ball((x, y), 6.0, c(0xC9DDE8));
        self.ball((x, y), 5.0, c(0xF0A03C));
        self.pen.rect((x - 1.0, y - 5.0, 3.0, 10.0), c(0xF2DC5E));
        self.pen.rect((x - 3.0, y - 3.0, 2.0, 2.0), WHITE);
        // Целое!
        if self.time > 1.2 {
            self.pen
                .path(&[(83.0, 9.0), (87.0, 13.0), (94.0, 4.0)], 4.0, OUTLINE);
            self.pen
                .path(&[(83.0, 9.0), (87.0, 13.0), (94.0, 4.0)], 2.0, c(0x8BE07A));
        }
    }

    /// Ухо к Ядру: а внутри кто-то живой.
    fn ear_to_core(&mut self, who: Who) {
        const MIDDLE: (f64, f64) = (78.0, 28.0);
        self.cave();
        self.pen.rect((0.0, GROUND, WIDE, TALL), c(0x24110F));
        self.pen.rect((0.0, GROUND, WIDE, 2.0), c(0x6B302A));
        self.core(MIDDLE, 34.0);
        self.ball(MIDDLE, 17.0, c(0xF6B45A));
        self.ball(MIDDLE, 15.0, c(0xFFDE9A));
        // Кто там, не видно: только огонёк, и от него в обе стороны стук.
        let beat = self.time % 2.8;
        let mut hits = [0.0, 0.5, 1.0].into_iter().filter(|from| beat >= *from);
        let age = hits.next_back().map_or(beat, |from| beat - from);
        for ring in 0..3 {
            if age < 0.08 * f64::from(ring) || beat > 2.2 {
                continue;
            }
            let radius = 6.0 + 3.0 * f64::from(ring);
            for middle in [0.0, PI] {
                self.pen.arc(
                    MIDDLE,
                    radius,
                    (middle - 0.7, middle + 0.7),
                    8,
                    1.6,
                    c(0xC4703A),
                );
            }
        }
        let warm = (1.0 - age * 2.0).max(0.0);
        self.ball(MIDDLE, 3.0 + warm, WHITE);
        let pose = stands(1, self.time);
        self.seeker(
            who,
            (38.0, GROUND + 1.0),
            &pose,
            reach(8.0, -4.0),
            Some(Face::Blink),
        );
    }

    // ---------------------------------------------------------------- ЁЛОЧНЫЙ ЛЕС

    /// Тень ходит хвостиком: один зевнёт — и она, один почешет ушко — и она.
    fn copycat(&mut self, who: Who) {
        self.scenery(Biome::Forest);
        self.spruce(90.0, GROUND, 36.0, c(0x2F6B4A));
        let low = GROUND + 1.0;
        let pose = stands(1, self.time);
        let is_yawning = |time: f64| time % 3.2 < 1.6;
        let (now, late) = (self.time, (self.time - 0.25).max(0.0));
        let arm = |time: f64| match is_yawning(time) {
            true => Gesture::None,
            false => reach(4.0, -14.0 - sin(time * 16.0)),
        };
        self.shadow_of(who, (34.0, low), &pose, arm(late), is_yawning(late));
        if is_yawning(late) {
            self.yawn((34.0, low), c(0x120D22));
        }
        let face = is_yawning(now).then_some(Face::Blink);
        self.seeker(who, (66.0, low), &pose, arm(now), face);
        if is_yawning(now) {
            self.yawn((66.0, low), c(0x8E3A42));
        }
    }

    /// Рот до ушей: зевает тот, кто здесь стоит и смотрит вправо.
    fn yawn(&mut self, (x, low): (f64, f64), ink: Rgba) {
        let wide = f64::from(round(1.0 + sin(self.time % 1.6 * 2.0)));
        self.pen
            .rect((x + 1.0, low - 20.0, 6.0, 4.0 + wide), OUTLINE);
        self.pen.rect((x + 2.0, low - 19.0, 4.0, 2.0 + wide), ink);
    }

    /// Глубоко внизу спит котёнок, а тени из его сна гоняют клубок.
    fn dreams(&mut self) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), c(0x1A1426));
        for (x, y, wide) in [
            (6.0, 8.0, 8.0),
            (30.0, 52.0, 9.0),
            (4.0, 24.0, 6.0),
            (84.0, 51.0, 8.0),
        ] {
            self.pen.rect((x, y, wide, 3.0), c(0x2E263C));
            self.pen.rect((x, y, wide, 1.0), c(0x3D344D));
        }
        let middle = (19.0, 41.0);
        let warm = 0.5 + 0.14 * sin(self.time * 1.6);
        self.glow(middle, 20.0, c(0xFFB06A), warm);
        self.ball(middle, 13.0, c(0xEDB45A));
        self.ball(middle, 11.0, c(0xFFE29A));
        let kitten = Rc::new(globe::paint_star(8, c(0xFFF0B8)));
        let breath = self.breath();
        curl(
            self.pen.0,
            &kitten,
            Vec2::new(middle.0, middle.1),
            1.0,
            breath,
        );
        // Сон: пузырьки и облако.
        let dream = c(0xB8A8E0);
        for (i, (x, y, size)) in [(34.0, 30.0, 2.0), (40.0, 25.0, 3.0)]
            .into_iter()
            .enumerate()
        {
            let bob = f64::from(round(sin(self.time * 2.0 + i as f64)));
            self.ball((x, y + bob), size, dream);
        }
        for (x, y, size) in [
            (54.0, 22.0, 11.0),
            (68.0, 16.0, 14.0),
            (84.0, 21.0, 12.0),
            (69.0, 29.0, 13.0),
        ] {
            self.ball((x, y), size, dream);
        }
        for (i, x) in [55.0, 70.0, 84.0].into_iter().enumerate() {
            let hop = sin(self.time * 5.0 + i as f64 * 2.1).max(0.0) * 4.0;
            self.tiny((x, 23.0 - hop), SHADE, LIGHT, SHADE.lightened(0.25));
        }
        // Клубок катается от одной к другой.
        let roll = 70.0 + 13.0 * sin(self.time * 1.7);
        self.ball((f64::from(round(roll)), 34.0), 3.0, c(0xC9504A));
        self.pen
            .rect((f64::from(round(roll)) - 1.0, 32.0, 2.0, 1.0), c(0xF08A80));
    }

    // ---------------------------------------------------------------- КОСТЯНОЙ КРАЙ

    /// Ниже мурозавра копать некуда — а там тёплый полосатый бок, и он мурлычет.
    fn warm_side(&mut self, who: Who) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), c(0x4A3626));
        for (x, y, wide) in [
            (4.0, 6.0, 8.0),
            (82.0, 9.0, 9.0),
            (14.0, 30.0, 7.0),
            (80.0, 28.0, 6.0),
        ] {
            self.pen.rect((x, y, wide, 3.0), c(0x5E4733));
            self.pen.rect((x, y, wide, 1.0), c(0x735A42));
        }
        self.skull((8.0, 13.0));
        self.ribs(70.0, 14.0);
        // Ход, который он выкопал.
        self.pen.rect((34.0, 0.0, 30.0, 40.0), c(0x1E1512));
        self.pen.rect((32.0, 14.0, 34.0, 26.0), c(0x1E1512));
        let rise = self.breath();
        let warm = 0.5 + 0.14 * sin(self.time * 1.6);
        self.glow((49.0, 44.0), 24.0, c(0xFFB06A), warm);
        self.ball((48.0, 132.0 - rise), 92.0, c(0x1F4F4E));
        self.ball((48.0, 133.0 - rise), 92.0, FUR[1]);
        for (x, lean) in [(10.0, -5.0), (30.0, -2.0), (68.0, 2.0), (88.0, 5.0)] {
            let top = 41.0 - rise + (x - 48.0_f64).abs() * 0.1;
            self.pen.shape(
                &[
                    (x - 3.0, top),
                    (x + 4.0, top),
                    (x + 3.0 + lean, TALL + 2.0),
                    (x - 4.0 + lean, TALL + 2.0),
                ],
                c(0x1F4F4E),
            );
        }
        for i in 0..26 {
            let i = f64::from(i);
            let (x, y) = (2.0 + (i * 31.0) % 92.0, 45.0 + (i * 5.0) % 11.0);
            self.pen
                .rect((x, y - rise, 2.0, 1.0), FUR[[2, 3][i as usize % 2]]);
        }
        let pose = stands(1, self.time);
        self.seeker(
            who,
            (47.0, 42.0 - rise),
            &pose,
            reach(9.0, -4.0),
            Some(Face::Wow),
        );
        self.pick((58.0, 30.0 - rise));
        // Мур-р-р: волны с обеих сторон.
        for (x, way) in [(20.0, -1.0), (76.0, 1.0)] {
            for i in 0..3 {
                let share = (self.time * 0.6 + f64::from(i) / 3.0) % 1.0;
                let x = f64::from(round(x + way * 11.0 * share));
                let y = f64::from(round(33.0 - 5.0 * share));
                let ink = LIGHT.alpha(1.0 - 0.8 * share);
                self.pen.rect((x, y, 2.0, 5.0), ink);
                self.pen.rect((x - way, y - 1.0, 2.0, 1.0), ink);
                self.pen.rect((x - way, y + 5.0, 2.0, 1.0), ink);
            }
        }
    }

    /// Мурра клубком, а в самой серединке — её котёнок.
    fn inside_her(&mut self) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), c(0x0B0D1E));
        self.stars();
        self.glow((48.0, 31.0), 27.0, FUR[2], 0.4);
        let murra = Rc::new(globe::paint_murra(20));
        let breath = self.breath();
        curl(self.pen.0, &murra, Vec2::new(48.0, 32.0), 1.0, breath);
        let warm = 0.5 + 0.5 * sin(self.time * 1.6);
        self.glow((48.0, 33.0), 14.0, c(0xFFC36B), 0.6 + 0.2 * warm);
        self.ball((48.0, 33.0), 9.0, c(0xEDB45A));
        self.ball((48.0, 33.0), 8.0, c(0xFFE29A));
        let kitten = Rc::new(globe::paint_star(5, c(0xFFF0B8)));
        curl(self.pen.0, &kitten, Vec2::new(48.0, 33.0), 1.0, 0.0);
        self.knocks((48.0, 34.0), 11.0, LIGHT);
    }

    /// Семеро на краю карты, а в небе новый мир без имени. Место в серединке пустое — и на нём ты.
    fn waiting(&mut self, home: i64) {
        const MIDDLE: f64 = 48.0;
        self.sky(NIGHT);
        self.stars();
        let time = self.time;
        let light = 0.5 + 0.1 * sin(time * 1.6);
        self.glow((MIDDLE, 7.0), 15.0, c(0xFFC36B), light);
        self.ball((MIDDLE, 7.0), 8.0, c(0xFFE29A));
        self.ball((MIDDLE, 7.0), 7.0, c(0xEDB45A));
        self.what((MIDDLE, 6.0), INK);
        self.ground(47.0, c(0x2C3B36), c(0x4C6B4A));
        // Сперва тот, кто позади, потом крайние: так никто никого не закроет.
        for place in [3, 0, 6, 1, 5, 2, 4] {
            let aside = f64::from(place) - 3.0;
            let (x, low) = match place {
                3 => (MIDDLE, 46.0),
                _ => (MIDDLE + aside * 13.5, 54.0 - aside.abs()),
            };
            let way = if aside > 0.0 { -1 } else { 1 };
            let wave = (time * 1.1 + f64::from(place) * 0.9) % 6.3;
            let arm = if wave < 1.4 && place != 3 {
                reach(9.0, -6.0 - sin(time * 8.0))
            } else {
                Gesture::None
            };
            let pose = stands(way, time + f64::from(place));
            self.seeker((place, home), (x, low), &pose, arm, Some(Face::Happy));
        }
        let hop = (time - COMES) / 0.4;
        if hop < 0.0 {
            let light = 0.45 + 0.2 * sin(time * 5.0);
            self.figure((MIDDLE, 55.0), NIGHT[1], LIGHT.alpha(light));
            return;
        }
        let up = f64::from(round(7.0 * sin(hop.min(1.0) * PI)));
        let (pose, low, fur) = (stands(1, time), 55.0 - up, self.you.0.fur());
        self.own((MIDDLE, low), &pose, &Outfit::default());
        self.pen.0.aside(Vec2::new(MIDDLE, low - PAWS), |canvas| {
            draw_face(canvas, Face::Happy, &pose, fur, false);
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lore::{letter_author, LETTER_COUNT, ROLES};
    use alloc::collections::BTreeSet;

    /// Тайну раскрывают письма, и каждое говорит своё: что внутри кто-то живой — пятое, что это котёнок — шестое, а чей он —
    /// последнее.
    #[test]
    fn the_words_tell_no_more_than_the_letters_did() {
        let told = |from: u8, secrets: &[&str]| {
            let words = WORDS[..usize::from(from)].iter().flatten();
            for words in words {
                for secret in secrets {
                    assert!(!words.contains(secret), "{words}");
                }
            }
        };
        told(4, &["живой"]);
        told(5, &["котён", "сны"]);
        told(6, &["кошка", "её котён"]);
    }

    /// У каждого письма свой автор, и на картинках он стоит на том же месте в гамме, что и у рощи.
    #[test]
    fn every_letter_has_its_own_cat() {
        let seats: BTreeSet<usize> = (0..LETTER_COUNT).map(|land| seat((land, 7))).collect();
        assert_eq!(seats.len(), LANDS.len());
        let authors: BTreeSet<usize> = (0..LETTER_COUNT).map(letter_author).collect();
        assert_eq!(authors.len(), ROLES.len());
    }
}
