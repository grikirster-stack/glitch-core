//! Журнал котика: какие страницы он прочёл и какие записки нашёл (scripts/autoload/tech.gd). Сами
//! тексты — в [`Tales`], их даёт сид дома.
//!
//! Страницы читают на терминалах, записки лежат ещё и в шкатулках теней. Всё это летит с котиком
//! в другой край.

use super::GameWorld;
use crate::{
    godot::Variant,
    lore::{letter_title, note_words, Page, Tales, LETTER_COUNT, PARTS},
    terrain::Biome,
};
use alloc::{format, string::String, vec::Vec};

/// Записка терминала — от сида края и номера главы.
const NOTE: i64 = 0x4E4F_5445;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Diary {
    /// Номера страниц по порядку чтения, как в файле: страницу новее этой версии игра сохранит.
    read: Vec<i64>,
    /// Записки по порядку находки, вместе с числами, из которых их собрали.
    notes: Vec<String>,
}

/// Что рассказал терминал.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Told {
    /// Глава дневника или кусочек письма.
    Page(Page),
    /// Прочитано уже всё: записка.
    Note,
    /// Ничего нового.
    Nothing,
}

impl Diary {
    pub(super) fn load(file: Option<&Variant>) -> Self {
        let list = |key| file.map_or(&[][..], |file| file.list(key));
        Self {
            read: list("read_chapters")
                .iter()
                .filter_map(Variant::as_int)
                .collect(),
            notes: list("fragments")
                .iter()
                .filter_map(|note| note.as_str().map(String::from))
                .collect(),
        }
    }

    pub(super) fn save(&self) -> Variant {
        let mut file = Variant::Nil;
        file.set("read_chapters", Variant::from_iter(self.read.iter().copied()));
        let notes = self.notes.iter().map(String::as_str);
        file.set("fragments", Variant::from_iter(notes));
        file
    }

    /// Прочитанные страницы, последняя — в конце.
    pub fn pages(&self) -> impl DoubleEndedIterator<Item = Page> + '_ {
        self.read.iter().filter_map(|&number| Page::from_number(number))
    }

    pub fn has(&self, page: Page) -> bool {
        self.read.contains(&page.number())
    }

    /// Слова записок, последняя найденная — в конце.
    pub fn notes(&self) -> impl DoubleEndedIterator<Item = &str> {
        self.notes.iter().map(|note| note_words(note))
    }

    /// Сколько кусочков этого письма найдено.
    pub fn parts(&self, land: u8) -> u8 {
        let found = (0..PARTS).filter(|&part| self.has(Page::Letter { land, part }));
        found.count() as u8
    }

    pub fn is_whole(&self, land: u8) -> bool {
        self.parts(land) == PARTS
    }

    /// Нашёл ли котик хоть кусочек какого-нибудь письма.
    pub fn has_letters(&self) -> bool {
        self.pages().any(|page| matches!(page, Page::Letter { .. }))
    }

    /// Записать найденное. `false` — такая записка уже есть. Записки старых версий лежат без чисел.
    fn keep(&mut self, note: String) -> bool {
        let old = note_words(&note);
        let known = self.notes.iter().any(|kept| *kept == note || kept == old);
        if !known {
            self.notes.push(note);
        }
        !known
    }
}

impl GameWorld {
    /// Тексты дневника, писем и записок этой игры.
    pub fn tales(&self) -> Tales {
        Tales::new(self.home)
    }

    /// Письмо этого края, считая от Снега. `None` — писем тут нет: дома, в мастерской, на чужой
    /// карте и в игре, которая началась не в Мурграде.
    fn letter_land(&self) -> Option<u8> {
        let own = self.rest.text("world_pack", "").is_empty() && !self.is_workshop();
        let from_home = self.voyage.visited.contains(&Biome::Meadow);
        let land = (self.land.biome as u8).checked_sub(1)?;
        (own && from_home && land < LETTER_COUNT).then_some(land)
    }

    /// Следующий кусочек письма этого края. `None` — письмо сложено, или его тут нет.
    pub fn next_letter(&self) -> Option<Page> {
        let land = self.letter_land()?;
        let mut parts = (0..PARTS).map(|part| Page::Letter { land, part });
        parts.find(|&page| !self.diary.has(page))
    }

    /// Терминал главы `chapter` рассказывает: в чужом краю — следующий кусочек письма, потом свою
    /// главу, потом ту, которой ещё не читали, а прочли все — записку.
    pub(super) fn open_page(&mut self, chapter: Option<u8>) -> Told {
        let own = chapter.map(Page::Chapter);
        let own = own.filter(|&page| !self.diary.has(page));
        if let Some(page) = self.next_letter().or(own) {
            self.read_page(page);
            return Told::Page(page);
        }
        let Some(chapter) = chapter.filter(|_| self.rest.text("world_pack", "").is_empty()) else {
            return Told::Nothing;
        };
        let chapters = Page::all().filter(|page| matches!(page, Page::Chapter(_)));
        let fresh = chapters.into_iter().find(|&page| !self.diary.has(page));
        if let Some(page) = fresh {
            self.read_page(page);
            return Told::Page(page);
        }
        let seed = self.land.seed ^ NOTE ^ (i64::from(chapter) * 7919);
        if self.diary.keep(self.tales().signed_note(seed)) {
            Told::Note
        } else {
            Told::Nothing
        }
    }

    /// Новая страница в журнале. О сложенном письме помнит и хроника мира.
    fn read_page(&mut self, page: Page) {
        self.diary.read.push(page.number());
        let words = match page {
            Page::Chapter(chapter) => {
                let title = self.tales().chapters[usize::from(chapter)].title;
                format!("Журнал: глава «{title}» (J)")
            }
            Page::Letter { land, .. } if self.diary.is_whole(land) => {
                let title = letter_title(land);
                self.note_thing(["letter", "", title], 1);
                format!("{title} — сложено! Прочитай в журнале (J)")
            }
            Page::Letter { land, .. } => {
                let (title, found) = (letter_title(land), self.diary.parts(land));
                format!("{title}: кусочек {found} из {PARTS} (J)")
            }
        };
        self.said.push(words);
    }

    /// Терминалов в краю меньше, чем не хватает кусочков: их прочли ещё до того, как в игре появились
    /// письма. Недостающие находятся сами.
    pub(super) fn find_lost_letter(&mut self) {
        while let Some(page @ Page::Letter { land, .. }) = self.next_letter() {
            let lacks = PARTS - self.diary.parts(land);
            if usize::from(lacks) <= self.land.terminals.len() {
                return;
            }
            self.read_page(page);
        }
    }
}
