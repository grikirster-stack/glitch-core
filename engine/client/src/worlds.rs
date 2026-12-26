//! Миры игрока на диске и его профиль. Файлы версии на Godot только читаем, играют в них
//! уже в копии: она лежит рядом с остальными мирами этой версии.

use crate::PHONE;
use mur_glitch_core::{
    godot::ConfigFile,
    inventory::Inventory,
    legacy_save::{Error, LegacySave},
    profile::Profile,
    skills::Skills,
    world::{save, GameWorld, Player},
};
use std::{
    cmp::Reverse,
    fs::{self, File},
    io::{self, Write},
    path::{Path, PathBuf},
};

/// Папки данных игры: нынешняя и та, из которой она переезжает (`DataMove.OLD_NAMES`).
const FOLDERS: [&str; 2] = ["Мур-Глитч", "ГЛИТЧ-КОРЕ"];
/// Расширение миров, в которые играли здесь.
const OWN: &str = "mgw";

/// Миры игрока, новые первыми. `own` — папка миров этой версии, `godot` — та, где Godot
/// держит данные всех проектов.
pub(crate) fn list(own: &Path, godot: Option<&Path>) -> Vec<PathBuf> {
    let folders = godot
        .into_iter()
        .flat_map(|root| FOLDERS.map(|folder| root.join(folder)));
    let entries = folders
        .chain([own.to_owned()])
        .filter_map(|folder| fs::read_dir(folder).ok())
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

/// Мир этой версии, а не сохранение из Godot.
pub(crate) fn is_own(path: &Path) -> bool {
    path.extension().is_some_and(|extension| extension == OWN)
}

/// Имя слота (`Save.slots`). Файлы тестов с «~t» и другие края той же игры с «@» — не слоты.
fn slot(path: &Path) -> Option<&str> {
    if is_own(path) {
        return path.file_stem()?.to_str();
    }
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
    let save = if is_own(path) {
        save::decode(&file)
    } else {
        LegacySave::read(&file)
    };
    let world = save.and_then(|save| GameWorld::open(save, player));
    world.map_err(|error| match error {
        Error::Old => "Мир из старой игры. Открой его в новой и сохрани",
        Error::Newer => "Мир из более новой игры",
        Error::Pack => "Мир сервера пока не открывается",
        Error::Foreign | Error::Damaged | Error::Grid | Error::TooBig => "Файл повреждён",
    })
}

/// Куда писать мир. Открытый из файла этой версии пишется в него же, а мир из Godot и новый
/// край — в свободный файл: чужое сохранение остаётся каким было.
pub(crate) fn target(own: &Path, from: Option<&Path>, world: &GameWorld) -> PathBuf {
    if let Some(path) = from.filter(|path| is_own(path)) {
        return path.to_owned();
    }
    let name = match from.and_then(slot) {
        Some(slot) => slot.to_owned(),
        None => format!("{}_{}", world.land.biome.id(), world.land.seed),
    };
    let mut path = own.join(format!("{name}.{OWN}"));
    let mut number = 1;
    while path.exists() {
        number += 1;
        path = own.join(format!("{name}_{number}.{OWN}"));
    }
    path
}

/// Записать мир во временный файл, перечитать его и только тогда подменить прежний.
pub(crate) fn write(path: &Path, world: &GameWorld) -> io::Result<()> {
    if let Some(folder) = path.parent() {
        fs::create_dir_all(folder)?;
    }
    let bytes = save::encode(&world.save());
    let temp = path.with_extension("tmp");
    let mut file = File::create(&temp)?;
    file.write_all(&bytes)?;
    file.sync_all()?;
    drop(file);
    let written = fs::read(&temp)?;
    if written != bytes || save::decode(&written).is_err() {
        return Err(io::Error::other("Мир записался с ошибкой"));
    }
    fs::rename(temp, path)
}
