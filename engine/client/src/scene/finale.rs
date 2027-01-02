//! Итог главы: звёзды выпадают по одной, под ними — чем кончилось дело и куда дальше
//! (scripts/ui/end_screen.gd). Последние слова кампании ведут в свободную игру: на сигнал ответили снизу.
//! Таким же экраном кончается и игра с одной жизнью — [`life`], а с картинок на нём глава начинается — [`opening`]. Картинками же
//! говорят и главное, что узнали из писем, — [`reveal`], и то, на чём остановились, — [`lately`]. А письмо, в которое вошли,
//! кончается его же последними словами: [`told`].
mod lately;
mod life;
mod opening;
mod reveal;
#[cfg(test)]
mod tests;
mod told;

use super::{
    bag::Wish,
    light::{Light, Material},
    now::{holds, Area},
    Scene, STEP,
};
use crate::{
    render::{blend, Canvas},
    screen::STAGE,
    text::{self, wrap},
    title::{shade, wide_button, BACKGROUND, GOLD, LIGHT, MINT, PLAY_FILL, PLAY_HOVER, TEXT},
};
use life::Life;
use mur_glitch_core::{
    campaign::Chapter,
    canvas,
    catalog::Rgba,
    math::Vec2,
    sound::{Cue, Sound},
    world::StarMarks,
};
pub(crate) use opening::Hello;
use opening::Opening;
pub(super) use reveal::{Reveal, Seen};
use std::f64::consts::PI;
use told::Told;

/// Первая звезда, просвет между ними и сколько она растёт, секунды. Звук — на пике подскока.
const FIRST: f64 = 0.4;
const NEXT: f64 = 0.35;
const GROWS: f64 = 0.25;
const PITCH: [f64; 3] = [1., 1.19, 1.41];
/// Раньше кнопки не слушают: случайное касание главу не решает.
const GUARD: f64 = 1.2;
/// Радиус звезды и просвет между их серединами.
const STAR: f64 = 20.;
const STEP_X: i32 = 150;
/// Чем кончилась глава, пишут крупно: ради этого её и проходили.
const BIG: i32 = 2;

/// Золото звезды и подпись той, что не досталась.
const STARLIGHT: u32 = 0xffd640;
const DIM: u32 = 0x99a3b8;

#[derive(Clone, Copy, Debug, PartialEq)]
enum Choice {
    /// Следующая глава, эта же или такая же жизнь с начала, остаться в мире и уйти в меню.
    Next(Chapter),
    Again,
    Stay,
    Leave,
    /// Из письма — в свой мир, а если в него вошли из меню, то к остальным письмам.
    Home,
    /// Картинки посмотрели — начать.
    Begin,
}

/// Экран итога, пока его не закрыли.
pub(super) struct Finale {
    about: About,
    shown: f64,
}

/// Что закончилось или вот-вот начнётся.
enum About {
    Chapter(Passed),
    /// Единственная жизнь котика, а с ней и мир.
    Life(Life),
    Opening(Opening),
    /// Письмо Первой семёрки, в которое вошли.
    Letter(Told),
}

/// Пройденная глава.
struct Passed {
    chapter: Chapter,
    marks: StarMarks,
    /// За сколько секунд прошли, быстрее скольких — третья звезда, и сколько раз котик отдыхал.
    took: f64,
    par: f64,
    deaths: i64,
    /// Сколько звёзд прибавилось к лучшему результату.
    fresh: u8,
    outro: String,
    rung: usize,
    stars: canvas::Canvas,
}

impl Finale {
    fn new(about: About) -> Self {
        Self { about, shown: 0. }
    }

    /// Раньше кнопки не слушают.
    fn guard(&self) -> f64 {
        match self.about {
            About::Opening(_) => opening::GUARD,
            _ => GUARD,
        }
    }

    fn chapter(&self) -> Option<Chapter> {
        match &self.about {
            About::Chapter(passed) => Some(passed.chapter),
            About::Letter(told) => Some(told.letter),
            About::Life(_) | About::Opening(_) => None,
        }
    }
}

fn clock(seconds: f64) -> String {
    let seconds = seconds as i64;
    format!("{}:{:02}", seconds / 60, seconds % 60)
}

/// Пять лучей вокруг середины, верхний смотрит вверх.
fn star(middle: Vec2, radius: f64) -> Vec<Vec2> {
    let corner = |k: i32| {
        let turn = -PI * 0.5 + f64::from(k) * PI / 5.;
        let far = if k % 2 == 0 { radius } else { radius * 0.45 };
        middle + Vec2::new(turn.cos(), turn.sin()) * far
    };
    (0..10).map(corner).collect()
}

/// Строка с серединой в этой точке.
fn center(canvas: &mut Canvas, x: i32, y: i32, size: i32, words: &str, ink: u32) {
    let left = x - (text::width(words, size) - size) / 2;
    canvas.label(left, y, size, words, ink);
}

impl Scene {
    /// Лучший прежний результат главы, пока она идёт.
    pub(super) fn running_best(&self) -> Option<u8> {
        let mission = self.world.mission.as_ref()?;
        let place = mission.chapter.place();
        let best = place.map_or(0, |place| self.world.laurels[place]);
        mission.is_running().then_some(best)
    }

    /// Шла ли глава только что, а теперь пройдена. Да — открыть итог.
    pub(super) fn meet_win(&mut self, best: Option<u8>) -> bool {
        let is_won = best.is_some() && self.is_story_over();
        if let Some(best) = best.filter(|_| is_won) {
            self.open_finale(best);
        }
        is_won
    }

    /// `best` — сколько звёзд было до этого.
    fn open_finale(&mut self, best: u8) {
        let Some(mission) = &self.world.mission else {
            return;
        };
        let Some(took) = mission.took else { return };
        if let Some(told) = self.told_letter(mission.chapter) {
            let letter = told.letter;
            self.keep_letter(letter);
            return self.conclude(About::Letter(told));
        }
        let marks = self.world.star_marks();
        let earned = marks.into_iter().filter(|&mark| mark).count() as u8;
        let passed = Passed {
            chapter: mission.chapter,
            marks,
            took,
            par: mission.par(),
            deaths: self.world.deaths,
            fresh: earned.saturating_sub(best),
            outro: mission.outro(),
            rung: 0,
            stars: canvas::Canvas::default(),
        };
        if passed.fresh > 0 {
            self.keep_chapter(passed.chapter);
        }
        // Последний сигнал ушёл с маяка, и на него отвечают снизу. А в шестой главе звенит колокольчик фонарщика.
        match passed.chapter {
            Chapter::Snow => self.await_answer(false),
            Chapter::Mine => self.await_answer(true),
            _ => {}
        }
        self.conclude(About::Chapter(passed));
    }

    fn conclude(&mut self, about: About) {
        self.close_window();
        self.end_touch();
        self.story.finale = Some(Finale::new(about));
    }

    /// Звёзды растут и звенят. Мир под этим экраном стоит.
    pub(super) fn step_finale(&mut self) {
        // Поверх картинок бывает и карточка «С возвращением!»: они подождут, пока её прочтут.
        let is_paused = self.is_paused();
        let finale = self.story.finale.as_mut().filter(|_| !is_paused);
        let Some(finale) = finale else {
            return;
        };
        let before = finale.shown;
        finale.shown += STEP;
        let passed = match &mut finale.about {
            About::Chapter(passed) => passed,
            About::Life(life) => return life.breathe(self.less_glitch),
            About::Letter(_) => return,
            About::Opening(opening) => {
                let heard = opening.heard(before, finale.shown);
                return self.cues.extend(heard);
            }
        };
        let peak = |i: usize| FIRST + NEXT * i as f64 + GROWS * 0.5;
        while passed.rung < 3 && finale.shown >= peak(passed.rung) {
            if passed.marks[passed.rung] {
                self.cues.push(Cue {
                    sound: Sound::Pickup,
                    at: None,
                    volume: -6.,
                    pitch: PITCH[passed.rung].into(),
                });
            }
            passed.rung += 1;
        }
    }

    pub(super) fn has_finale(&self) -> bool {
        self.story.finale.is_some()
    }

    fn choices(&self, finale: &Finale) -> Vec<(Choice, Area)> {
        let next = finale.chapter().map(Chapter::next);
        let choices = match next {
            _ if matches!(finale.about, About::Opening(_)) => vec![Choice::Begin],
            _ if matches!(finale.about, About::Letter(_)) => vec![Choice::Home, Choice::Again],
            None => vec![Choice::Again, Choice::Leave],
            // С друзьями главу меняет хозяин мира, а здесь её уже прошли.
            Some(_) if self.is_shared() => vec![Choice::Stay, Choice::Leave],
            Some(Some(next)) => vec![Choice::Next(next), Choice::Again, Choice::Leave],
            Some(None) => vec![Choice::Stay, Choice::Again, Choice::Leave],
        };
        let (tall, low) = if self.phone { (48, 306) } else { (30, 322) };
        let main = choices[0];
        let wide = |choice: Choice| if choice == main { 260 } else { 140 };
        let full: i32 = choices.iter().map(|&choice| wide(choice) + 10).sum();
        let mut left = (STAGE.size.0 - full + 10) / 2;
        let places = choices.into_iter().map(|choice| {
            let area = [left, low, wide(choice), tall];
            left += wide(choice) + 10;
            (choice, area)
        });
        places.collect()
    }

    fn finale_cursor(&self) -> (i32, i32) {
        let (left, top) = self.shape.stage();
        let (x, y) = self.pointed_at();
        (x - left, y - top)
    }

    /// Кнопка под мышью или пальцем: где она на обычном кадре и какая.
    pub(super) fn finale_under(&self) -> Option<(Area, String)> {
        if let Some(voice) = self.voice_at(self.finale_cursor()) {
            return Some((voice, "Voice".into()));
        }
        let mut choices = self.choices(self.story.finale.as_ref()?).into_iter();
        let (choice, area) = choices.find(|&(_, area)| holds(area, self.finale_cursor()))?;
        Some((area, format!("{choice:?}")))
    }

    /// Нажали на кнопку итога.
    pub(super) fn press_finale(&mut self) -> Option<Wish> {
        let at = self.finale_cursor();
        if self.voice_at(at).is_some() {
            self.chirp(1.2);
            return Some(self.flip_voice());
        }
        if self.has_opening() {
            self.press_opening(self.finale_under().is_some());
            return None;
        }
        let finale = self.story.finale.as_ref()?;
        if finale.shown < GUARD {
            return None;
        }
        let chapter = finale.chapter();
        let mut choices = self.choices(finale).into_iter();
        let (choice, _) = choices.find(|&(_, area)| holds(area, at))?;
        self.choose_finale(choice, chapter)
    }

    /// `chapter` — итог какой это главы. `None` — итог одной жизни.
    fn choose_finale(&mut self, choice: Choice, chapter: Option<Chapter>) -> Option<Wish> {
        self.cues.push(Cue {
            sound: Sound::Pickup,
            at: None,
            volume: -12.,
            pitch: 1.2.into(),
        });
        match choice {
            Choice::Next(next) => Some(Wish::Fly(next)),
            Choice::Again => Some(chapter.map_or(Wish::Again, Wish::Fly)),
            Choice::Leave => Some(Wish::Leave),
            Choice::Home if std::mem::take(&mut self.story.owes_seven) => {
                self.seen.seven = true;
                self.show_seven();
                None
            }
            Choice::Home => Some(Wish::Home),
            Choice::Begin => {
                self.close_opening();
                None
            }
            Choice::Stay => {
                self.story.finale = None;
                self.say(match chapter.and_then(Chapter::next) {
                    None => "Все главы пройдены! Дальше — свободная игра: узнай, кто стучит снизу!",
                    Some(_) => "Глава пройдена! Следующую начинает тот, чей это мир",
                });
                None
            }
        }
    }

    /// Enter и кнопка A: то, на чём рамка, а без неё — главная кнопка.
    pub(super) fn press_finale_steered(&mut self) -> Option<Wish> {
        if self.has_opening() {
            self.press_opening(true);
            return None;
        }
        if self.is_steered() {
            return self.press_finale();
        }
        let finale = self.story.finale.as_ref()?;
        if finale.shown < GUARD {
            return None;
        }
        let chapter = finale.chapter();
        let (choice, _) = *self.choices(finale).first()?;
        self.choose_finale(choice, chapter)
    }

    /// Рамка идёт по кнопкам влево и вправо.
    pub(super) fn steer_finale(&mut self, way: (i32, i32)) {
        let Some(finale) = &self.story.finale else {
            return;
        };
        let choices = self.choices(finale);
        let at = self.finale_cursor();
        let now = choices.iter().position(|&(_, area)| holds(area, at));
        let now = now.filter(|_| self.is_steered());
        let step = if way.0 + way.1 > 0 { 1 } else { -1 };
        let next = now.map_or(0, |now| {
            (now as i32 + step).rem_euclid(choices.len() as i32)
        });
        let (_, [x, y, wide, tall]) = choices[next as usize];
        self.point_at_stage((x + wide / 2, y + tall / 2));
    }

    /// Чем кончилось дело или с чего начинается, для чтения вслух. Счёт одной жизни — не история.
    pub(super) fn finale_words(&self) -> Vec<String> {
        if let Some(words) = self.opening_told() {
            return words;
        }
        let finale = self.story.finale.as_ref();
        let passed = match finale.map(|finale| &finale.about) {
            Some(About::Chapter(passed)) => passed,
            Some(About::Letter(told)) => return self.letter_told(told),
            _ => return Vec::new(),
        };
        let outro = self.outro_words(passed);
        [self.passed_head(passed)]
            .into_iter()
            .chain(outro)
            .collect()
    }

    fn passed_head(&self, passed: &Passed) -> String {
        let (lang, number) = (self.lang, passed.chapter.number());
        if lang == Default::default() {
            return format!("Глава {number} пройдена");
        }
        let head = lang.text("ГЛАВА %d ПРОЙДЕНА");
        head.replace("%d", &number.to_string())
    }

    fn outro_words(&self, passed: &Passed) -> Vec<String> {
        let parts = passed.outro.split('\n');
        let parts = parts.map(|part| self.translated(part).unwrap_or_else(|| part.to_owned()));
        parts.collect()
    }

    // ---------------------------------------------------------------- РИСУНОК

    /// Готовит звёзды к кадру.
    pub(super) fn settle_finale(&mut self) {
        let Some(Finale {
            about: About::Chapter(Passed { marks, stars, .. }),
            shown,
        }) = &mut self.story.finale
        else {
            return;
        };
        stars.clear();
        let high = if self.phone { 74. } else { 78. };
        for (i, &got) in marks.iter().enumerate() {
            let x = f64::from(STAGE.size.0 / 2 + (i as i32 - 1) * STEP_X);
            let middle = Vec2::new(x, high);
            let grown = ((*shown - FIRST - NEXT * i as f64) / GROWS).clamp(0., 1.);
            let hollow = Rgba::opaque(0x59627a);
            stars.blob(
                star(middle, STAR + 2.),
                if got { Rgba::opaque(0xb38a1f) } else { hollow },
            );
            stars.blob(star(middle, STAR), Rgba::opaque(0x1b2130));
            if got && grown > 0. {
                let pop = 1. + 0.35 * (grown * PI).sin();
                stars.blob(star(middle, STAR * grown * pop), Rgba::opaque(STARLIGHT));
            }
        }
    }

    pub(super) fn draw_finale(&self, canvas: &mut Canvas, light: &mut Light, finale: &Finale) {
        let share = (finale.shown * 1.6).min(1.);
        // После глав в Снегу видно маяк и почту, и под снегом толкается свет: это не конец.
        let is_open = matches!(finale.chapter(), Some(Chapter::Snow | Chapter::Mine));
        let veil = if is_open { 0.72 } else { 0.94 };
        canvas.veil([5, 5, 13, (share * veil * 255.) as u8]);
        if share < 0.3 {
            return;
        }
        let mut stage = canvas.part(self.shape.stage(), STAGE.size);
        let canvas = &mut stage;
        match &finale.about {
            About::Chapter(passed) => self.draw_passed(canvas, light, passed, finale.shown),
            About::Life(life) => self.draw_lived(canvas, life),
            About::Opening(opening) => self.draw_opening(canvas, opening, finale.shown),
            About::Letter(told) => self.draw_last_words(canvas, told, finale.shown),
        }
        self.draw_choices(canvas, finale);
    }

    fn draw_passed(&self, canvas: &mut Canvas, light: &mut Light, passed: &Passed, shown: f64) {
        let Passed {
            chapter,
            marks,
            took,
            par,
            deaths,
            fresh,
            stars,
            ..
        } = passed;
        let middle = STAGE.size.0 / 2;
        let lang = self.lang;
        let is_russian = lang == Default::default();
        // Время в строке словаря записано как «%d:%02d»: минуты и секунды.
        let timed = |key: &str, seconds: f64| lang.text(key).replace("%d:%02d", &clock(seconds));
        center(canvas, middle, 8, 3, &self.passed_head(passed), MINT);
        let name = lang.text(chapter.book().title);
        let name = lang.fill("«{title}»", &[("title", name)]);
        center(canvas, middle, 36, 2, &name, LIGHT);
        canvas.play(&stars.list, (0, 0), light, Material::Lit);
        let labels = [
            lang.text("пройдена").to_owned(),
            lang.text("без передышек").to_owned(),
            if is_russian {
                format!("быстрее {}", clock(*par))
            } else {
                timed("быстрее %d:%02d", *par)
            },
        ];
        for (i, (label, got)) in (0..).zip(labels.iter().zip(marks)) {
            let ink = if *got { 0xffeb99 } else { DIM };
            center(canvas, middle + (i - 1) * STEP_X, 104, 1, label, ink);
        }
        let mut y = 118;
        if *fresh > 0 && shown > 1.6 {
            let fish = i32::from(*fresh) * 5;
            let words = if is_russian {
                format!("Новый рекорд звёзд! Рыбок: +{fish}")
            } else {
                let more = lang.text("Рыбки: %d").replace("%d", &format!("+{fish}"));
                format!("{} {more}", lang.text("Новый рекорд звёзд!"))
            };
            center(canvas, middle, y, 1, &words, GOLD);
        }
        y += 14;
        let letters = text::fit(600 / BIG);
        for part in self.outro_words(passed) {
            for row in wrap(&part, letters) {
                center(canvas, middle, y, BIG, &row, TEXT);
                y += 7 * BIG + 4;
            }
            y += 3;
        }
        let stats = if is_russian {
            format!("Время главы: {}   Передышек: {deaths}", clock(*took))
        } else {
            let rests = lang
                .text("Передышек: %d")
                .replace("%d", &deaths.to_string());
            format!("{}   {rests}", timed("Время главы: %d:%02d", *took))
        };
        center(canvas, middle, y + 5, BIG, &stats, LIGHT);
    }

    /// Кнопки под итогом: первая — главная.
    fn draw_choices(&self, canvas: &mut Canvas, finale: &Finale) {
        let lang = self.lang;
        let at = self.finale_cursor();
        for (i, (choice, area)) in self.choices(finale).into_iter().enumerate() {
            let words = match choice {
                Choice::Next(next) => {
                    let n = next.number().to_string();
                    lang.fill("Дальше: глава {n}", &[("n", &n)])
                }
                Choice::Again => lang.text("Ещё раз").into(),
                Choice::Stay => lang.text("Остаться на планете").into(),
                Choice::Leave => lang.text("В меню").into(),
                Choice::Home => lang.text("Вернуться").into(),
                Choice::Begin => lang.text(self.begin_label()).into(),
            };
            let is_main = i == 0;
            let is_hot = holds(area, at) && (!self.by_touch() || self.is_steered());
            let fill = match (is_main, is_hot) {
                (true, true) => PLAY_HOVER,
                (true, false) => PLAY_FILL,
                (false, _) => shade(is_hot, false),
            };
            let fill = if finale.shown < finale.guard() {
                blend(BACKGROUND, fill, 128)
            } else {
                fill
            };
            let [x, y, wide, tall] = area;
            wide_button(canvas, (x, y, wide, tall), &words, is_main || is_hot, fill);
        }
    }
}
