//! Ошибка в мире не закрывает игру. Он тут же поднимается из самого себя: ломается обычно то, чего в записи нет, и тогда не
//! пропадает ничего. Сломался снова — ещё раз, но с обычной камерой. Не помогло и это — берём файл, а не помог и он — игра
//! возвращается в меню. На сервере так же поднимается край (engine/server/src/hall/fence.rs), и там об этом подробнее.

use crate::{problem, scene::Scene, worlds, App};
use mur_glitch_core::{
    campaign::Chapter,
    world::{GameWorld, Input, Player},
};
use std::{
    panic::{catch_unwind, AssertUnwindSafe},
    time::{Duration, Instant},
};

#[cfg(test)]
mod tests;

/// Сломался снова так быстро — прежнее средство не помогло, пробуем следующее.
const SOON: Duration = Duration::from_secs(60);
/// Столько шагов поднятый мир живёт на пробу, прежде чем в него пустят котика.
const TRIAL: usize = 60;

/// Что игрок прочтёт в ленте, а если поднять мир не вышло — в меню.
const STUMBLED: &str = "Игра споткнулась и тут же поднялась. Всё на месте, играем дальше!";
const RAISED: &str = "Игра споткнулась, и мир вернулся к последней записи.";
const LOST: &str = "Игра споткнулась. Мир записан и ждёт тебя";
const UNSAVED: &str = "Игра споткнулась. Попробуй ещё раз";
const AGAIN: &str = "Игра споткнулась. Зайди снова: твой котик ждёт там же";

/// Мир из записи, которую он сделал сам, если он проживёт в ней хотя бы секунду.
fn salvage(world: &mut GameWorld, player: Player) -> Option<GameWorld> {
    let mend = AssertUnwindSafe(|| {
        let world = GameWorld::open(world.salvage(), player).ok()?;
        let mut copy = GameWorld::from_snapshot(&world.snapshot())?;
        (0..TRIAL).for_each(|_| copy.play(Input::default()));
        Some(world)
    });
    catch_unwind(mend).ok().flatten()
}

impl App {
    /// Поднимать мир, если он сломается. Проверкам это не нужно: им ошибка должна быть видна сразу.
    pub fn with_fence(mut self) -> Self {
        self.has_fence = true;
        self
    }

    /// Шаги этого кадра. `None` — на них или на прошлом рисунке мир сломался.
    pub(crate) fn play(&mut self, scene: &mut Scene, frame_ms: u32) -> Option<bool> {
        if !self.has_fence {
            return Some(self.play_steps(scene, frame_ms));
        } else if self.torn.take() {
            return None;
        }
        let steps = AssertUnwindSafe(|| self.play_steps(scene, frame_ms));
        catch_unwind(steps).ok()
    }

    /// Рисует кадр. Точек в нём столько, сколько ответил [`App::canvas`].
    pub fn render(&self, pixels: &mut [u32]) {
        if !self.has_fence || self.scene.is_none() {
            return self.paint(pixels);
        }
        // Недорисованный кадр остаётся на экране на мгновение: следующий шаг поднимет мир.
        let paint = AssertUnwindSafe(|| self.paint(pixels));
        if catch_unwind(paint).is_err() {
            self.torn.set(true);
        }
    }

    /// Мир сломался: поднять его и играть дальше.
    pub(crate) fn stand_up(&mut self, mut scene: Box<Scene>) {
        self.falls.retain(|fall| fall.elapsed() < SOON);
        let soon = self.falls.len();
        self.falls.push(Instant::now());
        self.release_keys();
        self.touches.clear();
        (self.remainder, self.taps) = (0, [0; 2]);
        self.crash = problem::last_crash(self.data_folder());
        if scene.is_visiting() {
            return self.leave_broken(scene);
        }
        let player = worlds::player(&self.profile, self.home);
        let own = (soon < 2)
            .then(|| salvage(scene.map_to_save(), player))
            .flatten();
        // Во второй раз — с обычной камерой и без обзора мастерской: вдруг дело во взгляде, а не в мире.
        let is_editing = scene.editing() && soon == 0;
        if soon > 0 {
            self.profile.zoom = 0.;
        }
        let is_host = scene.is_shared();
        let (touched, start) = (scene.touched, scene.map_start.take());
        let mission = scene.world().mission.as_ref();
        let chapter = mission.map(|mission| mission.chapter);
        // Друзья узнают сразу, что мир закрылся: их игра споткнулась на том же ходу.
        drop(scene);
        let is_up = self.tries(|app| {
            let Some(world) = own else { return false };
            app.start_local(world, None, is_editing);
            if let Some(scene) = &mut app.scene {
                (scene.touched, scene.map_start) = (touched, start);
            }
            true
        });
        let words = if is_up {
            STUMBLED
        } else if soon < 3 && self.tries(|app| app.reopen_file(chapter)) {
            RAISED
        } else {
            self.exit_scene();
            let is_kept = chapter.is_some() || self.file.exists();
            self.refusal = Some(if is_kept { LOST } else { UNSAVED });
            return;
        };
        if is_host {
            self.invite();
        }
        if let Some(scene) = &mut self.scene {
            scene.say(words);
        }
    }

    /// Открыть мир заново. `false` — его нет, или игра споткнулась и на этом.
    fn tries(&mut self, open: impl FnOnce(&mut Self) -> bool) -> bool {
        catch_unwind(AssertUnwindSafe(|| open(self))).unwrap_or(false)
    }

    /// Открыть заново тот же файл, а главу — с последнего дела. `false` — мира в файле ещё нет, или он не открылся.
    fn reopen_file(&mut self, chapter: Option<Chapter>) -> bool {
        if let Some(chapter) = chapter {
            self.begin_flight(chapter);
            return true;
        }
        self.settle();
        self.find_worlds();
        let number = self.own.iter().position(|path| *path == self.file);
        number.is_some_and(|number| self.reopen(number))
    }

    /// Чужой мир хранит хозяин, и котик ждёт там же, где стоял. Рыбки и навыки у каждого свои: их записываем.
    fn leave_broken(&mut self, scene: Box<Scene>) {
        self.scene = Some(scene);
        let _ = catch_unwind(AssertUnwindSafe(|| self.store()));
        self.exit_scene();
        self.tell_lobby(AGAIN);
    }
}
