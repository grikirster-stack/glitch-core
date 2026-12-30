//! Терминалы Первой семёрки: два в лагере, семь в старых мастерских. E держат, и терминал рассказывает
//! страницу [журнала](super::diary), отдаёт следующий чертёж и подарок, а на его месте остаётся
//! обычная панель (`_read_terminal` из scripts/entities/player.gd, `World.terminal_gift`).

use super::{GameWorld, Memo, Reply, Told};
use crate::{
    body::center,
    catalog::{
        balance::{BLUEPRINT_ORDER, TERMINAL_GIFT_MAX, TERMINAL_GIFT_MIN, TERMINAL_GIFT_POOL},
        Item, Tile,
    },
    hash,
    inventory::Stack,
    lore::{Page, CAMP, ROLES},
    rng::Rng,
    sound::Sound,
    worldgen::{Cell, Terminal},
};
use alloc::{format, string::String, vec::Vec};

/// E держат столько секунд, а достаёт она с такого расстояния, пиксели до середины клетки.
pub(super) const READ: f64 = 2.2;
const REACH: f64 = 42.0;
/// Подарок — от сида края, номера главы и того, чья это мастерская.
const GIFT: i64 = 0x4749_4654;
/// У терминалов лагеря хозяина нет. Слова видны только этим числам.
const CAMP_KEYS: [&str; CAMP] = ["капитан", "инженер"];

impl GameWorld {
    /// Далеко ли терминал, если E до него достаёт. На его месте постройка — E достаётся ей. А в главе на лагерь встаёт
    /// стартовая площадка: его терминалов под ней нет.
    fn terminal_away(&self, &Terminal { cell, .. }: &Terminal) -> Option<f64> {
        let away = center((cell.x, cell.y)).distance_to(self.hero.position);
        let is_covered = self.building_at(cell).is_some()
            || self.is_story() && self.space().tile(cell.x, cell.y) != Tile::TERMINAL;
        (away < REACH && !is_covered).then_some(away)
    }

    pub(super) fn reaches_terminal(&self, cell: Cell) -> bool {
        let mut terminals = self.land.terminals.iter();
        let terminal = terminals.find(|terminal| terminal.cell == cell);
        terminal.is_some_and(|terminal| self.terminal_away(terminal).is_some())
    }

    /// Ближайший непрочитанный терминал, до которого достаёт E.
    pub(super) fn terminal_at_hand(&self) -> Option<(f64, Cell)> {
        let terminals = self.land.terminals.iter();
        let near =
            terminals.filter_map(|terminal| Some((self.terminal_away(terminal)?, terminal.cell)));
        near.min_by(|(a, _), (b, _)| a.total_cmp(b))
    }

    /// E продержали до конца.
    pub(super) fn read_terminal(&mut self, cell: Cell) -> Option<Reply> {
        let terminals = &mut self.land.terminals;
        let place = terminals
            .iter()
            .position(|terminal| terminal.cell == cell)?;
        let Terminal { chapter, .. } = terminals.remove(place);
        self.set_tile(cell.x, cell.y, Tile::PANEL.0);
        let done = self.tally("tasks_done") + 1;
        self.set_game("tasks_done", done.into());
        let all = self.tally("tasks_total");
        self.said.push(format!("Задание выполнено! ({done}/{all})"));

        let told = self.open_page(chapter);
        if let Told::Page(page) = told {
            self.jot(Memo::Read(page));
        }
        let plan = self.next_plan();
        if let Some(item) = plan {
            self.learn_plan(item);
        }
        let gift = chapter.map_or(Vec::new(), |chapter| self.terminal_gift(chapter));
        for &stack in &gift {
            self.drops
                .toss(stack, self.hero.position.offset(0.0, -10.0));
        }
        self.hear(Sound::Craft, -6.0, 1.0);
        self.tell_of_terminal(chapter, told, plan, &gift);
        Some(Reply::Read(cell, told))
    }

    fn tell_of_terminal(
        &mut self,
        chapter: Option<u8>,
        told: Told,
        plan: Option<Item>,
        gift: &[Stack],
    ) {
        if let Some(item) = plan {
            let name = self.catalog.item_name(item);
            self.said.push(format!("Чертёж: {name}"));
        }
        let page = match told {
            Told::Page(Page::Chapter(_)) => "глава журнала",
            Told::Page(Page::Letter { .. }) => "кусочек письма",
            Told::Note => "записка",
            Told::Nothing => "",
        };
        let got = match (page, plan) {
            ("", Some(_)) => "чертёж и подарок".into(),
            ("", None) => "подарок".into(),
            (page, Some(_)) => format!("{page}, чертёж и подарок"),
            (page, None) => format!("{page} и подарок"),
        };
        let place = chapter.map(|chapter| self.land.lore.terminal_place(chapter.into()));
        let place = place.map_or(String::new(), |place| format!(" «{place}»"));
        self.said.push(format!("Терминал{place}: {got}."));
        let who = self.shown_nick();
        self.tell_friends(&format!("{who}: терминал{place} прочитан — {got}."));
        if told == Told::Note {
            let note = self.diary.notes().next_back().unwrap_or_default();
            self.said.push(format!("Записка: «{note}»"));
        }
        let things = gift.iter().map(|thing| {
            let name = self.catalog.item_name(thing.item);
            format!("{name} ×{}", thing.count)
        });
        let things: Vec<String> = things.collect();
        if !things.is_empty() {
            self.said.push(format!("Подарок: {}", things.join(", ")));
        }
    }

    /// Чертёж, который даст следующий терминал. `None` — розданы все.
    pub(super) fn next_plan(&self) -> Option<Item> {
        let mut plans = BLUEPRINT_ORDER.into_iter();
        plans.find(|&plan| !self.team.blueprints.contains(plan))
    }

    /// Подарок терминала этой главы. Чья мастерская, решает, что лежит в нём первым.
    pub fn terminal_gift(&self, chapter: u8) -> Vec<Stack> {
        let owners = &self.land.lore.ruin_owner;
        let role = match usize::from(chapter).checked_sub(CAMP) {
            Some(ruin) => ROLES[owners[ruin % owners.len()]],
            None => CAMP_KEYS[usize::from(chapter)],
        };
        let key = i64::from(hash::text(role));
        let seed = self.land.seed ^ GIFT ^ (i64::from(chapter) * 7919) ^ (key & 0xFFFF);
        let mut rng = Rng::new(seed);
        let count = rng.int(TERMINAL_GIFT_MIN, TERMINAL_GIFT_MAX) as usize;
        let mut pool = TERMINAL_GIFT_POOL;
        let first = key as usize % pool.len();
        pool.rotate_left(first);
        // Любимая вещь котика остаётся первой, перемешивают остальные.
        for last in (2..pool.len()).rev() {
            pool.swap(last, rng.int(1, last as i32) as usize);
        }
        let gift = pool.into_iter().take(count);
        gift.map(|(item, low, high)| Stack::new(item, rng.int(low, high) as u32))
            .collect()
    }
}
