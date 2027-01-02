//! Журнал котика: какие страницы он прочёл и какие записки нашёл (scripts/autoload/tech.gd). Сами
//! тексты — в [`Tales`], их даёт сид дома.
//!
//! Страницы читают на терминалах, записки лежат ещё в шкатулках теней и в небесном тайнике. Всё
//! это летит с котиком в другой край.

use super::{mates::Warden, voyage::words::land as land_words, GameWorld};
use crate::{
    catalog::{balance::BLACK_BOX_CRYSTALS, Item},
    godot::Variant,
    inventory::Stack,
    lore::{letter_title, note_words, Page, Tales, Tongue, LETTER_COUNT, PARTS, RUSSIAN},
    state::State,
    terrain::{Biome, Lands},
};
use alloc::{format, string::String, vec::Vec};

/// Записка терминала — от сида края и номера главы.
const NOTE: i64 = 0x4E4F_5445;

#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Diary {
    /// Номера страниц по порядку чтения, как в файле: страницу новее этой версии игра сохранит.
    read: Vec<i64>,
    /// Записки по порядку находки, вместе с числами, из которых их собрали.
    notes: Vec<String>,
}

/// Что рассказал терминал.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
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
        file.set(
            "read_chapters",
            Variant::from_iter(self.read.iter().copied()),
        );
        let notes = self.notes.iter().map(String::as_str);
        file.set("fragments", Variant::from_iter(notes));
        file
    }

    /// Прочитанные страницы, последняя — в конце.
    pub fn pages(&self) -> impl DoubleEndedIterator<Item = Page> + '_ {
        self.read
            .iter()
            .filter_map(|&number| Page::from_number(number))
    }

    pub fn has(&self, page: Page) -> bool {
        self.read.contains(&page.number())
    }

    /// Слова записок, последняя найденная — в конце.
    pub fn notes(&self) -> impl DoubleEndedIterator<Item = &str> {
        self.notes.iter().map(|note| note_words(note))
    }

    /// Записки, как их записали в файл: с числами, по которым их собирают на другом языке
    /// ([`Tales::read_note`]).
    pub fn saved_notes(&self) -> impl DoubleEndedIterator<Item = &str> {
        self.notes.iter().map(String::as_str)
    }

    /// Сколько кусочков этого письма найдено.
    pub fn parts(&self, land: u8) -> u8 {
        let found = (0..PARTS).filter(|&part| self.has(Page::Letter { land, part }));
        found.count() as u8
    }

    pub fn is_whole(&self, land: u8) -> bool {
        self.parts(land) == PARTS
    }

    /// Из каких краёв письма сложены целиком.
    fn whole(&self) -> Lands {
        let mut lands = Lands::default();
        for (number, &land) in Biome::ALL.iter().enumerate().skip(1) {
            if self.is_whole(number as u8 - 1) {
                lands.note(land);
            }
        }
        lands
    }

    /// Нашёл ли котик хоть кусочек какого-нибудь письма.
    pub fn has_letters(&self) -> bool {
        self.pages().any(|page| matches!(page, Page::Letter { .. }))
    }

    /// Прибавить страницы и записки другого края вселенной.
    pub(super) fn absorb(&mut self, other: &Self) {
        for page in &other.read {
            if !self.read.contains(page) {
                self.read.push(*page);
            }
        }
        for note in &other.notes {
            if !self.notes.contains(note) {
                self.notes.push(note.clone());
            }
        }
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
    /// Тексты дневника, писем и записок этой игры. Главы, которые написал автор мира, стоят на месте обычных.
    pub fn tales(&self) -> Tales {
        self.tales_in(&RUSSIAN)
    }

    /// Они же на языке игрока.
    pub fn tales_in(&self, tongue: &'static dyn Tongue) -> Tales {
        let mut tales = Tales::new_in(self.home, tongue);
        for (chapter, (title, text)) in tales.chapters.iter_mut().zip(self.host_chapters()) {
            if !title.is_empty() {
                chapter.title = title.clone().into();
            }
            if !text.is_empty() {
                chapter.text = tongue.word(text).into_owned();
            }
        }
        tales
    }

    /// Есть ли в этой игре письма. Их нет в мастерской, в главе кампании, на чужой карте, на звезде, в новом мире и в
    /// игре, которая началась не в Мурграде, пока котик там не побывал. С сервера туда не летают, и ждать этого незачем.
    pub fn has_mail(&self) -> bool {
        let own = !self.has_pack() && !self.is_workshop() && !self.is_story() && !self.is_beyond();
        own && (self.voyage.visited.contains(&Biome::Meadow) || self.is_alone())
    }

    /// Из каких краёв письма Первой семёрки здесь уже сложены: в них можно войти.
    pub fn letters_found(&self) -> Lands {
        self.diary.whole()
    }

    /// Письмо этого края, считая от Снега. `None` — писем тут нет, и дома тоже.
    pub(super) fn letter_land(&self) -> Option<u8> {
        let land = (self.land.biome as u8).checked_sub(1)?;
        (self.has_mail() && land < LETTER_COUNT).then_some(land)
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
        let Some(chapter) = chapter.filter(|_| !self.has_pack()) else {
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

    /// Новая страница в журнале, он у друзей общий. О сложенном письме помнит и хроника мира.
    fn read_page(&mut self, page: Page) {
        self.diary.read.push(page.number());
        let words = match page {
            Page::Chapter(chapter) => {
                let title = &self.tales().chapters[usize::from(chapter)].title;
                format!("Журнал: глава «{title}» (J)")
            }
            Page::Letter { land, .. } if self.diary.is_whole(land) => {
                let title = letter_title(land);
                self.note_thing(["letter", "", title], 1);
                self.await_stretch();
                // Во вселенной его сложили друзья в том краю, и в окно оно не залетало.
                if self.letter_land() == Some(land) || self.is_universe {
                    format!("{title} — сложено! Прочитай в журнале (J)")
                } else {
                    let [over, _] = land_words(Biome::ALL[usize::from(land) + 1]);
                    self.tales().lap_hint(land, over)
                }
            }
            // Письмо чужого края залетает целиком.
            Page::Letter { land, .. } if self.letter_land() != Some(land) => return,
            Page::Letter { land, .. } => {
                let (title, found) = (letter_title(land), self.diary.parts(land));
                format!("{title}: кусочек {found} из {PARTS} (J)")
            }
        };
        self.recite_all(&words);
    }

    /// Узнать, что прочли в других краях вселенной. Пока в этом никого, страницы ложатся молча.
    pub(super) fn read_along(&mut self, other: &Diary) {
        let is_watched = !matches!(self.warden, Warden::Alone);
        for number in &other.read {
            match Page::from_number(*number).filter(|_| is_watched) {
                Some(page) if !self.diary.has(page) => self.read_page(page),
                _ => {}
            }
        }
        self.diary.absorb(other);
    }

    /// На облёте планеты в окно залетает письмо, которое ещё не сложено, — целиком и по порядку краёв
    /// (`lap_letter`). На рейсе к соседям — тоже: в другие края отсюда всё равно не попасть.
    pub(super) fn catch_letter(&mut self) {
        let mut lands = (0..LETTER_COUNT).filter(|&land| !self.diary.is_whole(land));
        let Some(land) = lands.next().filter(|_| self.has_mail()) else {
            return;
        };
        for part in 0..PARTS {
            let page = Page::Letter { land, part };
            if !self.diary.has(page) {
                self.read_page(page);
            }
        }
    }

    /// Шкатулки теней открываются сами, едва попадут в рюкзак: внутри кристаллы и записка.
    pub(super) fn open_boxes(&mut self) {
        let boxes = self.bag.count_of(Item::BLACK_BOX);
        if boxes == 0 {
            return;
        }
        self.bag.remove(Item::BLACK_BOX, boxes);
        let tales = self.tales();
        for _ in 0..boxes {
            let crystals = Stack::new(Item::CRYSTAL, BLACK_BOX_CRYSTALS as u32);
            let left = self.bag.add(&self.catalog, crystals);
            let place = match left.count {
                0 => "в рюкзак",
                count if count == crystals.count => "на пол",
                _ => "часть на пол",
            };
            if !left.is_empty() {
                self.drops.toss(left, self.hero.position);
            }
            let (count, note) = (crystals.count, tales.next_note(self.night.rng()));
            let words = note_words(&note);
            self.recite(format!(
                "Шкатулка: +{count} кристалла ({place}). Записка: «{words}»"
            ));
            // Журнал общий, поэтому о записке слышат все.
            self.recite_friends(&format!("Шкатулка: +{count} кристалла. Записка: «{words}»"));
            self.diary.keep(note);
        }
    }

    /// В сундуке небесного тайника тоже записка. Её находят, когда открывают его впервые.
    pub(super) fn find_sky_note(&mut self) {
        let caches = self.land.sky_cache.iter();
        if !caches
            .into_iter()
            .any(|cache| Some(cache.chest) == self.chest)
        {
            return;
        }
        let land = self.rest.get("world");
        let sky = land.and_then(|land| land.get("sky"));
        if sky.is_some_and(|sky| sky.flag("opened", false)) {
            return;
        }
        let mut land = self.rest.take("world");
        let mut sky = land.take("sky");
        sky.set("opened", true);
        land.set("sky", sky);
        self.rest.set("world", land);
        let note = self.tales().signed_note(self.land.sky_note_seed());
        if self.diary.keep(note) {
            let words = "Шкатулка: внутри записка для дневника (J).";
            self.recite(words);
        }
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
