//! Программа, которую обновляем: положить новую рядом и поменять их местами.
//!
//! Запущенную программу Windows не даёт ни стереть, ни переписать, а переименовать даёт. Поэтому старая становится
//! `….old.exe`, новая — на её место, и ярлык со значком ведут туда же, куда и раньше. Остатки убирает следующий запуск.
//! На Linux всё так же, только без `.exe`.
use crate::{web, Package};
use std::{
    env, fs, io,
    path::{Path, PathBuf},
    process::Command,
    thread,
    time::{Duration, SystemTime},
};

/// Забытую новую программу старше суток никто уже не ждёт.
const FORGOTTEN: Duration = Duration::from_secs(24 * 3600);

/// Столько раз пробуем скачать. Перед каждой новой попыткой ждём дольше.
const TRIES: u32 = 3;
const PAUSE: Duration = Duration::from_secs(2);

/// Программа, которую обновляем.
#[derive(Clone)]
pub struct Place(PathBuf);

impl Place {
    /// Эта программа. `None` — её открыли прямо из архива: Windows распаковала её во временную папку, и новая версия
    /// там бы и пропала. Тогда нужен браузер и шаги «извлечь все».
    pub fn find() -> Option<Self> {
        let program = env::current_exe().ok()?;
        let real = |path: &Path| fs::canonicalize(path).ok();
        let is_temporary = real(&program)?.starts_with(real(&env::temp_dir())?);
        (!is_temporary).then_some(Self(program))
    }

    /// Программа с таким путём.
    pub fn at(program: PathBuf) -> Self {
        Self(program)
    }

    pub fn program(&self) -> &Path {
        &self.0
    }

    /// Новая программа, пока она ждёт своей очереди.
    pub fn fresh(&self) -> PathBuf {
        self.beside("new")
    }

    /// Куда уходит прежняя. Обычно хватает первого имени. Но сервер в Windows ждёт того, кому отдал мир, и файл самой первой
    /// программы занят, пока окно не закроют: следующей нужно второе.
    fn olds(&self) -> [PathBuf; 2] {
        ["old", "old2"].map(|kind| self.beside(kind))
    }

    /// Дают ли нам писать в папку с программой.
    pub fn is_writable(&self) -> bool {
        let probe = self.beside("probe");
        let is_written = fs::write(&probe, "").is_ok();
        let _ = fs::remove_file(probe);
        is_written
    }

    /// Сосед программы: `mur-glitch.new.exe`, а на Linux `mur-glitch.new`.
    fn beside(&self, kind: &str) -> PathBuf {
        if cfg!(windows) {
            return self.0.with_extension(format!("{kind}.exe"));
        }
        let mut path = self.0.clone().into_os_string();
        path.push(format!(".{kind}"));
        path.into()
    }

    /// Скачать пакет, проверить его и положить программу рядом. `arrived` узнаёт, сколько байт уже пришло.
    pub fn bring(&self, package: &Package, mut arrived: impl FnMut(usize)) -> Option<()> {
        // Связь рвётся и посреди загрузки: пробуем ещё пару раз, прежде чем звать на помощь человека.
        let program = (0..TRIES).find_map(|again| {
            thread::sleep(PAUSE * again);
            let archive = web::download(&package.url, package.size, &mut arrived);
            package.open(&archive?)
        });
        self.put(&program?).ok()
    }

    /// Положить новую программу рядом. Пока она не записана целиком, старую не трогаем.
    fn put(&self, program: &[u8]) -> io::Result<()> {
        let new = self.fresh();
        let written = fs::write(&new, program).and_then(|()| {
            let kept = fs::read(&new)?;
            if kept != program {
                return Err(io::Error::other("Записалось не то"));
            }
            // Запускать новую можно ровно тем же, кому и старую.
            #[cfg(unix)]
            fs::set_permissions(&new, fs::metadata(&self.0)?.permissions())?;
            Ok(())
        });
        if written.is_err() {
            let _ = fs::remove_file(new);
        }
        written
    }

    /// Поменять программы местами. Не вышло — старая остаётся на своём месте.
    pub fn swap(&self) -> io::Result<()> {
        let new = self.fresh();
        // Без новой программы и начинать нечего.
        fs::metadata(&new)?;
        let is_free = |old: &PathBuf| fs::remove_file(old).is_ok() || !old.exists();
        let old = self.olds().into_iter().find(is_free);
        let old = old.ok_or_else(|| io::Error::other("прежние программы ещё работают"))?;
        fs::rename(&self.0, &old)?;
        fs::rename(&new, &self.0).inspect_err(|_| {
            let _ = fs::rename(&old, &self.0);
        })
    }

    /// Вернуть прежнюю программу: новая не поднялась. Та уходит туда, где ждала.
    pub fn restore(&self) -> io::Result<()> {
        // Занято второе имя — прежняя под ним, а под первым самая первая.
        let old = self.olds().into_iter().rev().find(|old| old.exists());
        let old = old.ok_or(io::ErrorKind::NotFound)?;
        let new = self.fresh();
        // Новую мог унести и антивирус.
        if self.0.exists() {
            fs::rename(&self.0, &new)?;
        }
        fs::rename(&old, &self.0).inspect_err(|_| {
            let _ = fs::rename(&new, &self.0);
        })
    }

    /// Новая программа не подошла.
    pub fn discard(&self) {
        let _ = fs::remove_file(self.fresh());
    }

    /// Команда, которая откроет программу на этом месте с теми же ключами, что у этой. Какие оставить, решает `is_kept`.
    pub fn again(&self, is_kept: impl Fn(&str) -> bool) -> Command {
        let keys = env::args_os().skip(1);
        let mut command = Command::new(&self.0);
        command.args(keys.filter(|key| is_kept(&key.to_string_lossy())));
        command
    }

    /// Убрать остатки прошлого обновления. Старая программа могла ещё не закрыться — подождём её в стороне от игры.
    pub fn tidy(&self) {
        let new = self.fresh();
        let age = |path: &Path| {
            let written = fs::metadata(path).and_then(|info| info.modified()).ok()?;
            SystemTime::now().duration_since(written).ok()
        };
        if age(&new).is_some_and(|age| age > FORGOTTEN) {
            let _ = fs::remove_file(new);
        }
        let mut olds = Vec::from(self.olds());
        olds.retain(|old| old.exists());
        if olds.is_empty() {
            return;
        }
        let wait = move || {
            for _ in 0..60 {
                olds.retain(|old| fs::remove_file(old).is_err());
                if olds.is_empty() {
                    return;
                }
                thread::sleep(Duration::from_millis(500));
            }
        };
        let _ = thread::Builder::new().spawn(wait);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Как зовутся программа и две её соседки: новая и прежняя.
    const NAMES: [&str; 3] = if cfg!(windows) {
        ["Мур Глитч.exe", "Мур Глитч.new.exe", "Мур Глитч.old.exe"]
    } else {
        ["Мур Глитч", "Мур Глитч.new", "Мур Глитч.old"]
    };

    /// Своя папка с «программой», которую обновляем.
    fn place(name: &str) -> (PathBuf, Place) {
        let folder = env::temp_dir().join(format!("mur-renew-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&folder);
        fs::create_dir_all(&folder).unwrap();
        let program = folder.join(NAMES[0]);
        fs::write(&program, "старая").unwrap();
        (folder, Place(program))
    }

    fn names(folder: &Path) -> Vec<String> {
        let files = fs::read_dir(folder).unwrap();
        let mut names: Vec<_> = files
            .map(|file| file.unwrap().file_name().into_string().unwrap())
            .collect();
        names.sort();
        names
    }

    #[test]
    fn the_new_program_takes_the_place_and_the_name_of_the_old_one() {
        let (folder, place) = place("swap");
        // Новой ещё нет: старая на месте.
        assert!(place.swap().is_err());
        assert_eq!(names(&folder), NAMES[..1]);
        place.put("новая".as_bytes()).unwrap();
        assert_eq!(fs::read_to_string(&place.0).unwrap(), "старая");
        place.swap().unwrap();
        assert_eq!(fs::read_to_string(&place.0).unwrap(), "новая");
        assert_eq!(names(&folder), [NAMES[0], NAMES[2]]);
        // И ещё раз, пока прошлая старая не убрана.
        place.put("ещё новее".as_bytes()).unwrap();
        place.swap().unwrap();
        assert_eq!(fs::read_to_string(&place.0).unwrap(), "ещё новее");
        // Не поднялась — на её месте снова прежняя.
        place.restore().unwrap();
        assert_eq!(fs::read_to_string(&place.0).unwrap(), "новая");
        assert_eq!(fs::read_to_string(place.fresh()).unwrap(), "ещё новее");
        assert_eq!(names(&folder), NAMES[..2]);
        assert!(place.restore().is_err(), "возвращать больше нечего");
        assert_eq!(fs::read_to_string(&place.0).unwrap(), "новая");
        // Новую унёс антивирус.
        place.swap().unwrap();
        fs::remove_file(&place.0).unwrap();
        place.restore().unwrap();
        assert_eq!(names(&folder), NAMES[..1]);
        assert!(place.is_writable());
        place.put("новейшая".as_bytes()).unwrap();
        place.swap().unwrap();
        place.tidy();
        for _ in 0..100 {
            if names(&folder).len() == 1 {
                break;
            }
            thread::sleep(Duration::from_millis(20));
        }
        assert_eq!(names(&folder), NAMES[..1]);
        fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn a_fresh_download_survives_the_next_launch() {
        let (folder, place) = place("tidy");
        place.put("новая".as_bytes()).unwrap();
        place.tidy();
        assert_eq!(names(&folder), NAMES[..2]);
        fs::remove_dir_all(folder).unwrap();
    }

    /// Настоящая программа, пока она запущена, уступает место новой.
    #[test]
    fn a_running_program_gives_up_its_place() {
        let (folder, _) = place("running");
        let (shell, wait): (_, &[&str]) = if cfg!(windows) {
            (env::var_os("ComSpec").unwrap(), &["/d", "/c", "set /p x="])
        } else {
            ("/bin/sh".into(), &["-c", "read x"])
        };
        let place = Place(folder.join("shell.exe"));
        fs::copy(&shell, &place.0).unwrap();
        // Ждёт строку на входе и живёт, пока вход не закроют.
        let mut program = Command::new(&place.0);
        program
            .args(wait)
            .stdin(std::process::Stdio::piped())
            .stdout(std::process::Stdio::null());
        // Соседний тест мог запускать своё как раз в миг записи. Тогда Linux ещё считает файл недописанным.
        let mut old = loop {
            match program.spawn() {
                Err(error) if error.kind() == io::ErrorKind::ExecutableFileBusy => {
                    thread::sleep(Duration::from_millis(5));
                }
                old => break old.unwrap(),
            }
        };
        assert!(
            fs::write(&place.0, "поверх").is_err(),
            "запущенную программу не переписать"
        );
        place.put(&fs::read(&shell).unwrap()).unwrap();
        place.swap().unwrap();
        assert!(old.try_wait().unwrap().is_none(), "старая ещё работает");
        // Пока она ждёт, новая сменилась ещё раз. Windows держит файл работающей программы, а Linux отдаёт сразу.
        place.put("ещё новее".as_bytes()).unwrap();
        place.swap().unwrap();
        assert_eq!(place.beside("old2").exists(), cfg!(windows));
        place.restore().unwrap();
        assert_eq!(fs::read(&place.0).unwrap(), fs::read(&shell).unwrap());
        assert_eq!(place.beside("old").exists(), cfg!(windows));
        drop(old.stdin.take());
        old.wait().unwrap();
        fs::remove_dir_all(folder).unwrap();
    }
}
