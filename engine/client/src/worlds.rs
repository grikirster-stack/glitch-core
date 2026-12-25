//! Миры и профиль игрока из версии на Godot. Файлы только читаем.

use mur_glitch_core::{
    godot::ConfigFile,
    inventory::Inventory,
    legacy_save::{Error, LegacySave},
    profile::Profile,
    skills::Skills,
    world::{GameWorld, Player},
};
use std::{
    cmp::Reverse,
    fs,
    path::{Path, PathBuf},
};

/// Папки данных игры: нынешняя и та, из которой она переезжает (`DataMove.OLD_NAMES`).
const FOLDERS: [&str; 2] = ["Мур-Глитч", "ГЛИТЧ-КОРЕ"];
const PHONE: bool = cfg!(target_os = "android");

/// Сохранения игрока, новые первыми. `root` — папка, где Godot держит данные всех проектов.
pub(crate) fn list(root: &Path) -> Vec<PathBuf> {
    let entries = FOLDERS
        .iter()
        .filter_map(|folder| fs::read_dir(root.join(folder)).ok())
        .flatten();
    let mut files: Vec<_> = entries
        .filter_map(|entry| {
            let path = entry.ok()?.path();
            slot(&path)?;
            Some((Reverse(path.metadata().ok()?.modified().ok()?), path))
        })
        .collect();
    files.sort();
    files.into_iter().map(|(_, path)| path).collect()
}

/// Профиль: вид котика, навыки и настройки. Запись могла оборваться, тогда берём, что уцелело.
pub(crate) fn profile(root: &Path) -> Profile {
    let mut paths = FOLDERS
        .iter()
        .map(|folder| root.join(folder).join("profile.cfg"));
    let file = paths.find_map(|path| fs::read(path).ok());
    let config = ConfigFile::parse(&file.unwrap_or_default());
    Profile::read(&config.unwrap_or_else(|partial| partial))
}

/// Что мир узнаёт из профиля. На телефоне шесть ячеек в быстром ряду, на ПК десять.
pub(crate) fn player(profile: &Profile) -> Player {
    let [phone, desktop] = Inventory::HOTBARS;
    Player {
        hotbar: match profile.hotbar {
            0 if PHONE => phone,
            0 => desktop,
            chosen => chosen.into(),
        },
        skills: Skills(profile.skills),
        auto_step: PHONE && profile.auto_step,
    }
}

/// Имя слота (`Save.slots`). Файлы тестов с «~t» и другие края той же игры с «@» — не слоты.
fn slot(path: &Path) -> Option<&str> {
    let name = path.file_name()?.to_str()?;
    let slot = name.strip_prefix("save_")?.strip_suffix(".sav")?;
    (!slot.is_empty() && !slot.contains("~t") && !slot.contains('@')).then_some(slot)
}

/// Название мира, который не открылся: названная игра лежит в слоте `s_<название>`.
pub(crate) fn name(path: &Path) -> String {
    let slot = slot(path).unwrap_or_default();
    slot.strip_prefix("s_").unwrap_or(slot).replace('_', " ")
}

/// Открыть мир. Вместо ошибки — слова для экрана.
pub(crate) fn open(path: &Path, player: Player) -> Result<GameWorld, &'static str> {
    let file = fs::read(path).map_err(|_| "Файл не читается")?;
    let world = LegacySave::read(&file).and_then(|save| GameWorld::open(save, player));
    world.map_err(|error| match error {
        Error::Old => "Мир из старой игры. Открой его в новой и сохрани",
        Error::Newer => "Мир из более новой игры",
        Error::Pack => "Мир сервера пока не открывается",
        Error::Foreign | Error::Damaged | Error::Grid | Error::TooBig => "Файл повреждён",
    })
}
