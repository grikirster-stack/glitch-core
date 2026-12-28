//! Главы кампании на диске: путевой журнал той, что ещё идёт, и что осталось в профиле от пройденных. Среди
//! миров игрока журналов нет.

use super::{history, parse, settings, MapFile, Update, OWN};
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

pub(super) fn is_journal(own: &Path, file: &Path) -> bool {
    Chapter::ALL
        .into_iter()
        .any(|chapter| file == path(own, chapter))
}

fn checked(own: &Path, file: &Path) -> io::Result<bool> {
    history::checked(own, fs::Metadata::is_dir)?;
    history::checked(&own.join(FOLDER), fs::Metadata::is_dir)?;
    Ok(history::checked(file, fs::Metadata::is_file)?.is_some())
}

pub(crate) fn snapshot(own: &Path, chapter: Chapter) -> Option<MapFile> {
    let file = path(own, chapter);
    if !checked(own, &file).ok()? {
        return None;
    }
    Some(MapFile::new(&file, fs::read(&file).ok()?))
}

/// Даже если журнал не прочитался как глава, запоминаем версию на диске,
/// чтобы не заменить чужой прогресс после старта заново.
pub(crate) fn resume(
    own: &Path,
    chapter: Chapter,
    player: Player,
) -> (Option<GameWorld>, Option<MapFile>) {
    let Some(version) = snapshot(own, chapter) else {
        return (None, None);
    };
    let world = super::read(version.path(), version.bytes())
        .and_then(|save| GameWorld::open(save, player))
        .ok()
        .filter(|w| {
            w.mission
                .as_ref()
                .is_some_and(|m| m.chapter == chapter && m.is_running())
        });
    (world, Some(version))
}

/// Первый поступок в новой главе. Если с начала игры журнал появился
/// в другом окне, не перезаписываем его и не создаём обычный мир.
pub(crate) fn first<'a>(own: &Path, file: &'a Path) -> io::Result<Option<Update<'a>>> {
    let guard = super::lock(own)?;
    if !is_journal(own, file) || checked(own, file)? {
        return Ok(None);
    }
    fs::create_dir_all(own.join(FOLDER))?;
    Ok(Some(Update {
        path: file,
        _guard: guard,
    }))
}

/// Убрать журнал: глава пройдена, или её начинают сначала.
pub(crate) fn discard(own: &Path, chapter: Chapter, version: Option<&MapFile>) -> io::Result<()> {
    let _guard = super::lock(own)?;
    let file = path(own, chapter);
    if !checked(own, &file)? {
        return Ok(());
    }
    if !version.is_some_and(|last| last.unchanged(&file)) {
        return Err(io::Error::other("Путевой журнал изменился"));
    }
    fs::remove_file(file)
}

/// Глава пройдена. `cargo` — ящик, который выбрали для «Снега».
pub(crate) fn pass(
    own: &Path,
    chapter: Chapter,
    stars: u8,
    cargo: Option<Cargo>,
) -> io::Result<()> {
    // Другое окно игры могло пройти свою главу.
    let _guard = super::lock(own)?;
    let mut known = Profile::read(&parse(&settings(own)?));
    known.pass(chapter, stars);
    let stars = known.stars.iter();
    let stars = stars.map(|(id, best)| (id.as_str().into(), i64::from(*best).into()));
    let stars = Variant::Dictionary(Dictionary(stars.collect()));
    let done = Variant::PackedStringArray(known.campaign_done);
    // Звёзды, прохождение и груз должны попасть в профиль одной записью.
    let results = [("campaign", "done", done), ("campaign", "stars", stars)];
    let route = cargo.map(|cargo| ("post_route", "cargo", cargo.id().into()));
    super::set_fields(own, results.into_iter().chain(route))
}
