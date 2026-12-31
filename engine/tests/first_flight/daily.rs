//! Новичок в мире дня: карточка сама приводит его к заданию, каким бы оно ни было.
use crate::newbie::{Newbie, DEEDS, PLAYER};
use mur_glitch_core::{
    body::{cell_of, center},
    catalog::balance::{DUSK_START, PLAY_CYCLE},
    daily::{Date, Goal, TASKS},
    hero::Keys,
    world::{Card, GameWorld, Input, STEP},
    worldgen::Cell,
};
use std::sync::{
    atomic::{AtomicUsize, Ordering},
    Mutex,
};

/// Первый день, в который задания пошли по кругу.
const FIRST: i64 = 20261215;

impl Newbie {
    /// Дело, которого карточка просит только ради задания дня. `false` — дело обычное.
    fn obey_day(&mut self, card: &Card) -> bool {
        let text = card.text.as_str();
        let begins = |words: &[&str]| words.iter().any(|word| text.starts_with(word));
        let Some(at) = card.at else {
            let waits = begins(&[
                "Дождись ночи",
                "Дождись рассвета",
                "Скоро придут тени",
                "Найди секретик",
            ]);
            if waits {
                self.live(1.);
            }
            return waits;
        };
        let (x, y) = cell_of(at);
        let cell = Cell { x, y };
        if self.climb(card, cell) {
            return true;
        }
        if begins(&["Загляни в телескоп", "Найди секретик", "Отнеси в ратушу"])
            && self.world.hero.indoors
        {
            self.world.hero.teleport(at);
            self.hold(at, STEP);
        } else if begins(&[
            "Загляни в телескоп",
            "Отнеси в ратушу",
            "Спрячься в своём домике",
            "Зайди в домик Мурграда",
        ]) {
            let here = self.here();
            if here.x == x && here.y > y + 1 {
                self.climb_out();
            } else {
                self.come(cell, 0);
                self.hold(at, STEP);
            }
        } else if begins(&["Держись у огня", "Дождись теней"]) {
            self.come(cell, 0);
            self.live(1.);
        } else if begins(&["Рассей тень"]) {
            self.world.hero.teleport(at.offset(-40., 0.));
            self.hands(at, true, false, STEP);
            self.live(0.4);
        } else if begins(&["Добудь руду"]) && self.is_solid(cell) {
            self.dig(cell);
        } else if begins(&["Сруби дерево"]) {
            self.come(cell, 1);
            self.hands(at, true, false, 8.);
            self.live(1.);
        } else if begins(&["Заберись на трубу"]) {
            self.world.hero.teleport(at.offset(0., -16.));
            let up = Keys {
                up: true,
                ..Keys::default()
            };
            let climb = Input {
                keys: up,
                ..Input::default()
            };
            self.act(climb, 1.);
        } else if begins(&["Сними котёнка", "Забери котёнка"]) {
            self.world.hero.teleport(at.offset(4., -7.));
            self.live(1.);
        } else if begins(&["Отнеси котёнка"]) {
            self.come(cell, 0);
            self.live(1.);
        } else if begins(&["Погладь Большого Мура"]) {
            self.world.hero.teleport(at.offset(24., 10.));
            self.hold(at, STEP);
        } else if begins(&["Копай вглубь"]) {
            self.sink(cell);
        } else {
            return false;
        }
        true
    }

    fn is_day_done(&self) -> bool {
        let line = self.world.daily_line().expect("у мира дня есть задание");
        line.starts_with("Задание дня выполнено")
    }

    /// Выкопать под собой несколько клеток — по-настоящему, лапами.
    fn sink(&mut self, goal: Cell) {
        if self.here().x != goal.x {
            return self.stand(goal);
        }
        for _ in 0..6 {
            let Cell { x, y } = self.here();
            if y >= goal.y {
                return self.live(1.);
            } else if self.is_solid(Cell { x, y: y + 1 }) {
                self.hands(center((x, y + 1)), true, false, 1.);
            } else {
                self.live(0.3);
            }
        }
    }

    /// Стрелка показывает вверх: выбраться из ямы на ближний сухой берег.
    fn climb_out(&mut self) {
        let here = self.here().x;
        let shore = |x: i32| Cell {
            x,
            y: i32::from(self.world.land.surface[x as usize]) - 1,
        };
        let is_dry = |&cell: &Cell| {
            let under = Cell {
                y: cell.y + 1,
                ..cell
            };
            let is_wet = self.world.cells.water_at(cell.x, cell.y) > 0;
            !is_wet && !self.is_solid(cell) && self.is_solid(under)
        };
        let mut shores = (0..90).flat_map(|step| [shore(here - step), shore(here + step)]);
        let shore = shores.find(is_dry).expect("берег есть");
        self.come(shore, 0);
    }
}

/// Как прошёл мир дня: какое было задание, сколько дел и секунд игры на него ушло и больно ли было.
#[derive(Debug)]
struct Day {
    goal: Goal,
    deeds: usize,
    seconds: f64,
    pain: f64,
}

/// Слушается карточки, пока задание этого дня не выполнено.
fn live_day(date: Date, pace: f64) -> Day {
    let world = GameWorld::of_day(date, PLAYER);
    let goal = date.task().goal;
    let mut newbie = Newbie::of(world, date.number(), pace);
    newbie.is_brave = goal == Goal::Shades;
    let from = newbie.world.clock.seconds;
    newbie.pain = 0.;
    for deeds in 0..DEEDS {
        if newbie.is_day_done() {
            return Day {
                goal,
                deeds,
                seconds: newbie.world.clock.seconds - from,
                pain: newbie.pain,
            };
        }
        let card = newbie.look();
        if !newbie.obey_day(&card) {
            newbie.obey(&card);
        }
        // В драке не зевают.
        if !newbie.is_brave || !newbie.world.clock.is_night() {
            newbie.pass(pace);
        }
    }
    panic!(
        "{}: задание «{goal:?}» не выполнено за {DEEDS} дел",
        date.title()
    );
}

/// Дни подряд, начиная с первого.
fn days() -> impl Iterator<Item = Date> {
    (FIRST..).filter_map(Date::of_world)
}

/// Проходит эти дни в шесть потоков. Дневники тех, кто застрял, — в выводе и в папке `FLIGHT_LOGS`.
fn live_days(dates: &[Date], pace: f64) -> Vec<(Date, Option<Day>)> {
    let next = AtomicUsize::new(0);
    let told = Mutex::new(Vec::new());
    std::thread::scope(|scope| {
        for _ in 0..6 {
            scope.spawn(|| {
                while let Some(&date) = dates.get(next.fetch_add(1, Ordering::Relaxed)) {
                    let day = std::panic::catch_unwind(|| live_day(date, pace)).ok();
                    told.lock().unwrap().push((date, day));
                }
            });
        }
    });
    let mut told = told.into_inner().unwrap();
    told.sort_by_key(|(date, _)| date.number());
    told
}

/// Два круга заданий и дни, где карточка раньше путалась: дом котёнка и тайник стоят на острове, тайник — на втором этаже
/// или за спиной хозяйки, песок для города — на дне озера, а под лагерем — сплошные пещеры.
#[test]
fn the_card_leads_a_newbie_to_the_task_of_the_day() {
    let hard = [20270112, 20270301, 20270410, 20271201, 20271209, 20271211];
    let hard = hard.into_iter().filter_map(Date::of_world);
    let dates: Vec<Date> = days().take(22).chain(hard).collect();
    let told = live_days(&dates, 0.);
    let mut goals = Vec::new();
    for (date, day) in &told {
        let day = day
            .as_ref()
            .unwrap_or_else(|| panic!("застрял: {}", date.title()));
        let is_long = day.deeds > DEEDS / 2 || day.seconds > 2. * PLAY_CYCLE;
        assert!(!is_long, "{} {day:?}", date.title());
        // В шахту, которую показала карточка, не падают, и воды с лавой в ней нет.
        assert!(
            day.goal != Goal::Deep || day.pain == 0.,
            "{} {day:?}",
            date.title()
        );
        if !goals.contains(&day.goal) {
            goals.push(day.goal);
        }
    }
    assert_eq!(goals.len(), TASKS.len(), "{goals:?}");
}

/// Много дней подряд: `DAYS=400 PACE=60 cargo test --test first_flight -- --ignored --nocapture many_days`.
#[test]
#[ignore = "долго"]
fn many_days_are_done_by_the_card() {
    let number = |name, usual| std::env::var(name).map_or(usual, |value| value.parse().unwrap());
    let dates: Vec<Date> = days().take(number("DAYS", 60)).collect();
    let told = live_days(&dates, number("PACE", 0) as f64);
    for (date, day) in &told {
        println!("{} {:?}: {day:?}", date.number(), date.land());
    }
    let stuck = told.iter().filter(|(_, day)| day.is_none());
    assert_eq!(stuck.count(), 0);
}

/// Днём ночное задание говорит, чего ждать, и отпускает заниматься своим.
#[test]
fn a_task_of_the_night_tells_its_plan_by_day_and_lets_go() {
    let nights = [
        (20261215, "Спрячешься в домике"),
        (20261220, "Тени придут к тебе сами"),
    ];
    for (number, how) in nights {
        let date = Date::of_world(number).unwrap();
        let mut newbie = Newbie::of(GameWorld::of_day(date, PLAYER), number, 0.);
        let card = newbie.look();
        assert_eq!(
            (card.title.as_str(), card.text.as_str()),
            ("Задание дня", "Дождись ночи")
        );
        assert!(card.detail.starts_with(how), "{card:?}");
        newbie.live(26.);
        let card = newbie.look();
        assert!(card.title.starts_with("Котолёт → "), "{card:?}");
    }
}

/// В первые ночи по всему миру бродит одна тень. Задание дня зовёт их само: котик, который весь день простоял у лагеря,
/// рассеивает пять за одну ночь, и сил у него хватает.
#[test]
fn five_shades_come_to_the_camp_in_the_first_night() {
    let shades = |date: &Date| date.task().goal == Goal::Shades;
    for date in days().filter(shades).take(14) {
        let world = GameWorld::of_day(date, PLAYER);
        let mut newbie = Newbie::of(world, date.number(), 0.);
        (newbie.is_brave, newbie.is_mortal) = (true, true);
        newbie.world.clock.time = DUSK_START;
        while newbie.world.clock.day == 1 && !newbie.is_day_done() {
            let card = newbie.look();
            if !newbie.obey_day(&card) {
                newbie.live(1.);
            }
        }
        let title = date.title();
        assert!(
            newbie.is_day_done(),
            "{title}: {:?}",
            newbie.world.daily_line()
        );
        println!(
            "{title}: {:?}, здоровья было не меньше {}",
            date.land(),
            newbie.least_hp
        );
        assert!(
            newbie.least_hp > 20.,
            "{title}: здоровья {}",
            newbie.least_hp
        );
    }
}
