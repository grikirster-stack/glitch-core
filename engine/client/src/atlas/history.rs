//! Автосохранения выбранного мира. Пока список открыт, за ним нельзя
//! переключить карту, начать игру или включить туман.
use super::{Canvas, Page};
use crate::{
    keys::Labels,
    screen::Device,
    text, title,
    worlds::{
        self,
        history::{CopyInfo, History},
    },
    Action, App, Touch,
};
use mur_glitch_core::daily::Date;

type Area = [i32; 4];
const OPEN: Area = super::FOG_OR_COPIES;
const BACK: Area = [52, 268, 134, 44];
const LOAD: Area = [194, 268, 211, 44];
const REMOVE: Area = [413, 268, 175, 44];
const UP: Area = [544, 69, 44, 44];
const DOWN: Area = [544, 210, 44, 44];
const ROWS: usize = 4;
fn row(i: usize) -> Area {
    [52, 69 + 47 * i as i32, 484, 44]
}

pub(crate) struct Card {
    list: History,
    number: usize,
    selected: usize,
    armed: bool,
    notice: Option<&'static str>,
}

impl Card {
    fn first(&self) -> usize {
        self.selected / ROWS * ROWS
    }

    fn select(&mut self, i: usize) {
        self.selected = i;
        self.armed = false;
        self.notice = None;
    }

    fn shift(&mut self, step: i32) {
        let n = self.list.rows().len() as i32;
        self.select((self.selected as i32 + step).rem_euclid(n) as usize);
    }
}

fn inside([x, y, w, h]: Area, u: i32, v: i32) -> bool {
    (x..x + w).contains(&u) && (y..y + h).contains(&v)
}

impl App {
    fn copy_slot(&self) -> Option<usize> {
        match &self.page {
            Some(Page::Own(own)) if own.copies > 0 && !own.godot => Some(own.number),
            _ => None,
        }
    }

    pub(crate) fn open_copies(&mut self) -> bool {
        let Some(number) = self.copy_slot() else {
            return false;
        };
        let player = worlds::player(&self.profile, self.home);
        self.refusal = None;
        self.touches.values_mut().for_each(|t| *t = Touch::Blocked);
        match History::open(&self.worlds, &self.own[number], player) {
            Ok(list) if !list.rows().is_empty() => {
                self.history = Some(Card {
                    list,
                    number,
                    selected: 0,
                    armed: false,
                    notice: None,
                });
            }
            _ => {
                self.page = Some(self.own_page(number));
                self.refusal = Some("Список копий изменился");
            }
        }
        true
    }

    pub(crate) fn choose_copy(&mut self, action: Action) {
        let Some(mut card) = self.history.take() else {
            return;
        };
        let index = card.selected;
        let number = card.number;
        match action {
            Action::Close | Action::Atlas | Action::Jump | Action::Use if card.armed => {
                card.armed = false;
            }
            Action::Close | Action::Atlas | Action::Jump | Action::Use => return,
            Action::Left | Action::Up => card.shift(-1),
            Action::Right | Action::Down | Action::Save => card.shift(1),
            // При назначении удаления на Shift модификатор приходит первым.
            Action::Shift => (),
            Action::Take if !card.armed => {
                card.notice = None;
                card.armed = true;
            }
            Action::Take => {
                card.armed = false;
                if card.list.remove(index).is_err() {
                    card.notice = Some("Копия не удалена. Открой список заново");
                } else {
                    self.page = Some(self.own_page(number));
                    if self.copy_slot().is_some() {
                        self.open_copies();
                        if let Some(new) = &mut self.history {
                            new.select(index.min(new.list.rows().len() - 1));
                        }
                    }
                    return;
                }
            }
            Action::Enter => {
                card.armed = false;
                if let Some(why) = card.list.rows()[index].error {
                    card.notice = Some(why);
                } else {
                    let player = worlds::player(&self.profile, self.home);
                    if card.list.restore(index, player).is_err() {
                        card.notice =
                            Some("Не удалось вернуть мир. Проверь файл и открой список заново");
                    } else {
                        if !self.reopen(number) {
                            self.page = Some(self.own_page(number));
                            self.refusal = Some("Мир восстановлен, но не открылся");
                        }
                        return;
                    }
                }
            }
            _ => card.armed = false,
        }
        self.history = Some(card);
    }

    pub(crate) fn tap_copies(&mut self, x: i32, y: i32, fresh: bool) -> bool {
        let hit = |r| inside(r, x, y);
        let Some(card) = &mut self.history else {
            return fresh
                && self.workshop.is_none()
                && !self.marks.open()
                && hit(OPEN)
                && self.open_copies();
        };
        if !fresh {
            return true;
        }
        for i in 0..ROWS {
            let at = card.first() + i;
            if hit(row(i)) && at < card.list.rows().len() {
                card.select(at);
                return true;
            }
        }
        let buttons = [
            (BACK, Action::Close),
            (LOAD, Action::Enter),
            (REMOVE, Action::Take),
            (UP, Action::Up),
            (DOWN, Action::Down),
        ];
        if let Some((_, a)) = buttons.into_iter().find(|&(r, _)| hit(r)) {
            if card.list.rows().len() > 1 || !matches!(a, Action::Up | Action::Down) {
                self.choose_copy(a);
            }
        } else {
            card.armed = false;
        }
        true
    }

    /// Возвращает true, когда список занимает всю страницу атласа.
    pub(crate) fn draw_copies(&self, c: &mut Canvas) -> bool {
        let labels = Labels {
            device: self.device,
            keys: self.profile.keys,
        };
        let pointer = self.atlas_pointer();
        let lang = c.lang;
        let Some(card) = &self.history else {
            if let Some(Page::Own(own)) = &self.page {
                if !own.godot && own.map.is_ok() {
                    let enabled = own.copies > 0;
                    let mark = match self.device {
                        Device::Keys => format!("{} · {}", labels.key("E"), own.copies),
                        Device::Gamepad => format!("X · {}", own.copies),
                        Device::Touch => format!("{}", own.copies),
                    };
                    if enabled {
                        title::control(c, OPEN.into(), pointer.over(OPEN));
                    } else {
                        title::panel(c, OPEN.into(), title::BORDER, title::BACKGROUND);
                    }
                    title::centered(
                        c,
                        OPEN[0] + OPEN[2] / 2,
                        43,
                        2,
                        lang.text("Копии"),
                        if enabled { title::TEXT } else { title::LIGHT },
                    );
                    title::centered(
                        c,
                        OPEN[0] + OPEN[2] / 2,
                        66,
                        1,
                        &mark,
                        if enabled { title::MINT } else { title::LIGHT },
                    );
                }
            }
            return false;
        };
        title::page(c, lang.text("Автосохранения"), 3);
        pointer.cover();
        let rows = card.list.rows();
        if let Some(Page::Own(own)) = &self.page {
            let (now, all) = ((card.selected + 1).to_string(), rows.len().to_string());
            let which = lang.fill("{now} из {all}", &[("now", &now), ("all", &all)]);
            let label = format!("{}  ·  {which}", text::cut(&own.title(lang), 43));
            title::centered(c, 320, 51, 1, &label, title::LIGHT);
        }
        let hot = |r: Area| pointer.over(r);
        for (i, copy) in rows.iter().skip(card.first()).take(ROWS).enumerate() {
            let area = row(i);
            let selected = card.first() + i == card.selected;
            title::toggle(c, area.into(), selected, hot(area));
            copy.draw(c, area, self.zone);
        }
        for (area, glyph) in [(UP, [4, 14, 31, 4, 4]), (DOWN, [4, 4, 31, 14, 4])] {
            if rows.len() == 1 {
                break;
            }
            title::control(c, area.into(), hot(area));
            c.symbol(area[0] + 15, area[1] + 15, 3, &glyph, 5, title::TEXT);
        }
        let (back, load, remove) = (
            lang.text("Назад"),
            lang.text("Вернуть"),
            lang.text("Удалить"),
        );
        let ([back, load], remove) = match self.device {
            Device::Keys => (
                [format!("Esc {back}"), format!("Enter {load}")],
                format!("{} {remove}", labels.key("X")),
            ),
            Device::Gamepad => (
                [format!("B {back}"), format!("A {load}")],
                format!("Y {remove}"),
            ),
            Device::Touch => ([back.into(), load.into()], remove.into()),
        };
        let ok = rows[card.selected].error.is_none();
        title::wide_button(
            c,
            BACK.into(),
            &back,
            hot(BACK),
            title::shade(hot(BACK), false),
        );
        title::wide_button(
            c,
            LOAD.into(),
            if ok {
                load.as_str()
            } else {
                lang.text("Недоступно")
            },
            ok,
            if !ok {
                title::BACKGROUND
            } else if hot(LOAD) {
                title::PLAY_HOVER
            } else {
                title::PLAY_FILL
            },
        );
        let (ask, fill) = if card.armed {
            (lang.text("Точно?"), title::CONFIRM)
        } else {
            (remove.as_str(), title::shade(hot(REMOVE), false))
        };
        title::wide_button(c, REMOVE.into(), ask, hot(REMOVE), fill);
        let info = lang.text(if card.armed {
            "Ещё раз — удалить только эту копию"
        } else {
            card.notice
                .unwrap_or("После возврата можно снова выбрать прежний мир")
        });
        let size = if text::width(info, 2) < 590 { 2 } else { 1 };
        title::centered(
            c,
            320,
            328,
            size,
            &text::cut(info, text::fit(592 / size)),
            if card.armed || card.notice.is_some() {
                title::GOLD
            } else {
                title::LIGHT
            },
        );
        true
    }
}

impl CopyInfo {
    fn draw(&self, c: &mut Canvas, [x, y, w, _]: Area, zone: i64) {
        let lang = c.lang;
        let (title, note) = match self.kind {
            'e' => ("Вход в игру", "Мир перед началом игры"),
            'u' => ("До возврата", "Мир до восстановления копии"),
            _ => ("Рассвет", "Автосохранение в начале дня"),
        };
        let (title, note, day) = (lang.text(title), lang.text(note), self.day.to_string());
        let head = lang.fill("{title} · день {day}", &[("title", title), ("day", &day)]);
        let size = if text::width(&head, 2) <= w - 155 {
            2
        } else {
            1
        };
        c.label(x + 10, y + 8, size, &head, title::TEXT);
        let stamp = date(self.unix, zone);
        let stamp = lang.text(&stamp).to_owned();
        c.label(
            x + w - text::width(&stamp, 1) - 10,
            y + 10,
            1,
            &stamp,
            title::LIGHT,
        );
        let (words, ink) = self
            .error
            .map_or((note, title::LIGHT), |why| (lang.text(why), title::GOLD));
        c.label(x + 10, y + 28, 1, &text::cut(words, text::fit(w - 20)), ink);
    }
}

fn date(unix: i64, zone: i64) -> String {
    if unix <= 0 {
        return "Дата неизвестна".into();
    }
    let t = unix.saturating_add(zone);
    let date = Date::of_clock(t).number();
    let minutes = t.rem_euclid(86400) / 60;
    format!(
        "{:02}.{:02}.{:04} {:02}:{:02}",
        date % 100,
        date / 100 % 100,
        date / 10000,
        minutes / 60,
        minutes % 60
    )
}

#[test]
fn the_date_of_a_copy_follows_the_local_clock_across_midnight() {
    assert_eq!(date(0, 0), "Дата неизвестна");
    assert_eq!(date(23 * 3600, 3 * 3600), "02.01.1970 02:00");
    assert_eq!(date(1, -3600), "31.12.1969 23:00");
}
