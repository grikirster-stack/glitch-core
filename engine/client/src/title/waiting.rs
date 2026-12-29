//! Ожидание в меню (scripts/ui/loading_screen.gd): полоска, а на ней котик игрока. Он спит и просыпается по
//! мере того, как приходит мир друга или новая версия игры.
use super::{centered, panel, portrait, Rect, BORDER, INK, LIGHT, MINT};
use crate::render::{blend, Canvas};
use mur_glitch_core::{cat::waking::WakingCat, math::sin, profile::Profile};

/// Столько точек над полоской занимают котик и его огонёк.
pub(super) const ROOM: i32 = 123;
/// Пока ничего не пришло, по полоске бегает огонёк такой ширины: видно, что игра не зависла.
const RUNNER: i32 = 40;
/// Столько секунд без новостей — ещё не беда, но пора сказать, что дело в связи.
const SLOW: f64 = 6.;

/// Чего ждёт открытая страница.
pub(super) struct Awaited {
    pub bar: Rect,
    /// Сколько сделано, от 0 до 1.
    pub done: f64,
    /// Строка под полоской, а если давно ничего не приходит — другая.
    pub words: String,
    pub slow: Option<&'static str>,
}

#[derive(Default)]
pub(super) struct Waiting {
    cat: WakingCat,
    time: f64,
    done: f64,
    /// Сколько секунд ничего нового.
    still: f64,
}

impl Waiting {
    /// Прошло столько миллисекунд. Страница закрылась или дождалась — в другой раз котик проснётся заново.
    pub fn step(&mut self, done: Option<f64>, calm: bool, ms: u32) {
        let Some(done) = done else {
            *self = Self::default();
            return;
        };
        let seconds = f64::from(ms.min(250)) / 1000.;
        self.still = if done == self.done {
            self.still + seconds
        } else {
            0.
        };
        self.time += seconds;
        self.done = done;
        self.cat.step(done, calm, seconds);
    }

    pub fn draw(&self, c: &mut Canvas<'_>, awaited: Awaited, profile: &Profile, calm: bool) {
        let Awaited { bar, done, .. } = awaited;
        let (x, y, wide, tall) = bar;
        panel(c, bar, BORDER, INK);
        let room = wide - 6;
        if done > 0. {
            let full = (f64::from(room) * done.min(1.)) as i32;
            c.rect(x + 3, y + 3, full, tall - 6, MINT);
        } else {
            let share = sin(self.time * 2.5) * 0.5 + 0.5;
            let at = (f64::from(room - RUNNER) * share) as i32;
            let glow = blend(INK, MINT, 154);
            c.rect(x + 3 + at, y + 3, RUNNER, tall - 6, glow);
        }
        let middle = x + wide / 2;
        portrait::waking(c, (middle, y), profile, &self.cat, calm);
        let slow = awaited.slow.filter(|_| self.still > SLOW);
        let words = slow.map_or(awaited.words, |words| c.lang.text(words).into());
        centered(c, middle, y + tall + 10, 2, &words, LIGHT);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use mur_glitch_core::godot::ConfigFile;

    const BAR: Rect = (60, 240, 520, 18);

    fn awaited(done: f64) -> Awaited {
        Awaited {
            bar: BAR,
            done,
            words: "Мир в пути".into(),
            slow: Some("Связь слабая — ждём, мир придёт."),
        }
    }

    fn frame(waiting: &Waiting, done: f64, calm: bool) -> Vec<u32> {
        let mut pixels = vec![0; 640 * 360];
        let mut canvas = Canvas::new(&mut pixels, (640, 360));
        let profile = Profile::read(&ConfigFile::default());
        waiting.draw(&mut canvas, awaited(done), &profile, calm);
        pixels
    }

    /// Самый верхний ряд кадра, где что-нибудь нарисовано.
    fn top(frame: &[u32]) -> i32 {
        let first = frame.iter().position(|&dot| dot != 0).unwrap();
        (first / 640) as i32
    }

    #[test]
    fn the_cat_wakes_up_with_the_work_and_stays_in_its_room() {
        for calm in [false, true] {
            let mut waiting = Waiting::default();
            let mut highest = i32::MAX;
            for step in 0..1200 {
                let done = f64::from(step) / 900.;
                waiting.step(Some(done), calm, 16);
                if step % 7 == 0 {
                    highest = highest.min(top(&frame(&waiting, done, calm)));
                }
            }
            assert!(BAR.1 - ROOM <= highest, "{highest}");
            // Дождались: в следующий раз он снова спит.
            assert_ne!(waiting.cat, WakingCat::default());
            waiting.step(None, calm, 16);
            assert_eq!(waiting.cat, WakingCat::default());
        }
    }

    #[test]
    fn a_long_silence_is_explained_until_something_comes() {
        let mut waiting = Waiting::default();
        let said = |waiting: &Waiting, done| {
            let shown = crate::text::shown(|| {
                frame(waiting, done, false);
            });
            shown.join(" ")
        };
        for _ in 0..59 {
            waiting.step(Some(0.4), false, 100);
        }
        assert_eq!(said(&waiting, 0.4), "Мир в пути");
        for _ in 0..3 {
            waiting.step(Some(0.4), false, 100);
        }
        assert!(said(&waiting, 0.4).starts_with("Связь слабая"));
        waiting.step(Some(0.5), false, 100);
        assert_eq!(said(&waiting, 0.5), "Мир в пути");
    }

    /// Пока не пришло ни байта, огонёк бегает по полоске.
    #[test]
    fn an_empty_bar_is_not_still() {
        let mut waiting = Waiting::default();
        let bar = |waiting: &Waiting| {
            let row = ((BAR.1 + BAR.3 / 2) * 640) as usize;
            frame(waiting, 0., true)[row..row + 640].to_vec()
        };
        let before = bar(&waiting);
        waiting.step(Some(0.), true, 250);
        assert_ne!(bar(&waiting), before);
    }
}
