//! «Дверь друзьям» по-настоящему: игра поднимает сервер этой же программой и входит к себе. Её закрывают, а к котику в мир приходит
//! друг. Потом дверь закрывают — и мир снова в игре, со всем, что в нём нажили.
#![cfg(any(windows, target_os = "linux"))]

use mur_episode::{Action, App};
use mur_server::trial;
use std::{
    fs::{self, File},
    net::UdpSocket,
    path::{Path, PathBuf},
    process::{Child, Command, Stdio},
    thread::sleep,
    time::{Duration, Instant},
};

const RELEASE: &[u8] = include_bytes!("../../../tools/fixtures/saves/v0.93.4.sav");
/// Середины кнопок главного меню: «Продолжить» и «Выбрать мир».
const RESUME: (i32, i32) = (372, 300);
const WORLDS: (i32, i32) = (568, 300);
/// На занятой машине сборки сервер просыпается не сразу.
const PATIENCE: Duration = Duration::from_secs(120);

/// Игра и то, что для неё делает система.
struct Home {
    folder: PathBuf,
    port: u16,
    app: App,
    /// Серверы, которых она поднимала. Работает только последний.
    servers: Vec<Child>,
}

impl Drop for Home {
    fn drop(&mut self) {
        for server in &mut self.servers {
            let _ = server.kill();
            let _ = server.wait();
        }
        let _ = fs::remove_dir_all(&self.folder);
    }
}

fn game(folder: &Path, port: u16) -> App {
    App::game(folder).unwrap().with_server(port).at_menu()
}

impl Home {
    fn new() -> Self {
        let folder = std::env::temp_dir().join(format!("mur-open-door-{}", std::process::id()));
        let _ = fs::remove_dir_all(&folder);
        fs::create_dir_all(folder.join("worlds")).unwrap();
        // Правила игры по сети уже прочитаны.
        fs::write(
            folder.join("worlds/settings.cfg"),
            "[net]\n\nrules_seen=true\n",
        )
        .unwrap();
        let free = UdpSocket::bind("127.0.0.1:0").unwrap();
        let port = free.local_addr().unwrap().port();
        Self {
            app: game(&folder, port),
            folder,
            port,
            servers: Vec::new(),
        }
    }

    /// Игру закрыли и открыли снова.
    fn again(&mut self) {
        assert!(self.app.close_requested().unwrap());
        self.app = game(&self.folder, self.port);
    }

    /// Жить, пока не случится. Сервер, о котором просит игра, поднимаем, как поднял бы его настольный клиент.
    fn live(&mut self, what: &str, is_done: impl Fn(&Self) -> bool) {
        let began = Instant::now();
        while !is_done(self) {
            let journal = fs::read_to_string(self.folder.join("worlds/hearth/journal.txt"));
            assert!(
                began.elapsed() < PATIENCE,
                "{what}: {}\n{}",
                self.app.summary(),
                journal.unwrap_or_default()
            );
            if let Some(raise) = self.app.asks_server() {
                let journal = File::create(&raise.journal).unwrap();
                let mut server = Command::new(env!("CARGO_BIN_EXE_mur-episode"));
                server.args(&raise.flags).arg("--mp-bind=127.0.0.1");
                server.stdin(Stdio::null()).stderr(Stdio::null());
                self.servers.push(server.stdout(journal).spawn().unwrap());
                self.app.server_raised(true);
            }
            self.app.advance(16);
            sleep(Duration::from_millis(8));
        }
    }

    fn wait(&mut self, seconds: u64) {
        let began = Instant::now();
        let time = Duration::from_secs(seconds);
        self.live("ждём", |_| began.elapsed() > time);
    }

    fn press(&mut self, action: Action) {
        self.app.key(action, true);
        self.app.key(action, false);
    }

    fn click(&mut self, (x, y): (i32, i32)) {
        self.app.pointer(0, x, y, true);
        self.app.pointer(0, x, y, false);
    }

    fn is_playing(&self) -> bool {
        self.app.summary().starts_with("world=")
    }

    /// Число из сводки: `x`, `bag`.
    fn read(&self, name: &str) -> i32 {
        let summary = self.app.summary();
        let mut words = summary.split(' ');
        let word = words.find_map(|word| word.strip_prefix(name)?.strip_prefix('='));
        word.unwrap_or_else(|| panic!("{name}: {summary}"))
            .parse()
            .unwrap()
    }

    fn has_door(&self) -> bool {
        self.folder.join("worlds/hearth").exists()
    }
}

#[test]
fn friends_come_in_while_the_game_is_closed_and_the_world_returns() {
    let mut home = Home::new();
    home.app.receive(RELEASE, "Дом.sav");
    assert!(
        home.app.summary().starts_with("own=0 "),
        "{}",
        home.app.summary()
    );
    // «Файл мира» → «Дверь друзьям» → «Открыть дверь».
    home.press(Action::Rocket);
    home.press(Action::Right);
    home.press(Action::Enter);
    home.live("дверь открылась", Home::is_playing);
    assert!(home.app.has_friends() && home.has_door());
    assert_eq!(home.servers.len(), 1);
    let bag = home.read("bag");
    assert!(bag > 0, "рюкзак при нём");

    // Прочёл, что мир переехал, отошёл и закрыл игру, а мир остался.
    home.wait(1);
    home.press(Action::Close);
    let camp = home.read("x");
    home.app.key(Action::Right, true);
    home.wait(2);
    home.app.key(Action::Right, false);
    home.wait(1);
    let place = home.read("x");
    assert_ne!(place, camp);
    home.again();
    trial::visit(&format!("127.0.0.1:{}", home.port)).expect("друга пустили");

    // «Продолжить» ведёт в тот же мир, и поднимать его заново незачем.
    home.click(RESUME);
    home.live("вернулся", Home::is_playing);
    assert!(home.app.has_friends());
    assert_eq!(home.servers.len(), 1);
    assert!((home.read("x") - place).abs() <= 32, "ждал там, где вышел");
    home.again();

    // Компьютер выключали: сервер ушёл, а «Продолжить» его будит.
    let stop = home.folder.join("worlds/hearth/server_stop");
    fs::write(&stop, "раз").unwrap();
    assert!(home.servers[0].wait().unwrap().success());
    home.click(RESUME);
    home.live("проснулся", Home::is_playing);
    assert_eq!(home.servers.len(), 2);
    assert_eq!(home.read("bag"), bag);
    home.again();

    // «Вместе с компьютером»: включили его, а друга пускают раньше, чем кто-нибудь открыл игру.
    home.click(WORLDS);
    home.press(Action::Rocket);
    home.press(Action::Journal);
    assert_eq!(home.app.asks_at_boot(), Some(true));
    home.again();
    // Пустой файл поверх пустого свежим не стал бы, и сервер его бы не заметил.
    fs::write(&stop, "два").unwrap();
    assert!(home.servers[1].wait().unwrap().success());
    home.app = App::game(&home.folder).unwrap().with_server(home.port);
    home.app.wake();
    home.live("дверь открылась сама", |home| {
        home.servers.len() == 3
    });
    trial::visit(&format!("127.0.0.1:{}", home.port)).expect("друга пустили и без хозяина");

    // «Выбрать мир» → «Дверь открыта» → «Закрыть дверь».
    home.app = game(&home.folder, home.port);
    home.click(WORLDS);
    home.press(Action::Rocket);
    home.press(Action::Take);
    home.live("дверь закрылась", |home| !home.has_door());
    assert_eq!(home.app.asks_at_boot(), Some(false));
    assert!(home.servers[2].wait().unwrap().success());
    home.press(Action::Enter);
    assert!(home.is_playing() && !home.app.has_friends());
    assert!((home.read("x") - place).abs() <= 32, "и здесь он там же");
    assert_eq!(home.read("bag"), bag);
    home.again();

    // Открыли снова, а закрыли значком у часов, когда игры уже не было.
    home.click(WORLDS);
    home.press(Action::Rocket);
    home.press(Action::Right);
    home.press(Action::Enter);
    home.live("открылась снова", Home::is_playing);
    assert_eq!((home.read("bag"), home.servers.len()), (bag, 4));
    assert!(home.app.close_requested().unwrap());
    let hearth = home.folder.join("worlds/hearth");
    fs::write(hearth.join(mur_episode::CLOSED), "").unwrap();
    fs::write(hearth.join("server_stop"), "").unwrap();
    assert!(home.servers[3].wait().unwrap().success());
    assert!(home.has_door());
    home.app = game(&home.folder, home.port);
    assert!(!home.has_door());
    home.click(RESUME);
    assert!(home.is_playing() && !home.app.has_friends());
    assert_eq!(home.read("bag"), bag);
}
