//! Мир за открытой дверью: его держит сервер, которого подняла сама игра (docs/home-server.md), и друзья заходят туда, даже когда
//! игра закрыта.
//!
//! Файл мира ждёт на своём месте, а сервер играет с копией в папке `hearth` рядом. Есть папка с запиской, чей это мир, — дверь
//! открыта. Закроют её — копия вернётся на место файла.
use super::{history, is_own, unix, MapFile};
use mur_glitch_core::{
    chat::Mode,
    godot::{ConfigFile, Variant},
    world::save,
};
use std::{
    fs::{self, File, TryLockError},
    io,
    path::{Path, PathBuf},
    time::{Duration, UNIX_EPOCH},
};

const FOLDER: &str = "hearth";
/// Мир уже вернулся, а папка ещё полежит: вдруг вернулось не всё.
const COLD: &str = "hearth.old";
const NOTE: &str = "hearth.cfg";
/// Что говорит сервер: взрослый прочтёт, почему дверь не открылась.
const JOURNAL: &str = "journal.txt";
/// Пока сервер работает, этот файл в его папке под замком, а свежий файл остановки просит его уйти (engine/server/src/vault.rs).
const LOCK: &str = ".mur-server.lock";
const STOP: &str = "server_stop";
/// Дверь закрыли, пока игры не было: значком у часов. Мир вернётся, когда её откроют.
pub const CLOSED: &str = "closed";
/// С какого часа мир стоял без гостей: так сервер помечает свой файл.
pub(super) const SLEPT: &str = "server_slept_at";

/// Открытая дверь.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Hearth {
    folder: PathBuf,
    /// Файл этого мира в игре: на его место мир и вернётся.
    pub world: PathBuf,
    /// Как мир зовут в «Играть вместе».
    pub title: String,
    /// Открывается ли она сама, когда включают компьютер.
    pub is_at_boot: bool,
}

impl Hearth {
    /// Дверь, которую открыли раньше. `None` — закрыта.
    pub fn find(own: &Path) -> Option<Self> {
        let folder = own.join(FOLDER);
        let note = ConfigFile::parse(&fs::read(folder.join(NOTE)).ok()?).ok()?;
        let line = |key| note.get(FOLDER, key).and_then(Variant::as_str);
        // Записку могли и поправить: файл только из папки миров.
        let name = Path::new(line("world")?).file_name()?;
        let world = own.join(name);
        let is_at_boot = note.get(FOLDER, "boot") == Some(&Variant::Bool(true));
        (is_own(&world) && world.is_file()).then(|| Self {
            folder,
            world,
            title: line("title").unwrap_or_default().into(),
            is_at_boot,
        })
    }

    /// Открыть дверь в этот мир: сервер возьмёт его, когда поднимется.
    pub fn light(own: &Path, world: &Path, title: &str) -> io::Result<Self> {
        let folder = own.join(FOLDER);
        put_aside(own)?;
        fs::create_dir_all(&folder)?;
        let hearth = Self {
            folder,
            world: world.into(),
            title: title.into(),
            is_at_boot: false,
        };
        hearth.keep()?;
        Self::find(own).ok_or_else(|| io::Error::other("записка не читается"))
    }

    /// Записать, чей это мир и как открывается дверь.
    fn keep(&self) -> io::Result<()> {
        let name = self.world.file_name().unwrap_or_default();
        let name = Variant::String(name.to_string_lossy().into_owned());
        let mut note = ConfigFile::default();
        note.set(FOLDER, "world", name);
        note.set(FOLDER, "title", Variant::String(self.title.clone()));
        note.set(FOLDER, "boot", self.is_at_boot.into());
        fs::write(self.folder.join(NOTE), note.text())
    }

    /// Открывать ли её вместе с компьютером.
    pub fn set_at_boot(&mut self, on: bool) -> io::Result<()> {
        self.is_at_boot = on;
        self.keep().inspect_err(|_| self.is_at_boot = !on)
    }

    /// С какими флагами поднять сервер.
    pub fn flags(&self, port: u16, chat: Mode) -> Vec<String> {
        let chat = match chat {
            Mode::Text => "text",
            Mode::Phrases => "phrases",
            Mode::Off => "off",
        };
        vec![
            format!("--server={port}"),
            format!("--name={}", self.title),
            format!("--folder={}", self.folder.display()),
            format!("--load={}", self.world.display()),
            format!("--chat={chat}"),
            // Разговоры и дела котиков дома никто не записывает: дневник, если он нужен, взрослый включит в игре.
            "--moderator=off".into(),
            "--diary=off".into(),
        ]
    }

    pub fn journal(&self) -> PathBuf {
        self.folder.join(JOURNAL)
    }

    /// Работает ли сервер. Спрашивать, пока он поднимается, нельзя: замок в этот миг нужен ему самому.
    pub fn is_lit(&self) -> bool {
        let path = self.folder.join(LOCK);
        let lock = File::options().read(true).write(true).open(path);
        lock.is_ok_and(|lock| matches!(lock.try_lock(), Err(TryLockError::WouldBlock)))
    }

    /// Попросить сервер записать мир и уйти. Пустой файл поверх пустого свежим бы не стал.
    pub fn stop(&self) -> io::Result<()> {
        fs::write(self.folder.join(STOP), super::unix_now().to_string())
    }

    /// Закрыли ли дверь без игры. Сервер при этом мог ещё и не уйти.
    pub fn is_closed(&self) -> bool {
        self.folder.join(CLOSED).exists()
    }

    /// Сервер снова поднимают: о том, что дверь закрывали, забыли.
    pub fn reopen(&self) {
        let _ = fs::remove_file(self.folder.join(CLOSED));
    }

    /// Мир, каким его записал сервер. `None` — он ещё не поднимался.
    pub fn kept(&self) -> Option<PathBuf> {
        let files = fs::read_dir(&self.folder).ok()?;
        let mut files = files.filter_map(|file| Some(file.ok()?.path()));
        files.find(|path| is_own(path) && path.is_file())
    }

    /// Сервер ушёл: мир возвращается в игру. `Err` — дверь осталась открытой, и ничего не пропало.
    pub fn put_out(self, own: &Path) -> io::Result<()> {
        if let Some(kept) = self.kept() {
            let mut save = save::decode(&fs::read(&kept)?).map_err(|_| broken())?;
            let slept = save.data.take(SLEPT).as_int();
            save.data.set_or_drop(SLEPT, None::<i64>);
            // Прежний файл остаётся среди копий этого мира.
            let old = MapFile::new(&self.world, fs::read(&self.world)?);
            let known = save::decode(old.bytes()).map_err(|_| broken())?;
            let known = known.summary();
            let _ = history::entry(own, &self.world, known.day, old.bytes());
            // В «Играть вместе» он назывался, как понятнее друзьям, а здесь — снова как раньше.
            save.data.set("title", &*known.title);
            let bytes = save::encode(&save.data);
            let update = old.update(own, &self.world)?.ok_or_else(broken)?;
            update.replace(bytes)?;
            // Сколько мир простоял без гостей, посчитает «Пока тебя не было».
            let written = unix(fs::metadata(&kept)?.modified()?);
            let since = slept.filter(|at| (1..written).contains(at));
            let since = Duration::from_secs(since.unwrap_or(written).max(0) as u64);
            let world = File::options().write(true).open(&self.world)?;
            world.set_modified(UNIX_EPOCH + since)?;
        }
        put_aside(own)
    }
}

fn broken() -> io::Error {
    io::Error::other("мир не читается")
}

/// Папка сервера больше не нужна. Прошлую такую же стираем.
fn put_aside(own: &Path) -> io::Result<()> {
    let (folder, cold) = (own.join(FOLDER), own.join(COLD));
    if !folder.exists() {
        return Ok(());
    }
    if cold.exists() {
        fs::remove_dir_all(&cold)?;
    }
    fs::rename(folder, cold)
}

#[cfg(all(test, any(windows, target_os = "linux")))]
mod tests {
    use super::*;
    use mur_glitch_core::terrain::Biome;
    use mur_glitch_core::world::{GameWorld, Player};
    use mur_server::{Flags, Vault};

    const PLAYER: Player = Player {
        hotbar: 10,
        skills: mur_glitch_core::skills::Skills(0),
        auto_step: false,
    };

    /// Пустая папка миров с одним миром: `day` — какой в нём день.
    fn home(name: &str, day: i64) -> (PathBuf, PathBuf) {
        let own = std::env::temp_dir().join(format!("mur-hearth-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&own);
        fs::create_dir_all(&own).unwrap();
        let world = own.join("meadow_7.mgw");
        fs::write(&world, file(day, None)).unwrap();
        (own, world)
    }

    fn file(day: i64, slept: Option<i64>) -> Vec<u8> {
        let mut world = GameWorld::new(7, Biome::Meadow, PLAYER);
        world.clock.day = day;
        // Имя миру даёт и сервер.
        world.title = slept.map_or("", |_| "Дом").into();
        let mut tree = world.save();
        tree.set_or_drop(SLEPT, slept);
        save::encode(&tree)
    }

    /// Имена файлов у игры и у сервера одни, хотя написаны порознь: на телефоне сервера нет.
    #[test]
    fn the_server_and_the_game_speak_of_the_same_files() {
        assert_eq!(
            (LOCK, STOP, SLEPT),
            (mur_server::LOCK, mur_server::STOP, mur_server::SLEPT)
        );
        let (own, world) = home("names", 3);
        let hearth = Hearth::light(&own, &world, "Дом у озера").unwrap();
        let flags = hearth.flags(24_642, Mode::Phrases).into_iter();
        let flags = Flags::read(flags, Path::new("нигде")).unwrap();
        assert_eq!((&*flags.title, flags.port), ("Дом у озера", 24_642));
        assert_eq!((&flags.folder, &flags.load), (&hearth.folder, &Some(world)));
        assert!(flags.is_universe && flags.renews && !flags.is_new && !flags.diary);
        assert_eq!(flags.chat, Mode::Phrases);
        // Замок сервера виден, пока он работает, а мир — с первой записи.
        assert!(!hearth.is_lit() && hearth.kept().is_none());
        let vault = Vault::new(&flags.folder, &flags.title).unwrap();
        assert!(hearth.is_lit());
        fs::write(vault.path(), "мир").unwrap();
        assert_eq!(hearth.kept().as_deref(), Some(vault.path()));
        drop(vault);
        assert!(!hearth.is_lit());
        fs::remove_dir_all(own).unwrap();
    }

    /// Файл с сервера принесли руками: пометка о том, с какого часа он спал, на следующем сервере прожила бы лишнее.
    #[test]
    fn a_file_brought_from_a_server_forgets_when_it_slept() {
        let (own, _) = home("received", 3);
        let came = file(4, Some(1_700_000_000));
        let path = super::super::receive(&own, &came, "Дом.mgw", PLAYER).unwrap();
        let save = save::decode(&fs::read(path).unwrap()).unwrap();
        assert_eq!((save.summary().day, save.data.get(SLEPT)), (4, None));
        fs::remove_dir_all(own).unwrap();
    }

    /// Мир возвращается на место прежнего файла, а тот остаётся среди копий. Часы, пока в мире никого не было, посчитает игра.
    #[test]
    fn the_world_comes_back_in_the_place_of_the_old_file() {
        let (own, world) = home("back", 3);
        let old = fs::read(&world).unwrap();
        let hearth = Hearth::light(&own, &world, "Дом").unwrap();
        assert_eq!(Hearth::find(&own), Some(hearth.clone()));
        let kept = hearth.folder.join("Дом.mgw");
        fs::write(&kept, file(9, Some(1_700_000_000))).unwrap();
        hearth.put_out(&own).unwrap();
        assert_eq!(Hearth::find(&own), None);
        let back = fs::read(&world).unwrap();
        let back = save::decode(&back).unwrap();
        assert_eq!((back.summary().day, &*back.summary().title), (9, ""));
        assert!(
            back.data.get(SLEPT).is_none(),
            "второй сервер счёл бы его своим"
        );
        assert_eq!(super::super::written(&world), 1_700_000_000);
        assert_eq!(history::count(&world), 1);
        let copy = own.join("history/meadow_7.mgw/e3.mgw");
        assert!(fs::read(copy).unwrap() == old);
        assert!(own.join(COLD).join("Дом.mgw").exists());
        // Не поднялся — возвращать нечего, и мир остаётся каким был.
        let hearth = Hearth::light(&own, &world, "Дом").unwrap();
        hearth.put_out(&own).unwrap();
        assert_eq!(
            save::decode(&fs::read(&world).unwrap())
                .unwrap()
                .summary()
                .day,
            9
        );
        // А испорченный файл на его место не встанет, и дверь останется открытой.
        let hearth = Hearth::light(&own, &world, "Дом").unwrap();
        fs::write(hearth.folder.join("Дом.mgw"), "MGRW?").unwrap();
        assert!(hearth.put_out(&own).is_err() && Hearth::find(&own).is_some());
        fs::remove_dir_all(own).unwrap();
    }
}
