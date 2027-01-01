//! Миры игрока на диске и его профиль. Файлы версии на Godot только читаем, играют в них
//! уже в копии: она лежит рядом с остальными мирами этой версии.

mod album;
pub(crate) mod atelier;
pub(crate) mod clerk;
mod favorites;
pub(crate) use clerk::Clerk;
pub(crate) use favorites::Favorites;
pub(crate) mod flights;
mod hearth;
pub(crate) use hearth::Hearth;
pub use hearth::CLOSED;
pub(crate) mod history;
mod lived;
pub(crate) use lived::lay_to_rest;
pub(crate) mod parcel;
mod purse;
pub(crate) mod show;
mod threads;
mod trial;
#[cfg(any(target_os = "android", test))]
pub(crate) mod upgrade;
mod workshop;
pub(crate) use album::{read_album, write_album};
#[cfg(test)]
pub(crate) use purse::purse;
pub(crate) use purse::Wallet;
pub(crate) use threads::grant_thread;
pub(crate) use trial::MapFile;
pub(crate) use workshop::{create_map, create_workshop, open_workshop, workshop_slots, Reset};

use crate::screen::Device;
use mur_glitch_core::{
    calls::{Memory, SECTION},
    dna,
    godot::{ConfigFile, Dictionary, Variant},
    inventory::Inventory,
    legacy_save::{Bundle, Error, LegacySave, Summary},
    profile::{Profile, DEFAULT_NICK},
    skills::Skills,
    terrain::Biome,
    world::{save, GameWorld, Player, Sower},
};
use std::{
    cmp::Reverse,
    fs::{self, File},
    io::{self, Write},
    path::{Path, PathBuf},
    sync::{Mutex, PoisonError},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

/// Папки данных игры: нынешняя и та, из которой она переезжает (`DataMove.OLD_NAMES`).
const FOLDERS: [&str; 2] = ["Мур-Глитч", "ГЛИТЧ-КОРЕ"];
/// Расширение миров, в которые играли здесь.
const OWN: &str = "mgw";
const COLORS: &str = "colors.txt";
/// Настройки, которые выбрали здесь. Профиль версии на Godot мы только читаем.
const SETTINGS: &str = "settings.cfg";

/// Один замок на каталог, поскольку «Заново» перемещает и мир, и его историю.
/// Файл замка не удаляем: все окна должны открывать один и тот же файл.
fn lock(own: &Path) -> io::Result<File> {
    fs::create_dir_all(own)?;
    let path = own.join("worlds.lock");
    history::checked(own, fs::Metadata::is_dir)?;
    history::checked(&path, fs::Metadata::is_file)?;
    let file = File::options()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(path)?;
    let start = Instant::now();
    loop {
        match file.try_lock() {
            Ok(()) => return Ok(file),
            Err(fs::TryLockError::WouldBlock) if start.elapsed() < Duration::from_secs(1) => {
                std::thread::sleep(Duration::from_millis(10));
            }
            Err(error) => return Err(error.into()),
        }
    }
}

fn godot_folders(godot: Option<&Path>) -> impl Iterator<Item = PathBuf> + '_ {
    godot
        .into_iter()
        .flat_map(|root| FOLDERS.map(|folder| root.join(folder)))
}

/// Миры игрока, новые первыми. `own` — папка миров этой версии, `godot` — та, где Godot
/// держит данные всех проектов.
pub(crate) fn list(own: &Path, godot: Option<&Path>) -> Vec<PathBuf> {
    let entries = godot_folders(godot)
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

/// Профиль: вид котика, навыки и настройки. `godot` — где Godot держит данные всех проектов.
/// Что выбрали в этой версии, ложится поверх.
pub(crate) fn profile(own: &Path, godot: Option<&Path>) -> Profile {
    let mut config = original(godot);
    let legacy = Profile::read(&config);
    let learnt = Skills(legacy.skills);
    config.cover(parse(&settings(own).unwrap_or_default()));
    let _ = atelier::cover(own, &mut config);
    let mut profile = Profile::read(&config);
    // Навыки могли учить в обеих версиях, и купленное не пропадает.
    profile.skills = learnt.best(Skills(profile.skills)).0;
    profile.light_threads |= legacy.light_threads | threads::read(own).unwrap_or_default();
    profile.add_chapters(&legacy);
    // И штампы: в «Наши миры» летали и на Godot.
    profile.passport.join(legacy.passport);
    profile
}

/// Профиль, каким его оставила версия на Godot.
fn original(godot: Option<&Path>) -> ConfigFile {
    // Если основная запись оборвалась, у рисунка, блеска и рыбок одна резервная копия.
    atelier::original(godot).unwrap_or_else(|_| {
        let bytes = godot_folders(godot).find_map(|dir| fs::read(dir.join("profile.cfg")).ok());
        parse(&bytes.unwrap_or_default())
    })
}

/// Память зова на телефон.
pub(crate) fn calls(own: &Path, godot: Option<&Path>) -> Memory {
    let mut config = original(godot);
    config.cover(parse(&settings(own).unwrap_or_default()));
    Memory::read(&config)
}

pub(crate) fn keep_calls(own: &Path, memory: &Memory) -> io::Result<()> {
    let fields = memory.fields().into_iter();
    set_fields(own, fields.map(|(key, value)| (SECTION, key, value)))
}

/// Запись могла оборваться, тогда берём, что уцелело.
fn parse(file: &[u8]) -> ConfigFile {
    ConfigFile::parse(file).unwrap_or_else(|partial| partial)
}

/// Игрок здесь уже был: в этой версии или в версии на Godot. Настройки появляются, когда он что-то в них поменяет, а мир
/// записан с первого же рассвета.
pub(crate) fn has_player(own: &Path, godot: Option<&Path>) -> bool {
    let mut profiles = godot_folders(godot).map(|folder| folder.join("profile.cfg"));
    let mut files = fs::read_dir(own).into_iter().flatten().flatten();
    own.join(SETTINGS).exists()
        || files.any(|file| file.path().extension().is_some_and(|kind| kind == OWN))
        || profiles.any(|profile| profile.exists())
}

fn settings(own: &Path) -> io::Result<Vec<u8>> {
    match fs::read(own.join(SETTINGS)) {
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(Vec::new()),
        other => other,
    }
}

/// Запомнить настройку. Раздел и поле — как в `profile.cfg`, чтобы её прочёл [`Profile::read`].
pub(crate) fn set(own: &Path, section: &str, key: &str, value: Variant) -> io::Result<()> {
    set_fields(own, [(section, key, value)])
}

/// Настройки правят и кадр, и писарь: каждый читает файл, меняет своё и кладёт обратно.
static EDITING: Mutex<()> = Mutex::new(());

pub(crate) fn set_fields<'a>(
    own: &Path,
    fields: impl IntoIterator<Item = (&'a str, &'a str, Variant)>,
) -> io::Result<()> {
    let _guard = EDITING.lock().unwrap_or_else(PoisonError::into_inner);
    // Другое окно игры могло записать своё, а файл, который не читается, оставляем как есть.
    let invalid = || {
        io::Error::new(
            io::ErrorKind::InvalidData,
            "Не удалось сохранить все настройки",
        )
    };
    let mut settings = ConfigFile::parse(&settings(own)?).map_err(|_| invalid())?;
    for (section, key, value) in fields {
        settings.set(section, key, value.sorted());
    }
    // У новой версии игры могут быть поля, которые эта ещё не умеет писать.
    // Перед заменой сверяем все значения, порядок разделов роли не играет.
    let text = settings.text();
    let saved = ConfigFile::parse(text.as_bytes()).map_err(|_| invalid())?;
    for (section, key, value) in &settings.values {
        if saved.get(section, key) != Some(value) {
            return Err(invalid());
        }
    }
    write_local(own, SETTINGS, &text)
}

/// Общие для всех миров цвета лучей из профиля Godot и открытые в этой версии.
pub(crate) fn colors_seen(own: &Path, profile: &Profile) -> u8 {
    profile.colors_seen as u8 | local_colors(own).unwrap_or_default()
}

fn local_colors(own: &Path) -> io::Result<u8> {
    match fs::read_to_string(own.join(COLORS)) {
        Ok(file) => file
            .trim()
            .parse()
            .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e)),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(0),
        Err(e) => Err(e),
    }
}

pub(crate) fn write_colors(own: &Path, seen: u8) -> io::Result<()> {
    // Пока мир был открыт, в другом окне могли найти ещё цвет. Файл,
    // который не удалось прочитать, оставляем для восстановления.
    let seen = seen | local_colors(own)?;
    write_local(own, COLORS, &format!("{seen}\n"))
}

pub(crate) fn write_local(own: &Path, name: &str, file: &str) -> io::Result<()> {
    fs::create_dir_all(own)?;
    let path = own.join(name);
    let temp = path.with_extension("tmp");
    let mut draft = File::create(&temp)?;
    draft.write_all(file.as_bytes())?;
    draft.sync_all()?;
    drop(draft);
    fs::rename(temp, path)
}

/// Что мир узнаёт из профиля. На телефоне шесть ячеек в быстром ряду, на ПК десять.
pub(crate) fn player(profile: &Profile, device: Device) -> Player {
    let [phone, desktop] = Inventory::HOTBARS;
    let touch = device == Device::Touch;
    Player {
        hotbar: match profile.hotbar {
            0 if touch => phone,
            0 => desktop,
            chosen => chosen.into(),
        },
        skills: Skills(profile.skills),
        auto_step: profile.auto_step,
    }
}

/// Что запомнит дерево, которое посадит этот котик.
pub(crate) fn sower(profile: &Profile) -> Sower {
    let coat = (profile.look & 15) as u8;
    Sower {
        dna: profile.chest.map_or(0, |patch| dna::of(&patch, coat)),
        coat,
        nick: profile.nick.clone().unwrap_or(DEFAULT_NICK.into()),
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

/// Знаки, которые остаются в имени файла (`SaveFiles._file_name`).
pub(crate) fn title_letter(c: char) -> bool {
    c.is_ascii_alphanumeric() || matches!(c, 'А'..='я' | 'ё' | 'Ё')
}

/// Слот мира с таким названием (`Save.title_slot`).
fn title_slot(title: &str) -> String {
    let letters = title.chars();
    let letters = letters.map(|c| if title_letter(c) { c } else { '_' });
    format!("s_{}", letters.collect::<String>())
}

/// Миры с таким названием из этого списка: их номера и что в них. Повреждённые пропускаем.
pub(crate) fn titled<'a>(
    files: &'a [PathBuf],
    title: &'a str,
) -> impl Iterator<Item = (usize, Summary)> + 'a {
    let name = title_slot(title);
    // У копии в конце имени номер, его дал `free`.
    let is_copy = |rest: &str| {
        let number = rest.strip_prefix('_');
        rest.is_empty() || number.is_some_and(|number| number.parse::<u32>().is_ok())
    };
    let worlds = files.iter().enumerate().filter_map(move |(i, path)| {
        slot(path)?
            .strip_prefix(&*name)
            .filter(|rest| is_copy(rest))?;
        let file = fs::read(path).ok()?;
        Some((i, read(path, &file).ok()?.summary()))
    });
    worlds.filter(move |(_, world)| world.title == title)
}

fn unix(time: SystemTime) -> i64 {
    let since = time.duration_since(UNIX_EPOCH);
    since.map_or(0, |since| since.as_secs() as i64)
}

/// Который час, секунды Unix.
pub(crate) fn unix_now() -> i64 {
    unix(SystemTime::now())
}

/// Когда записан файл (`Away.stamp_of`). Ноль — неизвестно.
fn written(path: &Path) -> i64 {
    let file = path.metadata().and_then(|file| file.modified());
    file.map_or(0, unix)
}

/// Сколько секунд мир пролежал в файле. Ноль — неизвестно или часы перевели назад.
pub(crate) fn waited(path: &Path) -> f64 {
    match written(path) {
        0 => 0.,
        then => (unix_now() - then).max(0) as f64,
    }
}

/// Открыть мир. Вместо ошибки — слова для экрана.
pub(crate) fn open(path: &Path, player: Player) -> Result<GameWorld, &'static str> {
    open_checked(path, player, None)
}

impl crate::App {
    /// Для «Продолжить» нужен мир, в который можно войти. Даже целый файл
    /// может требовать серверных правил. В атласе оставляем все страницы.
    pub(crate) fn first_playable(&self) -> Option<usize> {
        let player = player(&self.profile, self.home);
        self.own.iter().position(|path| open(path, player).is_ok())
    }
}

pub(crate) fn open_checked(
    path: &Path,
    player: Player,
    original: Option<&[u8]>,
) -> Result<GameWorld, &'static str> {
    open_file(path, player, original).map(|(world, _)| world)
}

/// История получает ровно те байты, которые разбирала игра.
pub(crate) fn open_file(
    path: &Path,
    player: Player,
    original: Option<&[u8]>,
) -> Result<(GameWorld, MapFile), &'static str> {
    let file = fs::read(path).map_err(|_| "Файл не читается")?;
    if original.is_some_and(|bytes| file != bytes) {
        return Err("Мастерская изменилась. Игра продолжится");
    }
    let parks = if is_own(path) {
        Vec::new()
    } else {
        neighbours(path)
    };
    let file = MapFile::new(path, file);
    let save = read(path, file.bytes()).map(|save| with_parks(save, parks));
    let world = save.and_then(|save| GameWorld::open(save, player));
    world.map(|world| (world, file)).map_err(refusal)
}

/// Сведения под кнопкой слота без генерации карты и входа в мир.
pub(crate) fn workshop_info(path: &Path) -> Option<(Biome, i64)> {
    let save = read(path, &fs::read(path).ok()?).ok()?.summary();
    let biome = Biome::ALL.into_iter().find(|b| b.id() == save.biome)?;
    save.creative.then_some((biome, save.seed))
}

/// Разобрать файл мира, этой версии или из игры на Godot.
fn read(path: &Path, file: &[u8]) -> Result<LegacySave, Error> {
    if is_own(path) {
        save::decode(file)
    } else {
        LegacySave::read(file)
    }
}

/// Край, из которого улетел котолёт: его файл и когда тот записан.
struct Park {
    land: Biome,
    file: Vec<u8>,
    written: i64,
}

/// Игра на Godot держит такие края рядом с миром, в слотах `<слот>@<край>`.
fn neighbours(path: &Path) -> Vec<Park> {
    let files = slot(path).into_iter().flat_map(|slot| {
        Biome::ALL.into_iter().filter_map(move |land| {
            let path = path.with_file_name(format!("save_{slot}@{}.sav", land.id()));
            Some(Park {
                land,
                file: fs::read(&path).ok()?,
                written: written(&path),
            })
        })
    });
    files.collect()
}

/// Мир и края, которые ждут котолёт обратно. Пока ждут, они растут, поэтому помним, с каких пор.
fn with_parks(mut save: LegacySave, parks: Vec<Park>) -> LegacySave {
    if parks.is_empty() {
        return save;
    }
    let times = parks.iter();
    let times = times.map(|park| (park.land.id().into(), park.written.into()));
    let times = Variant::Dictionary(Dictionary(times.collect()));
    let files = parks.into_iter();
    let files = files.map(|park| (park.land.id().into(), park.file.into()));
    let files = Variant::Dictionary(Dictionary(files.collect()));
    save.data.set("parks", files);
    save.data.set("parked", times);
    save
}

fn refusal(error: Error) -> &'static str {
    match error {
        Error::Newer => "Мир из более новой игры",
        Error::Pack => "Мир сервера пока не открывается",
        Error::Foreign | Error::Damaged | Error::Grid | Error::TooBig => "Файл повреждён",
    }
}

/// Принять файл мира: `.mursave`, который игра пишет для друга, её сохранение или мир этой
/// версии. Он ложится новым миром, путь к нему — ответ. Имя файла нужно миру без названия.
pub(crate) fn receive(
    own: &Path,
    file: &[u8],
    name: &str,
    player: Player,
) -> Result<PathBuf, &'static str> {
    let (save, title, parks) = match Bundle::read(file) {
        Ok(bundle) => (LegacySave::read(&bundle.main), bundle.title, bundle.parks),
        Err(Error::Foreign) => (save::read(file), String::new(), Vec::new()),
        Err(error) => return Err(refusal(error)),
    };
    let save = save.map_err(|error| match error {
        Error::Foreign => "Это не файл мира",
        error => refusal(error),
    })?;
    // Края из посылки приехали только что.
    let written = unix_now();
    let parks = parks.into_iter().map(|(land, file)| Park {
        land,
        file,
        written,
    });
    let mut save = with_parks(save, parks.collect());
    // Файл мог вернуться с сервера, а следующий сервер принял бы его пометку за свою.
    save.data.set_or_drop(hearth::SLEPT, None::<i64>);
    let named = save.summary().title;
    let stem = Path::new(name).file_stem().unwrap_or_default();
    for title in [&title, &named, &*stem.to_string_lossy(), "Мир друга"] {
        save.data.set("title", title);
        if save.summary().title.contains(char::is_alphanumeric) {
            break;
        }
    }
    let world = GameWorld::open(save, player).map_err(refusal)?;
    let path = free(own, &title_slot(&world.title));
    create_copy(&path, save::encode(&world.save()))
        .map(|file| file.path().to_owned())
        .map_err(|_| "Мир не записался")
}

/// Куда писать мир. Открытый из файла этой версии пишется в него же, а мир из Godot и новый
/// край — в свободный файл: чужое сохранение остаётся каким было.
pub(crate) fn target(own: &Path, from: Option<&Path>, world: &GameWorld) -> PathBuf {
    if let Some(path) = from.filter(|path| is_own(path) && path.parent() == Some(own)) {
        return path.to_owned();
    }
    let name = match from.and_then(slot) {
        Some(slot) => slot.to_owned(),
        None if world.title.is_empty() => {
            format!("{}_{}", world.land.biome.id(), world.land.seed)
        }
        None => title_slot(&world.title),
    };
    free(own, &name)
}

/// Свободный файл с таким именем: занято — с номером.
fn free(own: &Path, name: &str) -> PathBuf {
    let mut path = own.join(format!("{name}.{OWN}"));
    let mut number = 1;
    while path.exists() || slot(&path).is_some_and(workshop::reserved) {
        number += 1;
        path = own.join(format!("{name}_{number}.{OWN}"));
    }
    path
}

/// Между выбором имени и записью могли занять слот. Выбираем следующий
/// с тем же основанием. Обе копии останутся в атласе.
pub(crate) fn create_copy(path: &Path, bytes: Vec<u8>) -> io::Result<MapFile> {
    let own = path.parent().ok_or(io::ErrorKind::InvalidInput)?;
    let _guard = lock(own)?;
    let stem = slot(path).ok_or(io::ErrorKind::InvalidInput)?;
    let mut next = path.to_owned();
    let mut number = 1;
    loop {
        let reserved = slot(&next).is_some_and(workshop::reserved);
        let write = if reserved {
            Err(io::ErrorKind::AlreadyExists.into())
        } else {
            create_slot(&next, &bytes)
        };
        match write {
            Ok(()) => return Ok(MapFile::new(&next, bytes)),
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {
                number += 1;
                next.set_file_name(format!("{stem}_{number}.{OWN}"));
            }
            Err(error) => return Err(error),
        }
    }
}

/// Имя с оставшейся историей занято, даже если основной файл уже убрали.
/// Проверяем и занимаем имя под одним замком.
fn create_slot(path: &Path, bytes: &[u8]) -> io::Result<()> {
    if history::reserved(path)? {
        return Err(io::ErrorKind::AlreadyExists.into());
    }
    create(path, bytes)
}

/// Первую запись проверяем как обычную, но файл могло успеть занять другое окно.
fn create(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let file = File::create_new(path)?;
    if let Err(error) = write_checked(path, file, bytes) {
        let _ = fs::remove_file(path);
        return Err(error);
    }
    Ok(())
}

/// Версия проверяется до расчётов с кошельком. Другое окно не сможет
/// подменить карту между списанием рыбок и записью купленной вещи.
pub(crate) struct Update<'a> {
    path: &'a Path,
    _guard: File,
}

impl MapFile {
    pub(crate) fn update<'a>(&self, own: &Path, path: &'a Path) -> io::Result<Option<Update<'a>>> {
        let guard = lock(own)?;
        Ok(
            ((path.parent() == Some(own) || flights::is_journal(own, path))
                && self.unchanged(path))
            .then_some(Update {
                path,
                _guard: guard,
            }),
        )
    }
}

impl Update<'_> {
    pub(crate) fn replace(self, bytes: Vec<u8>) -> io::Result<MapFile> {
        let path = self.path;
        // Не затираем временный файл после прерванной записи.
        let mut temp = path.with_extension("tmp");
        if history::checked(&temp, fs::Metadata::is_file)?.is_some() {
            temp = path.with_extension(format!("{}.tmp", std::process::id()));
        }
        create(&temp, &bytes)?;
        let result = fs::rename(&temp, path);
        if result.is_err() {
            let _ = fs::remove_file(temp);
        }
        result.map(|_| MapFile::new(path, bytes))
    }
}

fn write_checked(path: &Path, mut file: File, bytes: &[u8]) -> io::Result<()> {
    file.write_all(bytes)?;
    file.sync_all()?;
    drop(file);
    let written = fs::read(path)?;
    if written != bytes || save::decode(&written).is_err() {
        return Err(io::Error::other("Мир записался с ошибкой"));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn settings_chosen_here_cover_the_profile_of_the_game() {
        let own = std::env::temp_dir().join(format!("mur-settings-{}", std::process::id()));
        let game = own.join("godot").join(FOLDERS[0]);
        fs::create_dir_all(&game).unwrap();
        let file = "[access]\n\nsound=1\ncolor_marks=true\n\n[wallet]\n\nfish=7\n";
        fs::write(game.join("profile.cfg"), file).unwrap();
        let read = || {
            let profile = profile(&own, Some(&own.join("godot")));
            (profile.sound, profile.color_marks, profile.fish)
        };
        assert_eq!(read(), (1, true, 7));
        set(&own, "access", "sound", Variant::Int(0)).unwrap();
        set(&own, "access", "color_marks", Variant::Bool(false)).unwrap();
        assert_eq!(read(), (0, false, 7));
        set(&own, "access", "sound", Variant::Int(2)).unwrap();
        assert_eq!(read(), (2, false, 7));
        // На телефоне профиля из Godot нет.
        assert_eq!(profile(&own, None).sound, 2);
        assert_eq!(fs::read_to_string(game.join("profile.cfg")).unwrap(), file);
        fs::remove_dir_all(own).unwrap();
    }

    #[test]
    fn discoveries_survive_restart_and_include_new_profile_colors() {
        let own = std::env::temp_dir().join(format!("mur-colors-{}", std::process::id()));
        let mut profile = Profile::read(&ConfigFile::default());
        profile.colors_seen = 1 << 1;
        let seen = colors_seen(&own, &profile);
        assert_eq!(seen, 1 << 1);
        write_colors(&own, seen | (1 << 4)).unwrap();
        profile.colors_seen |= 1 << 2;
        assert_eq!(colors_seen(&own, &profile), (1 << 1) | (1 << 2) | (1 << 4));
        write_colors(&own, 1 << 3).unwrap();
        assert_eq!(local_colors(&own).unwrap(), (1 << 1) | (1 << 3) | (1 << 4));
        fs::write(own.join(COLORS), "14?").unwrap();
        assert_eq!(
            write_colors(&own, 1 << 5).unwrap_err().kind(),
            io::ErrorKind::InvalidData
        );
        assert_eq!(fs::read_to_string(own.join(COLORS)).unwrap(), "14?");
        fs::remove_dir_all(own).unwrap();
    }

    /// Рыбок считаем от профиля игры на Godot: заработал там ещё пять — прибавились и здесь.
    #[test]
    fn purse_counts_from_the_profile_and_keeps_receipts() {
        let own = std::env::temp_dir().join(format!("mur-receipts-{}", std::process::id()));
        let config = ConfigFile::parse(b"[wallet]\nfish=10\n[paid]\nhome=7\n").unwrap();
        let mut profile = Profile::read(&config);
        let mut wallet = Wallet::default();
        let mut spent = wallet.open(&own, &profile);
        assert_eq!((spent.fish, spent.paid["home"]), (Some(10), 7));
        spent.fish = Some(4);
        spent.paid.insert("home".into(), 9);
        spent.paid.insert("сад у озера".into(), 2);
        wallet.save(&own, &profile, &spent).unwrap();

        profile.fish += 5;
        let kept = purse(&own, &profile);
        assert_eq!((kept.fish, &kept.paid), (Some(4 + 5), &spent.paid));
        // В игре на Godot все рыбки потратили: в минус кошелёк не уходит.
        profile.fish = 0;
        assert_eq!(purse(&own, &profile).fish, Some(0));
        fs::remove_dir_all(own).unwrap();
    }
}
