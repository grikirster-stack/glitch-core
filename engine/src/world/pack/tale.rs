//! Что автор мира о нём рассказал: вступление, главы журнала и жители со своими именами, словами и просьбами (разделы
//! `lore` и `npcs` файла мира). Чего он не назвал, то здесь как в обычной игре.
use super::{
    super::{
        quests::{Npc, Parcel},
        NPCS,
    },
    cut, ground, stacks, Biome, GameWorld, Names, Stack, State, Variant,
};
use crate::{cat::Look, keeper};
use alloc::{string::String, vec::Vec};

/// Строк вступления, глав и просьб одного жителя — не больше.
pub(super) const INTRO: usize = 6;
pub(super) const CHAPTERS: usize = 9;
pub(super) const WISHES: usize = 6;

#[derive(Clone, Debug, Default, PartialEq, State)]
pub(in crate::world) struct Tale {
    /// Как мир зовётся в своём файле. Пусто — он себя не назвал.
    pub id: String,
    title: String,
    /// Край, который автор построил. `None` — мир без файла.
    land: Option<Biome>,
    intro: Vec<String>,
    /// Название и текст каждой главы. Пусто — она обычная.
    chapters: Vec<(String, String)>,
    pub locals: [Local; NPCS.len()],
}

/// Житель, каким его описал автор.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(in crate::world) struct Local {
    /// Автор о нём написал: чужих слов этот житель не говорит.
    pub is_own: bool,
    pub name: Option<String>,
    pub hello: Option<String>,
    pub thanks: Option<String>,
    look: Option<Look>,
    pub wishes: Vec<Parcel>,
    pub rewards: Vec<Parcel>,
}

impl Local {
    fn read(saved: &Variant, names: Names) -> Option<Self> {
        let words = |key, most| {
            let words = saved.get(key)?.as_str()?;
            Some(cut(words, most))
        };
        let parcels = |key| -> Option<Vec<Parcel>> {
            let stacks = stacks(saved.list(key), WISHES, names)?;
            let parcel = |Stack { item, count, .. }| (item, count);
            Some(stacks.into_iter().map(parcel).collect())
        };
        Some(Self {
            is_own: true,
            name: words("name", 28),
            hello: words("hello", 160),
            thanks: words("thanks", 160),
            look: (saved.list("look").len() == 4).then(|| keeper::look(saved)),
            wishes: parcels("quests")?,
            rewards: parcels("rewards")?,
        })
    }
}

impl Tale {
    /// `None` — такого жителя или такой вещи нет.
    pub fn read(file: &Variant, names: Names) -> Option<Self> {
        let lore = file.get("lore").unwrap_or(&Variant::Nil);
        let intro = lore.list("intro").iter().take(INTRO);
        let intro = intro.filter_map(Variant::as_str).map(|line| cut(line, 160));
        let is_part = |part: &&Variant| part.as_dictionary().is_some();
        let chapters = lore.list("chapters").iter().filter(is_part).take(CHAPTERS);
        let chapters = chapters.map(|chapter| {
            let part = |key, most| cut(chapter.text(key, ""), most);
            (part("title", 40), part("text", 700))
        });
        let mut tale = Self {
            id: file.text("id", "").into(),
            title: cut(file.text("title", ""), 80),
            land: Some(ground(file)),
            intro: intro.collect(),
            chapters: chapters.collect(),
            locals: Default::default(),
        };
        for saved in file.list("npcs").iter().filter(is_part) {
            let npc = usize::try_from(saved.int("i", -1)).ok()?;
            *tale.locals.get_mut(npc)? = Local::read(saved, names)?;
        }
        Some(tale)
    }

    /// Этот ли край построил автор.
    pub fn is_about(&self, land: Biome) -> bool {
        self.land == Some(land)
    }

    /// Что помнит о доме котик, который улетел в обычный край. Жители там говорят своими словами, а главы в журнале
    /// остаются прежними.
    pub fn abroad(&self) -> Self {
        Self {
            intro: Vec::new(),
            locals: Default::default(),
            ..self.clone()
        }
    }
}

impl GameWorld {
    /// Как мир назвал автор файла.
    pub fn host_title(&self) -> Option<&str> {
        Some(&*self.tale.title).filter(|title| !title.is_empty())
    }

    /// Как этот край зовут иначе, чем на карте Мурры: в «Звёздном саду» луг и есть сад. Мир переименовали — и край зовётся
    /// по-старому.
    pub(in crate::world) fn host_land(&self, land: Biome) -> Option<&str> {
        let title = self.host_title().filter(|_| self.tale.is_about(land));
        title.filter(|title| *title == self.title)
    }

    /// Как мир назвал автор и что он говорит тому, кто пришёл впервые. `None` — рассказать о Мурре, как всегда.
    pub fn host_intro(&self) -> Option<(&str, &[String])> {
        let Tale { title, intro, .. } = &self.tale;
        (!intro.is_empty()).then_some((title, intro))
    }

    /// Свои главы журнала: номер, название и текст. Пустое — как в обычной игре.
    pub(in crate::world) fn host_chapters(&self) -> &[(String, String)] {
        &self.tale.chapters
    }

    /// Как зовут жителя. Имя русское, на язык игрока его переводит тот, кто показывает.
    pub fn npc_name(&self, npc: usize) -> &str {
        let Npc { name, .. } = &NPCS[npc];
        self.tale.locals[npc].name.as_deref().unwrap_or(name)
    }

    /// Жители одеваются, как велел автор: погода края его слов не меняет.
    pub(in crate::world) fn dress_villagers(&mut self) {
        for (villager, local) in self.villagers.iter_mut().zip(&self.tale.locals) {
            villager.body.look = local.look.unwrap_or(villager.body.look);
        }
    }
}
