//! F9 в одиночной игре. Как UI._f9_pressed, ждём второго нажатия
//! не дольше четырёх секунд. Повтор клавиатуры не подтверждает загрузку.
use crate::{render::Canvas, text, title, worlds, App};
use std::time::{Duration, Instant};

#[cfg(test)]
mod tests;

const CONFIRM: Duration = Duration::from_secs(4);
const QUESTION: &str = "Загрузить сохранение?";
const LOSS: &str = "Изменения после записи пропадут";
const AGAIN: &str = "Нажми F9 ещё раз";
const WIDTH: i32 = 300;

#[derive(Default)]
pub(super) struct Key {
    down: bool,
    asked: Option<Instant>,
}

impl Key {
    // В редакторе над картой два ряда инструментов.
    fn rect(middle: i32, editing: bool) -> (i32, i32, i32, i32) {
        (
            middle - WIDTH / 2,
            if editing { 134 } else { 92 },
            WIDTH,
            62,
        )
    }

    /// Через вопрос нельзя нанести случайный мазок на карту.
    pub(super) fn dismiss(&mut self, middle: i32, editing: bool, at: (i32, i32)) -> bool {
        let Some(asked) = self.asked.take() else {
            return false;
        };
        let (x, y, w, h) = Self::rect(middle, editing);
        asked.elapsed() <= CONFIRM && (x..x + w).contains(&at.0) && (y..y + h).contains(&at.1)
    }

    /// В ленте длинный вопрос может оборваться прямо перед предупреждением.
    pub(super) fn draw(&self, c: &mut Canvas<'_>, middle: i32, editing: bool, now: Instant) {
        let Some(at) = self.asked else { return };
        let Some(left) = CONFIRM.checked_sub(now.saturating_duration_since(at)) else {
            return;
        };
        let area @ (x, y, _, _) = Self::rect(middle, editing);
        title::panel(c, area, title::BORDER, title::BACKGROUND);
        for (down, big, words, color) in [
            (8, 2, QUESTION, title::MINT),
            (29, 1, LOSS, title::TEXT),
            (43, 1, AGAIN, title::GOLD),
        ] {
            let words = c.lang.text(words);
            let (size, words) = text::squeeze(words, big, WIDTH - 12);
            let top = y + down + (big - size) * 7 / 2;
            title::centered(c, middle, top, size, &words, color);
        }
        let width = (WIDTH - 16) as u128 * left.as_millis() / CONFIRM.as_millis();
        c.rect(x + 8, y + 56, width as i32, 2, title::MINT);
    }

    pub(super) fn cancel(&mut self) {
        self.asked = None;
    }
}

impl App {
    /// Получает оба события клавиши, чтобы два нажатия требовали отпускания.
    pub fn reload_key(&mut self, down: bool) {
        self.reload_at(down, Instant::now());
    }

    fn reload_at(&mut self, down: bool, now: Instant) {
        if std::mem::replace(&mut self.reload.down, down) == down || !down {
            return;
        }
        let asked = self.reload.asked.take();
        if self.naming() || self.writing_sign() || !self.touches.is_empty() {
            return;
        }
        self.settle();
        let Some(scene) = self.scene.as_mut() else {
            return;
        };
        if scene.has_window() {
            return;
        }
        let warning = if scene.world().is_story() {
            Some("В главе кампании загрузка недоступна.")
        } else if scene.is_shared() {
            Some("В сети загрузка — из меню при создании игры.")
        } else if scene.world().one_life().is_some() {
            Some("Одна жизнь: вернуться назад нельзя.")
        } else if self.first_write || self.version.is_none() || !self.file.is_file() {
            Some("Загрузить нельзя. Сохранения нет.")
        } else if self.purse_pending {
            Some("Кошелёк не записался. Сохрани игру.")
        } else if self.purse_ahead {
            Some("Сохрани мир, чтобы не потерять покупку.")
        } else {
            None
        };
        if let Some(why) = warning {
            scene.warn(why);
            return;
        }
        if !asked.is_some_and(|at| now.saturating_duration_since(at) <= CONFIRM) {
            self.reload.asked = Some(now);
            return;
        }

        // Ещё одно окно могло уже заменить, переименовать или убрать файл.
        let Some(previous) = self.version.as_ref().filter(|v| v.unchanged(&self.file)) else {
            scene.warn("Мир изменился. Открой его через меню.");
            return;
        };
        let player = worlds::player(&self.profile, self.home);
        let opened = worlds::open_file(&self.file, player, Some(previous.bytes()));
        let (mut world, file) = match opened {
            Ok(pair) => pair,
            Err(_) => {
                scene.warn("Файл не открылся. Игра продолжится.");
                return;
            }
        };
        world.settle_home(self.profile.uid);
        // Не создаём копию входа, не начисляем время отсутствия. В пробе
        // оставляем возможность вернуться именно в исходную мастерскую.
        let map_start = scene.map_start.take();
        let overview = scene.editing();
        let day = world.clock.day;
        self.version = Some(file);
        self.start_local(world, None, overview);
        if let Some(scene) = self.scene.as_mut() {
            scene.map_start = map_start;
            scene.say_with_ink(
                &format!("Забег загружен: день {day}."),
                Some(crate::title::MINT),
            );
        }
    }
}
