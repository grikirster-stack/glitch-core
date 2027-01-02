//! Новичок проходит все шесть глав и слушается только карточки. За стрелкой он бежит: прыгает, когда упёрся или цель выше,
//! не допрыгнул — пробует понизу, и лезет по лиане. У станции решает её прибор, а зеркала, стену и горелки ставит и крутит лапами. Где он заблудится,
//! там заблудится и ребёнок, поэтому дорогу, которую он не нашёл, тест не прощает.
use super::{solution, Flight, PLAYER};
use mur_glitch_core::{
    body::{cell_of, center},
    campaign::{Cargo, Chapter, Device, Station},
    catalog::{Item, Machine},
    craft::Line,
    hero::Keys,
    math::Vec2,
    paws::Hands,
    world::{Card, Command, GameWorld, Input, Player, Stop, Work, STEP},
    worldgen::Cell,
};

/// Столько секунд он не подходит к метке ближе — дороги не нашёл. А мечется стрелка — столько на всю дорогу.
const LOST: f64 = 12.;
const LONG: f64 = 90.;
/// Прыгает, а ближе не становится — через столько секунд секунду бежит понизу.
const LEAPS: f64 = 3.;
/// Столько дел хватает на главу.
const DEEDS: usize = 400;
/// Дела под открытым небом: котик у метки, хотя прибора там нет. А троих котиков доводят до неё самой.
const OPEN_AIR: [(Station, f64); 8] = [
    (Station::Eaves, 40.),
    (Station::Workshop, 40.),
    (Station::Forge, 40.),
    (Station::Receive, 40.),
    (Station::Arcs, 40.),
    (Station::Fuel, 40.),
    (Station::Defend, 40.),
    (Station::Home, 8.),
];
/// Дела шестой главы: как их зовёт карточка и как близко к стрелке надо подойти.
const MINE: [(&str, f64); 7] = [
    ("Раскопай", 40.),
    ("Натяни", 30.),
    ("Повесь гондолу", 40.),
    ("Спустись", 30.),
    ("Разбери", 40.),
    ("Постучи", 80.),
    ("Поднимись к почте", 30.),
];
/// То же в письмах Первой семёрки. Дела, для которых хватит дойти, сюда не входят: за стрелкой бегут, пока она ведёт.
const LETTERS: [(&str, f64); 8] = [
    ("Раскопай", 40.),
    ("Попрыгай", 60.),
    ("Слушай", 60.),
    ("Постой", 40.),
    ("Подожди", 60.),
    ("Отведи", 24.),
    ("Копай", 60.),
    ("Смотри", 60.),
];
/// Как карточка зовёт горелки у ядра и какого цвета их пламя.
const FLAMES: [(&str, u8); 3] = [("красную", 1), ("зелёную", 2), ("синюю", 4)];

pub struct Newbie {
    pub flight: Flight,
    /// Что говорила карточка и что из этого вышло.
    pub log: Vec<String>,
    /// Последние её слова.
    said: String,
}

impl Drop for Newbie {
    /// Не прошёл — видно, на чём остановился и что было вокруг.
    fn drop(&mut self) {
        if std::thread::panicking() {
            println!("{}\n{}", self.log.join("\n"), self.surroundings());
        }
    }
}

impl Newbie {
    fn begin(chapter: Chapter, cargo: Cargo, auto_step: bool) -> Self {
        let player = Player {
            auto_step,
            ..PLAYER
        };
        Self::of(GameWorld::begin_chapter(chapter, player, cargo, false))
    }

    /// Тот же новичок входит в письмо.
    pub fn open(letter: Chapter) -> Self {
        Self::of(GameWorld::begin_letter(
            letter,
            super::letters::HOME,
            PLAYER,
        ))
    }

    pub fn of(world: GameWorld) -> Self {
        Self {
            flight: Flight::of(world),
            log: Vec::new(),
            said: String::new(),
        }
    }

    fn here(&self) -> Vec2 {
        self.flight.world.hero.position
    }

    /// Земля вокруг котика: `#` — твердь, `@` — он сам, `|` — лиана, буква — постройка.
    fn surroundings(&self) -> String {
        let world = &self.flight.world;
        let (here_x, here_y) = cell_of(self.here());
        let is_liana = |x: i32, y: i32| {
            let mut lianas = world.land.lianas.iter();
            lianas.any(|liana| {
                liana.top.x == x && (liana.top.y..liana.top.y + liana.len).contains(&y)
            })
        };
        let sign = |x: i32, y: i32| match world.building_at(Cell { x, y }) {
            _ if (x, y) == (here_x, here_y) => "@".into(),
            Some(i) => format!("{:?}", world.buildings[i].kind)[..1].to_string(),
            None if world.space().def(x, y).solid => "#".into(),
            None if is_liana(x, y) => "|".into(),
            None => "·".into(),
        };
        let row = |y: i32| -> String { (here_x - 24..=here_x + 24).map(|x| sign(x, y)).collect() };
        let rows: Vec<String> = (here_y - 12..=here_y + 4).map(row).collect();
        rows.join("\n")
    }

    // ------------------------------------------------------------------ ДОРОГА

    fn act(&mut self, input: Input, seconds: f64) {
        for _ in 0..(seconds / STEP).round().max(1.) as usize {
            self.flight.world.play(input);
        }
    }

    fn wait(&mut self, seconds: f64) {
        self.act(Input::default(), seconds);
    }

    fn look(&mut self) -> Card {
        let card = self.flight.world.now(true).expect("глава ведёт");
        let said = format!("{} {} — {}", card.text, card.have, card.detail);
        if said != self.said {
            let (at, here) = (card.at.map(cell_of), cell_of(self.here()));
            let seconds = self.flight.world.clock.seconds;
            self.log
                .push(format!("{seconds:4.0} {said} | {at:?}, котик {here:?}"));
            self.said = said;
        }
        card
    }

    /// Прибор этой станции: E до него уже достаёт.
    fn stop_at(&self, at: Vec2) -> Option<Stop> {
        let world = &self.flight.world;
        let stop = world.stop_at_hand();
        stop.filter(|&stop| world.stop_place(stop) == Some(at))
    }

    fn is_there(&self, card: &Card, at: Vec2) -> bool {
        let (mission, away) = (self.flight.mission(), self.here().distance_to(at));
        let is_reached =
            |(station, near): (Station, f64)| mission.place(station) == Some(at) && away < near;
        let boards = card.text.starts_with("Садись в котолёт") && away < 40.;
        let is_deed = |(words, near): (&str, f64)| card.text.starts_with(words) && away < near;
        let digs = mission.chapter == Chapter::Mine && MINE.into_iter().any(is_deed);
        let plays = mission.chapter.letter().is_some() && LETTERS.into_iter().any(is_deed);
        let is_deed = boards || digs || plays;
        self.stop_at(at).is_some() || is_deed || OPEN_AIR.into_iter().any(is_reached)
    }

    /// Четверть секунды бежать к этой точке, до которой уже столько секунд не становится ближе.
    fn run(&mut self, at: Vec2, stale: f64) {
        let is_low = stale % (LEAPS + 1.) >= LEAPS;
        for tick in 0..15 {
            let mut keys = self.keys(at, stale > 0.3 && tick < 12);
            keys.jump &= !is_low;
            let input = Input {
                keys,
                ..Input::default()
            };
            self.flight.world.play(input);
        }
    }

    /// Что ребёнок держит, чтобы попасть в эту точку: бежит к ней, к высокой прыгает, а по лиане лезет.
    fn keys(&self, at: Vec2, is_stuck: bool) -> Keys {
        let here = self.here();
        let (aside, down) = (at.x() - here.x(), at.y() - here.y());
        let ((x, y), column) = (cell_of(here), cell_of(at).0);
        let mut lianas = self.flight.world.land.lianas.iter();
        let liana = lianas.find(|liana| liana.top.x == column);
        let hangs = liana.is_some_and(|liana| {
            let rows = liana.top.y - 1..=liana.top.y + liana.len;
            x == column && rows.contains(&y)
        });
        if hangs && down.abs() > 20. {
            return Keys {
                up: down < 0.,
                down: down > 0.,
                ..Keys::default()
            };
        }
        // Прыжок держат, пока летят вверх, а потом отпускают, чтобы прыгнуть снова.
        let rises = self.flight.world.clock.seconds % 0.5 < 0.35;
        Keys {
            left: aside < -4.,
            right: aside > 4.,
            jump: rises && (is_stuck || liana.is_none() && down < -20.),
            ..Keys::default()
        }
    }

    /// Бежать за стрелкой, пока дело не окажется под лапой.
    fn follow(&mut self) -> Card {
        let (mut goal, mut best) = (None, f64::MAX);
        let (mut stale, mut whole) = (0., 0.);
        loop {
            let card = self.look();
            let Some(at) = card.at.filter(|_| card.make.is_none()) else {
                return card;
            };
            if self.is_there(&card, at) || !self.flight.mission().is_running() {
                return card;
            }
            if goal != Some(at) {
                (goal, best, stale) = (Some(at), f64::MAX, 0.);
            }
            let away = self.here().distance_to(at);
            if away < best - 6. {
                (best, stale) = (away, 0.);
            }
            assert!(stale < LOST && whole < LONG, "заблудился: {}", card.text);
            self.run(at, stale);
            stale += 0.25;
            whole += 0.25;
        }
    }

    // ------------------------------------------------------------------ ДЕЛА

    fn make(&mut self, item: Item) {
        let mut recipes = self.flight.world.catalog.recipes().iter();
        let number = recipes.position(|recipe| recipe.out == item).unwrap();
        let recipe = Command::Craft(Line::Recipe(number));
        self.flight.world.fulfil(recipe);
        self.wait(0.5);
    }

    /// Подержать E столько секунд и отпустить.
    fn hold(&mut self, seconds: f64) {
        let input = Input {
            touch: true,
            ..Input::default()
        };
        self.act(input, seconds);
        self.wait(0.25);
    }

    fn operate(&mut self, stop: Stop) {
        let mission = self.flight.mission();
        if mission.device(stop) == Device::Act {
            // «Тук, тук, ту-у-ук» и «держи E» написано на самой карточке, остальное — одно нажатие.
            let says_hold = self.said.contains("ержи E");
            match stop {
                Stop::Station(Station::Flash) => {
                    [0.1, 0.1, 0.8].into_iter().for_each(|held| self.hold(held));
                }
                _ if says_hold => self.hold(1.3),
                _ => self.hold(0.1),
            }
            return self.wait(0.4);
        }
        let dial = mission.dial(stop).cloned().unwrap_or_default();
        for button in solution(mission.device(stop), dial) {
            self.flight.push(stop, button);
        }
        self.wait(0.5);
    }

    /// Показать пальцем и нажать E.
    fn press(&mut self, at: Vec2) {
        let hands = Hands {
            at,
            ..Hands::default()
        };
        let input = Input {
            hands,
            touch: true,
            points: true,
            ..Input::default()
        };
        self.act(input, STEP);
        self.wait(0.3);
    }

    /// Отойти на шаг и поставить вещь в рамку.
    fn put(&mut self, item: Item, at: Vec2) {
        self.flight.world.fulfil(Command::Grab(item));
        let side = if self.here().x() < at.x() { -34. } else { 34. };
        for _ in 0..2 {
            self.run(at.offset(side, 0.), 0.);
        }
        let hands = Hands {
            at,
            place: true,
            dig: false,
        };
        let input = Input {
            hands,
            ..Input::default()
        };
        self.act(input, STEP);
        self.wait(0.3);
    }

    /// Щёлкнуть вещью из лапы по этой клетке.
    fn put_here(&mut self, at: Vec2) {
        let hands = Hands {
            at,
            place: true,
            dig: false,
        };
        let input = Input {
            hands,
            ..Input::default()
        };
        self.act(input, STEP);
        self.wait(0.3);
    }

    /// Крутить оба зеркала двора, пока луч не дойдёт до лампы. У каждого восемь положений.
    fn tune(&mut self, at: Vec2) {
        let (x, y) = cell_of(at);
        let done = |newbie: &Self| {
            let mission = newbie.flight.mission();
            (mission.stage, mission.found.len())
        };
        let before = done(self);
        for turn in 0..64 {
            self.wait(0.4);
            if done(self) != before {
                return;
            }
            let high = (turn % 8 == 7).then_some(y - 2);
            for y in high.into_iter().chain([y]) {
                let mirror = self.flight.world.building_at(Cell { x, y });
                self.flight.world.turn(mirror.expect("зеркало")).unwrap();
            }
        }
        panic!("луч не дошёл до лампы");
    }

    /// Горелка у ядра: такого цвета или пустая.
    fn burner(&self, color: Option<u8>) -> Option<Vec2> {
        let mut buildings = self.flight.world.buildings.iter();
        buildings.find_map(|building| {
            let Work::Burner(burner) = &building.work else {
                return None;
            };
            let is_it = match color {
                Some(color) => burner.color == color,
                None => burner.left <= 0. && burner.fuel.is_empty(),
            };
            let Cell { x, y } = building.cell;
            (building.kind == Machine::Burner && is_it).then_some(center((x, y)))
        })
    }

    /// Первое, что карточка велит сделать с горелками: «Зелёная дуга: положи медь в пустую горелку, выключи красную».
    fn tend_fire(&mut self, card: &Card) {
        let steps = card.detail.split_once(": ").map_or("", |(_, steps)| steps);
        let first = steps.split(", ").next().unwrap_or_default();
        let color = FLAMES.iter().find(|(name, _)| first.contains(name));
        let burner = if first.starts_with("положи") {
            let fuel = card.paw.expect("топливо в лапе");
            self.flight.world.fulfil(Command::Grab(fuel));
            self.burner(None)
        } else {
            color.and_then(|&(_, color)| self.burner(Some(color)))
        };
        if let Some(at) = burner {
            self.flight.world.hero.teleport(at.offset(0., -3.));
            self.press(at);
        }
        self.wait(1.5);
    }

    /// Держать лапу на этой клетке, пока она не выкопана.
    fn dig(&mut self, at: Vec2) {
        let hands = Hands {
            at,
            dig: true,
            place: false,
        };
        let input = Input {
            hands,
            ..Input::default()
        };
        self.act(input, 0.5);
    }

    /// Сесть в гондолу и доехать. Выходит котик сам.
    fn ride(&mut self, at: Vec2) {
        self.press(at);
        for _ in 0..40 {
            if self.flight.world.hero.ride.is_none() {
                return;
            }
            self.look();
            self.wait(0.5);
        }
        panic!("гондола не доехала");
    }

    /// Три удара и подождать, пока ответят.
    fn knock(&mut self, at: Vec2) {
        for _ in 0..3 {
            self.press(at);
        }
        self.wait(6.);
    }

    /// Бить тех, кто рядом, а к дальним бежать.
    fn fight(&mut self) {
        let here = self.here();
        let world = &self.flight.world;
        let shades = world.phantoms.iter().map(|shade| shade.position);
        let foes = shades.chain(world.ninjas.iter().map(|ninja| ninja.position));
        let away = |foe: &Vec2| foe.distance_to(here);
        match foes.min_by(|a, b| away(a).total_cmp(&away(b))) {
            Some(foe) if away(&foe) < 56. => {
                let hands = Hands {
                    at: foe,
                    dig: true,
                    place: false,
                };
                let input = Input {
                    hands,
                    ..Input::default()
                };
                self.act(input, 0.25);
            }
            Some(foe) if away(&foe) < 260. => self.run(foe, 0.),
            _ => self.wait(0.25),
        }
    }

    fn obey(&mut self) {
        let card = self.follow();
        let world = &self.flight.world;
        if !world.phantoms.is_empty() || !world.ninjas.is_empty() {
            return (0..4).for_each(|_| self.fight());
        }
        if let Some(item) = card.make {
            return self.make(item);
        }
        // Идти некуда — ждут: идёт отсчёт или полёт. А фонарик достают там, где стоят.
        let Some(at) = card.at else {
            if let Some(item) = card.paw {
                self.flight.world.fulfil(Command::Grab(item));
            }
            return self.wait(1.);
        };
        let begins = |words: &str| card.text.starts_with(words);
        if let Some(stop) = self.stop_at(at) {
            self.operate(stop);
        } else if begins("Почини луч") {
            if let Some(mirror) = card.paw {
                self.put(mirror, at);
            }
            self.tune(at);
        } else if begins("Поставь защиту") {
            self.put(card.paw.expect("стена в лапе"), at);
        } else if begins("Зажги шесть дуг") {
            self.tend_fire(&card);
        } else if begins("Садись в котолёт") {
            self.press(at);
        } else if begins("Раскопай") || begins("Разбери") || begins("Копай") {
            let (x, y) = cell_of(at);
            if self.flight.world.space().def(x, y).solid {
                self.dig(at);
            } else {
                self.run(at, 0.);
            }
        } else if begins("Натяни трос") || begins("Повесь гондолу") {
            self.flight
                .world
                .fulfil(Command::Grab(card.paw.expect("вещь в лапе")));
            if begins("Натяни трос") {
                self.press(at);
            } else {
                self.put_here(at);
            }
        } else if begins("Спустись на дно") || begins("Поднимись к почте")
        {
            self.ride(at);
        } else if begins("Постучи") {
            self.knock(at);
        } else if begins("Попрыгай") {
            let jump = Input {
                keys: Keys {
                    jump: true,
                    ..Keys::default()
                },
                ..Input::default()
            };
            self.act(jump, 0.2);
            self.wait(0.8);
        } else {
            self.wait(0.5);
        }
    }

    pub fn pass(&mut self) {
        self.reach(usize::MAX);
    }

    /// Дойти до этого этапа или до самого конца.
    pub fn reach(&mut self, stage: usize) {
        let chapter = self.flight.mission().chapter;
        for _ in 0..DEEDS {
            let mission = self.flight.mission();
            if !mission.is_running() || mission.stage >= stage {
                return;
            }
            self.obey();
        }
        panic!("глава {chapter:?} не пройдена");
    }
}

#[test]
fn a_newbie_passes_every_chapter_by_the_card_alone() {
    for (cargo, auto_step) in [(Cargo::Bridge, true), (Cargo::Light, false)] {
        for chapter in Chapter::ALL {
            let mut newbie = Newbie::begin(chapter, cargo, auto_step);
            newbie.pass();
            assert_eq!(newbie.flight.stars(), 3, "{chapter:?}, {cargo:?}");
        }
    }
}

/// Котик в кабине: дверца уже позади, и стрелка ведёт к красной кнопке. Нажал — она молчит: второе нажатие остановило бы
/// отсчёт.
#[test]
fn in_the_cabin_the_card_leads_to_the_red_button() {
    let mut newbie = Newbie::begin(Chapter::Launch, Cargo::Bridge, true);
    newbie.flight.mission_mut().stage = 3;
    let rocket = newbie.flight.world.voyage.rocket.as_mut();
    rocket.expect("котолёт").fuel = 1.;
    newbie.wait(1.);
    let hatch = newbie.look();
    assert!(hatch.detail.starts_with("Бак полон!"), "{}", hatch.detail);
    newbie.flight.world.hero.teleport(hatch.at.unwrap());
    newbie.press(hatch.at.unwrap());
    let button = newbie.look();
    assert_eq!(button.detail, "Жми красную кнопку!");
    assert!(button.at != hatch.at, "стрелка звала назад, к дверце");
    newbie.follow();
    newbie.press(button.at.unwrap());
    let count = newbie.look();
    assert_eq!(
        (count.at, count.detail.as_str()),
        (None, "Отсчёт уже идёт!")
    );
    newbie.flight.world.bell_only = true;
    assert_eq!(newbie.look().at, hatch.at, "в Godot — к дверце");
}

/// К телескопу последней главы приходят от маяка, а лестница — с другой стороны. Стрелка ведёт к нижней ступени, а не
/// сквозь площадку вверх.
#[test]
fn under_the_stairs_the_arrow_leads_to_the_lowest_step() {
    let mut newbie = Newbie::begin(Chapter::Snow, Cargo::Bridge, true);
    let mission = newbie.flight.mission_mut();
    (mission.stage, mission.found) = (3, vec![Station::Beacon]);
    newbie.wait(0.5);
    let scope = newbie.flight.mission().place(Station::Reply).unwrap();
    let column = cell_of(scope).0;
    let ground = i32::from(newbie.flight.world.land.surface[column as usize]);
    let below = center((column, ground - 1));
    newbie.flight.world.hero.teleport(below);
    let step = newbie.look().at.unwrap();
    assert!(step.x() < scope.x() - 40. && step.y() > scope.y() + 20.);
    newbie.flight.world.hero.teleport(step);
    assert_eq!(newbie.look().at, Some(scope), "со ступеньки — наверх");
    newbie.flight.world.hero.teleport(below);
    newbie.flight.world.bell_only = true;
    assert_eq!(newbie.look().at, Some(scope), "в Godot — сквозь площадку");
}
