//! Сосед один (docs/adr/0039-answer-me.md, семьдесят девятый проход). Пока на сервере никого, мир стоит: ни ночей, ни теней, ни
//! смен. А сосед поскучает и берётся за дело: чинит, что не успел, и строит одно новое. Дальше ждёт гостей: показывать постройки
//! некому. Вернётся кто-нибудь — он [покажет](super::recall), а карточка «Сейчас» доведёт до самой постройки. Друзьям из других
//! миров о ней расскажет [открытка](Bulletin).
//!
//! Строит он по-настоящему: теми же шагами и из тех же блоков, что при гостях. Службу, которая придумывает рисунки, без гостей не
//! зовёт и своё собирает по заготовкам.

use super::{head::plain, Duty, Keeper, SCAN};
use crate::{
    body::cell_of,
    catalog::Item,
    godot::Variant,
    state::State,
    world::{Bulletin, GameWorld, Work, STEP},
    worldgen::{Area, Cell},
};
use alloc::{format, string::String, vec::Vec};
use core::mem::take;

/// Дольше стольких секунд он один не трудится: не вышло — подождёт гостей.
const SHIFT: f64 = 2400.0;
/// Букв в названии постройки.
const NAME: usize = 48;
/// Котик посмотрел на постройку, когда до неё не больше стольких клеток. Стольких зрителей сосед ждёт, а дальше она уже не новая.
const LOOKS: (i32, i32) = (4, 6);
const VIEWERS: usize = 32;

/// Его работа без гостей.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Alone {
    /// С какого часа мир спит: на каждый сон — одна новая постройка.
    pub since: i64,
    spent: f64,
    pub is_over: bool,
    /// Что он построил один и ещё никому не показал.
    pub built: String,
    /// Что уже показал и кто на это посмотрел, по номерам профилей.
    shown: String,
    seen: Vec<i64>,
}

/// Постройка, на которую этот котик ещё не посмотрел.
pub(in crate::world) struct Showpiece<'a> {
    pub name: &'a str,
    /// Где она. `None` — сосед её ещё не показывал.
    pub at: Option<Area>,
}

/// Чем он занят без гостей.
#[derive(Clone, Debug, PartialEq)]
pub enum Solo {
    /// Чинит и строит.
    Works,
    /// Построил. Пустое название — его придумала модель, и показывать его нельзя.
    Built(String),
    /// Начал и встал: столько этих вещей ему самому не добыть.
    Stuck(Item, u32),
    /// Строить нечего.
    Idle,
}

impl Alone {
    /// Поле файла мира: с какого часа мир спал, когда сосед построил новое, что он ещё не показал, что показал и кто это видел. Встал
    /// без блоков — часа в файле нет: сервер перезапустят, и он посмотрит в сундук снова.
    pub fn read(saved: &[Variant]) -> Self {
        let since = saved.first().and_then(Variant::as_int).unwrap_or(0);
        let name = |i: usize| saved.get(i).and_then(Variant::as_str).unwrap_or_default();
        let seen = saved.get(3).and_then(Variant::as_array).unwrap_or_default();
        Self {
            since,
            spent: 0.0,
            is_over: since > 0,
            built: plain(name(1), NAME),
            shown: plain(name(2), NAME),
            seen: seen
                .iter()
                .filter_map(Variant::as_int)
                .take(VIEWERS)
                .collect(),
        }
    }

    pub fn save(&self, is_stuck: bool) -> Option<Variant> {
        let since = if self.is_over && !is_stuck {
            self.since
        } else {
            0
        };
        let is_empty = since == 0 && self.built.is_empty() && self.shown.is_empty();
        (!is_empty).then(|| {
            let seen = self.seen.iter().copied().collect::<Variant>();
            let names = [&self.built, &self.shown].map(|name| Variant::from(&**name));
            [Variant::from(since)]
                .into_iter()
                .chain(names)
                .chain([seen])
                .collect()
        })
    }
}

impl Keeper {
    /// Новая постройка готова. Делал её без гостей — на этот сон хватит.
    pub(super) fn finish_alone(&mut self, name: &str, is_alone: bool) {
        if is_alone {
            self.alone.is_over = true;
            self.alone.built = name.into();
        }
    }

    /// Он показал постройку гостю — теперь ждёт, когда на неё посмотрят.
    pub(super) fn show_built(&mut self) {
        self.alone.shown = take(&mut self.alone.built);
        self.alone.seen.clear();
    }

    /// Пришло то, чего ему не хватало: можно достроить и без гостей.
    pub(super) fn cheer_up(&mut self) {
        if self.library.is_busy {
            (self.alone.is_over, self.alone.spent) = (false, 0.0);
        }
    }
}

impl GameWorld {
    /// Гостей нет, а свою постройку на этот сон он уже построил.
    pub(super) fn is_rested(&self, keeper: &Keeper) -> bool {
        self.on_paper && keeper.alone.is_over
    }

    /// Мир спит с часа `since`, и в нём никого. Один шаг соседа, остальной мир стоит. Ответ — чем он занят, `None` — уже ждёт гостей
    /// или его тут нет.
    pub fn work_alone(&mut self, since: i64) -> Option<Solo> {
        let i = self.keeper_post()?;
        let keeper = self.keeper_at(i)?;
        if keeper.alone.since != since {
            keeper.alone = Alone {
                since,
                spent: 0.0,
                is_over: false,
                ..take(&mut keeper.alone)
            };
        } else if keeper.alone.is_over {
            return None;
        }
        keeper.alone.spent += STEP;
        // Крошку из-под лап и стук слышать некому.
        let omens = self.omens.len();
        self.on_paper = true;
        self.run_keeper(i);
        self.on_paper = false;
        self.omens.truncate(omens);
        let keeper = self.keeper_at(i)?;
        if keeper.alone.is_over {
            return Some(Solo::Built(keeper.alone.built.clone()));
        }
        // Сперва пусть заглянет в сундук: раньше там могло и не быть того, что есть теперь.
        let lacks = keeper.lacks().filter(|_| keeper.alone.spent > 2.0 * SCAN);
        keeper.alone.is_over = lacks.is_some() || keeper.alone.spent >= SHIFT;
        Some(match lacks {
            Some((item, count)) => Solo::Stuck(item, count),
            None if keeper.alone.is_over => Solo::Idle,
            None => Solo::Works,
        })
    }

    fn keeper_at(&mut self, i: usize) -> Option<&mut Keeper> {
        match &mut self.buildings[i].work {
            Work::Keeper(keeper) => Some(keeper),
            _ => None,
        }
    }

    /// Где стоит постройка соседа с этим названием: из файла мира или его собственная. `None` — её тут нет.
    pub(super) fn area_of(&self, keeper: &Keeper, name: &str) -> Option<Area> {
        let town = self.land.town.as_ref()?;
        let builds = town.builds.list.iter().zip(&town.stood);
        let mut stood = builds.filter(|(build, _)| build.name == name);
        let own = || keeper.works.iter().rev().find(|own| own.name == name);
        let stood = stood.find_map(|(_, &stood)| stood);
        stood.or_else(|| Some(own()?.area))
    }

    /// На что сосед зовёт посмотреть котика, чей ход.
    pub(in crate::world) fn showpiece(&self) -> Option<Showpiece<'_>> {
        let keeper = self.keeper()?;
        let Alone {
            built, shown, seen, ..
        } = &keeper.alone;
        if !built.is_empty() {
            return Some(Showpiece {
                name: built,
                at: None,
            });
        }
        let is_waiting = !shown.is_empty() && !seen.contains(&self.uid);
        let at = is_waiting.then(|| self.area_of(keeper, shown))?;
        Some(Showpiece { name: shown, at }).filter(|show| show.at.is_some())
    }

    /// Кто из гостей дошёл до постройки, которую сосед показал.
    pub(super) fn watch_viewers(&mut self, keeper: &mut Keeper) {
        if keeper.alone.shown.is_empty() {
            return;
        }
        let area = self.area_of(keeper, &keeper.alone.shown);
        let Some(Area { x, y, w, h }) = area.filter(|_| keeper.alone.seen.len() < VIEWERS) else {
            // Посмотрели все, кто хотел, или на её месте уже другая.
            keeper.alone.shown.clear();
            return keeper.alone.seen.clear();
        };
        let is_near = |at: Cell| {
            (x - LOOKS.0..x + w + LOOKS.0).contains(&at.x)
                && (y - LOOKS.1..y + h + LOOKS.1).contains(&at.y)
        };
        for who in 0..self.players() {
            let (cat, uid) = (self.cat(who), self.uid_of(who));
            let (x, y) = cell_of(cat.position);
            let is_here = !cat.is_dead() && !cat.indoors && is_near(Cell { x, y });
            if is_here && !keeper.alone.seen.contains(&uid) {
                keeper.alone.seen.push(uid);
                let words = format!("Вот она, новая постройка: «{}»!", keeper.alone.shown);
                self.recite_one(uid, &words);
            }
        }
    }

    /// Что нового у здешнего соседа: о чём он написал бы другу.
    pub fn bulletin(&self) -> Bulletin {
        let (Some(charter), Some(keeper)) = (self.charter(), self.keeper()) else {
            return Bulletin::default();
        };
        let begun = keeper.library.begun.checked_sub(1);
        let begun = begun.and_then(|number| charter.library.get(number));
        if let Some((thing, lacks)) = begun.zip(keeper.lacks()) {
            return Bulletin {
                thing: thing.clone(),
                lacks: Some(lacks),
            };
        }
        Bulletin {
            thing: self.chronicle.latest_build().unwrap_or_default().into(),
            lacks: None,
        }
    }
}

impl Keeper {
    /// Постройка из файла стоит, потому что нужного ему самому не добыть: чего не хватает больше всего.
    fn lacks(&self) -> Option<(Item, u32)> {
        let is_stuck = self.library.is_busy && self.duty == Duty::Waits;
        self.asks.first().copied().filter(|_| is_stuck)
    }
}
