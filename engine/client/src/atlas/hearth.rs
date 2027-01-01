//! «Дверь друзьям»: открыть её, войти и закрыть. Сюда ведёт «Файл мира», а что происходит за дверью, знает `hearth.rs` клиента.
use super::{parcel::inside, Canvas, Page};
use crate::{hearth, keys::Labels, screen::Device, text, title, tr::Lang, Action, App, Touch};
use mur_glitch_core::profile::DEFAULT_NICK;
use std::{fs, path::PathBuf};

type Area = [i32; 4];
const MAIN: Area = [52, 206, 536, 44];
const SHUT: Area = [52, 258, 536, 44];
const BACK: Area = [52, 310, 134, 40];
/// Рядом с «Назад»: открывать ли дверь, когда включат компьютер.
const BOOT: Area = [202, 310, 386, 40];
/// Главная кнопка, когда закрывать нечего: словам над ней просторнее.
const ALONE: Area = [52, 240, 536, 44];
/// Слова стоят отсюда, строка выше букв на столько точек, между абзацами столько, а в ширину они не шире кнопок.
const TOP: i32 = 78;
const LINE: i32 = 4;
const GAP: i32 = 9;
const WIDE: i32 = 536;

pub(crate) struct Card {
    /// Мир, со страницы которого пришли: «Мурград, день 12» — и как он зовётся у друзей. `None` — их туда не зовут.
    world: PathBuf,
    label: String,
    title: Option<String>,
    /// Спросили ли уже: внутри играют, точно закрыть?
    armed: bool,
    notice: Option<&'static str>,
}

/// Что сейчас с дверью.
enum Door {
    Shut,
    Open,
    /// Открыта, но в другой мир.
    Elsewhere,
    /// Её закрывают.
    Closing,
}

impl App {
    /// Есть ли на странице мира кнопка «Дверь друзьям». Мир версии на Godot сперва берут себе: зайти в него один раз.
    pub(crate) fn offers_hearth(&self) -> bool {
        self.server.can_raise() && matches!(&self.page, Some(Page::Own(own)) if !own.godot)
    }

    pub(crate) fn open_hearth(&mut self) {
        let Some(Page::Own(own)) = &self.page else {
            return;
        };
        let world = self.own[own.number].clone();
        let nick = self.profile.nick.as_deref().unwrap_or(DEFAULT_NICK);
        let file = fs::read(&world).unwrap_or_default();
        let lang = Lang::from_code(&self.profile.language);
        let (name, day) = (own.title(lang), own.day.to_string());
        let card = Card {
            label: lang.fill("{title}, день {day}", &[("title", &name), ("day", &day)]),
            title: hearth::title(&file, nick),
            world,
            armed: false,
            notice: None,
        };
        self.find_hearth();
        self.server.look_away();
        (self.parcel, self.refusal) = (None, None);
        self.door = Some(card);
        let touches = self.touches.values_mut();
        touches.for_each(|touch| *touch = Touch::Blocked);
    }

    fn opens_at_boot(&self) -> bool {
        self.server.hearth().is_some_and(|hearth| hearth.is_at_boot)
    }

    fn door_of(&self, card: &Card) -> Door {
        match self.server.hearth() {
            _ if self.server.is_leaving() => Door::Closing,
            None => Door::Shut,
            Some(hearth) if hearth.world == card.world => Door::Open,
            Some(_) => Door::Elsewhere,
        }
    }

    pub(crate) fn choose_door(&mut self, action: Action) {
        let Some(mut card) = self.door.take() else {
            return;
        };
        let door = self.door_of(&card);
        card.notice = None;
        match (action, door) {
            // Пока сервер записывает мир, отойти нельзя: без этого мира страницы нет.
            (_, Door::Closing) => {}
            (Action::Close | Action::Atlas | Action::Jump | Action::Use | Action::Rocket, _) => {
                if !std::mem::take(&mut card.armed) {
                    return self.server.look_away();
                }
            }
            (Action::Enter, Door::Shut) => {
                if let Some(title) = card.title.clone() {
                    match self.light_hearth(&card.world, &title) {
                        Ok(()) => return,
                        Err(why) => card.notice = Some(why),
                    }
                }
            }
            (Action::Enter, Door::Open) if !card.armed => return self.enter_hearth(),
            (Action::Enter, Door::Open) => card.armed = false,
            (Action::Enter, Door::Elsewhere) => return self.go_to_hearth(),
            (Action::Take, Door::Open) => {
                let is_empty = self.server.players() == 0;
                if card.armed || is_empty {
                    card.armed = false;
                    self.door = Some(card);
                    return self.put_out_hearth();
                }
                card.armed = true;
            }
            (Action::Journal, Door::Open) if !card.armed => {
                card.notice = Some(match self.turn_at_boot() {
                    Ok(true) => "Включат компьютер — дверь откроется сама",
                    Ok(false) => "Теперь дверь подождёт, пока ты войдёшь",
                    Err(why) => why,
                });
            }
            _ => card.armed = false,
        }
        self.door = Some(card);
    }

    /// Страница двери из «Играть вместе»: та, что уже открыта, а нет её — последнего мира, куда можно звать друзей.
    pub(crate) fn go_to_hearth(&mut self) {
        self.find_worlds();
        let is_shared = |path: &PathBuf| {
            let file = fs::read(path).unwrap_or_default();
            hearth::title(&file, DEFAULT_NICK).is_some()
        };
        let kept = self.own.iter().position(|path| self.server.keeps(path));
        let number = kept.or_else(|| self.own.iter().position(is_shared));
        if let Some(number) = number {
            self.change_screen();
            self.page = Some(self.own_page(number));
            self.open_hearth();
        }
    }

    /// Сказать на странице двери, почему не вышло. Её уже закрыли — на странице «Играть вместе».
    pub(crate) fn tell_hearth(&mut self, words: &'static str) {
        match &mut self.door {
            Some(card) => card.notice = Some(words),
            None => self.tell_road(words),
        }
    }

    /// `true` — касание досталось этой странице.
    pub(crate) fn tap_door(&mut self, x: i32, y: i32, fresh: bool) -> bool {
        let Some(card) = &self.door else { return false };
        let buttons = self.door_buttons(card);
        let hit = buttons.into_iter().find(|(area, ..)| inside(*area, x, y));
        if let Some((_, action, _)) = hit.filter(|_| fresh) {
            self.choose_door(action);
        }
        true
    }

    /// Кнопки страницы: место, дело и слова.
    fn door_buttons(&self, card: &Card) -> Vec<(Area, Action, &'static str)> {
        let back = (BACK, Action::Close, "Назад");
        match self.door_of(card) {
            Door::Closing => vec![],
            Door::Shut if card.title.is_none() => vec![back],
            Door::Shut => vec![(ALONE, Action::Enter, "Открыть дверь"), back],
            Door::Open if card.armed => vec![
                (MAIN, Action::Close, "Оставить открытой"),
                (SHUT, Action::Take, "Всё равно закрыть"),
            ],
            Door::Open => {
                let boot = if self.opens_at_boot() {
                    "Вместе с компьютером: да"
                } else {
                    "Вместе с компьютером: нет"
                };
                vec![
                    (MAIN, Action::Enter, "Войти"),
                    (SHUT, Action::Take, "Закрыть дверь"),
                    back,
                    (BOOT, Action::Journal, boot),
                ]
            }
            Door::Elsewhere => vec![(ALONE, Action::Enter, "Показать тот мир"), back],
        }
    }

    /// Что сказано над кнопками.
    fn door_words(&self, card: &Card, lang: Lang) -> Vec<String> {
        let own = |words: &str| lang.text(words).to_owned();
        let named = |words: &str, title: &str| lang.fill(words, &[("title", title)]);
        let title = self.server.hearth().map_or("", |hearth| &hearth.title);
        let title = &title::shown_title(title, lang);
        match self.door_of(card) {
            Door::Closing => vec![own("Закрываю дверь: сервер записывает мир…")],
            Door::Shut if card.title.is_none() => {
                vec![own("В этот мир друзей не зовут: он для одного котика.")]
            }
            Door::Shut => {
                let mut words = vec![
                    own("Друзья из дома зайдут в этот мир, даже когда игра закрыта."),
                    own("Держать его будет этот компьютер. Двор, рюкзак и края останутся твоими."),
                ];
                if cfg!(windows) {
                    words.push(own(
                        "Windows спросит про сеть — позови взрослого, пусть нажмёт «Разрешить».",
                    ));
                }
                words
            }
            Door::Open if card.armed => {
                vec![own(
                    "Внутри ещё играют. Закроешь дверь — они выйдут в меню.",
                )]
            }
            Door::Open => {
                let inside = match &self.server.seen {
                    None => own("Спрашиваю…"),
                    Some(None) => own("Сервер спит. Войдёшь — и он проснётся."),
                    Some(Some(_)) if self.server.players() == 0 => own("Внутри пока никого."),
                    Some(Some(_)) => {
                        let count = self.server.players().to_string();
                        lang.fill("Внутри котиков: {count}.", &[("count", &count)])
                    }
                };
                let mut words = vec![
                    named(
                        "Дверь открыта! Друзья жмут «Играть вместе», а там — «{title}».",
                        title,
                    ),
                    inside,
                ];
                // Сообщение встаёт на место этой подсказки.
                if cfg!(windows) && card.notice.is_none() {
                    words.push(own("Закрыть её можно и значком у часов."));
                }
                words
            }
            Door::Elsewhere => vec![named(
                "Дверь уже открыта в другой мир: «{title}». Вторую этот компьютер не удержит.",
                title,
            )],
        }
    }

    /// Строки над кнопками: где они стоят, какого размера и что в них. Перевод бывает длиннее: тогда мелко, зато целиком.
    fn door_rows(&self, card: &Card, lang: Lang) -> Vec<(i32, i32, String)> {
        let letters = text::fit(WIDE);
        let (mut rows, mut top) = (Vec::new(), TOP);
        for words in self.door_words(card, lang) {
            let big = text::wrap(&words, letters / 2);
            let (size, lines) = match big.len() {
                0..=2 => (2, big),
                _ => (1, text::wrap(&words, letters)),
            };
            for line in lines {
                rows.push((top, size, line));
                top += 7 * size + LINE;
            }
            top += GAP;
        }
        rows
    }

    /// `true` — страница двери занимает весь кадр.
    pub(crate) fn draw_door(&self, c: &mut Canvas) -> bool {
        let Some(card) = &self.door else { return false };
        let labels = Labels {
            device: self.device,
            keys: self.profile.keys,
        };
        let (pointer, lang) = (self.atlas_pointer(), c.lang);
        title::page(c, lang.text("Дверь друзьям"), 3);
        pointer.cover();
        let label = text::cut(&card.label, text::fit(592));
        title::centered(c, 320, 54, 1, &label, title::LIGHT);
        for (y, size, words) in self.door_rows(card, lang) {
            title::centered(c, 320, y, size, &words, title::TEXT);
        }
        for (area, action, words) in self.door_buttons(card) {
            let key = match (self.device, action) {
                (Device::Touch, _) => "",
                (Device::Keys, Action::Take) => labels.key("X"),
                (Device::Keys, Action::Journal) => labels.key("J"),
                (Device::Keys, Action::Enter) => "Enter",
                (Device::Keys, _) => "Esc",
                (Device::Gamepad, Action::Take) => "Y",
                (Device::Gamepad, Action::Journal) => "Back",
                (Device::Gamepad, Action::Enter) => "A",
                (Device::Gamepad, _) => "B",
            };
            let words = lang.text(words);
            let label = match key {
                "" => words.to_owned(),
                key => format!("{key}  {words}"),
            };
            let hot = pointer.over(area);
            if action == Action::Journal {
                title::toggle(c, area.into(), self.opens_at_boot(), hot);
                title::wide_label(c, area.into(), &label);
                continue;
            }
            let fill = match (area, action) {
                (SHUT, _) if card.armed => title::CONFIRM,
                (_, Action::Enter) => title::primary(hot, false),
                _ => title::shade(hot, false),
            };
            title::wide_button(c, area.into(), &label, hot, fill);
        }
        if let Some(notice) = card.notice {
            let words = lang.text(notice);
            // Рядом с «Назад» обычно свободно, а у открытой двери там кнопка: сообщение встаёт над всеми ними.
            let (middle, y, wide) = match self.door_of(card) {
                Door::Open if !card.armed => (320, MAIN[1] - 16, WIDE),
                _ => (392, 330, 390),
            };
            let size = if text::width(words, 2) < wide { 2 } else { 1 };
            title::centered(c, middle, y - 7 * size / 2, size, words, title::GOLD);
        }
        true
    }
}

#[cfg(test)]
mod tests;
