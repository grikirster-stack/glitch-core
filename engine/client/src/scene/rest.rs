//! Усталость, сон и гибель глазами игрока: полоса усталости, мир темнеет над спящим, а погибший
//! котик слышит добрые слова и просыпается дома (scripts/ui/hud.gd, scripts/ui/end_screen.gd). Спящему снятся
//! [сны](dream).
mod dream;

use super::{words, Scene};
use crate::{
    render::{blend, Canvas},
    screen::Device,
    text,
};
pub(super) use dream::Slumber;
use mur_glitch_core::{
    canvas::Rect,
    catalog::balance::{FATIGUE_EXHAUSTED, FATIGUE_MAX, SLEEP_GROUND_WAKE},
    hero::Nap,
    lore::Lore,
    world::{Plight, STEP},
};

/// Заливка полосы: голубая, к пределу сиреневая.
const REST: u32 = 0x8ea6ff;
const REST_HIGH: u32 = 0xb07cff;
/// Экран передышки: мир за ним почти не виден.
pub(super) const NIGHT: u32 = 0x05050d;
const TITLE: u32 = 0xffbd73;
const COMFORT: u32 = 0xd9e6ff;
const COUNTDOWN: u32 = 0xfff2b3;
const VEIL: f64 = 0.86 * 255.;
/// Столько раз за секунду проявляется экран.
const APPEARS: f64 = 1.6;
/// Мир над спящим.
const DREAM: [u8; 3] = [10, 5, 26];
const DREAM_VEIL: f64 = 0.42 * 255.;

/// Экран передышки, пока погибший котик не проснётся.
pub(super) struct Respite {
    words: Vec<String>,
    /// Сколько секунд экран уже виден.
    shown: f64,
}

impl Scene {
    /// Что за шаг случилось с самим котиком.
    pub(super) fn live_through(&mut self) {
        self.doze.step(&self.world.hero, STEP);
        self.step_dream();
        if let Some(respite) = &mut self.respite {
            respite.shown += STEP;
        }
        let Some(plight) = self.world.plight else {
            return;
        };
        match plight {
            Plight::Fell if self.world.is_over() => self.open_last(),
            Plight::Fell => {
                self.close_window();
                self.fingers.drop_all();
                let words = self.comfort_words();
                let words = text::wrap(&words, text::LETTERS);
                self.respite = Some(Respite { words, shown: 0. });
            }
            Plight::Home | Plight::HomeSafe => self.respite = None,
            _ => {}
        }
        let is_by_core = plight == Plight::Home && self.world.rainbow.cell.is_some();
        let words = words::plight(plight, self.by_touch());
        if let Some(words) = words {
            self.say(if is_by_core { words::BY_CORE } else { words });
        }
        let dark = self.world.clock.is_night() || self.world.clock.is_dusk();
        if plight == Plight::Slept && dark && !self.told_night {
            self.told_night = true;
            self.announce(words::NIGHT_SLEEP.into());
        }
    }

    /// Добрые слова передышки на языке игрока: руины в них названы на нём же.
    fn comfort_words(&mut self) -> String {
        let tongue = self.lang.tongue();
        if tongue.is_source() {
            return self.comfort.say(&self.world.land.lore);
        }
        let lore = Lore::generate_in(self.world.home, self.world.land.seed, tongue);
        self.comfort.say_in(&lore, tongue)
    }

    /// Погибший не ждёт и просыпается дома: мир сейчас запишут.
    pub fn wake_home(&mut self) {
        let day = self.world.clock.day;
        self.world.wake_home();
        self.respite = None;
        if self.world.clock.day > day && self.has_local_hero() {
            self.begin_recap();
        }
    }

    /// Полоса усталости под зарядом импульса.
    pub(super) fn draw_fatigue(&self, canvas: &mut Canvas, (x, y): (i32, i32), wide: i32) {
        let hero = &self.world.hero;
        let share = (hero.fatigue / FATIGUE_MAX).clamp(0., 1.);
        let near = ((share - 0.4) / 0.4).clamp(0., 1.);
        let color = if hero.fatigue >= FATIGUE_EXHAUSTED {
            super::hud::DANGER
        } else {
            blend(REST, REST_HIGH, (near * 256.) as i32)
        };
        let [_, r, g, b] = color.to_be_bytes();
        let done = (share * f64::from(wide)) as f32;
        canvas.fill(
            Rect::new(x as f32, y as f32, done, 9.),
            [r, g, b, 191],
            (0, 0),
        );
        let label = self.lang.text(if hero.nap.is_some() {
            "Сон Zz"
        } else {
            "Усталость"
        });
        let left = x + (wide - text::width(label, 1)) / 2;
        canvas.outlined(left, y + 1, label, super::hud::LINE);
    }

    /// Котик спит: мир темнеет, рядом с ним плывёт облако сна, а под ним — сколько он отдохнул и как проснуться.
    pub(super) fn draw_dream(&self, canvas: &mut Canvas) {
        let hero = &self.world.hero;
        let Some(nap) = hero.nap else { return };
        let [r, g, b] = DREAM;
        let veil = (DREAM_VEIL * self.doze.lie) as u8;
        canvas.veil([r, g, b, veil]);
        let rest = FATIGUE_MAX - hero.fatigue;
        let line = match nap {
            Nap::Bed => {
                let how = match self.device {
                    Device::Touch => "прыжок",
                    _ => self.labels().key("пробел"),
                };
                let rest = (rest / FATIGUE_MAX * 100.) as i32;
                // В словаре строки из Godot: «Отдых %d %% · %s — проснуться».
                let key = "Отдых %d %% · %s — проснуться";
                match self.lang.text(key) {
                    words if words != key => {
                        let how = self.lang.say(how).unwrap_or_else(|| how.into());
                        let words = words.replacen("%d", &rest.to_string(), 1);
                        words.replace("%%", "%").replacen("%s", &how, 1)
                    }
                    _ => format!("Отдых {rest} %, {how} — проснуться"),
                }
            }
            Nap::Floor => {
                let rest = rest / (FATIGUE_MAX - SLEEP_GROUND_WAKE);
                let rest = (rest.clamp(0., 1.) * 100.) as i32;
                let key = "Котик без сил… силы возвращаются: %d %%";
                match self.lang.text(key) {
                    words if words != key => words
                        .replacen("%d", &rest.to_string(), 1)
                        .replace("%%", "%"),
                    _ => format!("Котик без сил… силы возвращаются: {rest} %"),
                }
            }
        };
        self.draw_cloud(canvas);
        let asleep = self.lang.text("Zzz… котик спит");
        let wide = [(asleep, 2), (&line, 1)].map(|(words, size)| text::width(words, size));
        let room = wide[0].max(wide[1]);
        let (x, y) = self.beside_dream(canvas.size, (room, 30));
        canvas.edged((x + (room - wide[0]) / 2, y), 2, asleep, COMFORT);
        canvas.edged(
            (x + (room - wide[1]) / 2, y + 22),
            1,
            &line,
            super::hud::LINE,
        );
    }

    /// Экран передышки поверх всего.
    pub(super) fn draw_respite(&self, canvas: &mut Canvas) {
        let Some(Respite { words, shown }) = &self.respite else {
            return;
        };
        let share = (shown * APPEARS).min(1.);
        let [_, r, g, b] = NIGHT.to_be_bytes();
        canvas.veil([r, g, b, (VEIL * share) as u8]);
        let ink = |color| blend(NIGHT, color, (share * 256.) as i32);
        let sway = ((shown * 2.).sin() * 1.5).round() as i32;
        let tall = canvas.size.1;
        let title = self.lang.text("Передышка");
        canvas.headline(tall * 30 / 100 - 28 + sway, 4, title, ink(TITLE));
        let mut y = tall * 30 / 100 + 16;
        for line in words {
            canvas.headline(y, 2, line, ink(COMFORT));
            y += 20;
        }
        let left = self.world.sleeps_for().unwrap_or(0.).ceil();
        let countdown = format!("Котик проснётся через {left} с…");
        let countdown = self.translated(&countdown).unwrap_or(countdown);
        let y = tall * 78 / 100 - 14;
        canvas.headline(y, 2, &countdown, ink(COUNTDOWN));
    }
}

impl Canvas<'_> {
    /// Цвет поверх всего кадра.
    pub(super) fn veil(&mut self, color: [u8; 4]) {
        let (wide, tall) = self.size;
        self.fill(Rect::new(0., 0., wide as f32, tall as f32), color, (0, 0));
    }

    /// Строка с тёмной каймой посередине кадра.
    pub(super) fn headline(&mut self, y: i32, size: i32, words: &str, color: u32) {
        let x = (self.size.0 - text::width(words, size)) / 2;
        self.edged((x, y), size, words, color);
    }

    /// Строка с тёмной каймой: читается и на небе, и на снегу.
    pub(super) fn edged(&mut self, (x, y): (i32, i32), size: i32, words: &str, color: u32) {
        for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
            self.label(x + dx, y + dy, size, words, NIGHT);
        }
        self.label(x, y, size, words, color);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{scene::tests::terrace, tr::Lang};

    /// Полоса усталости, сон и передышка говорят на языке игрока. Добрые слова передышки пока русские:
    /// в них имя места, которое ядро склеивает само.
    #[test]
    fn tiredness_sleep_and_respite_speak_the_players_language() {
        for code in ["en", "es", "pt", "id", "tr"] {
            let mut scene = terrace();
            scene.lang = Lang::from_code(code);
            let mut pixels = vec![0; 640 * 360];
            let mut canvas = Canvas::new(&mut pixels, (640, 360));
            canvas.lang = scene.lang;
            let mut drawn = text::shown(|| scene.draw_fatigue(&mut canvas, (10, 10), 100));
            for nap in [Nap::Bed, Nap::Floor] {
                scene.world.hero.nap = Some(nap);
                drawn.extend(text::shown(|| {
                    scene.draw_fatigue(&mut canvas, (10, 10), 100)
                }));
                drawn.extend(text::shown(|| scene.draw_dream(&mut canvas)));
            }
            scene.respite = Some(Respite {
                words: Vec::new(),
                shown: 1.,
            });
            drawn.extend(text::shown(|| scene.draw_respite(&mut canvas)));
            let russian = |line: &&String| {
                line.chars()
                    .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
            };
            let left: Vec<_> = drawn.iter().filter(russian).collect();
            assert!(left.is_empty() && drawn.len() >= 6, "{code}: {drawn:?}");
        }
    }
}
