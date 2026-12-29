//! Имя из трёх голосов (docs/adr/0039-answer-me.md, глава 6): его придумывают звезде у линзы, а потом поют её
//! котёнку-певуну. Круг голосов тот же, что в разговоре с семёркой.
#[cfg(test)]
mod tests;

use super::{answers::Layout, press, Area, Light, Material, Scene, NEWS};
use crate::{
    atlas::ink,
    render::Canvas,
    screen::{Device, Frame},
    text, title,
};
use mur_glitch_core::{
    afar::{Name, SYLLABLES as COUNT},
    canvas::{Canvas as Sketch, Rect},
    echo::{
        song::{SCALE, SYLLABLES},
        tone,
    },
    math::Vec2,
    telescope::naming::{Naming, NamingSky},
    world::{Command, SightSpot, STEP},
};

/// Так зовут другую звезду, и слогов не хватает.
const TAKEN: &str = "Так уже зовут другую звезду. Придумай ещё!";
const SHORT: &str = "Имя — это три слога. Выбери ещё!";
/// Певун услышал чужое имя.
const NOT_HIS: &str = "Красиво! Но это не он. Его имя — вон там, цветными буквами!";
/// Столько секунд держится ответ.
const TOLD: f64 = 5.;
/// Кнопки под словами не ниже пальца.
const BUTTON: i32 = 36;

/// Для кого складывают имя.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(in crate::scene) enum Whom {
    /// Звезда, у которой имени ещё нет.
    Star,
    /// Её котёнок ждёт, когда ему споют.
    Pal,
}

/// Окно, пока имя складывают.
pub(in crate::scene) struct Chant {
    whom: Whom,
    song: Naming,
    sky: NamingSky,
    time: f64,
    told: (&'static str, f64),
    /// Имя уже спели и ждут ответа: с друзьями он приходит вместе с ходом.
    is_sent: bool,
    sketch: Sketch,
}

impl Chant {
    fn tell(&mut self, words: &'static str) {
        self.told = (words, TOLD);
    }

    fn told(&self) -> Option<&'static str> {
        (self.told.1 > 0.).then_some(self.told.0)
    }

    fn restart(&mut self) {
        while self.song.undo() {}
        self.is_sent = false;
    }
}

/// Круг голосов и слова — как в разговоре, а внизу две кнопки.
struct Desk {
    frame: Layout,
    again: Area,
    done: Area,
}

impl Desk {
    fn new(frame: Frame) -> Self {
        let frame = Layout::new(frame);
        let Area(x, y, wide, tall) = frame.info;
        let half = (wide - 24) / 2;
        let row = y + tall - BUTTON - 8;
        Self {
            again: Area(x + 8, row, half, BUTTON),
            done: Area(x + wide - 8 - half, row, half, BUTTON),
            frame,
        }
    }
}

impl Scene {
    /// Открыть круг голосов: у звезды ещё нет имени или певун ждёт песню.
    pub(in crate::scene) fn open_chant(&mut self, whom: Whom) {
        self.end_touch();
        self.chant = Some(Chant {
            whom,
            song: Naming::new(self.world.star_temper()),
            sky: NamingSky::default(),
            time: 0.,
            told: ("", 0.),
            is_sent: false,
            sketch: Sketch::default(),
        });
    }

    pub(in crate::scene) fn step_chant(&mut self) {
        let Some(chant) = &mut self.chant else {
            return;
        };
        // Имя дают у линзы, а поют рядом с котёнком: отошли — круг закрывается сам.
        let is_here = match chant.whom {
            Whom::Star => self.lookout.is_some(),
            Whom::Pal => self.world.pal_at_hand().is_some(),
        };
        if !is_here {
            self.chant = None;
            return;
        }
        chant.time += STEP;
        chant.told.1 -= STEP;
        self.cues.extend(chant.song.tick(STEP));
        // Певун слушает, пока имя не отзвучит, и отвечает сам.
        let is_sung = chant.song.name().is_some() && !chant.song.is_singing();
        if chant.whom == Whom::Pal && is_sung && !chant.is_sent {
            self.finish_chant();
        }
    }

    /// Выбрать голос по номеру, считая с нуля.
    pub(in crate::scene) fn sing_syllable(&mut self, seat: usize) {
        if let Some(chant) = &mut self.chant {
            (chant.told.1, chant.is_sent) = (0., false);
            self.cues.extend(chant.song.press(seat));
        }
    }

    /// Стрелки ведут рамку по кругу, вниз — убрать последний слог, а если их нет — закрыть.
    pub(in crate::scene) fn steer_chant(&mut self, (dx, dy): (i32, i32)) {
        let Some(chant) = &mut self.chant else {
            return;
        };
        if dx != 0 {
            chant.song.move_cursor(dx);
        } else if dy > 0 && !chant.song.undo() {
            self.chant = None;
        }
    }

    /// Enter или A: спеть голос под рамкой, а готовое имя — назвать.
    pub(in crate::scene) fn confirm_chant(&mut self) {
        let Some(chant) = &mut self.chant else {
            return;
        };
        if chant.song.name().is_some() {
            return self.finish_chant();
        }
        chant.told.1 = 0.;
        self.cues.extend(chant.song.sing());
    }

    /// Имя сложено: назвать им звезду или спеть котёнку.
    fn finish_chant(&mut self) {
        let Some(chant) = &mut self.chant else {
            return;
        };
        let Some(name) = chant.song.name() else {
            return chant.tell(SHORT);
        };
        match chant.whom {
            Whom::Star if self.world.afar.is_taken(name) => {
                chant.restart();
                chant.tell(TAKEN);
            }
            Whom::Star => self.ask(Command::NameStar(name)),
            Whom::Pal => {
                chant.is_sent = true;
                self.ask(Command::SingToPal(name));
            }
        }
    }

    /// Звезда получила имя: линза смотрит на неё, и лететь можно прямо отсюда.
    pub(in crate::scene) fn star_named(&mut self, name: Name, is_named: bool) {
        self.touched |= is_named;
        let Some(chant) = self.chant.as_mut().filter(|chant| chant.whom == Whom::Star) else {
            return;
        };
        if !is_named {
            return chant.tell(TAKEN);
        }
        self.chant = None;
        if let Some(lookout) = &mut self.lookout {
            lookout.chosen = SightSpot::Star(Some(name));
            let words = format!("Звезда «{}» загорелась на карте полётов!", name.title());
            lookout.tell(words, NEWS);
        }
        self.chirp_at(-6., 1.3);
    }

    /// Певун ответил, его ли это имя.
    pub(in crate::scene) fn pal_answered(&mut self, is_his: bool) {
        self.touched |= is_his;
        let Some(chant) = self.chant.as_mut().filter(|chant| chant.whom == Whom::Pal) else {
            return;
        };
        if is_his {
            self.chant = None;
        } else {
            chant.restart();
            chant.tell(NOT_HIS);
        }
    }

    pub(in crate::scene::bag) fn chant_under(&self) -> Option<press::Button> {
        let desk = Desk::new(self.shape);
        press::button_at(
            self.pointer,
            [("ещё раз", desk.again), ("готово", desk.done)],
        )
    }

    pub(in crate::scene) fn press_chant(&mut self) {
        let Some(chant) = &mut self.chant else {
            return;
        };
        let (desk, at) = (Desk::new(self.shape), self.pointer);
        let point = Vec2::new(at.0.into(), at.1.into());
        if desk.frame.close.holds(at) {
            self.close_window();
        } else if desk.frame.back.holds(at) && chant.whom == Whom::Star {
            self.chant = None;
        } else if desk.again.holds(at) {
            chant.restart();
        } else if desk.done.holds(at) {
            self.finish_chant();
        } else if let Some(seat) = desk.frame.orbit.hit(point) {
            self.sing_syllable(seat);
        }
    }

    // ---------------------------------------------------------------- РИСУНОК

    pub(in crate::scene) fn settle_chant(&mut self) {
        let Some(chant) = &mut self.chant else {
            return;
        };
        let layout = Layout::new(self.shape);
        let Area(x, y, wide, tall) = layout.room;
        let room = Rect::new(x as f32, y as f32, wide as f32, tall as f32);
        chant.sketch.clear();
        chant.sky.draw(
            &mut chant.sketch,
            room,
            layout.orbit,
            &chant.song,
            chant.time,
            self.less_glitch,
        );
    }

    /// Что написано рядом с кругом: первая строка и рассказ под ней.
    fn chant_words(&self, chant: &Chant) -> (String, String) {
        let lang = self.lang;
        let steps = chant.song.steps();
        let how = match self.device {
            Device::Touch => "Коснись огоньков: три слога — и имя готово!",
            Device::Gamepad => "Выбирай огоньки крестовиной и жми A: три слога — и имя готово!",
            Device::Keys => "Выбирай голоса мышью или клавишами 1–7: три слога — и имя готово!",
        };
        let body = match (chant.told(), chant.whom, steps) {
            (Some(told), ..) => lang.text(told).into(),
            (_, Whom::Star, []) => lang.text(how).into(),
            (_, Whom::Star, &[first, ..]) if steps.len() < COUNT => {
                // Первый слог поёт тот, кто там бывал: по нему и видно, какой будет мир.
                let land = self.world.answer_author(first.into());
                let land = land.map_or("", |(land, _)| land);
                lang.fill(
                    "Похоже, там будет как в краю «{land}»!",
                    &[("land", lang.text(land))],
                )
            }
            (_, Whom::Star, _) => lang
                .text("Слышишь? Звезда поёт своё имя. Назовём её так?")
                .into(),
            (_, Whom::Pal, []) => lang
                .text("Как зовут звезду, так зовут и его. Спой это имя по слогам!")
                .into(),
            (_, Whom::Pal, _) => lang.text("Мур-мур… Он слушает!").into(),
        };
        let head = match chant.whom {
            Whom::Star => "Как её зовут?",
            Whom::Pal => "Спой ему имя!",
        };
        (lang.text(head).into(), body)
    }

    /// Слоги имени, каждый — своим цветом. Место ненайденного слога — вопрос.
    fn draw_syllables(&self, c: &mut Canvas, area: Area, steps: &[usize]) {
        let lang = self.lang;
        let words: Vec<(String, u32)> = (0..COUNT)
            .map(|i| match steps.get(i) {
                Some(&step) => {
                    let word = lang.text(SYLLABLES[step]);
                    let word = if i == 0 {
                        word.to_owned()
                    } else {
                        lang.lower_first(word)
                    };
                    (word, ink(tone(SCALE[step])))
                }
                None => ("?".into(), title::LIGHT),
            })
            .collect();
        let whole = words.iter().map(|(word, _)| word.as_str());
        let whole = whole.collect::<Vec<_>>().join("-");
        let Area(x, y, wide, _) = area;
        let big = if text::width(&whole, 3) <= wide { 3 } else { 2 };
        let mut left = x + (wide - text::width(&whole, big)) / 2;
        for (i, (word, color)) in words.iter().enumerate() {
            if i > 0 {
                c.label(left, y, big, "-", title::LIGHT);
                left += text::PITCH * big;
            }
            c.label(left, y, big, word, *color);
            left += text::PITCH * big * word.chars().count() as i32;
        }
    }

    pub(in crate::scene) fn draw_chant(&self, c: &mut Canvas, light: &mut Light, chant: &Chant) {
        let desk = Desk::new(self.shape);
        let layout = &desk.frame;
        let (lang, size) = (self.lang, self.shape.size);
        c.rect(0, 0, size.0, size.1, title::BACKGROUND);
        c.play(&chant.sketch.list, (0, 0), light, Material::Lit);
        if chant.whom == Whom::Star {
            self.reply_button(c, layout.back, lang.text("К карте"), false, self.pointer);
        }
        self.reply_button(c, layout.close, lang.text("Закрыть"), false, self.pointer);
        self.draw_dial_labels(c, &layout.orbit);

        let Area(x, y, wide, tall) = layout.info;
        title::panel(c, (x, y, wide, tall), title::BORDER, title::INK);
        let (head, body) = self.chant_words(chant);
        let mut line = y + 10;
        c.centred(Area(x + 6, line, wide - 12, 16), 2, &head, title::GOLD);
        line += 24;
        // Певуну поют имя звезды: оно перед глазами, пока не начнут складывать.
        let own: Vec<usize> = chant.song.steps().iter().map(|&step| step.into()).collect();
        let shown = match (chant.whom, self.world.star_name()) {
            (Whom::Pal, Some(name)) => {
                self.draw_syllables(c, Area(x + 6, line, wide - 12, 24), &name.steps());
                line += 30;
                own
            }
            _ => own,
        };
        self.draw_syllables(c, Area(x + 6, line, wide - 12, 24), &shown);
        line += 32;
        let room = desk.again.1 - 6 - line;
        let fit = |size: i32| text::wrap(&body, text::fit((wide - 16) / size));
        let big = if fit(2).len() as i32 * 18 <= room {
            2
        } else {
            1
        };
        for words in fit(big) {
            c.centred(
                Area(x + 6, line, wide - 12, 8 * big),
                big,
                &words,
                title::TEXT,
            );
            line += 9 * big;
        }
        let done = match chant.whom {
            Whom::Star => "Назвать",
            Whom::Pal => "Спеть",
        };
        let is_ready = chant.song.name().is_some();
        self.reply_button(c, desk.again, lang.text("Заново"), false, self.pointer);
        self.reply_button(c, desk.done, lang.text(done), is_ready, self.pointer);
    }
}
