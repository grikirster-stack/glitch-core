//! Новая версия на место старой: скачать пакет, положить программу рядом и поменять их местами.
//!
//! Запущенную программу Windows не даёт ни стереть, ни переписать, а переименовать даёт. Поэтому старая становится
//! `….old.exe`, новая — на её место, и ярлык со значком ведут туда же, куда и раньше. Остатки убирает следующий запуск.
//! На Linux всё так же, только без `.exe`.
use crate::system::web;
use mur_episode::Package;
use std::{
    env, fs, io,
    path::{Path, PathBuf},
    process::Command,
    sync::mpsc::{channel, Receiver, Sender},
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

    /// Сосед программы: `mur-glitch.new.exe`, а на Linux `mur-glitch.new`.
    fn beside(&self, kind: &str) -> PathBuf {
        if cfg!(windows) {
            return self.0.with_extension(format!("{kind}.exe"));
        }
        let mut path = self.0.clone().into_os_string();
        path.push(format!(".{kind}"));
        path.into()
    }

    /// Положить новую программу рядом. Пока она не записана целиком, старую не трогаем.
    fn put(&self, program: &[u8]) -> io::Result<()> {
        let new = self.beside("new");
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
        let (new, old) = (self.beside("new"), self.beside("old"));
        // Без новой программы и начинать нечего.
        fs::metadata(&new)?;
        fs::rename(&self.0, &old)?;
        fs::rename(&new, &self.0).inspect_err(|_| {
            let _ = fs::rename(&old, &self.0);
        })
    }

    /// Открыть программу, которая теперь на этом месте, с теми же ключами. Мир, с которым открыли эту, уже принят.
    pub fn start(&self) -> io::Result<()> {
        let once = ["--version=", "--channel="];
        let keys = env::args_os().skip(1).filter(|key| {
            let key = key.to_string_lossy();
            key.starts_with("--") && !once.iter().any(|start| key.starts_with(start))
        });
        Command::new(&self.0).args(keys).spawn().map(|_| ())
    }

    /// Убрать остатки прошлого обновления. Старая программа могла ещё не закрыться — подождём её в стороне от игры.
    pub fn tidy(&self) {
        let (new, old) = (self.beside("new"), self.beside("old"));
        let age = |path: &Path| {
            let written = fs::metadata(path).and_then(|info| info.modified()).ok()?;
            SystemTime::now().duration_since(written).ok()
        };
        if age(&new).is_some_and(|age| age > FORGOTTEN) {
            let _ = fs::remove_file(new);
        }
        if !old.exists() {
            return;
        }
        let wait = move || {
            for _ in 0..60 {
                if fs::remove_file(&old).is_ok() {
                    return;
                }
                thread::sleep(Duration::from_millis(500));
            }
        };
        let _ = thread::Builder::new().spawn(wait);
    }
}

/// Что слышно о загрузке.
pub enum News {
    Arrived(usize),
    Ready(bool),
}

/// Скачать пакет, проверить его и положить программу рядом. Всё — в своём потоке, игра не ждёт.
pub fn fetch(package: Package, place: Place) -> Receiver<News> {
    let (news, wait) = channel();
    let failed = news.clone();
    let work = move || {
        let done = bring(&package, &place, &news).is_some();
        let _ = news.send(News::Ready(done));
    };
    if thread::Builder::new().spawn(work).is_err() {
        let _ = failed.send(News::Ready(false));
    }
    wait
}

fn bring(package: &Package, place: &Place, news: &Sender<News>) -> Option<()> {
    // Связь рвётся и посреди загрузки: пробуем ещё пару раз, прежде чем звать на помощь игрока.
    let program = (0..TRIES).find_map(|again| {
        thread::sleep(PAUSE * again);
        let archive = web::download(&package.url, package.size, |got| {
            let _ = news.send(News::Arrived(got));
        });
        package.open(&archive?)
    });
    place.put(&program?).ok()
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
        // Windows держит её файл, пока она не закроется, а Linux отдаёт сразу.
        let is_kept = fs::remove_file(place.beside("old")).is_err();
        assert_eq!(is_kept, cfg!(windows));
        drop(old.stdin.take());
        old.wait().unwrap();
        fs::remove_dir_all(folder).unwrap();
    }
}
