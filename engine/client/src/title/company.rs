//! Кто сейчас играет в наших мирах. Друзья заходят ненадолго и легко разминулись бы, поэтому меню само говорит, что там уже
//! кто-то есть: строкой под названием игры и числом на кнопке «Играть вместе». Миры оно спрашивает, пока открыто, и только у
//! того, кто прочитал «Прежде чем играть по сети».
use super::{centered, lobby::Worlds, panel, text, Rect, BACKGROUND, GOLD};
use crate::{render::Canvas, tr::Lang};
use std::path::Path;

/// Так часто спрашиваем, в миллисекундах.
const ASK: u32 = 30_000;
/// Шире строка под названием не влезает.
const ROOM: i32 = 620;

#[derive(Default)]
pub(super) struct Company {
    asking: Option<Worlds>,
    /// Название мира и сколько в нём котиков. Где никого нет, тех миров здесь нет.
    seen: Vec<(String, u8)>,
    wait: u32,
    remainder: u32,
}

impl Company {
    /// В меню прошло столько миллисекунд. `folder` — где игра помнит адреса наших миров.
    pub fn advance(&mut self, ms: u32, folder: &Path) {
        let ms = ms.min(250);
        self.wait = self.wait.saturating_sub(ms);
        if self.asking.is_none() && self.wait == 0 {
            self.wait = ASK;
            self.asking = Some(Worlds::open(Some(folder), Vec::new()));
        }
        let Some(worlds) = &mut self.asking else {
            return;
        };
        self.remainder += ms * 60;
        while self.remainder >= 1000 {
            self.remainder -= 1000;
            worlds.step(None);
        }
        if let Some(seen) = worlds.busy() {
            (self.seen, self.asking) = (seen, None);
        }
    }

    /// Сколько котиков во всех мирах.
    pub fn players(&self) -> u32 {
        self.seen
            .iter()
            .map(|(_, players)| u32::from(*players))
            .sum()
    }

    /// Что сказать под названием игры. `None` — в мирах никого.
    pub fn words(&self, lang: Lang) -> Option<String> {
        if self.seen.is_empty() {
            return None;
        }
        let name = |(title, players): &(String, u8)| format!("{} — {players}", lang.text(title));
        let worlds: Vec<String> = self.seen.iter().map(name).collect();
        let slots = [("worlds", &*worlds.join(", "))];
        let words = lang.fill("Сейчас играют: {worlds}. Заходи и ты!", &slots);
        if text::width(&words, 1) <= ROOM {
            return Some(words);
        }
        let slots = [("n", &*self.players().to_string())];
        Some(lang.fill("В наших мирах сейчас котиков: {n}. Заходи и ты!", &slots))
    }
}

/// Столько котиков там сейчас — числом на углу кнопки: его поймёт и тот, кто не читает.
pub(super) fn badge(c: &mut Canvas<'_>, button: Rect, players: u32) {
    if players == 0 {
        return;
    }
    let words = players.min(99).to_string();
    let (x, y, wide, _) = button;
    let room = text::width(&words, 1) + 8;
    let (left, top) = (x + wide - room + 3, y - 3);
    panel(c, (left, top, room, 13), BACKGROUND, GOLD);
    centered(c, left + room / 2, top + 3, 1, &words, BACKGROUND);
}

#[cfg(test)]
mod tests;
