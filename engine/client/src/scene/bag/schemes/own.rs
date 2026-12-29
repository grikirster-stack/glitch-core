//! Свои схемы и тетрадь этого мира: запомнить то, что стоит вокруг, отправить другу кодом, вставить его код, назвать,
//! удалить, показать всем. Свои лежат в профиле и ходят с котиком из мира в мир.
use super::{layout::Key, Page, Scene, Wish};
use crate::scene::name::Name;
use mur_glitch_core::{
    body::cell_of,
    chat::Mode,
    scheme::{
        blocks,
        mine::{self, Kept, MINE},
        plain_title, Scheme, PREFIX,
    },
    world::Command,
    worldgen::Cell,
};

/// На телефоне код уходит через «Поделиться», на компьютере ложится в буфер обмена.
const ANDROID: bool = cfg!(target_os = "android");
const CODED: &str = "Код скопирован. Отправь его другу: у него «+ Вставить схему по коду».";
const SENT: &str = "Отправь код другу: у него «+ Вставить схему по коду».";

impl Scene {
    /// Видно ли этому игроку то, что другие написали сами. Когда он один, чужих слов нет.
    pub(super) fn reads_words(&self) -> bool {
        !self.is_shared() || self.chat_mode() == Mode::Text
    }

    /// Название чужой схемы, каким его можно показать.
    pub(super) fn shown_title(&self, scheme: &Scheme) -> String {
        self.shown_words(&scheme.title, scheme.parts.len())
    }

    /// То же, когда от схемы под рукой только название и сколько в ней блоков.
    pub(in crate::scene) fn shown_words(&self, title: &str, count: usize) -> String {
        if self.reads_words() {
            title.into()
        } else {
            plain_title(title, count)
        }
    }

    fn say_scheme(&mut self, words: impl Into<String>) {
        if let Some(book) = &mut self.schemes {
            book.say(words);
        }
    }

    pub(super) fn push_own_scheme(&mut self, key: Key) -> Option<Wish> {
        match (key, self.scheme_page) {
            (Key::Capture, _) => self.remember_scheme(),
            (Key::Paste, _) => return Some(Wish::Paste),
            (Key::Code, _) => {
                let code = self.schemes.as_ref()?.scheme.code();
                self.say_scheme(if ANDROID { SENT } else { CODED });
                return Some(Wish::Share(code));
            }
            (Key::Share, Page::Own(i)) => {
                self.ask(Command::ShareScheme(self.own_schemes[i].clone()));
                self.touched = true;
                self.say_scheme("Схема в тетради этого мира: её увидят все, кто здесь играет.");
            }
            (Key::Delete, Page::Own(i)) => {
                self.own_schemes.remove(i);
                // Перед первой своей — последняя готовая.
                let before = i.checked_sub(1).map(Page::Own);
                self.leaf_schemes(before.unwrap_or(Page::Ready(usize::MAX)));
                self.say_scheme("Схема удалена.");
            }
            (Key::Rename, Page::Own(i)) => {
                let title = &self.own_schemes[i].title;
                let ask = ["Как назвать схему?", "Имя схемы"];
                let name = Name::new(title, ask, self.lang);
                self.schemes.as_mut()?.name = Some(name);
            }
            _ => {}
        }
        None
    }

    /// Блоки логики вокруг котика — новая страница.
    fn remember_scheme(&mut self) {
        let (x, y) = cell_of(self.world.hero.position);
        let nick = match self.world.sower.nick.as_str() {
            "" => "котик",
            nick => nick,
        };
        let Some(scheme) = self.world.capture_scheme(Cell { x, y }, nick) else {
            let words = "Рядом нет блоков логики. Построй схему и встань рядом с ней.";
            return self.say_scheme(words);
        };
        let count = blocks(scheme.parts.len());
        let at = mine::remember(&mut self.own_schemes, scheme);
        self.leaf_schemes(Page::Own(at));
        let title = &self.own_schemes[at].title;
        self.say_scheme(format!(
            "Запомнила: «{title}», {count}. Нажми на название — дай ей имя."
        ));
    }

    /// Лёг ли код в буфер обмена.
    pub(in crate::scene::bag) fn scheme_shared(&mut self, done: bool) {
        if !done {
            self.say_scheme("Не скопировалось. Нажми ещё раз.");
        }
    }

    /// Скопированное пришло от системы: схема из него — новая среди своих.
    pub(in crate::scene::bag) fn paste_scheme(&mut self, text: &str) {
        if self.schemes.is_none() {
            return;
        }
        if text.trim().is_empty() {
            return self.say_scheme(format!(
                "Буфер обмена пуст. Скопируй код схемы — он начинается с «{PREFIX}»."
            ));
        }
        let scheme = match Scheme::decode(text) {
            Ok(scheme) => scheme,
            Err(why) => return self.say_scheme(format!("Схема не вставилась: {why}.")),
        };
        let count = blocks(scheme.parts.len());
        match mine::put(&mut self.own_schemes, scheme) {
            Kept::New(at) => {
                self.leaf_schemes(Page::Own(at));
                let build = if self.world.is_workshop() {
                    "«Поставить схему» — и она встанет рядом целиком."
                } else {
                    "«Построить по схеме» поставит призрак."
                };
                self.say_scheme(format!("Схема в тетради: {count}. {build}"));
            }
            Kept::Known(at) => {
                self.leaf_schemes(Page::Own(at));
                self.say_scheme("Такая схема уже есть — открыла её.");
            }
            Kept::Full => self.say_scheme(format!(
                "В тетради уже {MINE} своих схем — удали лишнюю, и место найдётся."
            )),
        }
    }

    /// Окошко имени закрыли. `save` — «Готово».
    pub(in crate::scene) fn finish_scheme_name(&mut self, save: bool) {
        let name = self.schemes.as_mut().and_then(|book| book.name.take());
        let (Some(name), Page::Own(i)) = (name.filter(|_| save), self.scheme_page) else {
            return;
        };
        if self.own_schemes[i].rename(&name.text) {
            self.show_scheme(self.scheme_page);
            self.say_scheme(
                "Новое имя записано. Его увидят и друг по коду, и мир по кнопке «В мир».",
            );
        } else {
            self.say_scheme("Имя схемы осталось прежним.");
        }
    }

    /// Друзья кладут схемы в тетрадь этого мира и пока она открыта. Страница идёт за своей схемой, а если та ушла —
    /// открывается ближайшая перед ней.
    pub(in crate::scene::bag) fn follow_scheme(&mut self) {
        let (Page::Shared(i), Some(book)) = (self.scheme_page, &self.schemes) else {
            return;
        };
        let is_same = |scheme: &Scheme| {
            scheme.by == book.scheme.by && self.shown_title(scheme) == book.scheme.title
        };
        let schemes = &self.world.schemes;
        if !schemes.get(i).is_some_and(is_same) {
            let place = schemes.iter().position(is_same);
            self.show_scheme(Page::Shared(place.unwrap_or(i.saturating_sub(1))));
        }
    }
}
