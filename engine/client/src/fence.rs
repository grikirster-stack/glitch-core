//! Ошибка не закрывает игру. Мир тут же поднимается из самого себя: ломается обычно то, чего в записи нет, и тогда не
//! пропадает ничего. Сломался снова — ещё раз, но с обычной камерой. Не помогло и это — берём файл, а не помог и он — игра
//! возвращается в меню. На сервере так же поднимается край (engine/server/src/hall/fence.rs), и там об этом подробнее.
//!
//! С друзьями ход у всех один, поэтому и ломается мир сразу у всех. Хозяин поднимает свой и раздаёт его заново, а гость ждёт
//! его, не выходя из игры.

use crate::{problem, scene::Scene, worlds, App};
use mur_glitch_core::{
    campaign::Chapter,
    world::{GameWorld, Input, Player, Turn},
};
use mur_glitch_net::Visit;
use std::{
    io,
    panic::{catch_unwind, AssertUnwindSafe},
    time::{Duration, Instant},
};

#[cfg(test)]
mod tests;

/// Сломался снова так быстро — прежнее средство не помогло, пробуем следующее.
const SOON: Duration = Duration::from_secs(60);
/// Столько раз за это время может споткнуться меню. Дальше ловить незачем: пусть игра закроется, и её откроют заново.
const MENU_FALLS: usize = 6;
/// Столько шагов поднятый мир живёт на пробу, прежде чем в него пустят котика.
const TRIAL: usize = 60;

/// Что игрок прочтёт в ленте, а если поднять мир не вышло — в меню.
const STUMBLED: &str = "Игра споткнулась и тут же поднялась. Всё на месте, играем дальше!";
const RAISED: &str = "Игра споткнулась, и мир вернулся к последней записи.";
const LOST: &str = "Игра споткнулась. Мир записан и ждёт тебя";
const UNSAVED: &str = "Игра споткнулась. Попробуй ещё раз";
const AGAIN: &str = "Игра споткнулась. Зайди снова: твой котик ждёт там же";

/// Мир из записи, которую он сделал сам, если он проживёт в ней хотя бы секунду. Друзья остаются в нём на своих местах.
fn salvage(world: &mut GameWorld, player: Player) -> Option<GameWorld> {
    let mend = AssertUnwindSafe(|| {
        let world = world.mended_at_home(player).ok()?;
        let mut copy = GameWorld::from_snapshot(&world.snapshot())?;
        let turn = Turn {
            unix: world.unix,
            inputs: vec![Input::default(); world.players()],
            ..Turn::default()
        };
        for _ in 0..TRIAL {
            if copy.is_open_to_friends() {
                copy.take_turn(&turn);
            } else {
                copy.play(Input::default());
            }
        }
        Some(world)
    });
    catch_unwind(mend).ok().flatten()
}

impl App {
    /// Поднимать игру, если она споткнётся. Проверкам это не нужно: им ошибка должна быть видна сразу.
    pub fn with_fence(mut self) -> Self {
        self.has_fence = true;
        self
    }

    /// Для обезьянки: игра споткнулась прямо сейчас.
    pub fn stumble_for_tests(&self) {
        self.torn.set(true);
    }

    fn is_fenced(&self) -> bool {
        let is_fresh = |fall: &&Instant| fall.elapsed() < SOON;
        let menu_holds = || self.falls.iter().filter(is_fresh).count() < MENU_FALLS;
        self.has_fence && (self.scene.is_some() || menu_holds())
    }

    /// Сделать то, чего ждёт окно: прожить кадр или послушаться нажатия. Споткнулись на этом — ответ такой, будто ничего не
    /// просили, а мир поднимет ближайший кадр.
    pub(crate) fn feel<T: Default>(&mut self, work: impl FnOnce(&mut Self) -> T) -> T {
        if self.torn.get() {
            return T::default();
        } else if !self.is_fenced() {
            return work(self);
        }
        let done = catch_unwind(AssertUnwindSafe(|| work(self)));
        done.unwrap_or_else(|_| {
            self.torn.set(true);
            T::default()
        })
    }

    /// Игру сворачивают или закрывают, и следующего кадра может не быть. Споткнулась на записи — поднимаем мир сразу и пишем
    /// ещё раз.
    pub(crate) fn insist<T>(&mut self, work: fn(&mut Self) -> io::Result<T>) -> io::Result<T> {
        for _ in 0..2 {
            if self.torn.take() {
                self.stand_up();
            }
            if let Some(done) = self.feel(|app| Some(work(app))) {
                return done;
            }
        }
        Err(io::Error::other("игра споткнулась на записи"))
    }

    /// Рисует кадр. Точек в нём столько, сколько ответил [`App::canvas`].
    pub fn render(&self, pixels: &mut [u32]) {
        if !self.is_fenced() {
            return self.paint(pixels);
        }
        // Недорисованный кадр остаётся на экране на мгновение: следующий шаг поднимет мир.
        let paint = AssertUnwindSafe(|| self.paint(pixels));
        if catch_unwind(paint).is_err() {
            self.torn.set(true);
        }
    }

    /// Игра споткнулась: поднять мир и играть дальше.
    pub(crate) fn stand_up(&mut self) {
        self.falls.retain(|fall| fall.elapsed() < SOON);
        let soon = self.falls.len();
        self.falls.push(Instant::now());
        self.crash = problem::last_crash(self.data_folder());
        // Писарь мог ещё держать кошелёк и мир.
        self.tries(|app| {
            app.settle();
            true
        });
        self.change_screen();
        match self.scene.take() {
            Some(scene) if scene.is_visiting() => self.leave_broken(scene, soon),
            Some(scene) => self.raise(scene, soon),
            None => self.return_to_menu(UNSAVED),
        }
    }

    /// Поднять свой мир, который сломался уже столько раз подряд.
    fn raise(&mut self, mut scene: Box<Scene>, soon: usize) {
        let player = worlds::player(&self.profile, self.home);
        let party = scene.take_party();
        let is_host = party.is_some();
        let own = (soon < 2)
            .then(|| salvage(scene.map_to_save(), player))
            .flatten();
        // Во второй раз — с обычной камерой и без обзора мастерской: вдруг дело во взгляде, а не в мире.
        let is_editing = scene.editing() && soon == 0;
        if soon > 0 {
            self.profile.zoom = 0.;
        }
        let (touched, start) = (scene.touched, scene.map_start.take());
        // Кошелёк на диске мог отстать: рыбки остаются такими, какими были в этом мире.
        let purse = scene.world().purse.clone();
        let debts = (self.fish, self.purse_pending, self.purse_ahead, self.flight);
        let mission = scene.world().mission.as_ref();
        let chapter = mission.map(|mission| mission.chapter);
        drop(scene);
        // Не поднимется — друзья узнают об этом сразу: связь с ними кончится здесь же.
        let is_up = self.tries(|app| {
            let Some(world) = own else { return false };
            app.start_with(purse, world, None, is_editing);
            (app.fish, app.purse_pending, app.purse_ahead, app.flight) = debts;
            if let Some(scene) = &mut app.scene {
                (scene.touched, scene.map_start) = (touched, start);
                match party {
                    Some(party) => scene.regroup(party, STUMBLED),
                    None => scene.say(STUMBLED),
                }
            }
            true
        });
        if is_up {
            return;
        }
        if soon >= 3 || !self.tries(|app| app.reopen_file(chapter)) {
            let is_kept = chapter.is_some() || self.file.exists();
            return self.return_to_menu(if is_kept { LOST } else { UNSAVED });
        }
        if is_host {
            self.invite();
        }
        if let Some(scene) = &mut self.scene {
            scene.say(RAISED);
        }
    }

    /// Сделать это, если выйдет. `false` — не вышло, или игра споткнулась и на этом.
    fn tries(&mut self, work: impl FnOnce(&mut Self) -> bool) -> bool {
        catch_unwind(AssertUnwindSafe(|| work(self))).unwrap_or(false)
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

    /// Чужой мир хранит хозяин: пусть пришлёт его заново, а котик ждёт там же, где стоял. Не помогло и это или связи уже нет —
    /// вернуться можно со страницы «Играть вместе». Рыбки и навыки у каждого свои: их записываем.
    fn leave_broken(&mut self, mut scene: Box<Scene>, soon: usize) {
        let visit = if soon < 2 {
            scene.lose_world()
        } else {
            None
        };
        self.scene = Some(scene);
        self.tries(|app| app.store().is_ok());
        let is_home = self.server.is_inside;
        self.exit_scene();
        self.open_lobby(None);
        match visit {
            Some(visit) => self.wait_for_world(visit, is_home),
            None => self.tell_lobby(AGAIN),
        }
    }

    /// Хозяин прислал мир, который здесь сломался. Здороваться в нём заново незачем: котик никуда не уходил.
    pub(crate) fn come_back(&mut self, mut world: GameWorld, visit: Visit) {
        let seat = world.seat_of(visit.uid()).unwrap_or(0);
        world.pass_turn(seat);
        self.show_world(world, None, true);
        if let Some(scene) = &mut self.scene {
            scene.join(visit);
            scene.say(STUMBLED);
        }
    }

    /// Первая страница меню, что бы ни было открыто.
    fn return_to_menu(&mut self, words: &'static str) {
        self.exit_scene();
        if let Some(menu) = &mut self.menu {
            menu.clear();
            self.page = None;
        }
        self.refusal = Some(words);
        self.menu_tells(words);
    }
}
