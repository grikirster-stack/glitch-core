//! Дела котика в счёте: что он делал, над чем и сколько раз.

use super::{
    super::{work::words::NAMES, GameWorld, Memo, NPCS},
    words,
};
use crate::lore::{letter_title, Page};
use alloc::{
    format,
    string::{String, ToString},
    vec::Vec,
};
use core::cmp::Reverse;

fn times((name, count): (&str, i64)) -> String {
    match count {
        1 => name.to_string(),
        _ => format!("{name} ×{count}"),
    }
}

/// Сколько чего набралось.
#[derive(Clone, Debug, Default)]
pub(super) struct Sum(Vec<(String, i64)>);

impl Sum {
    pub fn add(&mut self, name: &str, count: i64) {
        let known = self.0.iter_mut().find(|(known, _)| known == name);
        match known {
            Some((_, total)) => *total += count,
            None => self.0.push((name.into(), count)),
        }
    }

    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }

    pub fn total(&self) -> i64 {
        self.0.iter().map(|(_, count)| count).sum()
    }

    /// Самое частое первым, а поровну — что случилось раньше.
    pub fn ranked(&self) -> Vec<(&str, i64)> {
        let rows = self.0.iter().map(|(name, count)| (name.as_str(), *count));
        let mut rows: Vec<_> = rows.collect();
        rows.sort_by_key(|&(_, count)| Reverse(count));
        rows
    }

    /// «земля ×9, печка, ещё 2»: имён не больше `most`, остальные только считают.
    pub fn words(&self, most: usize) -> String {
        let more = self.0.len().saturating_sub(most);
        let more = (more > 0).then(|| format!("ещё {more}"));
        let rows = self.ranked().into_iter().take(most).map(times);
        rows.chain(more).collect::<Vec<_>>().join(", ")
    }

    /// Все имена по порядку, как было: кого спрашивал, что читал.
    pub fn listed(&self) -> String {
        let rows = self.0.iter().map(|(name, count)| (name.as_str(), *count));
        rows.map(times).collect::<Vec<_>>().join(", ")
    }

    /// «рассвет 3, птицы 2».
    pub fn counts(&self) -> String {
        let rows = self.ranked().into_iter();
        let rows = rows.map(|(name, count)| format!("{name} {count}"));
        rows.collect::<Vec<_>>().join(", ")
    }

    /// «5 (рассвет 3, птицы 2)».
    pub fn paid(&self) -> String {
        format!("{} ({})", self.total(), self.counts())
    }
}

/// Род дела. По этому порядку их и хранят.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Chore {
    Dig,
    Chop,
    Place,
    Build,
    Sow,
    Make,
    Dispel,
    Eat,
    Store,
    Teach,
    Feast,
    Talk,
    Read,
    Story,
    Full,
    Earn,
    Spend,
    /// Рыбки переложили: в копилку или из неё.
    Move,
}

impl Chore {
    /// О чём и в каком порядке говорит строка минуты.
    pub const MINUTE: [Self; 10] = [
        Self::Dig,
        Self::Chop,
        Self::Place,
        Self::Build,
        Self::Sow,
        Self::Make,
        Self::Dispel,
        Self::Eat,
        Self::Earn,
        Self::Spend,
    ];

    /// И список сводки. Рыбки в ней стоят отдельно.
    pub const TOTAL: [Self; 15] = [
        Self::Build,
        Self::Place,
        Self::Dig,
        Self::Chop,
        Self::Make,
        Self::Sow,
        Self::Eat,
        Self::Store,
        Self::Teach,
        Self::Feast,
        Self::Dispel,
        Self::Talk,
        Self::Read,
        Self::Story,
        Self::Full,
    ];

    fn words(self, sum: &Sum, most: usize) -> String {
        let (total, names) = (sum.total(), sum.words(most));
        match self {
            Self::Dig => format!("копал {total} ({names})"),
            Self::Chop => format!("срубил {total} ({names})"),
            Self::Place => format!("ставил {total} ({names})"),
            Self::Build => format!("построил: {names}"),
            Self::Sow => format!("посадил: {names}"),
            Self::Make => format!("сделал: {names}"),
            Self::Dispel => format!("рассеял теней: {total}"),
            Self::Eat => format!("съел: {names}"),
            Self::Store => format!("сложил на склад: {names}"),
            Self::Teach => format!("учил работников: {names}"),
            Self::Feast => format!("праздников двора: {total}"),
            // Здесь важно каждое имя и что было за чем.
            Self::Talk => format!("говорил: {}", sum.listed()),
            Self::Read => format!("прочитал: {}", sum.listed()),
            Self::Story => format!("история: {}", sum.listed()),
            Self::Full => format!("рюкзак полон: {total}"),
            Self::Earn => format!("рыбки +{}", sum.paid()),
            Self::Spend => format!("рыбок ушло {}", sum.paid()),
            Self::Move => format!("переложил: {}", sum.counts()),
        }
    }
}

/// Все дела за минуту или за прогон.
#[derive(Clone, Debug, Default)]
pub(super) struct Deeds([Sum; Chore::Move as usize + 1]);

impl Deeds {
    pub fn add(&mut self, chore: Chore, name: &str, count: i64) {
        self.0[chore as usize].add(name, count);
    }

    pub fn of(&self, chore: Chore) -> &Sum {
        &self.0[chore as usize]
    }

    /// По части на каждое дело, которое было.
    pub fn words(&self, chores: &[Chore], most: usize) -> Vec<String> {
        let done = chores.iter().map(|&chore| (chore, self.of(chore)));
        let done = done.filter(|(_, sum)| !sum.is_empty());
        done.map(|(chore, sum)| chore.words(sum, most)).collect()
    }
}

impl GameWorld {
    /// Какого рода это дело, над чем и сколько.
    pub(super) fn memo_words(&self, memo: Memo) -> (Chore, String, i64) {
        let thing = |item| self.catalog.item_name(item).to_lowercase();
        let (chore, name) = match memo {
            Memo::Dug(tile) => (Chore::Dig, self.catalog.tile_name(tile).to_lowercase()),
            Memo::Felled(kind) => (Chore::Chop, self.plant_name(kind).to_lowercase()),
            Memo::Placed(item) => (Chore::Place, thing(item)),
            Memo::Built(item) => (Chore::Build, self.catalog.item_name(item).into()),
            Memo::Sown(item) => (Chore::Sow, thing(item)),
            Memo::Ate(item) => (Chore::Eat, thing(item)),
            Memo::Made(item, _) => (Chore::Make, thing(item)),
            Memo::Talked(npc) => {
                let name = npc.map_or(crate::yard::NAME, |npc| NPCS[npc].name);
                (Chore::Talk, name.into())
            }
            Memo::Read(Page::Chapter(number)) => (Chore::Read, format!("глава {}", number + 1)),
            Memo::Read(Page::Letter { land, part }) => {
                let title = letter_title(land);
                (Chore::Read, format!("{title}, кусочек {}", part + 1))
            }
            Memo::Dispelled => (Chore::Dispel, "тень".into()),
            Memo::Fish(why, 0..) => (Chore::Earn, words::cause(why).into()),
            Memo::Fish(why, _) => (Chore::Spend, words::cause(why).into()),
            Memo::Stored(item, _) => (Chore::Store, thing(item)),
            Memo::Taught(name) => (Chore::Teach, NAMES[usize::from(name)].into()),
            Memo::Feast => (Chore::Feast, "праздник".into()),
            Memo::Story(step) => (Chore::Story, words::story(step).into()),
        };
        let count = match memo {
            Memo::Made(_, count) | Memo::Stored(_, count) => i64::from(count),
            Memo::Fish(_, count) => i64::from(count).abs(),
            _ => 1,
        };
        (chore, name, count)
    }
}
