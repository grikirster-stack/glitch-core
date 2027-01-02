//! Глава кампании в мире: что сделано на станциях, кого ведёт котик, пробная тень и отряд у котолёта
//! (scripts/campaign/mission.gd и first_flight.gd). Слова глав и приборы — в [`crate::campaign`].
//!
//! Глава у друзей общая, а стрелка и подсказка у каждого свои: их считают для котика, чей ход.

mod base;
mod guide;
mod journal;
mod letters;
mod mine;

pub(super) use guide::Picture;
pub use guide::{Logbook, Task};
pub(super) use journal::Log;
pub use letters::{author, Author, Cub, House, Role, Visitor};
pub(crate) use letters::{
    BREATH, CAMPFIRE, CORE, DRIFT_ROWS, FIRE, HERBS, HIDES, HITS, KETTLE, PARTS, RISES, SHADE,
    SHAPES, TABLE, WIND, YAWN,
};
pub(crate) use mine::{DEPTH as SHAFT_DEPTH, WIDE as HALL_WIDE};

use super::{
    clock::STEP,
    quests::{ELDER, GARDENER, NPCS, SCOUT, SMITH},
    touch::BOX,
    Cause, GameWorld, Pace, Player, Work,
};
use crate::{
    body::{cell_of, center, TILE},
    campaign::{props, Cargo, Chapter, Device, Dial, Episode, Station, SEED},
    cat::Look,
    catalog::{balance::DUSK_START, Item, Tile},
    inventory::Stack,
    math::{move_toward, Vec2},
    night::Shadow,
    sound::Sound,
    state::State,
    terrain::{Biome, HEIGHT, WIDTH},
    worldgen::{Cell, World},
};
use alloc::{string::String, vec::Vec};

/// До станции E достаёт с такого расстояния, а нажимать прибор можно, отойдя ещё немного.
pub const REACH: f64 = 48.0;
const SLACK: f64 = 8.0;
/// Сани и котики идут за тем, кто не дальше стольких пикселей.
const PARTY_REACH: f64 = 220.0;
/// С какой скоростью: пустые сани, гружёные, котики и те, кто отстал. Они чуть медленнее котика — он ведёт
/// их, а не ждёт.
const SLED: f64 = 150.0;
const LOADED: f64 = 132.0;
const CREW: f64 = 136.0;
const CATCH_UP: f64 = 190.0;
/// Первый держится на таком расстоянии от котика, каждый следующий — ещё на столько же дальше.
const SPACE: f64 = 9.0;
/// Сани у станции, если до неё не больше стольких пикселей. E достаёт на три клетки, а сани идут следом за котиком, и
/// от той же E они оказывались «ещё далеко».
const LOADS: f64 = REACH + SLACK + 2.0 * SPACE;
/// Котик дома, если до печки не больше стольких пикселей.
const HOME: f64 = 56.0;
/// Пробная тень выходит в стольких клетках от котика и бродит не дольше стольких секунд.
const TRIAL_AWAY: i32 = 15;
const TRIAL: f64 = 30.0;
/// Задачи сверяют раз в столько секунд.
const CHECK: f64 = 0.25;
/// Столько секунд висит плашка о врагах, а стрелка к ним — ещё немного.
const SHOWN: f64 = 3.0;
const POINTED: f64 = 1.5;
/// Когда бак дойдёт до этих долей, к котолёту придут ещё враги.
const RAIDS: [f64; 2] = [0.35, 0.72];
/// Доля суток, на которой в главах стоит солнце. Ночная начинается перед самыми сумерками.
const NOON: f64 = 0.32;
const EVENING: f64 = DUSK_START - 0.015;
/// Глубокая ночь: маяк видно лучше всего.
const NIGHT: f64 = 0.8;
/// Сколько угля кладут в каждую горелку световой почты. Догорает последний — за столько секунд подложат ещё.
const EMBERS: u32 = 8;
const LAST_EMBER: f64 = 1.0;
/// Рыбок за каждую новую звезду.
const FISH: i32 = 5;
/// Жители, которые в главе ждут у своих станций, и на сколько пикселей левее метки они стоят.
const CAST: [(Station, usize, f64); 3] = [
    (Station::Table, ELDER, 0.0),
    (Station::Ryzh, SMITH, 0.0),
    (Station::Lens, GARDENER, 14.0),
];
/// Житель у своей станции, если он не дальше стольких пикселей.
const BESIDE: f64 = 48.0;

/// Где котик нажимает E: станция, третий ящик у котолёта или сани.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Stop {
    Station(Station),
    Crate,
    Sled,
}

/// Кто идёт к котолёту.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Alarm {
    Trial,
    Ninja,
    Both,
}

impl Alarm {
    pub fn title(self) -> &'static str {
        match self {
            Self::Trial => "Пробная тень",
            Self::Ninja => "Котик-ниндзя!",
            Self::Both => "Тени идут!",
        }
    }

    pub fn words(self) -> &'static str {
        match self {
            Self::Trial => "Тень идёт слева! Свет её гонит. Удар лапой — тоже.",
            Self::Ninja => "Он забыл своё имя и бросает звёздочки. Отбей звёздочку взмахом лапы!",
            Self::Both => "Тень и ниндзя у двери котолёта!",
        }
    }
}

/// Плашка посреди экрана и место, откуда идут враги.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Warning {
    pub alarm: Alarm,
    pub at: Vec2,
    left: f64,
}

impl Warning {
    /// Плашка гаснет раньше стрелки.
    pub fn is_shown(&self) -> bool {
        self.left > POINTED
    }
}

/// Тень, которую котик позвал сам, и сколько секунд ей ещё бродить.
#[derive(Clone, Copy, Debug, PartialEq, State)]
struct Trial {
    shade: i64,
    left: f64,
}

#[derive(Clone, Debug, State)]
pub struct Mission {
    pub chapter: Chapter,
    /// Который идёт этап. У пройденной главы — число этапов.
    pub stage: usize,
    /// Какие задачи этапа выполнены: бит — место в списке. Обратно задача не открывается, даже если
    /// накопленное потратили.
    latched: u8,
    /// Что сделано на станциях, по порядку.
    pub found: Vec<Station>,
    places: Vec<(Station, Cell)>,
    /// Столбец, от которого считают станции.
    start: i32,
    /// Середина сцены, когда это письмо: клетка над землёй.
    middle: Cell,
    /// Приборы, которые трогали, но ещё не довели до дела.
    dials: Vec<(Stop, Dial)>,
    /// Сколько было нажатий и на каком из них прибор изменился в последний раз.
    presses: u32,
    versions: Vec<(Stop, u32)>,
    /// Третий ящик котолёта.
    pub cargo: Cargo,
    /// Последнюю главу проходят снова: ящик в ней можно выбрать заново.
    again: bool,
    /// Сани или котики, которых ведут.
    pub party: Vec<Vec2>,
    pub braked: bool,
    trial: Option<Trial>,
    /// Сколько раз к котолёту уже приходили.
    raids: usize,
    /// Лестницы, которые уже выросли.
    stairs: Vec<Station>,
    /// Горелки почты уже горят.
    kindled: bool,
    check: f64,
    /// Шестая глава: как скоро снизу снова постучат, сколько секунд ищут, где это, и сколько раз стенка уже
    /// повторила за котиком.
    mine: mine::Vigil,
    /// Письмо Первой семёрки, в которое вошли: что сейчас на сцене.
    pub act: letters::Act,
    /// На какой секунде мира глава началась и за сколько её прошли.
    pub(super) began: f64,
    pub took: Option<f64>,
    pub warning: Option<Warning>,
}

/// Три условия звёзд: глава пройдена, котик ни разу не погиб, прошёл быстро.
pub type Marks = [bool; 3];

impl Mission {
    fn new(chapter: Chapter, land: &World, cargo: Cargo, again: bool) -> Self {
        let (start, places) = base::survey(land, chapter);
        Self {
            chapter,
            stage: 0,
            latched: 0,
            found: Vec::new(),
            places,
            start,
            middle: land.camp,
            dials: Vec::new(),
            presses: 0,
            versions: Vec::new(),
            cargo,
            again: again && chapter == Chapter::Snow,
            party: Vec::new(),
            braked: true,
            trial: None,
            raids: 0,
            stairs: Vec::new(),
            kindled: false,
            check: 0.0,
            mine: mine::Vigil::default(),
            act: letters::Act::default(),
            began: 0.0,
            took: None,
            warning: None,
        }
    }

    pub fn is_running(&self) -> bool {
        self.took.is_none()
    }

    pub fn episode(&self) -> Option<&'static Episode> {
        self.chapter.book().episodes.get(self.stage)
    }

    pub fn has(&self, station: Station) -> bool {
        self.found.contains(&station)
    }

    /// Сделана ли задача: хватит одного из её путей.
    fn is_done(&self, task: &[Station]) -> bool {
        task.iter().any(|&station| self.has(station))
    }

    fn needs(&self, station: Station) -> &'static [&'static [Station]] {
        let spot = self.chapter.book().spot(station);
        spot.map_or(&[], |spot| spot.needs)
    }

    /// Нужна ли станция для этой задачи — сама или по дороге к ней.
    fn leads(&self, station: Station, task: &[Station]) -> bool {
        let through = |&way: &Station| {
            let mut needs = self.needs(way).iter();
            way == station || needs.any(|need| self.leads(station, need))
        };
        !self.is_done(task) && task.iter().any(through)
    }

    /// Ждёт ли станция котика.
    pub fn is_open(&self, station: Station) -> bool {
        let is_here = self.chapter.book().spot(station).is_some();
        let Some(episode) = self.episode().filter(|_| is_here && self.is_running()) else {
            return false;
        };
        if station == Station::Kit && self.chapter == Chapter::Cargo && self.stage == 3 {
            // Выбранный ящик ещё можно поменять.
            return true;
        }
        let waits = match station {
            Station::Crew | Station::Fault => !self.has(Station::Call),
            Station::West | Station::East => !self.has(Station::Shield),
            _ => false,
        };
        let ready = self.needs(station).iter().all(|need| self.is_done(need));
        let is_due = !self.has(station) && ready && !waits;
        is_due && episode.tasks.iter().any(|task| self.leads(station, task))
    }

    /// Это дело делают в самом мире, прибора у станции нет.
    fn is_open_air(&self, station: Station) -> bool {
        use Station::*;
        match station {
            Arcs | Fuel | Land | Defend | Home => true,
            Eaves | Workshop | Forge | Receive => self.chapter == Chapter::Radio,
            _ => {
                let spot = self.chapter.book().spot(station);
                spot.is_some_and(|spot| spot.device == Device::Bare)
            }
        }
    }

    pub(crate) fn cell_of(&self, station: Station) -> Option<Cell> {
        // Сумку подтянули в кладовую: открытку берут тут же, а не на островке.
        let in_store = self.has(Station::Loft) && !self.has(Station::Vine);
        let station = match station {
            Station::Card if in_store => Station::Loft,
            station => station,
        };
        let place = self.places.iter().find(|(other, _)| *other == station);
        place.map(|&(_, cell)| cell)
    }

    /// Середина клетки станции, пиксели мира.
    pub fn place(&self, station: Station) -> Option<Vec2> {
        self.cell_of(station).map(|Cell { x, y }| center((x, y)))
    }

    /// Что за прибор стоит на остановке. У перехода через трещину он зависит от третьего ящика.
    pub fn device(&self, stop: Stop) -> Device {
        let station = match stop {
            Stop::Crate => return Device::Kit,
            Stop::Sled => return Device::Sled,
            Stop::Station(station) => station,
        };
        let is_near = station == Station::Cross1;
        let own = self.chapter.book().spot(station);
        match (station, own.map_or(Device::Read, |spot| spot.device)) {
            (Station::Crate, _) if self.again => Device::Kit,
            (Station::Prints, _) => Device::Trail,
            (Station::Shield, _) => Device::Guard,
            (Station::Hull, _) => Device::Stow,
            (_, Device::Cross) => match (self.cargo, is_near) {
                (Cargo::Bridge, true) => Device::Deck,
                (Cargo::Bridge, false) => Device::DeckFar,
                (Cargo::Light, true) => Device::Tunnel,
                (Cargo::Light, false) => Device::TunnelFar,
            },
            (_, device) => device,
        }
    }

    /// Что стоит на приборе. У нетронутого — ничего.
    pub fn dial(&self, stop: Stop) -> Option<&Dial> {
        let dial = self.dials.iter().find(|(other, _)| *other == stop);
        dial.map(|(_, dial)| dial)
    }

    /// Каким по счёту нажатием изменился прибор. По этому числу видно, что друг успел раньше.
    pub fn version(&self, stop: Stop) -> u32 {
        let version = self.versions.iter().find(|(other, _)| *other == stop);
        version.map_or(0, |&(_, version)| version)
    }

    /// Нажать кнопку. `true` — прибор сработал.
    fn press(&mut self, stop: Stop, device: Device, button: usize, refusal: Option<&str>) -> bool {
        self.presses += 1;
        self.versions.retain(|(other, _)| *other != stop);
        self.versions.push((stop, self.presses));
        let known = self.dials.iter().position(|(other, _)| *other == stop);
        let mut dial = known.map_or_else(Dial::default, |i| self.dials.remove(i).1);
        let is_done = match refusal {
            Some(refusal) => {
                dial.note = refusal.into();
                false
            }
            None => dial.press(device, button),
        };
        if !is_done {
            self.dials.push((stop, dial));
        } else if device == Device::Kit {
            self.cargo = match dial.hands.marks() {
                1 => Cargo::Bridge,
                _ => Cargo::Light,
            };
        }
        is_done
    }

    /// Четвёртая глава: котолёт заправлен и ждёт пассажира.
    fn is_fueled(&self) -> bool {
        self.chapter == Chapter::Launch && self.stage == 3 && self.latched & 1 == 1
    }

    /// Доля суток, на которой глава держит солнце.
    fn sun(&self) -> Option<f64> {
        match self.chapter {
            Chapter::Launch if self.stage < 3 => Some(EVENING),
            // С заправкой приходит ночь. А с полным баком пассажира ждут днём: вторая ночь с тенями ни к чему.
            Chapter::Launch => self.is_fueled().then_some(NOON),
            // Мигают в темноте, а чай пьют под вечер: дальше темнеет на глазах.
            Chapter::Blink => Some(NIGHT),
            Chapter::Tea => (self.stage == 0).then_some(EVENING),
            // Домики строят с утра и до первых огней, а котят ищут до вечера.
            Chapter::Street => Some(self.street_hour()),
            Chapter::Brood => Some(self.brood_hour()),
            _ => Some(NOON),
        }
    }

    /// Что сказать тому, кто пришёл посреди главы: которая она и что сейчас делают.
    pub fn greeting(&self) -> Vec<String> {
        let head = self.chapter.head();
        let line = self.episode().map(|episode| episode.line.into());
        [head].into_iter().chain(line).collect()
    }

    /// Быстрее стольких секунд — ещё одна звезда.
    pub fn par(&self) -> f64 {
        f64::from(self.chapter.book().minutes + 5) * 60.0
    }
}

/// Как выглядит котик, который ждёт у этой станции: один и тот же у метки, в окне и в пути.
pub fn look_of(station: Station) -> Option<Look> {
    let look = match station.actor() {
        Station::Table => NPCS[ELDER].look,
        Station::Ryzh => NPCS[SMITH].look,
        Station::Ember => NPCS[SCOUT].look,
        // В Godot оба рыжие, как Рыжик, и друг от друга их не отличить. Ива лиловая, с бантиком — это она вязала
        // ленточки — и с почтовой сумкой, а Тиша полосатый.
        Station::Iva => 0x1109,
        Station::Tisha => 0x0008,
        _ => return None,
    };
    Some(Look(look))
}

/// Как его зовут.
pub fn name_of(station: Station) -> Option<&'static str> {
    Some(match station.actor() {
        Station::Table => NPCS[ELDER].name,
        Station::Ryzh => NPCS[SMITH].name,
        Station::Ember => "Уголёк",
        Station::Iva => "Ива",
        Station::Tisha => "Тиша",
        _ => return None,
    })
}

impl GameWorld {
    /// Начать главу. `again` — её уже проходили.
    pub fn begin_chapter(chapter: Chapter, player: Player, cargo: Cargo, again: bool) -> Self {
        let land = match chapter {
            Chapter::Snow | Chapter::Mine => World::story(Biome::Snow.seed(SEED), Biome::Snow),
            _ => World::story(SEED, Biome::Meadow),
        };
        Self::start(land, player).raise_chapter(chapter, cargo, again)
    }

    /// Войти в письмо Первой семёрки. `home` — сид дома: от него вся семёрка, и письмо пишет тот же котик, что и в игре.
    pub fn begin_letter(letter: Chapter, home: i64, player: Player) -> Self {
        let land = letter.letter().unwrap_or(Biome::Snow);
        let mut world = Self::start(World::letter(home, land), player);
        world.home = home;
        world.raise_chapter(letter, Cargo::default(), false)
    }

    fn raise_chapter(self, chapter: Chapter, cargo: Cargo, again: bool) -> Self {
        let mut world = self;
        world.clock.pace = Pace::Story;
        let mut mission = Mission::new(chapter, &world.land, cargo, again);
        mission.began = world.clock.seconds;
        world.clock.time = mission.sun().unwrap_or(NOON);
        world.mission = Some(mission);
        world.found_base();
        world.cast_villagers();
        world.give_chapter_kit();
        world.settle_beams();
        world.tell_all(&chapter.head());
        world.enter_stage(0);
        world
    }

    /// Жители играют в главе самих себя: каждый ждёт у своей станции. А Уголёк сейчас в «Снегу».
    fn cast_villagers(&mut self) {
        let Some(mission) = &self.mission else {
            return;
        };
        let places = CAST.map(|(station, npc, left)| {
            let place = mission.place(station).filter(|_| !mission.has(station));
            (npc, place.map(|at| at.offset(-left, -3.0)))
        });
        for (npc, place) in places {
            if let (Some(villager), Some(place)) = (self.villagers.get_mut(npc), place) {
                villager.move_to(place);
            }
        }
        if let Some(scout) = self.villagers.get_mut(SCOUT) {
            scout.is_gone = true;
        }
    }

    /// Играет ли эту станцию житель деревни: стоит у неё или уже всё рассказал и ушёл к себе. Тогда второго такого
    /// же котика там не рисуют.
    pub fn is_played(&self, station: Station) -> bool {
        let part = CAST.iter().find(|(own, ..)| *own == station);
        let actor = part.and_then(|&(_, npc, _)| self.villagers.get(npc));
        let (Some(actor), Some(mission)) = (actor, &self.mission) else {
            return false;
        };
        let place = mission.place(station);
        mission.has(station) || place.is_some_and(|at| actor.body.at.distance_to(at) < BESIDE)
    }

    /// Идёт глава кампании, пройденная она или нет.
    pub fn is_story(&self) -> bool {
        self.mission.is_some()
    }

    /// Глава зовёт сесть в котолёт.
    pub(super) fn calls_aboard(&self) -> bool {
        self.land.biome == Biome::Meadow && self.running().is_some_and(Mission::is_fueled)
    }

    /// Глава дошла до заправки котолёта.
    pub(super) fn is_launch_night(&self) -> bool {
        self.land.biome == Biome::Meadow
            && self
                .running()
                .is_some_and(|mission| mission.chapter == Chapter::Launch && mission.stage == 3)
    }

    fn running(&self) -> Option<&Mission> {
        self.mission.as_ref().filter(|mission| mission.is_running())
    }

    /// С чем котик выходит в путь.
    pub(super) fn give_chapter_kit(&mut self) {
        let chapter = self.mission.as_ref().map(|mission| mission.chapter);
        let Some(chapter) = chapter.filter(|chapter| chapter.letter().is_none()) else {
            return;
        };
        let kit: &[(Item, u32)] = match chapter {
            Chapter::Radio => &[(Item::COPPER_ORE, 6), (Item::COAL, 15), (Item::STONE, 8)],
            Chapter::Launch => &[
                (Item::STEEL_WALL, 6),
                (Item::LAMP, 2),
                (Item::MIRROR, 3),
                (Item::COAL, 12),
                (Item::COPPER_ORE, 12),
                (Item::CRYSTAL, 12),
                (Item::MIXER, 1),
            ],
            _ => &[(Item::LAMP, 3), (Item::STONE, 16)],
        };
        for &(item, count) in kit {
            self.bag.add(&self.catalog, Stack::new(item, count));
        }
    }

    // ------------------------------------------------------------------ ШАГ

    /// Шаг главы, после всего, что живёт в мире.
    pub(super) fn tend_mission(&mut self) {
        let Some(mission) = self.mission.as_mut().filter(|mission| mission.is_running()) else {
            return;
        };
        if let Some(warning) = &mut mission.warning {
            warning.left -= STEP;
            if warning.left <= 0.0 {
                mission.warning = None;
            }
        }
        if let Some(sun) = mission.sun() {
            let time = &mut self.clock.time;
            if *time > sun && *time < sun + 0.25 {
                *time = sun;
            }
        }
        match mission.chapter {
            Chapter::Radio => self.tend_radio(),
            Chapter::Launch => self.tend_fort(),
            Chapter::Snow => self.grow_stairs(),
            Chapter::Mine => self.tend_mine(),
            Chapter::Postcard | Chapter::Cargo => {}
            _ => self.tend_letter(),
        }
        self.lead_party();
        self.watch_trial();
        self.send_foes();
        self.count_party();
        let Some(mission) = &mut self.mission else {
            return;
        };
        mission.check -= STEP;
        if mission.check <= 0.0 {
            mission.check = CHECK;
            self.check_tasks();
        }
    }

    /// Световая почта: горелки разжигают вместе с этапом, а дело видно по лучу у лампы. Пока лампа не зажглась,
    /// горелка её двора не гаснет: без луча зеркала не настроить.
    fn tend_radio(&mut self) {
        let Some(mission) = self.mission.as_mut().filter(|mission| mission.stage == 1) else {
            return;
        };
        let yards = [Station::Eaves, Station::Workshop, Station::Receive];
        let kindle = !core::mem::replace(&mut mission.kindled, true);
        let yards = yards.map(|station| (station, mission.cell_of(station)));
        let waits = yards.map(|(station, _)| !mission.has(station));
        for ((_, yard), waits) in yards.into_iter().zip(waits) {
            let Some(i) = yard.and_then(|yard| self.building_at(base::burner(yard))) else {
                continue;
            };
            if kindle || waits && self.burns_out(i) {
                self.feed(i, Stack::new(Item::COAL, EMBERS));
            }
        }
        let Some(mission) = self.running() else {
            return;
        };
        if mission.has(Station::Glass) && !mission.has(Station::Forge) {
            let socket = mission.cell_of(Station::Receive);
            let is_set = socket.is_some_and(|socket| self.building_at(socket).is_some());
            if is_set || self.crew_has(Item::MIRROR) {
                self.complete(Station::Forge);
            }
        }
        for (station, yard) in yards {
            let is_open = self
                .running()
                .is_some_and(|mission| mission.is_open(station));
            let Some(Cell { x, y }) = yard.map(base::lamp).filter(|_| is_open) else {
                continue;
            };
            if self
                .beams
                .light()
                .contains_key(&super::index(Cell { x, y }))
            {
                self.complete(station);
            }
        }
    }

    /// Догорает ли в этой горелке последний уголёк.
    fn burns_out(&self, i: usize) -> bool {
        matches!(&self.buildings[i].work, Work::Burner(burner)
            if burner.fuel.is_empty() && burner.left < LAST_EMBER)
    }

    /// Есть ли эта вещь хоть у одного живого котика.
    fn crew_has(&self, item: Item) -> bool {
        (0..self.players())
            .any(|who| !self.cat(who).is_dead() && self.bag_of(who).count_of(item) > 0)
    }

    /// Стоит ли у котолёта стальная стена или фонарь.
    fn is_fortified(&self) -> bool {
        let Some(Cell { x, y }) = self.voyage.rocket.as_ref().map(|rocket| rocket.cell) else {
            return false;
        };
        let rows = y - 7..=y + 4;
        let mut cells = rows.flat_map(|y| (x - 16..=x + 16).map(move |x| (x, y)));
        cells.any(|(x, row)| match self.space().tile(x, row) {
            Tile::STEEL_WALL => true,
            // Кристалл в породе под площадкой никого не отгонит.
            Tile::LIGHT_CRYSTAL => row <= y,
            _ => false,
        })
    }

    fn tend_fort(&mut self) {
        let waits = self
            .running()
            .is_some_and(|mission| mission.stage == 1 && !mission.has(Station::Defend));
        if waits && self.is_fortified() {
            self.complete(Station::Defend);
        }
    }

    /// Печка разгорелась, и все трое бегут к ней сами. В Godot они так и стояли у котолёта, а рассказчик говорил, что
    /// они греют лапы.
    fn warm_party(&mut self) {
        let stove = self.running().and_then(|mission| {
            let stove = mission.place(Station::Stove);
            stove.filter(|_| mission.has(Station::Stove))
        });
        let Some(stove) = stove else {
            return;
        };
        for (i, aside) in props::WARM.into_iter().enumerate() {
            let party = self.mission.as_ref().map(|mission| &mission.party);
            let Some(x) = party.and_then(|party| party.get(i)).map(|at| at.x()) else {
                return;
            };
            let goal = stove.x() + aside;
            let at = self.on_the_road(move_toward(x, goal, CREW * STEP));
            if let Some(mission) = self.mission.as_mut().filter(|_| x != goal) {
                mission.party[i] = at;
            }
        }
    }

    /// Сани и котики идут за ближайшим котиком.
    fn lead_party(&mut self) {
        let Some(mission) = self.running().filter(|mission| mission.is_led()) else {
            return self.warm_party();
        };
        let is_loaded = mission.has(Station::Coal) || mission.has(Station::Lens);
        let pace = match mission.chapter {
            Chapter::Snow => CREW,
            _ if is_loaded => LOADED,
            _ => SLED,
        };
        let mut party = mission.party.clone();
        for (i, at) in party.iter_mut().enumerate() {
            let mut nearest = (PARTY_REACH, None);
            for cat in self.cats().filter(|cat| !cat.is_dead()) {
                let away = at.distance_to(cat.position);
                if away < nearest.0 {
                    nearest = (away, Some(cat.position));
                }
            }
            let (away, Some(guide)) = nearest else {
                continue;
            };
            let (space, gap) = (SPACE + i as f64 * SPACE, guide.x() - at.x());
            if gap.abs() > space {
                // Шагом их не потерять: отставшие догоняют.
                let is_late = away > PARTY_REACH * 0.5;
                let pace = if is_late { pace.max(CATCH_UP) } else { pace };
                let goal = guide.x() - gap.signum() * space;
                *at = self.on_the_road(move_toward(at.x(), goal, pace * STEP));
            }
        }
        if let Some(mission) = &mut self.mission {
            mission.party = party;
        }
    }

    /// Точка дороги в этом столбце: на мосту, на дне ямы или на полу ангара.
    fn on_the_road(&self, x: f64) -> Vec2 {
        let column = crate::math::floor(x / TILE).clamp(1, WIDTH as i32 - 2);
        let hangar = self.mission.as_ref().and_then(|mission| {
            let hull = mission.cell_of(Station::Hull)?;
            (mission.chapter == Chapter::Cargo && (column - hull.x).abs() <= 5).then_some(hull)
        });
        if let Some(Cell { x: _, y }) = hangar {
            return Vec2::new(x, center((0, y)).y());
        }
        let y = i32::from(self.land.surface[column as usize]);
        let mut rows = (y - 3).max(1)..(HEIGHT as i32 - 1).min(y + 7);
        let floor = rows.find(|&row| self.space().def(column, row).solid);
        Vec2::new(x, f64::from(floor.unwrap_or(y)) * TILE - TILE * 0.5)
    }

    /// Все трое у печки.
    fn count_party(&mut self) {
        let waits = self.running().is_some_and(|mission| {
            let is_time = mission.chapter == Chapter::Snow && mission.stage == 2;
            is_time && !mission.has(Station::Home) && mission.party_at_home() >= 3
        });
        if waits {
            self.complete(Station::Home);
        }
    }

    /// Пробную тень прогнали, или она ушла сама.
    fn watch_trial(&mut self) {
        let Some(trial) = self
            .mission
            .as_mut()
            .and_then(|mission| mission.trial.as_mut())
        else {
            return;
        };
        trial.left -= STEP;
        let Trial { shade, left } = *trial;
        let shade = self
            .phantoms
            .iter()
            .position(|phantom| phantom.number() == shade);
        if shade.is_some() && left > 0.0 {
            return;
        }
        if let Some(shade) = shade {
            self.phantoms.remove(shade);
        }
        if let Some(mission) = &mut self.mission {
            mission.trial = None;
        }
        self.complete(Station::Trial);
        self.tell_all("Тень отступила. Защита держит!");
    }

    /// Бак дошёл до следующей доли — к котолёту пришли ещё враги: сначала один ниндзя, потом вместе с тенью.
    fn send_foes(&mut self) {
        let (fuel, here) = (self.voyage.fuel(), self.land.biome);
        let Some(mission) = &mut self.mission else {
            return;
        };
        let is_time = mission.chapter == Chapter::Launch && mission.stage == 3;
        let mark = RAIDS
            .get(mission.raids)
            .filter(|_| is_time && here != Biome::Snow);
        if mark.is_none_or(|&mark| fuel < mark) {
            return;
        }
        mission.raids += 1;
        let is_first = mission.raids == 1;
        let from = if is_first {
            Station::East
        } else {
            Station::Land
        };
        let Some(at) = mission.place(from) else {
            return;
        };
        self.storm(1, u32::from(!is_first));
        self.warn(if is_first { Alarm::Ninja } else { Alarm::Both }, at);
    }

    fn warn(&mut self, alarm: Alarm, at: Vec2) {
        let left = SHOWN + POINTED;
        if let Some(mission) = &mut self.mission {
            mission.warning = Some(Warning { alarm, at, left });
        }
        self.tell_all(alarm.words());
        self.each_cat(|world| world.hear(Sound::Alarm, -10.0, 1.0));
    }

    // ------------------------------------------------------------------ ЭТАПЫ

    /// Дело на станции сделано. Рассказчик говорит, что из этого вышло.
    fn complete(&mut self, station: Station) {
        let Some(mission) = &mut self.mission else {
            return;
        };
        if !mission.has(station) {
            mission.found.push(station);
            mission.act.next_deed();
        }
        let (words, is_letter) = (station.after(), mission.chapter.letter().is_some());
        if words.is_empty() {
            return;
        }
        // Письмо — это история: её слышит и тот, кто не читает.
        if is_letter {
            self.recite_all(words);
        } else {
            self.tell_all(words);
        }
    }

    /// Отметки в журнале и подсказка видны уже в первом кадре после загрузки.
    fn latch_tasks(&mut self) -> Option<usize> {
        let mission = self.running()?;
        let tasks = mission.episode().map_or(&[][..], |episode| episode.tasks);
        let is_done = |task: &&[Station]| {
            let (have, need) = self.progress(task);
            have >= need
        };
        let done = tasks.iter().enumerate().filter(|(_, task)| is_done(task));
        let done = done.fold(0, |marks, (i, _)| marks | 1 << i);
        let mission = self.mission.as_mut()?;
        mission.latched |= done;
        (mission.latched.count_ones() as usize == tasks.len()).then_some(mission.stage + 1)
    }

    /// Все ли задачи этапа выполнены. Да — начать следующий.
    fn check_tasks(&mut self) {
        if let Some(next) = self.latch_tasks() {
            self.enter_stage(next);
        }
    }

    fn enter_stage(&mut self, stage: usize) {
        self.follow_stages(stage, false);
    }

    /// Некоторые дела можно сделать заранее. Показываем все пройденные этапы
    /// подряд, но при чтении журнала оставляем выдачу награды первому шагу.
    fn follow_stages(&mut self, mut stage: usize, loading: bool) {
        while let Some(mission) = &mut self.mission {
            if loading && stage >= mission.chapter.book().episodes.len() {
                return;
            }
            (mission.stage, mission.latched, mission.check) = (stage, 0, 0.0);
            mission.act.next_stage();
            let Some(episode) = mission.episode() else {
                return self.finish_chapter();
            };
            self.tell_all(episode.line);
            let Some(next) = self.latch_tasks() else {
                return;
            };
            stage = next;
        }
    }

    /// Глава пройдена.
    fn finish_chapter(&mut self) {
        let now = self.clock.seconds;
        if let Some(mission) = &mut self.mission {
            mission.took = Some((now - mission.began).max(0.0));
            mission.warning = None;
        }
        self.each_cat(Self::award_stars);
    }

    /// За что котику, чей ход, дают звёзды.
    pub fn star_marks(&self) -> Marks {
        let mission = self.mission.as_ref();
        let took = mission.and_then(|mission| Some((mission.took?, mission.par())));
        took.map_or([false; 3], |(took, par)| {
            [true, self.deaths == 0, took <= par]
        })
    }

    /// Каждая новая звезда — ещё рыбки. Повтор старого результата ничего не даёт.
    fn award_stars(&mut self) {
        let marks = self.star_marks();
        let Some(mission) = &self.mission else {
            return;
        };
        let stars = marks.into_iter().filter(|&mark| mark).count() as u8;
        // За письмо звёзд не дают: в него входят не ради них.
        let Some(place) = mission.chapter.place() else {
            return;
        };
        let best = &mut self.laurels[place];
        let fresh = stars.saturating_sub(*best);
        *best = stars.max(*best);
        self.purse.earn(i32::from(fresh) * FISH, Cause::Chapter);
    }

    // ------------------------------------------------------------------ СТАНЦИИ

    /// Можно ли поменять третий ящик: до старта, пока котолёт стоит на площадке.
    pub fn can_swap_crate(&self) -> bool {
        let voyage = &self.voyage;
        let is_parked = voyage.countdown.is_none() && voyage.flight.is_none();
        let mission = self.running();
        is_parked
            && self.land.biome == Biome::Meadow
            && mission.is_some_and(|mission| mission.chapter == Chapter::Launch)
    }

    /// Где стоит прибор этой остановки, пиксели мира.
    pub fn stop_place(&self, stop: Stop) -> Option<Vec2> {
        let mission = self.mission.as_ref()?;
        match stop {
            Stop::Station(station) => mission.place(station),
            Stop::Sled => mission.party.first().copied(),
            Stop::Crate => {
                let Cell { x, y } = self.voyage.rocket.as_ref()?.cell;
                Some(center((x - 5, y)))
            }
        }
    }

    /// К какой остановке подошёл котик.
    pub fn stop_at_hand(&self) -> Option<Stop> {
        let mission = self.running()?;
        if mission.chapter == Chapter::Launch && self.land.biome == Biome::Snow {
            return None;
        }
        let (here, mut nearest) = (self.hero.position, (REACH, None));
        for spot in mission.chapter.book().spots {
            let station = spot.station;
            if !mission.is_open(station) || mission.is_open_air(station) {
                continue;
            }
            let away = mission
                .place(station)
                .map_or(REACH, |at| here.distance_to(at));
            if away < nearest.0 {
                nearest = (away, Some(Stop::Station(station)));
            }
        }
        let is_near = |stop: &Stop| {
            let at = self.stop_place(*stop);
            at.is_some_and(|at| here.distance_to(at) < REACH)
        };
        // Пора в котолёт — и ящик зовёт к себе, только если он ближе дверцы.
        let hatch = self.voyage.rocket.as_ref().map(|rocket| rocket.hatch());
        let hatch = hatch.filter(|_| self.calls_aboard());
        let crate_at = self.stop_place(Stop::Crate);
        let is_shut_out = hatch
            .zip(crate_at)
            .is_some_and(|(hatch, load)| here.distance_to(hatch) < here.distance_to(load));
        let load = (self.can_swap_crate() && !is_shut_out).then_some(Stop::Crate);
        let sled = mission.has_sled().then_some(Stop::Sled);
        let other = || load.filter(is_near).or(sled.filter(is_near));
        nearest.1.or_else(other)
    }

    /// Она же вместе с местом, где стоит её прибор.
    pub(super) fn stop_beside(&self) -> Option<(Stop, Vec2)> {
        let stop = self.stop_at_hand()?;
        Some((stop, self.stop_place(stop)?))
    }

    /// Отвечает ли сейчас прибор этой остановки.
    fn is_ready(&self, mission: &Mission, stop: Stop) -> bool {
        match stop {
            Stop::Station(station) => mission.is_open(station) && !mission.is_open_air(station),
            Stop::Crate => self.can_swap_crate(),
            Stop::Sled => mission.has_sled(),
        }
    }

    /// Показали ли пальцем на остановку, до которой E не достаёт: на прибор, на котика у метки или на стрелку над ним.
    pub fn is_far_stop(&self, at: Vec2) -> bool {
        let has_landed = |mission: &&Mission| {
            mission.chapter == Chapter::Launch && self.land.biome == Biome::Snow
        };
        let Some(mission) = self.running().filter(|mission| !has_landed(mission)) else {
            return false;
        };
        let stations = mission.chapter.book().spots.iter();
        let stations = stations.map(|spot| Stop::Station(spot.station));
        let mut stops = stations.chain([Stop::Crate, Stop::Sled]);
        stops.any(|stop| {
            let place = self.stop_place(stop);
            place.is_some_and(|place| {
                let aside = at - place;
                let is_far = place.distance_to(self.hero.position) >= REACH;
                BOX.contains(aside.x, aside.y) && is_far && self.is_ready(mission, stop)
            })
        })
    }

    /// Нажать кнопку прибора. `version` — каким его видел котик: пока он думал, друг мог нажать раньше.
    /// `true` — дело сделано.
    pub(super) fn press_dial(
        &mut self,
        stop: Stop,
        button: usize,
        version: u32,
        stage: usize,
    ) -> bool {
        let Some(mission) = self.running().filter(|mission| {
            let is_fresh = mission.version(stop) == version && mission.stage == stage;
            is_fresh && !self.hero.is_dead()
        }) else {
            return false;
        };
        let is_open = self.is_ready(mission, stop);
        let device = mission.device(stop);
        let place = self.stop_place(stop).filter(|_| is_open);
        let Some(at) = place.filter(|&at| {
            let away = self.hero.position.distance_to(at);
            away <= REACH + SLACK && button < device.options().len()
        }) else {
            return false;
        };
        let sled = mission.party.first();
        let refusal = match device {
            Device::Load if sled.is_none_or(|sled| sled.distance_to(at) > LOADS) => {
                Some("Сани ещё далеко. Приведи их сюда и попробуй снова.")
            }
            Device::Trial if mission.trial.is_some() => Some("Тень ещё здесь. Прогони её!"),
            _ => None,
        };
        let Some(mission) = &mut self.mission else {
            return false;
        };
        if !mission.press(stop, device, button, refusal) {
            return false;
        }
        match stop {
            Stop::Crate => {}
            Stop::Sled => mission.braked = !mission.braked,
            Stop::Station(Station::Trial) => self.call_trial(),
            Stop::Station(station) => {
                self.complete(station);
                self.take_effect(station);
            }
        }
        self.check_tasks();
        true
    }

    /// Что меняется в мире, когда дело сделано.
    fn take_effect(&mut self, station: Station) {
        let is_dark = |mission: &Mission| mission.cargo == Cargo::Light;
        let below = self.mission.as_ref().is_some_and(is_dark);
        match station {
            Station::Glass => {
                self.hand_over(Stack::new(Item::GLASS, 1));
            }
            Station::Bridge | Station::Gate => self.span(0..2, station == Station::Gate),
            Station::Cross1 => self.span(0..1, below),
            Station::Cross2 => self.span(1..2, below),
            Station::Lid => self.open_shaft(),
            Station::Wick => self.light_wick(),
            Station::Hull => {
                let hull = self
                    .mission
                    .as_ref()
                    .and_then(|mission| mission.cell_of(station));
                if let Some(hull) = hull {
                    self.park_rocket(hull, Some(Biome::Snow.into()));
                }
            }
            Station::Sled | Station::Ember => {
                let Some(mission) = &mut self.mission else {
                    return;
                };
                if station == Station::Sled {
                    mission.braked = false;
                } else if let Some(at) = mission.place(station) {
                    mission.party = [0.0, 14.0, 26.0].map(|x| at.offset(x, 0.0)).to_vec();
                }
            }
            _ => {}
        }
    }

    /// Пробная тень выходит на площадке слева от котика и сразу идёт к нему.
    fn call_trial(&mut self) {
        let pad = self
            .mission
            .as_ref()
            .and_then(|mission| mission.cell_of(Station::Arcs));
        let Some(pad) = pad else {
            return;
        };
        let column = cell_of(self.hero.position).0 - TRIAL_AWAY;
        let at = center((column.clamp(pad.x - 14, pad.x + 9), pad.y - 1));
        let shade = self.summon(Shadow::Echo, at).map_or(-1, |shade| {
            shade.go_easy(TRIAL);
            shade.number()
        });
        if let Some(mission) = &mut self.mission {
            mission.trial = Some(Trial { shade, left: TRIAL });
        }
        self.warn(Alarm::Trial, at);
    }
}

impl Mission {
    /// Сани, за которые можно взяться: они есть только на этапах с дорогой.
    fn has_sled(&self) -> bool {
        self.chapter == Chapter::Cargo && matches!(self.stage, 1 | 2) && !self.party.is_empty()
    }

    /// Идут ли сейчас сани или котики за проводником.
    fn is_led(&self) -> bool {
        match self.chapter {
            Chapter::Cargo => !self.braked,
            Chapter::Snow => self.stage == 2 && !self.has(Station::Home),
            _ => false,
        }
    }

    fn party_at_home(&self) -> usize {
        let home = self.place(Station::Home);
        let is_home = |at: &&Vec2| home.is_some_and(|home| at.distance_to(home) < HOME);
        self.party.iter().filter(is_home).count()
    }
}
