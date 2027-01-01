//! «Файл мира»: отправить мир другу или удалить его («Отправить другу» и «Удалить» в scripts/ui/main_menu.gd). Пока эта
//! страница открыта, за ней нельзя переключить карту и начать игру.
use super::{Canvas, Page};
use crate::{
    keys::Labels,
    screen::Device,
    text, title,
    worlds::{self, parcel, MapFile},
    Action, App, Touch,
};
use std::{fs, path::PathBuf};

type Area = [i32; 4];
/// Кнопка на странице своего мира, между стрелками и «Продолжить».
const OPEN: Area = [129, 297, 92, 44];
const SEND: Area = [52, 92, 536, 44];
const REMOVE: Area = [52, 178, 536, 44];
const BACK: Area = [52, 268, 134, 44];
/// Стоит не там, где была «Удалить мир»: двойным нажатием мир не стереть.
const SURE: Area = [262, 268, 326, 44];
/// На его месте, пока об удалении не спросили, — дорога к двери. На телефоне её нет.
const DOOR: Area = SURE;

pub(crate) struct Card {
    /// Мир, каким он был, когда открыли страницу.
    file: MapFile,
    /// «Мурград, день 12» — на странице и в имени файла для друга.
    label: String,
    /// Повреждённый файл можно только удалить.
    can_send: bool,
    /// Миры версии на Godot мы только читаем.
    can_remove: bool,
    /// Спросили ли уже: «Удалить насовсем?»
    armed: bool,
    parcel: Option<PathBuf>,
    notice: Option<&'static str>,
}

pub(super) fn inside([x, y, w, h]: Area, u: i32, v: i32) -> bool {
    (x..x + w).contains(&u) && (y..y + h).contains(&v)
}

impl App {
    /// Есть ли на странице кнопка «Файл мира». С повреждённым миром Godot сделать нечего.
    pub(crate) fn offers_parcel(&self) -> bool {
        self.offers_favorite()
            && matches!(&self.page, Some(Page::Own(own)) if own.map.is_ok() || !own.godot)
    }

    pub(crate) fn open_parcel(&mut self) {
        let Some(Page::Own(own)) = &self.page else {
            return;
        };
        if own.is_open {
            // Пока мир держит сервер, файл в игре прежний: ни отправить, ни удалить его нельзя.
            return self.open_hearth();
        }
        let path = &self.own[own.number];
        let Ok(bytes) = fs::read(path) else {
            self.refusal = Some("Файл не читается");
            return;
        };
        let lang = crate::tr::Lang::from_code(&self.profile.language);
        let label = match &own.map {
            Ok(_) => {
                let (title, day) = (own.title(lang), own.day.to_string());
                lang.fill("{title}, день {day}", &[("title", &title), ("day", &day)])
            }
            Err(_) => own.name.clone(),
        };
        self.parcel = Some(Card {
            file: MapFile::new(path, bytes),
            label,
            can_send: own.map.is_ok(),
            can_remove: !own.godot,
            armed: false,
            parcel: None,
            notice: None,
        });
        self.refusal = None;
        self.touches
            .values_mut()
            .for_each(|touch| *touch = Touch::Blocked);
    }

    pub(crate) fn choose_parcel(&mut self, action: Action) {
        let Some(mut card) = self.parcel.take() else {
            return;
        };
        match action {
            Action::Close | Action::Atlas | Action::Jump | Action::Use | Action::Rocket => {
                if !std::mem::take(&mut card.armed) {
                    return;
                }
            }
            // При назначении удаления на Shift модификатор приходит первым.
            Action::Shift => (),
            Action::Right if !card.armed && self.offers_hearth() => return self.open_hearth(),
            Action::Take if card.can_remove && !card.armed => {
                card.armed = true;
                card.notice = None;
            }
            Action::Take if card.can_remove => {
                if parcel::remove(&self.worlds, &card.file).is_ok() {
                    return self.forget_page();
                }
                card.armed = false;
                card.notice = Some("Мир не удалился. Открой его заново");
            }
            Action::Enter if card.can_send && !card.armed => {
                let player = worlds::player(&self.profile, self.home);
                let sent = worlds::open(card.file.path(), player).ok();
                let sent =
                    sent.and_then(|world| parcel::pack(&self.worlds, &world, &card.label).ok());
                card.notice = sent
                    .is_none()
                    .then_some("Файл не собрался. Проверь, есть ли место");
                card.parcel = sent;
            }
            _ => card.armed = false,
        }
        self.parcel = Some(card);
    }

    /// Мира больше нет: покажем соседний, а когда он был последним — новый.
    fn forget_page(&mut self) {
        let place = match &self.page {
            Some(Page::Own(own)) => own.place,
            _ => 0,
        };
        self.find_worlds();
        self.page = Some(match self.own.len() {
            0 => self.first_page(),
            count => self.own_page(self.order.at(place.min(count - 1))),
        });
    }

    /// Файл мира, который игрок отправляет другу. На телефоне его отдают окну «Поделиться», на компьютере кладут в
    /// буфер обмена. Вышло ли, скажет [`App::parcel_sent`].
    /// Из мира так же уходят песня и открытка, а из меню — снимок из альбома ([`App::asks_scribe`]).
    pub fn asks_parcel(&mut self) -> Option<PathBuf> {
        match &mut self.parcel {
            Some(card) => card.parcel.take(),
            None => self.asks_scribe(),
        }
    }

    pub fn parcel_sent(&mut self, done: bool) {
        let is_phone = self.home == Device::Touch;
        if let Some(scene) = self.scene.as_mut().filter(|_| self.parcel.is_none()) {
            return scene.parcel_sent(done);
        }
        let album = self.menu.as_mut().and_then(|menu| menu.album.as_mut());
        if let Some(page) = album.filter(|_| self.parcel.is_none()) {
            return page.sending.sent(done, is_phone);
        }
        if let Some(card) = &mut self.parcel {
            card.notice = Some(match done {
                false => "Не получилось. Попробуй ещё раз",
                true if is_phone => "Друг нажмёт на файл и выберет «Мур-Глитч»",
                true => "Файл скопирован. Вставь его в чат другу или в папку: Ctrl+V",
            });
        }
    }

    /// `true` — касание досталось этой странице или её кнопке.
    pub(crate) fn tap_parcel(&mut self, x: i32, y: i32, fresh: bool) -> bool {
        let Some(card) = &self.parcel else {
            let opens = fresh && self.offers_parcel() && inside(OPEN, x, y);
            if opens {
                self.open_parcel();
            }
            return opens;
        };
        let buttons = if card.armed {
            [
                (BACK, Action::Close),
                (REMOVE, Action::Close),
                (SURE, Action::Take),
            ]
        } else {
            [
                (BACK, Action::Close),
                (REMOVE, Action::Take),
                (SEND, Action::Enter),
            ]
        };
        let door = (!card.armed).then_some((DOOR, Action::Right));
        let mut buttons = door.into_iter().chain(buttons);
        let hit = buttons.find(|&(area, _)| inside(area, x, y));
        if let Some((_, action)) = hit.filter(|_| fresh) {
            self.choose_parcel(action);
        }
        true
    }

    /// Возвращает true, когда «Файл мира» занимает всю страницу.
    pub(crate) fn draw_parcel(&self, c: &mut Canvas) -> bool {
        let labels = Labels {
            device: self.device,
            keys: self.profile.keys,
        };
        let pointer = self.atlas_pointer();
        let lang = c.lang;
        let Some(card) = &self.parcel else {
            if self.offers_parcel() {
                let [x, y, w, _] = OPEN;
                title::control(c, OPEN.into(), pointer.over(OPEN));
                let middle = x + w / 2;
                let is_open = matches!(&self.page, Some(Page::Own(own)) if own.is_open);
                let (picture, ink, words) = if is_open {
                    ([8, 28, 62, 127, 62, 54, 54], title::GOLD, "Дверь открыта")
                } else {
                    ([127, 99, 85, 73, 65, 65, 127], title::MINT, "Файл мира")
                };
                c.symbol(middle - 7, y + 6, 2, &picture, 7, ink);
                title::centered(c, middle, y + 27, 1, lang.text(words), title::TEXT);
                let key = match self.device {
                    Device::Keys => labels.key("F"),
                    Device::Gamepad => "↓",
                    Device::Touch => "",
                };
                title::centered(c, middle, y - 15, 1, key, title::LIGHT);
            }
            return false;
        };
        title::page(c, lang.text("Файл мира"), 3);
        pointer.cover();
        let label = text::cut(&card.label, text::fit(592));
        title::centered(c, 320, 54, 1, &label, title::LIGHT);
        let key = |on_keys: &'static str, on_pad: &'static str| match self.device {
            Device::Keys if on_keys.len() == 1 => labels.key(on_keys),
            Device::Keys => on_keys,
            Device::Gamepad => on_pad,
            Device::Touch => "",
        };
        let named = |key: &str, words: &str| {
            let words = lang.text(words);
            if key.is_empty() {
                words.to_owned()
            } else {
                format!("{key}  {words}")
            }
        };
        let button = |c: &mut Canvas, area: Area, label: &str, on: bool, fill: Option<u32>| {
            let hot = on && pointer.over(area);
            if on {
                let fill = fill.unwrap_or(title::shade(hot, false));
                title::wide_button(c, area.into(), label, hot, fill);
            } else {
                title::panel(c, area.into(), title::BORDER, title::BACKGROUND);
                let [x, y, w, h] = area;
                title::centered(c, x + w / 2, y + (h - 14) / 2, 2, label, title::BORDER);
            }
        };
        let (esc, take) = (key("Esc", "B"), key("X", "Y"));
        let note = |c: &mut Canvas, area: Area, words: &str, ink: u32| {
            let lines = text::wrap(lang.text(words), text::fit(536));
            for (i, line) in (0..).zip(&lines) {
                title::centered(c, 320, area[1] + area[3] + 8 + 11 * i, 1, line, ink);
            }
        };
        if card.armed {
            button(c, REMOVE, &named(esc, "Оставить"), true, None);
            button(
                c,
                SURE,
                &named(take, "Удалить насовсем"),
                true,
                Some(title::CONFIRM),
            );
            button(c, BACK, lang.text("Назад"), true, None);
            title::centered(c, 320, 104, 2, lang.text("Удалить этот мир?"), title::GOLD);
            let gone = lang.text("Он исчезнет насовсем вместе со своими копиями.");
            title::centered(c, 320, 134, 1, gone, title::TEXT);
            return true;
        }
        let is_phone = self.home == Device::Touch;
        button(
            c,
            SEND,
            &named(key("Enter", "A"), "Отправить другу"),
            card.can_send,
            None,
        );
        button(
            c,
            REMOVE,
            &named(take, "Удалить мир"),
            card.can_remove,
            None,
        );
        button(c, BACK, &named(esc, "Назад"), true, None);
        if self.offers_hearth() {
            button(c, DOOR, &named(key("→", "→"), "Дверь друзьям"), true, None);
        }
        let sending = match (card.can_send, is_phone) {
            (false, _) => "Этот файл не читается. Его можно только удалить.",
            (true, true) => {
                "Файл с этим миром уйдёт в чат, который ты выберешь. Твой мир останется."
            }
            (true, false) => "Файл с этим миром ляжет в буфер обмена. Твой мир останется.",
        };
        note(c, SEND, sending, title::LIGHT);
        let removing = if card.can_remove {
            "Мир исчезнет насовсем вместе со своими копиями."
        } else {
            "Этот мир лежит у версии на Godot. Удалить его можно только в ней."
        };
        note(c, REMOVE, removing, title::LIGHT);
        if let Some(notice) = card.notice {
            let words = lang.text(notice);
            let size = if text::width(words, 2) < 590 { 2 } else { 1 };
            title::centered(c, 320, 330, size, words, title::GOLD);
        }
        true
    }
}

#[cfg(test)]
mod tests;
