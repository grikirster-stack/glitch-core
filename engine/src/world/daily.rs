//! Задание мира дня (scripts/world/daily_task.gd, docs/adr/0023-daily-world.md, § 7–9): одна цель на день, одна на
//! всех, кто играет в этом мире. Считается тем, что игра и так считает, или событием: житель принял задание,
//! семечко посажено, Большого Мура погладили. Наград за него нет, только строка и салют над котиком.
//!
//! Счёт лежит в разделе игры, в полях `daily_*`, и летит с котиками в другой край.

use super::{voyage::words::land, work::Tone, Firework, GameWorld, Player, STEP};
use crate::{
    body::{cell_of, center, TILE},
    daily::{Date, Goal, Task, TASKS},
    hero::Hero,
    math::Vec2,
    night::{is_quiet, Shadow},
    sound::Sound,
    terrain::{Biome, WIDTH},
    worldgen::{house::Kind, Cell, World},
};
use alloc::{format, string::String, vec::Vec};
use core::ops::RangeInclusive;

/// Салют вспыхивает на столько точек выше котика.
const OVER: f64 = 64.0;
/// Раз в столько секунд ночи к котику выходит тень, которой ждёт задание, если ближе стольких точек их нет.
const SHADES: f64 = 6.0;
const ALONE: f64 = 30.0 * TILE;
/// Выходит она в стольких клетках сбоку и не выше и не ниже его, чем на столько: на остров в небе ей не забраться.
const ASIDE: RangeInclusive<i32> = 12..=22;
const LEVEL: i32 = 10;

impl Date {
    fn greeting(self) -> String {
        let label = self.label();
        format!("Мир дня {label}. У всех котиков сегодня такой же!")
    }

    /// Где мир начинается в субботу.
    fn outing(self) -> Option<String> {
        let away = Some(self.land()).filter(|&away| away != Biome::Meadow)?;
        let [name, _] = land(away);
        Some(format!(
            "Суббота — край дня: мир начинается не в Мурграде, а в краю «{name}»."
        ))
    }
}

impl GameWorld {
    /// Новый мир дня. В субботу он начинается в другом краю, а номер у него всё та же дата.
    pub fn of_day(date: Date, player: Player) -> Self {
        let (home, biome) = (date.number(), date.land());
        let land = World::visit(home, biome.seed(home), biome);
        let mut world = Self::start(land, player);
        world.home = home;
        world.title = date.title();
        world.settle_beams();
        world.choose_task();
        world
    }

    /// Что сказать, когда этот мир только что начали.
    pub fn daily_start(&self) -> Vec<String> {
        let date = self.daily_date();
        let words = date.map(Date::greeting).into_iter();
        let words = words.chain(date.and_then(Date::outing));
        words.chain(self.daily_line()).collect()
    }

    /// И что о нём узнаёт друг, который зашёл поиграть вместе.
    pub fn daily_hello(&self) -> Vec<String> {
        let words = self.daily_date().map(Date::greeting).into_iter();
        words.chain(self.daily_line()).collect()
    }

    /// День, чей это мир. Его начали кнопкой «Мир дня»: у мира, набранного по номеру, другое название, и
    /// задания в нём нет.
    pub(super) fn daily_date(&self) -> Option<Date> {
        let date = Date::of_world(self.home)?;
        (self.title == date.title() && !self.is_drawn()).then_some(date)
    }

    /// Задание этого мира.
    fn daily_task(&self) -> Option<&'static Task> {
        self.daily_date()?;
        Task::by_key(self.rest.get("game")?.text("daily_key", ""))
    }

    fn is_task_done(&self) -> bool {
        let game = self.rest.get("game");
        game.is_some_and(|game| game.flag("daily_done", false))
    }

    /// Мир запоминает своё задание. Если здесь его не выполнить, достаётся задание попроще.
    pub(super) fn choose_task(&mut self) {
        let Some(date) = self.daily_date().filter(|_| self.daily_task().is_none()) else {
            return;
        };
        let task = date.task();
        let task = if self.can_do(task.goal) {
            task
        } else {
            &TASKS[0]
        };
        self.set_game("daily_key", task.key.into());
    }

    /// Выполнимо ли это здесь: Большому Муру нужен ровный луг, а в редком мире нет и Мурграда.
    pub fn can_do(&self, goal: Goal) -> bool {
        let houses = &self.land.houses;
        let has = |kind: Kind| houses.iter().any(|lot| lot.house.kind == kind);
        match goal {
            Goal::Kitten => self.has_kitten_roof(),
            Goal::Mur => self.giant.is_some() || self.giant_home().is_some(),
            Goal::Roof => {
                let mut homes = houses.iter().filter(|lot| lot.house.kind == Kind::Hero);
                homes.any(|home| home.chimney_top().is_some())
            }
            Goal::Scope => has(Kind::Stars),
            Goal::Secret => !houses.is_empty(),
            Goal::Errand => self.errand().is_some(),
            _ => true,
        }
    }

    /// Задание дня, которое ещё ждёт, и сколько в нём сделано.
    pub(super) fn open_task(&self) -> Option<(&'static Task, u32)> {
        let task = self.daily_task().filter(|_| !self.is_task_done())?;
        Some((task, self.task_score(task) as u32))
    }

    /// Ждёт ли этого задание дня.
    pub(super) fn awaits(&self, goal: Goal) -> bool {
        let task = self.daily_task().filter(|_| !self.is_task_done());
        task.is_some_and(|task| task.goal == goal)
    }

    /// Ждёт ли задание дня теней.
    fn wants_shades(&self) -> bool {
        !self.bell_only && self.awaits(Goal::Shades)
    }

    /// В первые ночи по всему миру бродит одна тень, и та в сотне клеток от котика: в Godot «рассей пять теней»
    /// растягивалось на трое суток. Пока задание ждёт, они приходят к нему сами, по одной.
    pub(super) fn send_shade(&mut self) {
        let now = self.clock.seconds;
        let is_due = (now / SHADES) as i64 != ((now - STEP) / SHADES) as i64;
        if !is_due || !self.clock.is_night() || !self.wants_shades() || self.danger() <= 0.0 {
            return;
        }
        let place = {
            let mut cats = self.cats().filter(|cat| cat.is_outside());
            cats.find_map(|cat| Some((cat.position, self.shade_exit(cat.position)?)))
        };
        let Some((hero, exit)) = place else {
            return;
        };
        let shades = self.phantoms.iter().map(|shade| shade.position);
        let coming = self.night.pending.iter();
        let coming = coming.map(|exit| center((exit.cell.x, exit.cell.y)));
        if !shades.chain(coming).any(|at| at.distance_to(hero) < ALONE) {
            self.beckon(exit, Shadow::Echo);
        }
    }

    /// Откуда она выйдет: с травы сбоку от котика, где темнее. Каждая следующая — с другой стороны.
    fn shade_exit(&self, hero: Vec2) -> Option<Cell> {
        let (x, y) = cell_of(hero);
        let side = if self.tally("stats_kills") % 2 == 0 {
            1
        } else {
            -1
        };
        let columns = ASIDE.flat_map(|away| [x + away * side, x - away * side]);
        let columns = columns.filter(|x| (2..WIDTH as i32 - 2).contains(x));
        let is_open = |x: i32, y: i32| {
            !self.cells.solid(self.cells.tile(x, y)) && self.cells.water_at(x, y) == 0
        };
        let cells = columns.map(|x| Cell {
            x,
            y: self.land.grass(x) - 1,
        });
        let fits = |cell: &Cell| {
            (cell.y - y).abs() <= LEVEL && is_open(cell.x, cell.y) && is_open(cell.x, cell.y - 1)
        };
        let light = |cell: &Cell| self.lights.at(cell.x, cell.y);
        let cells = cells.filter(fits);
        cells.min_by(|a, b| light(a).total_cmp(&light(b)))
    }

    /// Ради задания выходит и новичок: в тихие первые ночи эти тени бьют вполсилы.
    pub(super) fn has_easy_shades(&self) -> bool {
        self.wants_shades() && is_quiet(self.clock.day as i32, false)
    }

    /// Случилось то, что считают заданием дня. Чьё это дело, неважно: задание общее.
    pub fn note_task(&mut self, goal: Goal) {
        if self.awaits(goal) {
            self.count("daily_have", 1);
            self.check_task();
        }
    }

    /// Раз в секунду игра сверяет счёт (`DailyTask.tick`).
    pub(super) fn tend_task(&mut self) {
        let now = self.clock.seconds;
        if now as i64 != (now - STEP) as i64 {
            self.check_task();
        }
    }

    /// Набралось — задание выполнено.
    pub fn check_task(&mut self) {
        let Some(task) = self.daily_task().filter(|_| !self.is_task_done()) else {
            return;
        };
        if task.goal == Goal::Deep {
            let most = self.tally("daily_have").max(self.deepest());
            self.set_game("daily_have", most.into());
        }
        if self.task_score(task) >= task.need {
            self.finish_task(task);
        }
    }

    /// Сколько сделано, не больше, чем нужно.
    fn task_score(&self, task: &Task) -> i64 {
        let count = self.tally(match task.goal {
            Goal::Night => "nights_survived",
            Goal::Ore => "stats_ore",
            Goal::Shades => "stats_kills",
            _ => "daily_have",
        });
        count.clamp(0, task.need)
    }

    /// На сколько клеток самый глубокий из котиков ниже поверхности над ним. В гостях глубины нет: комната
    /// лежит в стороне от мира.
    fn deepest(&self) -> i64 {
        let depth = |cat: &Hero| {
            let (x, y) = cell_of(cat.position);
            let column = x.clamp(0, WIDTH as i32 - 1) as usize;
            i64::from(y - i32::from(self.land.surface[column]))
        };
        let cats = self.cats().filter(|cat| cat.is_outside());
        cats.map(depth).max().unwrap_or(0).max(0)
    }

    fn finish_task(&mut self, task: &Task) {
        self.set_game("daily_done", true.into());
        let (text, look) = (task.text, self.home);
        let words = format!(
            "Задание дня выполнено: {text}! Расскажи друзьям — у них сегодня такой же мир."
        );
        self.each_cat(|world| {
            world.said.push(words.clone());
            let at = world.hero.position.offset(0.0, -OVER);
            world.fireworks.push(Firework::Burst { at, look });
            world.hear(Sound::FireworkWhoosh, -6.0, 1.2);
            world.hero.feats.cheered = true;
        });
    }

    /// Строка о задании: для начала мира, для загрузки и для журнала. Счёт говорим, когда нужно больше одного.
    pub fn daily_line(&self) -> Option<String> {
        let task = self.daily_task()?;
        let Task { need, text, .. } = *task;
        Some(match self.task_score(task) {
            _ if self.is_task_done() => format!("Задание дня выполнено: {text}."),
            have if need > 1 => format!("Задание дня: {text} — {have} из {need}."),
            _ => format!("Задание дня: {text}."),
        })
    }

    /// Она же на странице «Мир».
    pub(super) fn daily_card(&self) -> Option<(Tone, String)> {
        let tone = if self.is_task_done() {
            Tone::Works
        } else {
            Tone::Gold
        };
        Some((tone, self.daily_line()?))
    }
}
