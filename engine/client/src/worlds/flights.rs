//! Главы кампании на диске: путевой журнал той, что ещё идёт, и что осталось в профиле от пройденных. Среди
//! миров игрока журналов нет.

use super::{open, parse, settings, OWN};
use mur_glitch_core::{
    campaign::{Cargo, Chapter},
    godot::{Dictionary, Variant},
    profile::Profile,
    world::{GameWorld, Player},
};
use std::{
    fs, io,
    path::{Path, PathBuf},
};

/// Папка журналов рядом с мирами.
const FOLDER: &str = "flights";

/// Докуда дошла глава: которая она, её этап и сколько дел сделано. Изменилось — пора вести журнал.
pub(crate) type Mark = (Chapter, usize, usize);

pub(crate) fn mark(world: &GameWorld) -> Option<Mark> {
    let mission = world.mission.as_ref()?;
    Some((mission.chapter, mission.stage, mission.found.len()))
}

/// Путевой журнал этой главы. `own` — папка миров этой версии.
pub(crate) fn path(own: &Path, chapter: Chapter) -> PathBuf {
    own.join(FOLDER).join(chapter.id()).with_extension(OWN)
}

/// Глава с того места, где её оставили. `None` — журнала нет или он не читается: начнём сначала.
pub(crate) fn resume(own: &Path, chapter: Chapter, player: Player) -> Option<GameWorld> {
    let world = open(&path(own, chapter), player).ok()?;
    let mission = world.mission.as_ref()?;
    (mission.chapter == chapter && mission.is_running()).then_some(world)
}

/// Убрать журнал: глава пройдена, или её начинают сначала.
pub(crate) fn discard(own: &Path, chapter: Chapter) {
    // Не убрался — глава продолжится с прежнего места, и только.
    let _ = fs::remove_file(path(own, chapter));
}

/// Глава пройдена. `cargo` — ящик, который выбрали для «Снега».
pub(crate) fn pass(
    own: &Path,
    chapter: Chapter,
    stars: u8,
    cargo: Option<Cargo>,
) -> io::Result<()> {
    // Другое окно игры могло пройти свою главу.
    let mut known = Profile::read(&parse(&settings(own)?));
    known.pass(chapter, stars);
    let stars = known.stars.iter();
    let stars = stars.map(|(id, best)| (id.as_str().into(), i64::from(*best).into()));
    let stars = Variant::Dictionary(Dictionary(stars.collect()));
    let done = Variant::PackedStringArray(known.campaign_done);
    super::set(own, "campaign", "done", done)?;
    super::set(own, "campaign", "stars", stars)?;
    match cargo {
        Some(cargo) => super::set(own, "post_route", "cargo", cargo.id().into()),
        None => Ok(()),
    }
}
