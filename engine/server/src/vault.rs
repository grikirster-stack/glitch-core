//! Файл мира на диске и его копии за прошлые дни. Пишет его отдельный поток, чтобы мир не вздрагивал.

use mur_glitch_core::{
    daily::Date,
    godot::Variant,
    legacy_save::{Error, LegacySave},
    world::save,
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

pub struct Vault {
    path: PathBuf,
    job: Option<JoinHandle<io::Result<()>>>,
}

impl Vault {
    /// Место мира с таким названием.
    pub fn new(folder: &Path, title: &str) -> Self {
        let name = title
            .chars()
            .map(|c| if c.is_alphanumeric() { c } else { '_' });
        let name: String = name.collect();
        Self {
            path: folder.join(format!("{name}.mgw")),
            job: None,
        }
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
        let world = save::read(&file).map_err(|error| refusal(error).to_owned())?;
        Ok(Some((world, written(path))))
    }

    /// Отложить файл, с которым играть не будут. Стирать его нельзя.
    pub fn set_aside(&self, unix: i64) -> io::Result<PathBuf> {
        let aside = self.path.with_extension(format!("mgw.{unix}.bak"));
        fs::rename(&self.path, &aside)?;
        Ok(aside)
    }

    /// Начать запись. Прошлая, если ещё идёт, сперва дойдёт до конца: ответ — о ней.
    pub fn save(&mut self, world: Variant, unix: i64) -> io::Result<()> {
        let last = self.finish();
        let path = self.path.clone();
        self.job = Some(std::thread::spawn(move || write(&path, &world, unix)));
        last
    }

    /// Дождаться записи.
    pub fn finish(&mut self) -> io::Result<()> {
        let done = self.job.take().map(JoinHandle::join);
        done.unwrap_or(Ok(Ok(())))
            .unwrap_or_else(|_| Err(io::Error::other("запись мира сломалась")))
    }
}

/// Когда записан файл. Ноль — неизвестно.
fn written(path: &Path) -> i64 {
    let time = path.metadata().and_then(|file| file.modified());
    let since = |time: SystemTime| time.duration_since(UNIX_EPOCH).ok();
    let since = time.ok().and_then(since);
    since.map_or(0, |since| since.as_secs() as i64)
}

fn refusal(error: Error) -> &'static str {
    match error {
        Error::Old => "это мир из старой игры: откройте его в новой и сохраните",
        Error::Newer => "этот мир записала более новая игра: обновите сервер",
        Error::Pack => "у этого мира свой файл правил, а их сервер ещё не читает",
        Error::Foreign | Error::Damaged | Error::Grid | Error::TooBig => "файл повреждён",
    }
}

/// Сначала черновик, потом он встаёт на место мира: оборвётся запись — прежний файл цел.
fn write(path: &Path, world: &Variant, unix: i64) -> io::Result<()> {
    let folder = path.parent().unwrap_or(Path::new("."));
    fs::create_dir_all(folder)?;
    let draft = path.with_extension("tmp");
    let mut file = File::create(&draft)?;
    file.write_all(&save::encode(world))?;
    file.sync_all()?;
    drop(file);
    keep_yesterday(path, folder, unix)?;
    fs::rename(draft, path)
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
    fs::copy(path, folder.join(format!("{name}-{last}.mgw")))?;
    let files = fs::read_dir(folder)?.filter_map(|file| Some(file.ok()?.path()));
    let mut copies: Vec<PathBuf> = files.filter(is_copy).collect();
    copies.sort();
    let extra = copies.len().saturating_sub(DAYS);
    copies[..extra].iter().try_for_each(fs::remove_file)
}
