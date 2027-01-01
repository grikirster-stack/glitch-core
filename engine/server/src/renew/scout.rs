//! Поход за новой версией: спросить канал, скачать программу и дать ей сыграть на копии мира. Всё это — в своём потоке, а
//! проба — отдельным процессом: рухнет она, и мир этого не заметит.

use super::heir::name;
use crate::locks;
use mur_renew::{
    channel::{self, is_newer, Release, CHANNEL},
    web, Place,
};
use std::{
    fs::{self, File},
    io::{self, ErrorKind},
    path::{Path, PathBuf},
    process::{Child, Command, ExitStatus, Stdio},
    sync::{
        atomic::{AtomicBool, Ordering},
        mpsc::Sender,
    },
    thread::sleep,
    time::{Duration, Instant},
};

/// Какой программой подняли сервер: её же он себе и обновляет.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Shell {
    /// `mur-server`.
    Own,
    /// Самой игрой: `mur-glitch --server`.
    Game,
}

impl Shell {
    /// Чей файл берём из выпуска (`engine/release/release.py`). Пусто — для этой системы его там нет.
    pub(super) fn build(self) -> &'static str {
        let is_pc = cfg!(target_arch = "x86_64");
        let is_pi = cfg!(target_arch = "aarch64");
        match self {
            Self::Own if cfg!(windows) && is_pc => "server-windows",
            Self::Own if cfg!(target_os = "linux") && is_pc => "server-linux-x86_64",
            Self::Own if cfg!(target_os = "linux") && is_pi => "server-linux-aarch64",
            Self::Game if cfg!(windows) && is_pc => "windows",
            Self::Game if cfg!(target_os = "linux") && is_pc => "linux",
            _ => "",
        }
    }
}

/// В этой папке рядом с миром играет проба. Потом её стирают.
const STAGE: &str = ".mur-renew";
/// Столько ждём, пока новая программа поднимет копию мира, пока гость в ней погостит и пока она остановится. Вселенная на
/// маленьком компьютере поднимается не сразу.
const RAISE: Duration = Duration::from_secs(120);
const VISIT: Duration = Duration::from_secs(60);
const LEAVE: Duration = Duration::from_secs(30);
const GLANCE: Duration = Duration::from_millis(100);

/// Что известно о новой версии.
#[derive(Clone, Debug, PartialEq)]
pub enum Answer {
    /// Не вышло, и почему. Спросим ещё.
    Silent(String),
    /// Новее этой нет.
    Newest,
    /// Вышла такая версия.
    Out(String),
    /// Она лежит рядом и с копией мира справилась.
    Ready(String),
    /// С копией мира она не справилась, и почему.
    Failed(String, String),
}

/// Кто ходит за новой версией.
pub trait Envoy: Send + Sync {
    /// `brings` — принести её, а не только узнать. `bad` — эта версия уже не подошла.
    fn go(&self, brings: bool, bad: Option<&str>) -> Answer;

    /// Сервер останавливают. `true` — подождать: проба ещё играет, и бросать её нельзя.
    fn stop(&self) -> bool {
        false
    }
}

pub struct Scout {
    pub place: Place,
    pub shell: Shell,
    /// Как зовут эту версию.
    pub version: String,
    /// Свой файл канала — только у проверок.
    pub channel: Option<String>,
    pub world: PathBuf,
    /// Флаги, с которыми подняли сервер.
    pub args: Vec<String>,
    pub journal: Sender<String>,
    pub is_playing: AtomicBool,
    pub is_over: AtomicBool,
}

impl Envoy for Scout {
    fn go(&self, brings: bool, bad: Option<&str>) -> Answer {
        let file = web::get(self.channel.as_deref().unwrap_or(CHANNEL));
        let file = file.and_then(|file| channel::open(std::str::from_utf8(&file).ok()?));
        let Some(file) = file else {
            return Answer::Silent("GitHub не отвечает, спрошу позже".into());
        };
        let is_trusted = |link: &str| channel::is_trusted(link, self.channel.as_deref());
        let release = Release::read(&file, self.shell.build(), is_trusted);
        let release = release.filter(|release| {
            is_newer(&self.version, &release.version) && bad != Some(&*release.version)
        });
        let Some(Release {
            version, package, ..
        }) = release
        else {
            return Answer::Newest;
        };
        if !brings {
            return Answer::Out(version);
        }
        let Some(package) = package else {
            return Answer::Failed(version, "в выпуске нет сервера для этой системы".into());
        };
        let line = format!("вышла версия {version}, пробую её на копии мира");
        let _ = self.journal.send(line);
        if self.place.bring(&package, |_| ()).is_none() {
            return Answer::Silent(format!("версия {version} не скачалась, попробую позже"));
        }
        match self.rehearse() {
            Ok(()) => Answer::Ready(version),
            Err(why) => Answer::Failed(version, why),
        }
    }

    fn stop(&self) -> bool {
        self.is_over.store(true, Ordering::Relaxed);
        self.is_playing.load(Ordering::Relaxed)
    }
}

impl Scout {
    fn rehearse(&self) -> Result<(), String> {
        let stage = self.world.with_file_name(STAGE);
        self.is_playing.store(true, Ordering::Relaxed);
        if self.is_over.load(Ordering::Relaxed) {
            return Err("сервер останавливают".into());
        }
        // Прошлую пробу могли и оборвать.
        let _ = fs::remove_dir_all(&stage);
        let played = self.play(&stage);
        let _ = fs::remove_dir_all(&stage);
        self.is_playing.store(false, Ordering::Relaxed);
        played.map_err(|error| error.to_string())
    }

    /// Поднять новую программу на копии мира, впустить туда гостя и остановить её.
    fn play(&self, stage: &Path) -> io::Result<()> {
        fs::create_dir(stage)?;
        for file in [&self.world, &locks::path(&self.world)] {
            match fs::copy(file, stage.join(file.file_name().unwrap_or_default())) {
                Err(error) if error.kind() == ErrorKind::NotFound => (),
                copied => drop(copied?),
            }
        }
        let path = stage.join("log.txt");
        let log = File::create(&path)?;
        let said = || String::from_utf8_lossy(&fs::read(&path).unwrap_or_default()).into_owned();
        let open = |args: &[String]| {
            let mut program = Command::new(self.place.fresh());
            let program = program.args(args).stdin(Stdio::null());
            let program = program.stdout(log.try_clone()?).stderr(log.try_clone()?);
            program.spawn().map(Actor)
        };

        let mut server = open(&rehearsal(&self.args, stage))?;
        let mut port = None;
        self.wait(RAISE, || {
            port = port_of(&said());
            port.is_some() || server.left().is_some()
        });
        let Some(port) = port else {
            return Err(io::Error::other(last(&said()).to_owned()));
        };
        let mut guest = open(&[format!("--visit=127.0.0.1:{port}")])?;
        self.wait(VISIT, || guest.left().is_some());
        if !guest.left().is_some_and(|code| code.success()) {
            let why = format!("гость не вошёл. {}", last(&said()));
            return Err(io::Error::other(why));
        }
        File::create(stage.join(crate::STOP))?;
        self.wait(LEAVE, || server.left().is_some());
        let is_fine = server.left().is_some_and(|code| code.success());
        // По этим словам и набор для наших миров судит, взялась ли сборка за мир (tools/server/rust_worlds.py).
        let words = ["СЕРВЕР: продолжаю мир из ", "СЕРВЕР: мир записан, выхожу"];
        let said = said();
        if !is_fine || !words.iter().all(|words| said.contains(words)) {
            let why = format!("мир не записался. {}", last(&said));
            return Err(io::Error::other(why));
        }
        Ok(())
    }

    /// Ждать, пока не случится. Дольше `patience` не ждём, а когда сервер останавливают — вовсе.
    fn wait(&self, patience: Duration, mut is_done: impl FnMut() -> bool) {
        let began = Instant::now();
        while !is_done() && began.elapsed() < patience && !self.is_over.load(Ordering::Relaxed) {
            sleep(GLANCE);
        }
    }
}

/// Программа, которая не переживёт пробу.
struct Actor(Child);

impl Actor {
    /// С каким кодом она вышла. `None` — ещё работает.
    fn left(&mut self) -> Option<ExitStatus> {
        self.0.try_wait().ok().flatten()
    }
}

impl Drop for Actor {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

/// Флаги пробы: те же, что у сервера, но мир — копия, соседей у него нет, а заходят только с этого компьютера. Из одинаковых
/// флагов главнее последний.
fn rehearsal(args: &[String], stage: &Path) -> Vec<String> {
    const LONELY: [&str; 7] = [
        "--links",
        "--link-id",
        "--link-addr",
        "--load",
        "--new-world",
        "--version",
        "--channel",
    ];
    let own = args.iter().filter(|arg| !LONELY.contains(&name(arg)));
    let ours = [
        "--server=0",
        "--mp-bind=127.0.0.1",
        "--moderator=off",
        "--diary=off",
        "--server-stats=0",
        "--update=off",
    ];
    let folder = format!("--folder={}", stage.display());
    let ours = ours.into_iter().map(String::from).chain([folder]);
    own.cloned().chain(ours).collect()
}

/// На каком порту мир ждёт гостей: об этом сервер говорит, когда поднялся.
fn port_of(journal: &str) -> Option<u16> {
    let (_, rest) = journal.split_once("ждёт игроков на порту ")?;
    let (port, _) = rest.split_once(' ')?;
    port.parse().ok()
}

/// Последнее, что сказала программа: обычно это и есть ответ, что не так.
fn last(journal: &str) -> &str {
    let line = journal.lines().rev().find(|line| !line.trim().is_empty());
    let line = line.map(|line| line.strip_prefix("СЕРВЕР: ").unwrap_or(line));
    line.unwrap_or("программа ничего не сказала")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Flags;
    use std::net::Ipv4Addr;

    #[test]
    fn a_rehearsal_keeps_the_flags_of_the_world_but_not_its_neighbours() {
        let args = "--name=Мурград --max=12 --universe --server=24700 --links=общая --link-addr=a.b:1 --new-world \
                    --folder=миры --diary=on --load=старый.mgw --chat=phrases";
        let args: Vec<String> = args.split_whitespace().map(String::from).collect();
        let args = rehearsal(&args, Path::new("миры/проба"));
        let flags = Flags::read(args.into_iter(), Path::new("дом")).unwrap();
        assert_eq!((&*flags.title, flags.room), ("Мурград", 12));
        assert!(flags.is_universe && flags.chat == mur_glitch_core::chat::Mode::Phrases);
        assert_eq!((flags.port, flags.bind), (0, Ipv4Addr::LOCALHOST));
        assert_eq!(flags.folder, Path::new("миры/проба"));
        assert!(flags.links.is_none() && flags.link_hosts.is_empty());
        assert!(!flags.is_new && flags.load.is_none());
        assert!(!flags.diary && !flags.renews && flags.report == 0);
    }

    #[test]
    fn the_journal_of_a_rehearsal_names_its_port_or_the_trouble() {
        let journal =
            "СЕРВЕР: мир — x\nСЕРВЕР: «Дом на порту 5 » ждёт игроков на порту 50123 (мест 8)\n";
        assert_eq!(port_of(journal), Some(50_123));
        // Строка ещё пишется.
        assert_eq!(port_of("СЕРВЕР: «Дом» ждёт игроков на порту 501"), None);
        let journal = "СЕРВЕР: новый мир\nСЕРВЕР: не поднялся. Файл повреждён\n\n";
        assert_eq!(last(journal), "не поднялся. Файл повреждён");
        assert!(last("").contains("ничего"));
    }
}
