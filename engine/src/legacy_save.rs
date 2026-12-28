//! Миры, которые игрок сохранил в версии на Godot: слот (`GCSV`) и файл для друга (`GCPK`).
//! Правила чтения — `scripts/core/save.gd`. Старые файлы только читаем.

use crate::{
    godot::{zstd, Variant},
    terrain::{Biome, HEIGHT, WIDTH},
};
use alloc::{borrow::ToOwned, string::String, vec::Vec};

/// Версия формата, до которой файлы умеет читать игра.
pub(crate) const VERSION: u32 = 3;
const BUNDLE_VERSION: u32 = 1;
/// Предел `Save.BUNDLE_MAX_BYTES`. Мир с восемью краями занимает около мегабайта.
const SIZE_MAX: usize = 64 * 1024 * 1024;
/// Длина названия мира в меню и на диске (в символах).
pub const TITLE_MAX: usize = 24;

/// Почему файл не открылся.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Error {
    /// Это не файл игры.
    Foreign,
    /// Файл записан более новой игрой.
    Newer,
    Damaged,
    /// Карта в файле другого размера.
    Grid,
    TooBig,
    /// Записан до больших перестроек мира, починки из игры ещё не перенесены.
    Old,
    /// Мир сервера со своими правилами (`WorldPack`), их ещё нет.
    Pack,
}

/// Один мир: файл `save_*.sav`, край в `GCPK` или снимок для входа в сетевую игру.
#[derive(Clone, Debug)]
pub struct LegacySave {
    /// Все разделы файла: `world`, `machines`, `items`, `player`, `game`, `tech`, `threat`.
    pub data: Variant,
}

/// Слои карты, индекс `y * WIDTH + x`.
#[derive(Clone, Copy, Debug)]
pub struct Grid<'a> {
    /// Номера `IDs.T`.
    pub tiles: &'a [u8],
    pub fluid: &'a [u8],
    /// Единица — клетка разведана.
    pub explored: &'a [u8],
}

/// То, что показывает меню «Загрузить» (`Save.slot_info`).
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Summary {
    /// Пусто — игра без названия.
    pub title: String,
    pub seed: i64,
    /// Сид мира, с которого игра началась. Отличается, если её записали в другом краю.
    pub home_seed: i64,
    pub biome: String,
    pub day: i64,
    /// Мир из мастерской.
    pub creative: bool,
    pub offline_friend_map: bool,
    pub daily_key: String,
    pub daily_done: bool,
    /// Имя сетевой игры.
    pub session: String,
    /// Герои сетевой игры. У одиночной список пуст.
    pub nicks: Vec<String>,
}

impl LegacySave {
    pub fn read(file: &[u8]) -> Result<Self, Error> {
        let (version, body) = header(file, b"GCSV")?;
        if version > VERSION {
            return Err(Error::Newer);
        }
        let (size, packed) = body.split_first_chunk().ok_or(Error::Foreign)?;
        let size = u32::from_le_bytes(*size) as usize;
        if size > SIZE_MAX {
            return Err(Error::TooBig);
        }
        let raw = zstd::decompress(packed, size).ok_or(Error::Damaged)?;
        match Variant::decode(&raw) {
            Some(data @ Variant::Dictionary(_)) => Ok(Self { data }),
            _ => Err(Error::Damaged),
        }
    }

    /// Слои карты. Файл без них или с картой другого размера открывать нельзя.
    pub fn grid(&self) -> Result<Grid<'_>, Error> {
        if self.data.int("version", 0) <= 0 {
            return Err(Error::Damaged);
        }
        let world = self.data.get("world").ok_or(Error::Grid)?;
        let layer = |name| {
            let cells = world.get(name)?.as_bytes()?;
            (cells.len() == WIDTH * HEIGHT).then_some(cells)
        };
        let sized = world.int("w", 0) == WIDTH as i64 && world.int("h", 0) == HEIGHT as i64;
        match (layer("tiles"), layer("fluid"), layer("explored")) {
            (Some(tiles), Some(fluid), Some(explored)) if sized => Ok(Grid {
                tiles,
                fluid,
                explored,
            }),
            _ => Err(Error::Grid),
        }
    }

    pub fn summary(&self) -> Summary {
        let data = &self.data;
        let game = data.get("game").unwrap_or(&Variant::Nil);
        let seed = data.int("seed", 0);
        let voyage = data.get("voyage").unwrap_or(&Variant::Nil);
        let session = data.get("session").unwrap_or(&Variant::Nil);
        let heroes = data.get("players").and_then(Variant::as_dictionary);
        Summary {
            title: clean_title(data.text("title", "")),
            seed,
            home_seed: voyage.int("home_seed", seed),
            biome: data.text("biome", Biome::Meadow.id()).to_owned(),
            day: game.int("day_number", 1),
            creative: game.int("creative", 0) != 0,
            offline_friend_map: game.int("offline_friend_map", 0) != 0,
            daily_key: game.text("daily_key", "").to_owned(),
            daily_done: game.int("daily_done", 0) != 0,
            session: session.text("name", "").to_owned(),
            nicks: heroes.map_or(Vec::new(), |heroes| {
                let heroes = heroes.0.iter().map(|(_, hero)| hero);
                let known = heroes.filter(|hero| hero.as_dictionary().is_some());
                known
                    .map(|hero| hero.text("nick", "?").to_owned())
                    .collect()
            }),
        }
    }
}

/// Мир и края, куда летал котолёт, одним файлом: `.mursave` для друга и история слота.
#[derive(Clone, Debug)]
pub struct Bundle {
    pub title: String,
    /// Время состояния в истории (`SaveHistory.read`). Ноль — берём время файла.
    pub at: i64,
    /// Файл слота, его открывает [`LegacySave::read`].
    pub main: Vec<u8>,
    pub parks: Vec<(Biome, Vec<u8>)>,
}

impl Bundle {
    pub fn read(file: &[u8]) -> Result<Self, Error> {
        if file.len() > SIZE_MAX {
            return Err(Error::TooBig);
        }
        let (version, body) = header(file, b"GCPK")?;
        if version > BUNDLE_VERSION {
            return Err(Error::Newer);
        }
        let data = Variant::decode(body).ok_or(Error::Damaged)?;
        let main = data.get("main").and_then(Variant::as_bytes);
        let mut parks = Vec::new();
        if let Some(Variant::Dictionary(saved)) = data.get("parks") {
            for (name, file) in &saved.0 {
                let known = Biome::ALL
                    .into_iter()
                    .find(|b| name.as_str() == Some(b.id()));
                if let (Some(biome), Some(file)) = (known, file.as_bytes()) {
                    parks.push((biome, file.to_vec()));
                }
            }
        }
        Ok(Self {
            title: clean_title(data.text("title", "")),
            at: data.int("at", 0),
            main: main.ok_or(Error::Damaged)?.to_vec(),
            parks,
        })
    }
}

/// Метка и версия, дальше — содержимое.
fn header<'a>(file: &'a [u8], magic: &[u8]) -> Result<(u32, &'a [u8]), Error> {
    let body = file.strip_prefix(magic).ok_or(Error::Foreign)?;
    let (version, body) = body.split_first_chunk().ok_or(Error::Foreign)?;
    Ok((u32::from_le_bytes(*version), body))
}

/// Название без управляющих знаков и пробелов по краям (`Save.clean_title`).
pub fn clean_title(raw: &str) -> String {
    let blank = |c: char| c <= ' ';
    let kept: String = raw.chars().filter(|&c| c >= ' ' && c != '\u{7f}').collect();
    let cut: String = kept.trim_matches(blank).chars().take(TITLE_MAX).collect();
    cut.trim_matches(blank).to_owned()
}
