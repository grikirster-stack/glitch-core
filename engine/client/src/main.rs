#![cfg_attr(windows, windows_subsystem = "windows")]

use mur_episode::{Action, App, Device, Screen};
use mur_glitch_core::keymap::SHIFT;
use std::{
    io,
    process::ExitCode,
    time::{Duration, Instant},
};

#[cfg(any(windows, target_os = "linux"))]
mod desktop;
#[cfg(target_os = "linux")]
mod linux;
#[cfg(windows)]
mod windows;

#[cfg(target_os = "linux")]
use linux as system;
#[cfg(windows)]
use windows as system;

/// Размер кадра, который ответила игра.
type Size = (usize, usize);

// Один и тот же прямоугольник для вывода кадра и перевода клика в координаты мира.
struct View {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    frame: (i32, i32),
}

impl View {
    /// Кадр посередине окна. Поля по краям остаются, только если окно уж очень вытянуто.
    fn fit(w: i32, h: i32, frame: Size) -> Self {
        let frame = (frame.0 as i32, frame.1 as i32);
        // Точек по ширине столько же, сколько по высоте, с точностью до округления кадра.
        let part =
            |side: i32, by: i32, of: i32| (i64::from(side) * i64::from(by) / i64::from(of)) as i32;
        let near = |fit: i32, all: i32| if all - fit < 4 { all } else { fit };
        let fw = near(w.min(part(h, frame.0, frame.1)), w);
        let fh = near(h.min(part(w, frame.1, frame.0)), h);
        Self {
            x: (w - fw) / 2,
            y: (h - fh) / 2,
            w: fw,
            h: fh,
            frame,
        }
    }

    fn point(&self, x: i32, y: i32) -> Option<(i32, i32)> {
        let (x, y) = (x - self.x, y - self.y);
        if x < 0 || y < 0 || x >= self.w || y >= self.h {
            return None;
        }
        Some((x * self.frame.0 / self.w, y * self.frame.1 / self.h))
    }
}

struct Client {
    app: App,
    last: Option<Instant>,
    /// На месте этой программы уже новая.
    #[cfg(any(windows, target_os = "linux"))]
    renewed: bool,
}

impl Client {
    fn new(app: App) -> Self {
        Self {
            app,
            last: None,
            #[cfg(any(windows, target_os = "linux"))]
            renewed: false,
        }
    }

    fn key(&mut self, vk: u8, shift: bool, down: bool) {
        // Экран «Клавиши» ждёт саму клавишу, а не её дело.
        if down && self.app.take_key(vk) {
            return;
        }
        if vk == 0x78 {
            self.app.reload_key(down);
            return;
        }
        if vk == 0x74 {
            // F5
            if down {
                self.app.quick_save();
            }
            return;
        }
        if vk == SHIFT {
            self.app.key(Action::Shift, down);
        }
        if vk == 0x11 {
            self.app.key(Action::Control, down);
        }
        // Редактор читает WASD и стрелки напрямую, даже если котик ходит другими клавишами.
        if self.app.editor_key(vk, down) {
            return;
        }
        let Some(usual) = self.app.logical(vk) else {
            return;
        };
        // Коды 0x25–0x28 — стрелки, 0x10 — Shift, 0x09 — Tab, 0x1B — Esc.
        let action = match usual {
            b'0'..=b'9' => {
                if down {
                    // Десятая ячейка — на нуле, как в игре.
                    self.app.select(usize::from(usual + 9 - b'0') % 10);
                }
                return;
            }
            b'A' | 0x25 => Action::Left,
            b'D' | 0x27 => Action::Right,
            b'W' | 0x26 => Action::Up,
            0x28 => Action::Down,
            SHIFT => Action::Sprint,
            b'\r' => Action::Enter,
            b' ' => Action::Jump,
            b'E' => Action::Use,
            b'T' if self.app.has_friends() => Action::Chat,
            b'T' => Action::WorkshopClock,
            b'C' => Action::Editor,
            b'X' => Action::Take,
            b'I' | b'\t' => Action::Bag,
            b'J' => Action::Journal,
            b'N' => Action::Schemes,
            b'K' => Action::Skills,
            b'P' => Action::Gift,
            0x1b => Action::Close,
            b'Q' => Action::Place,
            b'F' => Action::Rocket,
            b'G' => Action::RollCall,
            b'S' => Action::Save,
            b'M' => Action::Atlas,
            b'O' => Action::File,
            // «+» и «−», в основном ряду и на цифровом блоке.
            0xbb | 0x6b => Action::ZoomIn,
            0xbd | 0x6d => Action::ZoomOut,
            b'R' if !shift && down && self.app.answer_key() => return,
            b'R' if shift || !down => Action::Reset,
            _ => return,
        };
        self.app.key(action, down);
    }

    fn tick(&mut self, now: Instant) {
        if let Some(last) = &mut self.last {
            // Оставляем дробную часть миллисекунды до следующего кадра.
            let ms = now.saturating_duration_since(*last).as_millis() as u64;
            *last += Duration::from_millis(ms);
            self.app.advance(ms.min(u32::MAX as u64) as u32);
        }
    }

    fn pause(&mut self) -> io::Result<()> {
        self.last = None;
        self.app.pause()
    }
}

// Этот путь никогда не открывает слот игрока, даже если его сохранение повреждено.
fn smoke() -> io::Result<()> {
    let dir = std::env::temp_dir().join(format!("mur-episode-smoke-{}", std::process::id()));
    std::fs::create_dir(&dir)?;
    let result = (|| {
        let app = App::open(&dir)?;
        let start = Instant::now();
        let mut client = Client::new(app);
        client.last = Some(start);
        let (start_x, start_y) = (client.app.world().x, client.app.world().y);
        // Сначала проверяем клавиши на заслонке перед героем.
        client.key(b'E', false, true);
        client.key(b'E', false, false);
        if client.app.world().blocks != 1 {
            return Err(io::Error::other("Клавиша E не открыла шлюз"));
        }
        client.key(b'Q', false, true);
        client.key(b'Q', false, false);
        if client.app.world().blocks != 0 {
            return Err(io::Error::other("Клавиша Q не закрыла шлюз"));
        }
        client.key(b'D', false, true);
        client.key(b' ', false, true);
        client.tick(start + Duration::from_millis(100));
        client.key(b' ', false, false);
        client.key(b'D', false, false);
        // Клик по той же клетке (11, 11) в окне повыше обычного.
        let size = client.app.fit(Screen {
            size: (1280, 800),
            ..Screen::default()
        });
        let (x, y) = View::fit(1280, 800, size).point(460, 500).unwrap();
        client.app.pointer(0, x, y, true);
        client.tick(start + Duration::from_millis(200));
        client.app.pointer(0, x, y, false);
        let mut pixels = vec![0; size.0 * size.1];
        client.app.render(&mut pixels);
        let world = client.app.world();
        if world.x <= start_x || world.y >= start_y || world.blocks != 1 {
            return Err(io::Error::other("Не сработали движение, прыжок или клик"));
        }
        if pixels.iter().all(|p| *p == pixels[0]) {
            return Err(io::Error::other("Пустой кадр"));
        }
        let before = client.app.summary();
        for key in *b"MDQ" {
            client.key(key, false, true);
            client.key(key, false, false);
        }
        client.app.render(&mut pixels);
        if client.app.summary() != "seed=4242 biome=1" {
            return Err(io::Error::other("Не удалось сменить биом или сид"));
        }
        // Из атласа в мир этого края: сдвигаем камеру, льём воду и возвращаемся.
        client.key(b'\r', false, true);
        client.key(b'\r', false, false);
        client.app.render(&mut pixels);
        let (arrived, frame) = (client.app.summary(), pixels.clone());
        client.key(0x26, false, true);
        client.tick(start + Duration::from_millis(400));
        client.key(0x26, false, false);
        client.key(b'Q', false, true);
        client.key(b'Q', false, false);
        client.app.pointer(0, 320, 100, true);
        client.app.pointer(0, 320, 100, false);
        client.app.render(&mut pixels);
        if !arrived.starts_with("world=4242 biome=1 ")
            || client.app.summary() == arrived
            || pixels == frame
        {
            return Err(io::Error::other("Мир не открылся или не отвечает"));
        }
        client.key(b'M', false, true);
        client.key(b'M', false, false);
        let back = client.app.summary();
        if back != "seed=4242 biome=1" {
            let words = format!("Из мира нет возврата к карте: {back}");
            return Err(io::Error::other(words));
        }
        client.key(b'M', false, true);
        client.key(b'M', false, false);
        if client.app.summary() != before {
            return Err(io::Error::other("Атлас изменил состояние игры"));
        }
        client.pause()?;
        let paused = client.app.summary();
        client.tick(start + Duration::from_secs(30));
        if client.app.summary() != paused || App::open(&dir)?.summary() != paused {
            return Err(io::Error::other(
                "Состояние изменилось на паузе или при загрузке",
            ));
        }
        // На Linux экрана может и не быть: на сервере проверяем остальное и говорим об этом.
        let has_screen =
            cfg!(windows) || cfg!(target_os = "linux") && std::env::var_os("DISPLAY").is_some();
        #[cfg(any(windows, target_os = "linux"))]
        if has_screen {
            system::window(&mut client, true, None)?;
            let saved = client.app.summary();
            if saved == paused || App::open(&dir)?.summary() != saved {
                return Err(io::Error::other("Ошибка шага или записи при закрытии окна"));
            }
        }
        let gap = if has_screen {
            ""
        } else {
            ", но без окна"
        };
        println!("smoke OK{gap}: {}", client.app.summary());
        Ok(())
    })();
    let cleanup = std::fs::remove_dir_all(dir);
    result.and(cleanup)
}

/// Слово после флага: `--lang=en`. Последнее побеждает.
fn text_flag(arguments: &mut Vec<std::ffi::OsString>, prefix: &str) -> Option<String> {
    let mut result = None;
    arguments.retain(|argument| {
        let Some(value) = argument.to_str().and_then(|s| s.strip_prefix(prefix)) else {
            return true;
        };
        if !value.is_empty() {
            result = Some(value.to_owned());
        }
        false
    });
    result
}

/// Неверный флаг игнорируем, последнее верное число побеждает.
#[cfg(any(windows, target_os = "linux", test))]
fn number_flag(arguments: &mut Vec<std::ffi::OsString>, prefix: &str) -> Option<i32> {
    let mut result = None;
    arguments.retain(|argument| {
        let Some(value) = argument.to_str().and_then(|s| s.strip_prefix(prefix)) else {
            return true;
        };
        if let Ok(n) = value.parse::<i64>() {
            result = Some(n.clamp(i32::MIN.into(), i32::MAX.into()) as i32);
        }
        false
    });
    result
}

/// Мир собирают глубоко вложенные вызовы, а у программы в Windows стопки всего мегабайт. Поэтому игра идёт в своём потоке,
/// где её вдоволь. Окну всё равно, какой поток его открыл, лишь бы он один им и занимался.
fn main() -> io::Result<ExitCode> {
    const STACK: usize = 16 << 20;
    // Мир может жить и без окна игры: `mur-glitch --server` держит его для друзей.
    #[cfg(any(windows, target_os = "linux"))]
    if let Some(flags) = desktop::door::flags(std::env::args_os().skip(1)) {
        return Ok(desktop::door::stand(flags));
    }
    let game = std::thread::Builder::new().name("game".into());
    let played = match game.stack_size(STACK).spawn(play) {
        Ok(game) => game
            .join()
            .unwrap_or_else(|error| std::panic::resume_unwind(error)),
        Err(_) => play(),
    };
    played.map(|()| ExitCode::SUCCESS)
}

fn play() -> io::Result<()> {
    let mut arguments: Vec<_> = std::env::args_os().skip(1).collect();
    // Язык на один запуск, как `--lang=en` у версии на Godot: для проверок и скриншотов.
    if let Some(code) = text_flag(&mut arguments, "--lang=") {
        mur_episode::set_launch_language(&code);
    }
    // Назваться старой версией: `--version=0.1.0` сразу покажет кнопку «Обновить».
    if let Some(version) = text_flag(&mut arguments, "--version=") {
        mur_episode::set_launch_version(&version);
    }
    // Свой файл канала — только у сборки без номера: игру из выпуска ключом к чужому не отправить.
    if let Some(address) = text_flag(&mut arguments, "--channel=") {
        if env!("MUR_RELEASE").is_empty() {
            mur_episode::set_launch_channel(&address);
        }
    }
    #[cfg(any(windows, target_os = "linux"))]
    if let Some(code) = system::system_language() {
        mur_episode::set_system_language(&code);
    }
    let mut flag = |name: &str| {
        let count = arguments.len();
        arguments.retain(|argument| argument != name);
        arguments.len() < count
    };
    if flag("--smoke") {
        return smoke();
    }
    // Так игру будит система, если дверь друзьям открывается вместе с компьютером.
    #[cfg(any(windows, target_os = "linux"))]
    if flag("--door") {
        return desktop::door::wake();
    }
    // Пульт телефона на компьютере: вместо пальца — мышь.
    let device = if flag("--touch") {
        Device::Touch
    } else {
        Device::Keys
    };
    #[cfg(any(windows, target_os = "linux"))]
    {
        let less_glitch = flag("--less-glitch");
        let limit = number_flag(&mut arguments, "--rentals=");
        let minutes = number_flag(&mut arguments, "--rent-time=");
        let file = arguments.into_iter().next().map(Into::into);
        system::run(file, device, limit, minutes, less_glitch).inspect_err(system::show_error)
    }
    #[cfg(not(any(windows, target_os = "linux")))]
    {
        let _ = device;
        eprintln!("Окно у игры есть в Windows и на Linux. Проверка без окна доступна с --smoke.");
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rental_flags_leave_the_world_path_alone() {
        let mut args = vec![
            "--rentals=2".into(),
            "снег.mgw".into(),
            "--rent-time=abc".into(),
            "--rentals=0".into(),
            "--rentals=".into(),
        ];
        assert_eq!(number_flag(&mut args, "--rentals="), Some(0));
        assert_eq!(number_flag(&mut args, "--rent-time="), None);
        assert_eq!(args, ["снег.mgw"]);
    }

    #[test]
    fn clicks_skip_bars_and_preserve_edges() {
        let wide = View::fit(1000, 360, (640, 360));
        assert_eq!(wide.point(179, 0), None);
        assert_eq!(wide.point(180, 0), Some((0, 0)));
        assert_eq!(wide.point(819, 359), Some((639, 359)));
        assert_eq!(wide.point(820, 359), None);
        let tall = View::fit(1280, 800, (640, 360));
        assert_eq!(tall.point(0, 39), None);
        assert_eq!(tall.point(1279, 759), Some((639, 359)));
        assert_eq!(tall.point(0, 760), None);
        assert_eq!(View::fit(0, 0, (640, 360)).point(0, 0), None);
        // Кадр под окно занимает его целиком, хотя его стороны и округлились.
        let full = View::fit(1366, 705, (698, 360));
        assert_eq!((full.x, full.y, full.w, full.h), (0, 0, 1366, 705));
        assert_eq!(full.point(1365, 704), Some((697, 359)));
    }

    #[test]
    fn keys_moved_in_the_game_work_from_their_new_places() -> io::Result<()> {
        let dir = std::env::temp_dir().join(format!("mur-keys-{}", std::process::id()));
        let game = dir.join("saves").join("Мур-Глитч");
        std::fs::create_dir_all(&game)?;
        // «Идти вправо» и «Действие» поменялись местами, «Бежать» теперь на L.
        let moved = "[access]\nkeys={\"right\": 69, \"use\": 68, \"run\": 76}\n";
        std::fs::write(game.join("profile.cfg"), moved)?;
        let app = App::open(&dir)?.with_saves(dir.join("saves"));
        let mut client = Client::new(app);
        let press = |client: &mut Client, vk: u8| {
            client.key(vk, false, true);
            client.key(vk, false, false);
        };
        press(&mut client, b'M');
        // Войти в край, секунду держать клавиши и вернуться. Ответ — где оказался котик.
        let mut hold = |keys: &[u8]| {
            press(&mut client, b'\r');
            keys.iter().for_each(|&vk| client.key(vk, false, true));
            (0..4).for_each(|_| client.app.advance(250));
            keys.iter().for_each(|&vk| client.key(vk, false, false));
            let world = client.app.summary();
            press(&mut client, b'M');
            let x = world.split(' ').find_map(|part| part.strip_prefix("x="));
            x.unwrap().parse::<i32>().unwrap()
        };
        let camp = hold(b"");
        // Справа фонарь: через него прыгают.
        let walked = hold(b"E ");
        assert!(walked > camp + 60);
        assert_eq!(hold(&[b'E', b' ', SHIFT]), walked, "бег с Shift ушёл");
        assert!(hold(b"EL ") > walked + 20);
        assert_eq!(hold(b"D "), camp, "теперь это «Действие»");
        std::fs::remove_dir_all(dir)
    }

    #[test]
    fn f9_reloads_only_after_release_and_a_second_press() -> io::Result<()> {
        const F9: u8 = 0x78;
        let dir = std::env::temp_dir().join(format!("mur-f9-vk-{}", std::process::id()));
        let app = App::open(&dir)?.with_saves(dir.join("godot"));
        let mut client = Client::new(app);
        let x = |client: &Client| {
            client
                .app
                .summary()
                .split_whitespace()
                .find_map(|s| s.strip_prefix("x="))
                .unwrap()
                .parse::<i32>()
                .unwrap()
        };
        for key in [b'M', b'\r', 0x74] {
            client.key(key, false, true);
            client.key(key, false, false);
        }
        let saved = x(&client);
        client.key(b'D', false, true);
        client.key(b' ', false, true);
        client.app.advance(250);
        client.key(b'D', false, false);
        client.key(b' ', false, false);
        let moved = x(&client);
        assert_ne!(moved, saved);

        client.key(F9, false, true);
        client.key(F9, false, true); // Автоповтор при удержании.
        client.key(F9, false, false);
        assert_eq!(x(&client), moved);
        client.key(F9, false, true);
        assert_eq!(x(&client), saved);
        client.key(F9, false, false);
        std::fs::remove_dir_all(dir)
    }

    #[test]
    fn f5_saves_an_untouched_land_but_waits_out_the_pause() -> io::Result<()> {
        let dir = std::env::temp_dir().join(format!("mur-f5-{}", std::process::id()));
        let mut client = Client::new(App::open(&dir)?);
        let mut press = |key| {
            client.key(key, false, true);
            client.key(key, false, false);
        };
        let world = dir.join("worlds/meadow_31337.mgw");
        for key in [b'M', b'\r', 0x1b, 0x74] {
            press(key);
        }
        assert!(!world.exists());
        press(0x1b);
        press(0x74);
        client.app.settle();
        assert!(world.is_file());
        std::fs::remove_dir_all(dir)
    }

    #[test]
    fn desktop_round_trip() -> io::Result<()> {
        smoke()
    }
}
