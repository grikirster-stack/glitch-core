//! Файл мира на диске и его копии за прошлые дни. Пишет его отдельный поток, чтобы мир не вздрагивал.

use crate::Draft;
use mur_glitch_core::{
    daily::Date,
    godot::Variant,
    legacy_save::{Error, LegacySave},
    world::{save, Park},
};
use std::{
    fs::{self, File},
    io::{self, ErrorKind, Write},
    path::{Path, PathBuf},
    thread::JoinHandle,
    time::{SystemTime, UNIX_EPOCH},
};

/// Столько прошлых дней лежит рядом с миром.
const DAYS: usize = 7;
/// С какого часа мир стоит, независимо от того, когда последний раз записан сам файл.
pub const SLEPT: &str = "server_slept_at";
/// Этот файл сервер держит под замком, пока работает. По нему игра узнаёт, ушёл ли тот, которого она поднимала.
pub const LOCK: &str = ".mur-server.lock";

pub struct Vault {
    path: PathBuf,
    // Файл остановки один на папку; два процесса не должны распоряжаться одним миром или сигналом.
    _lease: File,
    job: Option<JoinHandle<io::Result<()>>>,
}

impl Vault {
    /// Место мира с таким названием.
    pub fn new(folder: &Path, title: &str) -> io::Result<Self> {
        fs::create_dir_all(folder)?;
        let lease = File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(folder.join(LOCK))?;
        lease.try_lock().map_err(io::Error::from)?;
        let name = title
            .chars()
            .map(|c| if c.is_alphanumeric() { c } else { '_' });
        let name: String = name.collect();
        Ok(Self {
            path: folder.join(format!("{name}.mgw")),
            _lease: lease,
            job: None,
        })
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Мир из этого файла и когда тот записан, секунды Unix. `None` — файла нет, а `Err` говорит, чем он плох.
    pub fn read(path: &Path) -> Result<Option<(LegacySave, i64)>, String> {
        let file = match fs::read(path) {
            Err(error) if error.kind() == ErrorKind::NotFound => return Ok(None),
            file => file.map_err(|error| error.to_string())?,
        };
        let mut world = save::read(&file).map_err(|error| refusal(error).to_owned())?;
        // Старый файл хранит час только во времени изменения. Служебное поле не нужно в снимках гостям.
        let slept = world.data.take(SLEPT).as_int();
        world.data.set_or_drop(SLEPT, None::<i64>);
        let since = slept.filter(|at| *at > 0).unwrap_or_else(|| written(path));
        Ok(Some((world, since)))
    }

    /// Последняя запись одного края: из неё его поднимают, если он сломается. `land` — как его зовёт файл, `None` — дом: он и есть
    /// сам файл, а остальные лежат внутри. В ответе `None` — такого края в нём ещё нет.
    pub fn spare(path: &Path, land: Option<&str>) -> Result<Option<LegacySave>, String> {
        let world = Self::read(path)?;
        let (mut world, _) = world.ok_or("файла мира нет")?;
        let Some(land) = land else {
            Park::stow([], &mut world.data);
            return Ok(Some(world));
        };
        let file = Park::find(&world.data, land).map(save::read).transpose();
        file.map_err(|error| refusal(error).into())
    }

    /// Когда последний раз видели живым сервер, который держал мир из этого файла, секунды Unix. Ноль — неизвестно.
    pub fn alive_at(&self, world: &Path) -> i64 {
        let stamp = fs::read_to_string(stamp(&self.path)).ok();
        let stamp = stamp.filter(|_| world == self.path);
        let stamp = stamp.and_then(|stamp| stamp.trim().parse().ok());
        stamp.unwrap_or(0).max(written(world))
    }

    /// Отложить файл, с которым играть не будут. Стирать его нельзя.
    pub fn set_aside(&self, unix: i64) -> io::Result<PathBuf> {
        for index in 0.. {
            let suffix = if index == 0 {
                String::new()
            } else {
                format!(".{index}")
            };
            let aside = self.path.with_extension(format!("mgw.{unix}{suffix}.bak"));
            // В отличие от rename на Unix, hard_link никогда не заменяет готовую копию.
            match fs::hard_link(&self.path, &aside) {
                Err(error) if error.kind() == ErrorKind::AlreadyExists => continue,
                result => result?,
            }
            fs::remove_file(&self.path)?;
            return Ok(aside);
        }
        Err(io::Error::other("не нашлось имени для копии"))
    }

    /// Начать запись. Прошлая, если ещё идёт, сперва дойдёт до конца: ответ — о ней.
    pub fn save(&mut self, world: impl Into<Draft>, unix: i64) -> io::Result<()> {
        let last = self.finish();
        let (path, world) = (self.path.clone(), world.into());
        let write = move || write(&path, &world.finish(), unix);
        self.job = Some(std::thread::spawn(write));
        last
    }

    /// Записался ли мир. `None` — ещё пишется.
    pub fn written(&mut self) -> Option<io::Result<()>> {
        let is_done = self.job.as_ref().is_none_or(JoinHandle::is_finished);
        is_done.then(|| self.finish())
    }

    /// Дождаться записи.
    pub fn finish(&mut self) -> io::Result<()> {
        let done = self.job.take().map(JoinHandle::join);
        done.unwrap_or(Ok(Ok(())))
            .unwrap_or_else(|_| Err(io::Error::other("запись мира сломалась")))
    }
}

impl Drop for Vault {
    fn drop(&mut self) {
        // Не отдавать папку следующему процессу, пока поток ещё пишет.
        let _ = self.finish();
    }
}

/// Отложить мир, прежде чем его возьмёт новая версия: назад её файл уже не прочесть. Лежит он с прошлыми днями.
pub fn keep_before_renewal(world: &Path) -> io::Result<()> {
    let folder = world.with_extension("history");
    fs::create_dir_all(&folder)?;
    let name = world.file_stem().unwrap_or_default().to_string_lossy();
    let copy = folder.join(format!("{name}-до-обновления.mgw"));
    fs::copy(world, copy).map(|_| ())
}

/// Отметка рядом с миром: сервер жив.
fn stamp(world: &Path) -> PathBuf {
    world.with_extension("alive")
}

/// Отметить, что сервер, который держит этот мир, жив. Мир может и месяц стоять без гостей, и по его файлу не узнать,
/// сколько сервер простоял выключенным (`NetLapse.beat`).
pub fn mark_alive(world: &Path, unix: i64) {
    // Не записалась — после остановки спросим файл мира.
    let _ = fs::write(stamp(world), unix.to_string());
}

/// Когда записан файл. Ноль — неизвестно.
fn written(path: &Path) -> i64 {
    let time = path.metadata().and_then(|file| file.modified());
    let since = |time: SystemTime| time.duration_since(UNIX_EPOCH).ok();
    let since = time.ok().and_then(since);
    since.map_or(0, |since| since.as_secs() as i64)
}

/// Почему мир не открылся.
pub fn refusal(error: Error) -> &'static str {
    match error {
        Error::Newer => "этот мир записала более новая игра: обновите сервер",
        Error::Pack => {
            "в файле этого мира свои правила, блоки или рельеф, а их сервер ещё не понимает"
        }
        Error::Foreign | Error::Damaged | Error::Grid | Error::TooBig => "файл повреждён",
    }
}

/// Сначала черновик, потом он встаёт на место мира: оборвётся запись — прежний файл цел.
fn write(path: &Path, world: &Variant, unix: i64) -> io::Result<()> {
    let folder = path.parent().unwrap_or(Path::new("."));
    fs::create_dir_all(folder)?;
    let (draft, mut file) = draft(path)?;
    let result = (|| {
        file.write_all(&save::encode(world))?;
        file.sync_all()?;
        drop(file);
        keep_yesterday(path, folder, unix)?;
        fs::rename(&draft, path)?;
        #[cfg(unix)]
        File::open(folder)?.sync_all()?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(draft);
    }
    result
}

/// Только свой новый файл: после обрыва черновик может ещё лежать на диске.
fn draft(path: &Path) -> io::Result<(PathBuf, File)> {
    for i in 0.. {
        let draft = path.with_extension(format!("mgw.{}.{i}.tmp", std::process::id()));
        match File::create_new(&draft) {
            Ok(file) => return Ok((draft, file)),
            Err(error) if error.kind() == ErrorKind::AlreadyExists => continue,
            Err(error) => return Err(error),
        }
    }
    Err(io::Error::other("не нашлось имени для черновика"))
}

/// Сегодня пишут впервые — вчерашний файл остаётся копией: `<имя>-20261227.mgw`.
fn keep_yesterday(path: &Path, folder: &Path, unix: i64) -> io::Result<()> {
    let day = |unix| Date::of_clock(unix).number();
    let last = day(written(path));
    if !path.exists() || last >= day(unix) {
        return Ok(());
    }
    let name = path.file_stem().unwrap_or_default().to_string_lossy();
    let is_copy = |path: &PathBuf| {
        let copy = path.file_name().unwrap_or_default().to_string_lossy();
        let date = copy
            .strip_prefix(&*name)
            .and_then(|rest| rest.strip_prefix('-'));
        let date = date.and_then(|date| date.strip_suffix(".mgw"));
        date.is_some_and(|date| date.len() == 8 && date.bytes().all(|digit| digit.is_ascii_digit()))
    };
    // В отдельном каталоге только копии этого мира. Свежая запись всегда заменяет файл целиком,
    // поэтому жёсткая ссылка продолжает указывать на прежнее содержимое.
    let folder = folder.join(format!("{name}.history"));
    fs::create_dir_all(&folder)?;
    match fs::hard_link(path, folder.join(format!("{name}-{last}.mgw"))) {
        Err(error) if error.kind() == ErrorKind::AlreadyExists => (),
        result => result?,
    }
    let files = fs::read_dir(folder)?.filter_map(|file| Some(file.ok()?.path()));
    let mut copies: Vec<PathBuf> = files.filter(is_copy).collect();
    copies.sort();
    let extra = copies.len().saturating_sub(DAYS);
    copies[..extra].iter().try_for_each(fs::remove_file)
}
