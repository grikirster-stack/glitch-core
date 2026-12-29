//! Пока котика не было (docs/come-back.md): карточка «С возвращением!» (`PauseMenu.show_away`) и листок в
//! меню паузы — что вырастет, если уйти сейчас. Правила — engine/src/world/away.rs.
use super::{Area, Button, Page, Scene, Sheet, DIM, EDGE, PAPER, SIDE, TEXT, TITLE};
use crate::{
    render::Canvas,
    screen::{Device, STAGE},
    text::{self, wrap},
};
use mur_glitch_core::{
    catalog::Item,
    world::{Homecoming, News},
};

/// С этих слов начинается приветствие, а на карточке они в названии.
const HELLO: &str = "С возвращением!";
/// Ширина карточки и значок строки: под мышь и под палец.
const DESK: (i32, i32) = (330, 16);
const THUMBS: (i32, i32) = (612, 28);
/// Просвет между значком и словами.
const ASIDE: i32 = 8;
/// Когда и о чём игра зовёт, — под вопросом мелкими буквами.
const CALLS: &str =
    "Только о твоём деле: раз в день, после школы и до вечера. Выключить можно в «Настройках».";
/// Строка мелких букв и поля листка.
const LINE: i32 = 11;
const PAD: i32 = 10;

impl Scene {
    /// Котик вернулся, а без него в мире многое выросло: мир подождёт, пока он прочитает. С `question` карточка
    /// ещё и спросит, звать ли его уведомлением.
    pub(crate) fn greet(&mut self, home: &Homecoming, question: Option<String>) {
        let news = home.card().to_vec();
        self.say(&news[0].words);
        self.show_home_rows(news, question);
    }

    /// Возвращение по сети: мир хозяина не останавливается, карточку читает только вошедший.
    pub(in crate::scene) fn greet_missed(&mut self, hello: String, story: String) {
        self.notify_shown(&hello, None);
        let news = vec![
            News {
                words: hello,
                icon: Item::NONE,
            },
            News {
                words: story,
                icon: Item::GARLAND,
            },
        ];
        self.show_home_rows(news, None);
    }

    fn show_home_rows(&mut self, news: Vec<News>, question: Option<String>) {
        self.open_pause();
        if let Some(pause) = &mut self.pause {
            (pause.page, pause.direct, pause.news) = (Page::Home, true, news);
            pause.question = question;
        }
        if self.device == Device::Gamepad {
            self.lead_pause();
        }
    }

    /// Вопрос и пояснение к нему: какими буквами и по строкам.
    fn lay_question(&self, question: &str, wide: i32) -> Vec<(i32, Vec<String>)> {
        let big = self.sizes().big;
        let lay = |words: &str, big: i32| (big, wrap(&self.in_lang(words), text::fit(wide / big)));
        vec![lay(question, big), lay(CALLS, 1)]
    }

    pub(super) fn lay_home(&self, news: &[News], question: Option<&str>) -> Sheet {
        let [hello, rows @ ..] = news else {
            return Sheet::default();
        };
        let sizes = self.sizes();
        let (wide, icon) = if self.phone { THUMBS } else { DESK };
        let lay = |big: i32, count: usize| {
            let letters = text::fit((wide - icon - ASIDE) / big);
            let rows = rows.iter().take(count);
            let rows = rows.map(|News { words, icon: item }| {
                let lines = wrap(&self.in_lang(words), letters);
                let tall = (lines.len() as i32 * (7 * big + 4)).max(icon) + 4;
                (*item, lines, tall)
            });
            let rows: Vec<_> = rows.collect();
            let high = rows.iter().map(|(.., tall)| tall).sum::<i32>();
            (big, rows, high)
        };
        let asks = question.map_or(Vec::new(), |question| self.lay_question(question, wide));
        let tall = |(big, lines): &(i32, Vec<String>)| lines.len() as i32 * (7 * big + 4) + 4;
        let asked = asks.iter().map(tall).sum::<i32>();
        let foot = asked + sizes.gap + sizes.tall;
        // Семь длинных строк крупными буквами на телефон не влезут. А рядом с вопросом уступают место последние:
        // первым на карточке стоит хозяйство, о нём и спрашивают.
        let fits = |high: i32| sizes.head() + high + foot + SIDE <= STAGE.size.1;
        let least = if question.is_some() { 1 } else { rows.len() };
        let (big, rows, high) = (least..=rows.len())
            .rev()
            .flat_map(|count| [lay(sizes.big, count), lay(1, count)])
            .find(|&(.., high)| fits(high))
            .unwrap_or_else(|| lay(1, least));
        let (frame, mut y) = self.lay((wide, high + foot));
        let left = frame.0 + (frame.2 - wide) / 2;
        let news = rows.into_iter().map(|(item, lines, tall)| {
            let area = Area(left, y, wide, tall);
            y += tall;
            (area, item, big, lines)
        });
        let news = news.collect();
        let asks = asks.into_iter().map(|part| {
            let area = Area(left, y, wide, tall(&part));
            y += area.3;
            (area, part.0, part.1)
        });
        Sheet {
            news,
            asks: asks.collect(),
            frame: Some(frame),
            title: HELLO,
            lead: hello
                .words
                .strip_prefix(HELLO)
                .or_else(|| hello.words.strip_prefix(self.lang.text(HELLO)))
                .unwrap_or(&hello.words)
                .trim()
                .into(),
            buttons: self.foot(
                frame,
                match question {
                    Some(_) => vec![
                        (Button::Ring(true), "Звать"),
                        (Button::Ring(false), "Не звать"),
                    ],
                    None => vec![(Button::Resume, "Играть")],
                },
            ),
            ..Sheet::default()
        }
    }

    /// Обещание меню паузы по строкам: на телефоне оно под кнопками, а под мышь — на листке сбоку.
    fn promise(&self) -> Vec<String> {
        let pause = self.pause.as_ref();
        let Some(pause) = pause.filter(|p| p.page == Page::Menu && !p.promise.is_empty()) else {
            return Vec::new();
        };
        let wide = if self.phone { THUMBS.0 } else { self.leaf().2 };
        wrap(&self.in_lang(&pause.promise), text::fit(wide - 2 * PAD))
    }

    /// Место листка справа от меню.
    fn leaf(&self) -> Area {
        let edge = (STAGE.size.0 + self.sizes().wide) / 2 + SIDE + ASIDE;
        Area(edge, 0, STAGE.size.0 - edge - ASIDE, 0)
    }

    /// Сколько точек кнопкам меню надо под него оставить.
    pub(super) fn promise_height(&self) -> i32 {
        let lines = if self.phone { self.promise().len() } else { 0 };
        lines as i32 * LINE
    }

    pub(super) fn pin_promise(&self, sheet: &mut Sheet) {
        let lines = self.promise();
        let Some(Area(_, top, _, tall)) = sheet.frame.filter(|_| !lines.is_empty()) else {
            return;
        };
        let high = lines.len() as i32 * LINE;
        let area = if self.phone {
            for (_, area, _) in &mut sheet.buttons {
                area.1 -= high / 2;
            }
            Area(0, top + tall - SIDE - high, STAGE.size.0, high)
        } else {
            let Area(x, _, wide, _) = self.leaf();
            Area(x, top, wide, high + 2 * PAD - 4)
        };
        sheet.aside = Some((area, lines));
    }

    pub(super) fn draw_home(&self, canvas: &mut Canvas, sheet: &Sheet) {
        let icon = if self.phone { THUMBS.1 } else { DESK.1 };
        for (Area(x, y, _, tall), item, big, lines) in &sheet.news {
            if *item != Item::NONE {
                self.draw_icon(canvas, *item, (*x, y + (tall - icon) / 2), icon);
            }
            let down = 7 * big + 4;
            let top = y + (tall - lines.len() as i32 * down + 4) / 2;
            for (i, line) in (0..).zip(lines) {
                canvas.label(x + icon + ASIDE, top + i * down, *big, line, TEXT);
            }
        }
        for ((Area(x, y, wide, _), big, lines), ink) in sheet.asks.iter().zip([TITLE, DIM]) {
            let down = 7 * big + 4;
            for (i, line) in (0..).zip(lines) {
                canvas.centred(Area(*x, y + 4 + i * down, *wide, 7 * big), *big, line, ink);
            }
        }
        let Some((Area(x, y, wide, tall), lines)) = &sheet.aside else {
            return;
        };
        if self.phone {
            for (i, line) in (0..).zip(lines) {
                canvas.centred(Area(*x, y + i * LINE, *wide, 7), 1, line, DIM);
            }
            return;
        }
        crate::title::panel(canvas, (*x, *y, *wide, *tall), EDGE, PAPER);
        for (i, line) in (0..).zip(lines) {
            canvas.label(x + PAD, y + PAD + i * LINE, 1, line, DIM);
        }
    }
}
