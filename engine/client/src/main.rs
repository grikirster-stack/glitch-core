#![cfg_attr(windows, windows_subsystem = "windows")]

use mur_episode::{Action, App, Device, Screen};
use std::io;
use std::time::{Duration, Instant};

#[cfg(windows)]
mod windows;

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
}

impl Client {
    fn key(&mut self, vk: u32, shift: bool, down: bool) {
        // Коды 0x25–0x28 — стрелки, 0x10 — Shift, 0x0D — Enter, 0x09 — Tab, 0x1B — Esc.
        let action = match char::from_u32(vk) {
            Some(digit @ '0'..='9') => {
                if down {
                    // Десятая ячейка — на нуле, как в игре.
                    self.app.select((digit as usize + 9 - '0' as usize) % 10);
                }
                return;
            }
            Some('A' | '\x25') => Action::Left,
            Some('D' | '\x27') => Action::Right,
            Some('W' | '\x26') => Action::Up,
            Some('\x28') => Action::Down,
            Some('\x10') => Action::Sprint,
            Some('\r') => Action::Enter,
            Some(' ') => Action::Jump,
            Some('E') => Action::Use,
            Some('X') => Action::Take,
            Some('I' | '\t') => Action::Bag,
            Some('\x1b') => Action::Close,
            Some('Q') => Action::Place,
            Some('S') => Action::Save,
            Some('M') => Action::Atlas,
            Some('R') if shift || !down => Action::Reset,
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
        let mut client = Client {
            app,
            last: Some(start),
        };
        let (start_x, start_y) = (client.app.world().x, client.app.world().y);
        // Сначала проверяем клавиши на заслонке перед героем.
        client.key('E' as u32, false, true);
        client.key('E' as u32, false, false);
        if client.app.world().blocks != 1 {
            return Err(io::Error::other("Клавиша E не открыла шлюз"));
        }
        client.key('Q' as u32, false, true);
        client.key('Q' as u32, false, false);
        if client.app.world().blocks != 0 {
            return Err(io::Error::other("Клавиша Q не закрыла шлюз"));
        }
        client.key('D' as u32, false, true);
        client.key(' ' as u32, false, true);
        client.tick(start + Duration::from_millis(100));
        client.key(' ' as u32, false, false);
        client.key('D' as u32, false, false);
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
        for key in ['M', 'D', 'Q'] {
            client.key(key as u32, false, true);
            client.key(key as u32, false, false);
        }
        client.app.render(&mut pixels);
        if client.app.summary() != "seed=4242 biome=1" {
            return Err(io::Error::other("Не удалось сменить биом или сид"));
        }
        // Из атласа в мир этого края: сдвигаем камеру, льём воду и возвращаемся.
        client.key(0x0d, false, true);
        client.key(0x0d, false, false);
        client.app.render(&mut pixels);
        let (arrived, frame) = (client.app.summary(), pixels.clone());
        client.key(0x26, false, true);
        client.tick(start + Duration::from_millis(400));
        client.key(0x26, false, false);
        client.key('Q' as u32, false, true);
        client.key('Q' as u32, false, false);
        client.app.pointer(0, 320, 100, true);
        client.app.pointer(0, 320, 100, false);
        client.app.render(&mut pixels);
        if !arrived.starts_with("world=4242 biome=1 ")
            || client.app.summary() == arrived
            || pixels == frame
        {
            return Err(io::Error::other("Мир не открылся или не отвечает"));
        }
        client.key('M' as u32, false, true);
        client.key('M' as u32, false, false);
        if client.app.summary() != "seed=4242 biome=1" {
            return Err(io::Error::other("Из мира нет возврата к карте"));
        }
        client.key('M' as u32, false, true);
        client.key('M' as u32, false, false);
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
        #[cfg(windows)]
        {
            windows::window(&mut client, true)?;
            let saved = client.app.summary();
            if saved == paused || App::open(&dir)?.summary() != saved {
                return Err(io::Error::other("Ошибка шага или записи при закрытии окна"));
            }
        }
        println!("smoke OK: {}", client.app.summary());
        Ok(())
    })();
    let cleanup = std::fs::remove_dir_all(dir);
    result.and(cleanup)
}

fn main() -> io::Result<()> {
    let mut arguments: Vec<_> = std::env::args_os().skip(1).collect();
    let mut flag = |name: &str| {
        let count = arguments.len();
        arguments.retain(|argument| argument != name);
        arguments.len() < count
    };
    if flag("--smoke") {
        return smoke();
    }
    // Пульт телефона на компьютере: вместо пальца — мышь.
    let device = if flag("--touch") {
        Device::Touch
    } else {
        Device::Keys
    };
    #[cfg(windows)]
    {
        let file = arguments.into_iter().next().map(Into::into);
        windows::run(file, device).inspect_err(windows::show_error)
    }
    #[cfg(not(windows))]
    {
        let _ = device;
        eprintln!("Для запуска с окном нужна Windows. Проверка без окна доступна с --smoke.");
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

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
    fn desktop_round_trip() -> io::Result<()> {
        smoke()
    }
}
