//! Карточка вещи в «Находках» журнала (`JournalPanel.find_lines` из scripts/ui/journal_panel.gd): что
//! это и зачем, как пользоваться, где взять и для чего нужна. У цветка света ещё и гербарий, у пера и
//! сачка — птичий альбом, у котла и зелий — книга рецептов, у пульта заводного котика — задачки. О вещи,
//! которой котик не видел, сказано только, где её искать.

use super::{
    farm::flower::{herbarium, petal, RAINBOW},
    voyage::words::land,
    GameWorld,
};
use crate::{
    bird, brew,
    catalog::{Item, Place},
    clockwork::tasks::{Solved, Task, ALL_SOLVED},
    terrain::{Biome, Lands},
    words::capital,
};
use alloc::{format, string::String, vec, vec::Vec};

/// Цветки гербария по порядку: чистые цвета, смеси, белый и радужный. Имя и как такой вырастить.
const FLOWERS: [(u8, &str, &str); 8] = [
    (1, "красный", "горелка с углём"),
    (2, "зелёный", "горелка с медной рудой"),
    (4, "синий", "горелка с кристаллом"),
    (3, "жёлтый", "красный и зелёный лучи в смеситель"),
    (6, "голубой", "зелёный и синий лучи в смеситель"),
    (5, "пурпурный", "красный и синий лучи в смеситель"),
    (7, "белый", "все три цвета в смеситель — или коллектор днём"),
    (
        RAINBOW,
        "радужный",
        "три разных луча по очереди, каждый — не меньше четверти роста",
    ),
];

/// Каким лучом растёт цветок этого цвета.
pub(super) fn how_to_grow(color: u8) -> Option<&'static str> {
    let mut flowers = FLOWERS.iter();
    let flower = flowers.find(|(flower, ..)| *flower == color);
    flower.map(|&(_, _, how)| how)
}

/// О чём строка карточки: от этого её цвет.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum FindTone {
    /// Что это и зачем.
    About,
    /// Вещь ещё не нашли.
    Hidden,
    Head,
    /// Шаг «как пользоваться» и рецепт края.
    Step,
    /// Где взять, для чего нужна, чего ещё не хватает.
    Fact,
    /// Собрано всё.
    Done,
}

/// Строка карточки.
#[derive(Clone, Debug, PartialEq)]
pub enum FindLine {
    Words(FindTone, String),
    /// Вещи в ряд: собранные и ещё нет.
    Things(Vec<(Item, bool)>),
    /// Птицы всех краёв в ряд: чьи уже в альбоме.
    Birds(Lands),
}

fn say(tone: FindTone, words: impl Into<String>) -> FindLine {
    FindLine::Words(tone, words.into())
}

/// Задачки: решённые — одной строкой, у остальных — что попробовать.
fn tell_of_tasks(solved: Solved, rows: &mut Vec<FindLine>) {
    let (count, all) = (solved.count(), Task::ALL.len());
    rows.push(say(
        FindTone::Head,
        format!("Задачки котика: {count} из {all}"),
    ));
    if solved.is_full() {
        rows.push(say(FindTone::Done, ALL_SOLVED));
    }
    for task in Task::ALL {
        let title = task.title();
        rows.push(if solved.has(task) {
            say(FindTone::Done, format!("{title} — решена"))
        } else {
            say(FindTone::Fact, format!("{title}. {}", task.hint()))
        });
    }
}

impl GameWorld {
    /// Карточка вещи. `is_open` — котик знает, что это, `solved` — какие задачки заводного котика он решил.
    pub fn find_card(&self, item: Item, is_open: bool, solved: Solved) -> Vec<FindLine> {
        let note = item.note();
        let mut rows = if is_open {
            vec![say(FindTone::About, self.catalog.about(item))]
        } else {
            vec![say(FindTone::Hidden, "Ещё не найдено. Подсказка — ниже.")]
        };
        if is_open && !note.steps.is_empty() {
            rows.push(say(FindTone::Head, "Как пользоваться"));
            let steps = (1..).zip(note.steps);
            let steps = steps.map(|(i, step)| format!("{i}. {}", self.catalog.said(step)));
            rows.extend(steps.map(|step| say(FindTone::Step, step)));
        }
        let ways = self.catalog.ways(item, &self.known());
        if !ways.is_empty() {
            rows.push(say(FindTone::Head, "Где взять"));
            rows.extend(ways.into_iter().map(|way| say(FindTone::Fact, way)));
        }
        let uses = self.catalog.uses(item);
        if is_open && !uses.is_empty() {
            rows.push(say(FindTone::Head, "Нужен для"));
            rows.push(say(FindTone::Fact, capital(&uses)));
        }
        if item == Item::CLOCKWORK && self.bag.seen.contains(item) {
            tell_of_tasks(solved, &mut rows);
        }
        if item == Item::LIGHT_BUD || (1..=RAINBOW).any(|color| petal(color) == item) {
            self.tell_of_flowers(&mut rows);
        }
        if matches!(item, Item::FEATHER | Item::NET) && self.bag.seen.contains(item) {
            self.tell_of_birds(&mut rows);
        }
        if (item == Item::CAULDRON || item.is_potion()) && self.bag.seen.contains(item) {
            self.tell_of_potions(&mut rows);
        }
        rows
    }

    /// Гербарий: какие цветки света уже выросли и каким лучом вырастить остальные. О цветке света
    /// котик узнаёт сам.
    fn tell_of_flowers(&self, rows: &mut Vec<FindLine>) {
        let seen = &self.bag.seen;
        let count = herbarium(&self.bag);
        if !seen.contains(Item::LIGHT_BUD) && count == 0 {
            return;
        }
        let title = format!("Гербарий света: {count} из {}", FLOWERS.len());
        rows.push(say(FindTone::Head, title));
        let petals = FLOWERS.map(|(color, ..)| (petal(color), seen.contains(petal(color))));
        rows.push(FindLine::Things(petals.into()));
        if count == FLOWERS.len() {
            let words = "Все восемь цветков выросли у тебя: гербарий собран!";
            return rows.push(say(FindTone::Done, words));
        }
        let words = "Ещё не выросли — и каким лучом их вырастить:";
        rows.push(say(FindTone::Fact, words));
        let left = FLOWERS.iter().zip(petals).filter(|(_, (_, grown))| !grown);
        let left = left.map(|((_, name, how), _)| say(FindTone::Fact, format!("{name} — {how}")));
        rows.extend(left);
    }

    /// Птичий альбом: чьей птицей котик уже побывал или кого поймал, а кого ещё нет — где искать.
    fn tell_of_birds(&self, rows: &mut Vec<FindLine>) {
        let title = format!(
            "Птичий альбом: {} из {}",
            self.album.count(),
            Biome::ALL.len()
        );
        rows.push(say(FindTone::Head, title));
        rows.push(FindLine::Birds(self.album));
        if self.album.is_full() {
            let words = "Все птицы в альбоме — со всех краёв Мурры!";
            return rows.push(say(FindTone::Done, words));
        }
        let words = "Ещё нет в альбоме — и где эти птицы водятся:";
        rows.push(say(FindTone::Fact, words));
        let left = Biome::ALL.into_iter().filter(|&land| !self.album.has(land));
        let left = left.map(|land| format!("{} — {}", bird::name(land), bird::home(land)));
        rows.extend(left.map(|words| say(FindTone::Fact, words)));
    }

    /// Книга рецептов: в каких краях котик уже сварил зелье и из чего. Свой край в ней — по рецепту
    /// этого мира и только если его здесь уже нашли.
    fn tell_of_potions(&self, rows: &mut Vec<FindLine>) {
        let lands = Biome::ALL;
        let (known, left): (Vec<_>, Vec<_>) = lands.iter().partition(|&&land| self.book.has(land));
        let title = format!("Книга рецептов: {} из {}", known.len(), lands.len());
        rows.push(say(FindTone::Head, title));
        let potions = lands.map(|land| (brew::potion(land), self.book.has(land)));
        rows.push(FindLine::Things(potions.into()));
        let here = self.land.biome;
        for &biome in known {
            let gifts = if biome == here {
                self.secret.known.then(|| self.recipe())
            } else {
                (self.home >= 0).then(|| self.land_recipe(biome))
            };
            let Some(gifts) = gifts else {
                continue;
            };
            let gifts = gifts.map(|gift| self.catalog.item_name(gift).to_lowercase());
            let words = format!("{} — {}", land(biome)[0], gifts.join(", "));
            rows.push(say(FindTone::Step, words));
        }
        if left.is_empty() {
            let words = "Все края в книге: зелье сварено в каждом краю Мурры!";
            return rows.push(say(FindTone::Done, words));
        }
        let names: Vec<_> = left.iter().map(|&&biome| land(biome)[0]).collect();
        let names = names.join(", ");
        let words = format!("У каждого края рецепт свой. Ещё не сварено: {names}");
        rows.push(say(FindTone::Fact, words));
    }

    /// Как вещь ставят, одной строкой под именем. Пусто — её носят в лапе (`_find_place`).
    pub fn place_words(&self, item: Item) -> &'static str {
        let def = self.catalog.item(item);
        match def.place {
            Place::Tile(_) => "ставится блоком",
            Place::Machine(_) => "ставится постройкой",
            Place::Sheath(_) => "ставится фоном за блоками",
            _ if def.food > 0.0 => "еда",
            _ => "",
        }
    }
}
