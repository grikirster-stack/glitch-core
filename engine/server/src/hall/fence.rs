//! Один край не роняет остальные (docs/adr/0041-rust-net.md). Нашлась в игре ошибка — ход этого края обрывается на середине, и верить
//! такому миру больше нельзя. Он сразу поднимается: сперва из самого себя — ломается обычно то, чего в записи нет, и тогда
//! не пропадает ничего, — а если не вышло, из файла. Котики остаются в нём со всеми вещами, а в других краях ничего не
//! замечают. Сервер при этом не выключается.

use super::{Hall, News, Room};
use crate::crash;
use mur_glitch_core::{
    legacy_save::LegacySave,
    world::{Crossing, GameWorld, Input, KeeperSolo, Turn},
};
use std::{
    any::Any,
    panic::{catch_unwind, resume_unwind, AssertUnwindSafe},
};

/// Сколько раз за десять минут край поднимают из записи. Дальше так не помочь: пусть сервер начинает с файла целиком.
const FALLS: usize = 3;
const SPAN: i64 = 10 * 60;
/// Сломался снова так быстро — прежнее средство не помогло, пробуем следующее.
const SOON: i64 = 60;
/// Столько ходов поднятый край живёт на пробу, прежде чем в него пустят котиков.
const TRIAL: usize = 60;
/// Что слышат все, кто в этом краю играет: ничего не пропало или край взяли из файла.
pub const STUMBLED: &str = "Край споткнулся и тут же поднялся. Всё на месте, играем дальше!";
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
    /// Ничего не пропало: край поднялся сам, без файла.
    pub is_whole: bool,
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

    /// Шаг соседа, который трудится один. Сломался мир на этом — берём его из записи, а один сосед больше ничего не делает, пока
    /// сервер не начнут заново: гостям он важнее любой постройки.
    pub(super) fn labour(
        &mut self,
        number: usize,
        since: i64,
        news: &mut Vec<News>,
    ) -> Option<KeeperSolo> {
        if self.spare.is_none() {
            return self.rooms[number].world.work_alone(since);
        }
        let work = AssertUnwindSafe(|| {
            let Room { world, breaks, .. } = &mut self.rooms[number];
            if *breaks > 0 {
                *breaks -= 1;
                panic!("проверка: край сломался нарочно");
            }
            world.work_alone(since)
        });
        let error = match catch_unwind(work) {
            Ok(solo) => return solo,
            Err(error) => error,
        };
        let story = scene(&self.rooms[number].world, &Turn::default()) + &crash::last();
        let Some(world) = self.from_file(number, false) else {
            resume_unwind(error);
        };
        let room = &mut self.rooms[number];
        room.world = world;
        room.day = room.world.clock.day;
        room.is_tired = true;
        let fall = Fall {
            land: super::universe::name(&room.world),
            players: 0,
            is_whole: false,
            story,
        };
        news.push(News::Fell(fall.into()));
        self.open_head(number);
        None
    }

    fn raise(&mut self, number: usize, turn: &Turn, unix: i64, error: Box<dyn Any + Send>) -> Fall {
        let room = &mut self.rooms[number];
        room.falls.retain(|&at| unix - at < SPAN);
        let soon = room.falls.iter().filter(|&&at| unix - at < SOON).count();
        room.falls.push(unix);
        if room.falls.len() > FALLS {
            resume_unwind(error);
        }
        let story = scene(&room.world, turn) + &crash::last();
        let own = match soon {
            0 => stand_up(&mut room.world, true, |world| Some(world.salvage())),
            _ => None,
        };
        let is_whole = own.is_some();
        let Some(world) = own.or_else(|| self.from_file(number, soon < 2)) else {
            resume_unwind(error);
        };
        let room = &mut self.rooms[number];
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
        let words = if is_whole { STUMBLED } else { RAISED };
        self.host.cross_in(number, Crossing::Notice(words.into()));
        Fall {
            land: super::universe::name(&self.rooms[number].world),
            players: seats.len(),
            is_whole,
            story,
        }
    }

    /// Край из файла. Открыли его уже после записи — он строится заново, а дом в файле есть всегда. `keeps_cats` — котики
    /// остаются такими, какие они сейчас, если только дело не в них.
    fn from_file(&mut self, number: usize, keeps_cats: bool) -> Option<GameWorld> {
        let world = &mut self.rooms[number].world;
        let id = (number > 0).then(|| world.harbour().id());
        let save = (self.spare.as_ref()?)(id.as_deref()).ok()?;
        if save.is_none() && number == 0 {
            return None;
        }
        let whole = keeps_cats.then(|| stand_up(world, true, |_| save.clone()));
        whole
            .flatten()
            .or_else(|| stand_up(world, false, |_| save.clone()))
    }
}

/// Поднять край из этой записи. `None` — не вышло, или он сломался снова, не прожив и секунды.
fn stand_up(
    broken: &mut GameWorld,
    keeps_cats: bool,
    save: impl FnOnce(&mut GameWorld) -> Option<LegacySave>,
) -> Option<GameWorld> {
    let mend = AssertUnwindSafe(|| {
        let save = save(broken);
        let world = broken.mended(save, keeps_cats).ok()?;
        let mut copy = GameWorld::from_snapshot(&world.snapshot())?;
        let turn = Turn {
            unix: world.unix,
            inputs: vec![Input::default(); world.guest_uids().count()],
            ..Turn::default()
        };
        (0..TRIAL).for_each(|_| drop(copy.take_turn(&turn)));
        Some(world)
    });
    catch_unwind(mend).ok().flatten()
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
