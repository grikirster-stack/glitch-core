//! Один край не роняет остальные (docs/adr/0041-rust-net.md). Нашлась в игре ошибка — ход этого края обрывается на середине, и верить
//! такому миру больше нельзя. Он сразу поднимается из последней записи, котики остаются в нём со всеми вещами, а в других
//! краях ничего не замечают. Сервер при этом не выключается.

use super::{Hall, News};
use crate::crash;
use mur_glitch_core::{
    legacy_save::LegacySave,
    world::{Crossing, GameWorld, Turn},
};
use std::{
    any::Any,
    panic::{catch_unwind, resume_unwind, AssertUnwindSafe},
};

/// Сколько раз за десять минут край поднимают из записи. Дальше так не помочь: пусть сервер начинает с файла целиком.
const FALLS: usize = 3;
const SPAN: i64 = 10 * 60;
/// Сломался снова так быстро — дело, может быть, в ком-то из котиков: и они теперь из записи.
const SOON: i64 = 60;
/// Что слышат все, кто в этом краю играет.
pub const RAISED: &str =
    "Край споткнулся, и сервер поднял его из записи. Рюкзак при тебе, а последние минуты могли пропасть.";

/// Последняя запись края: `None` — дом, а остальных зовут, как в файле. В ответе `None` — такого края в файле ещё нет, а `Err` —
/// файл не прочёлся, и что в нём, неизвестно.
pub(super) type Spare = Box<dyn Fn(Option<&str>) -> Result<Option<LegacySave>, String>>;

/// Край сломался, и сервер поднял его из записи.
#[derive(Clone, Debug, PartialEq)]
pub struct Fall {
    pub land: String,
    /// Сколько котиков в нём играет.
    pub players: usize,
    /// Всё, что поможет найти ошибку: где был мир, какой ход он играл и на чём споткнулся. Ников и разговоров тут нет.
    pub story: String,
}

impl Hall {
    /// Откуда взять край, если он сломается. Без записи чинить его не из чего, и вместе с ним падает сервер.
    pub fn keep_spare(
        &mut self,
        spare: impl Fn(Option<&str>) -> Result<Option<LegacySave>, String> + 'static,
    ) {
        self.spare = Some(Box::new(spare));
    }

    /// Для проверок: ближайшие `times` ходов этого края оборвутся на середине.
    #[doc(hidden)]
    pub fn break_land(&mut self, number: usize, times: u32) {
        self.rooms[number].breaks = times;
    }

    /// Сыграть ход одного из миров. Сломался он на этом ходу — поднять его из записи.
    pub(super) fn play(&mut self, number: usize, turn: &Turn, unix: i64, news: &mut Vec<News>) {
        if self.spare.is_none() {
            return self.play_turn(number, turn, unix, news);
        }
        let play = AssertUnwindSafe(|| self.play_turn(number, turn, unix, news));
        if let Err(error) = catch_unwind(play) {
            let fall = self.raise(number, turn, unix, error);
            news.push(News::Fell(fall.into()));
        }
    }

    fn raise(&mut self, number: usize, turn: &Turn, unix: i64, error: Box<dyn Any + Send>) -> Fall {
        let room = &mut self.rooms[number];
        room.falls.retain(|&at| unix - at < SPAN);
        let is_soon = room.falls.last().is_some_and(|&at| unix - at < SOON);
        room.falls.push(unix);
        let story = scene(&room.world, turn) + &crash::last();
        let id = (number > 0).then(|| room.world.harbour().id());
        let spare = self.spare.as_ref().filter(|_| room.falls.len() <= FALLS);
        let save = match spare.map(|spare| spare(id.as_deref())) {
            Some(Ok(save)) if save.is_some() || number > 0 => save,
            _ => resume_unwind(error),
        };
        let mut mend = |save: Option<LegacySave>, keeps_cats| {
            let mended = AssertUnwindSafe(|| room.world.mended(save, keeps_cats));
            catch_unwind(mended).ok()?.ok()
        };
        let mended = match is_soon {
            true => mend(save, false),
            false => mend(save.clone(), true).or_else(|| mend(save, false)),
        };
        let Some(world) = mended else {
            resume_unwind(error);
        };
        room.world = world;
        room.day = room.world.clock.day;
        room.far.clear();
        room.unsaved += 1;
        self.is_stirred = true;
        self.open_head(number);
        let world = &mut self.rooms[number].world;
        let seats: Vec<i64> = world.guest_uids().collect();
        self.host.mend(number, &seats);
        self.host.played_in(number, world);
        self.host.cross_in(number, Crossing::Notice(RAISED.into()));
        Fall {
            land: super::universe::name(&self.rooms[number].world),
            players: seats.len(),
            story,
        }
    }
}

/// Где был мир и какой ход он играл.
fn scene(world: &GameWorld, turn: &Turn) -> String {
    let crossings = turn.crossings.iter().map(|crossing| match crossing {
        Crossing::Join(_) => "вошёл",
        Crossing::Part(_) => "вышел",
        Crossing::Land(_) => "прилетел из другого края",
        Crossing::Arrive(..) => "прилетел от соседей",
        Crossing::Letter(_) => "письмо",
        Crossing::Plan(_) => "рисунок соседа",
        _ => "слова или новости",
    });
    let crossings: Vec<&str> = crossings.collect();
    let deeds: Vec<String> = turn
        .deeds
        .iter()
        .map(|(who, deed)| gist(*who, deed))
        .collect();
    format!(
        "край: {}, сид {}, дом {}\nсмена {}, время {:.4}, с начала игры {:.1} с\nкотиков: {}, теней: {}, построек: \
         {}\nс этим ходом: {}\nдела: {}\n\n",
        world.harbour().id(),
        world.land.seed,
        world.home,
        world.clock.day,
        world.clock.time,
        world.clock.seconds,
        world.guest_uids().count(),
        world.phantoms.len(),
        world.buildings.len(),
        crossings.join(", "),
        deeds.join("; "),
    )
}

/// Дело котика одним словом: что он сказал, в записи об ошибке не нужно.
fn gist(who: usize, deed: &mur_glitch_core::world::Command) -> String {
    let words = format!("{deed:?}");
    let end = words.find(|c: char| !c.is_alphanumeric());
    format!("{who} {}", &words[..end.unwrap_or(words.len())])
}
