//! Куда идти и что делать: задачи этапа, стрелка, подсказка под карточкой, слова у приборов и путевой журнал.
//! Всё это — глазами котика, чей ход.

use super::{base, Mission, Stop, HOME, LOADS, PARTY_REACH};
use crate::{
    beams::{BLUE, GREEN, RED},
    campaign::{Cargo, Chapter, Device, Station, Station::*},
    catalog::{Item, Machine as Kind},
    math::Vec2,
    room::Fixture,
    terrain::Biome,
    world::{power::flame, GameWorld, Work, ARCS},
};
use alloc::{format, string::String, vec::Vec};

/// Рядом с двором световой почты подсказывают, как крутить зеркала.
const YARD: f64 = 150.0;
const TURN: &str =
    "Щёлкни по зеркалу правой кнопкой мыши — оно повернётся. Красный луч должен дойти до лампы.";
const DARK: &str = "Горелка выключена. Подойди к ней и нажми E.";
/// Так близко к телескопу котик уже на его островке.
const ISLAND: f64 = 200.0;

/// Как называется каждая дуга, какое топливо даёт цвет и что сделать с горелкой такого цвета: включить, положить
/// топливо, выключить.
const ARC_NAMES: [&str; ARCS.len()] = [
    "Красная дуга",
    "Зелёная дуга",
    "Синяя дуга",
    "Жёлтая дуга = красный + зелёный",
    "Голубая дуга = зелёный + синий",
    "Пурпурная дуга = красный + синий",
];
const FLAMES: [(u8, Item, [&str; 3]); 3] = [
    (
        RED,
        Item::COAL,
        [
            "включи красную",
            "положи уголь в пустую горелку",
            "выключи красную",
        ],
    ),
    (
        GREEN,
        Item::COPPER_ORE,
        [
            "включи зелёную",
            "положи медь в пустую горелку",
            "выключи зелёную",
        ],
    ),
    (
        BLUE,
        Item::CRYSTAL,
        [
            "включи синюю",
            "положи кристалл в пустую горелку",
            "выключи синюю",
        ],
    ),
];
/// Столько делений у бака на карточке: секунды заправки.
const TANK: i32 = 90;
const CREW: i32 = 3;

/// Задача этапа.
#[derive(Clone, Debug, PartialEq)]
pub struct Task {
    pub text: &'static str,
    pub have: i32,
    pub need: i32,
    pub icon: Item,
    /// Куда идти, пиксели мира.
    pub at: Option<Vec2>,
}

/// Что нарисовано на карточке дела.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(in crate::world) enum Picture {
    Letter,
    Thing(Item),
}

/// Путевой журнал, как его показывает окно.
#[derive(Clone, Debug, PartialEq)]
pub struct Logbook {
    pub title: String,
    /// Что делать сейчас.
    pub now: String,
    /// Что ещё в этом этапе, чем кончились прежние главы и что уже сделано.
    pub lines: Vec<String>,
}

impl Task {
    pub fn is_done(&self) -> bool {
        self.have >= self.need
    }
}

fn flag(is_done: bool) -> (i32, i32) {
    (is_done.into(), 1)
}

/// Картинка задачи.
fn icon(station: Station, device: Device) -> Item {
    match (station, device) {
        (Lens, _) => Item::LENS,
        (Unload, _) => Item::CHEST,
        (_, Device::Load | Device::Fuel) => Item::COAL,
        (_, Device::Forge) => Item::MIRROR,
        (_, device) if device.is_ray() => Item::MIRROR,
        (_, Device::Arcs) => Item::RAINBOW_CORE,
        (_, Device::Kit | Device::Deck | Device::Sled | Device::Hull) => Item::CHEST,
        _ => Item::LAMP,
    }
}

impl Mission {
    /// Что сказать под карточкой об этой задаче.
    fn help(&self, task: &[Station]) -> &'static str {
        let route = crate::campaign::book::route(task).map(|(_, help)| help);
        let station = task[0];
        let text = || {
            self.chapter
                .book()
                .spot(station)
                .map_or("", |spot| spot.text)
        };
        route.unwrap_or_else(|| match station.help() {
            "" => text(),
            help => help,
        })
    }

    /// Заголовок окна станции и подпись у метки.
    pub fn label(&self, stop: Stop) -> &'static str {
        const SWAP: &str = "Поменять третий ящик";
        match stop {
            Stop::Crate => SWAP,
            Stop::Sled if self.braked => "Отпустить тормоз",
            Stop::Sled => "Закрепить сани",
            // Набор уже выбран, теперь его можно только поменять.
            Stop::Station(Kit) if self.has(Kit) => SWAP,
            Stop::Station(station) => {
                let spot = self.chapter.book().spot(station);
                spot.map_or("", |spot| spot.label)
            }
        }
    }

    /// Что написано в окне станции.
    pub fn text(&self, stop: Stop) -> String {
        let station = match stop {
            Stop::Crate => return "Можно поменять третий ящик: складной мост или фонари. Когда начнётся отсчёт, люк закроется.".into(),
            Stop::Sled => return "На тормозе сани стоят и ждут тебя. Без тормоза — едут за тобой.".into(),
            Stop::Station(station) => station,
        };
        let Some(spot) = self.chapter.book().spot(station) else {
            return String::new();
        };
        let tail = match (spot.device, self.cargo) {
            (Device::Cross, Cargo::Bridge) => " У тебя складной мост: поставь опоры и балки.",
            (Device::Cross, Cargo::Light) => {
                " У тебя фонари: впереди тёмный ход, освети его повороты."
            }
            _ => "",
        };
        format!("{}{tail}", spot.text)
    }

    /// Надписи на кнопках прибора.
    pub fn buttons(&self, stop: Stop) -> Vec<&'static str> {
        let own = match stop {
            Stop::Station(station) => station.button(),
            Stop::Sled => self.label(stop),
            Stop::Crate => "",
        };
        match self.device(stop).options() {
            [_] if !own.is_empty() => [own].into(),
            options => options.into(),
        }
    }

    /// Чем кончились прежние главы и что сделано в этой.
    fn past(&self) -> impl Iterator<Item = String> + '_ {
        let before = Chapter::ALL
            .into_iter()
            .take(self.chapter.place().unwrap_or(0));
        let before = before.map(|chapter| {
            let book = chapter.book();
            format!("{}\n{}", book.title, book.outro)
        });
        let has_load = self.chapter >= Chapter::Launch && self.chapter.letter().is_none();
        let load = has_load.then(|| match self.cargo {
            Cargo::Bridge => "Третий ящик — складной мост.".into(),
            Cargo::Light => "Третий ящик — фонари.".into(),
        });
        let done = self.found.iter().map(|&station| {
            // У разговора итог — сама реплика.
            let spot = self.chapter.book().spot(station);
            let words = match station.after() {
                "" => spot.map_or("", |spot| spot.text),
                after => after,
            };
            format!("✓  {words}")
        });
        before.chain(load).chain(done)
    }

    /// Чем кончилась глава. Последние слова кампании ведут дальше: на сигнал ответили не только из Мурграда.
    pub fn outro(&self) -> String {
        let outro = self.chapter.book().outro;
        let load = match self.cargo {
            _ if self.chapter < Chapter::Cargo || self.chapter >= Chapter::Mine => "",
            Cargo::Bridge => " Твой третий ящик — складной мост.",
            Cargo::Light => " Твой третий ящик — фонари.",
        };
        let answer = match self.chapter {
            Chapter::Snow => "\nТс-с… Слышишь? Тук, тук, ту-у-ук! Кто-то ответил тебе снизу, из-под снега. Но все трое греются у печки… Кто же это?",
            Chapter::Mine => "\nЗазвенит сам — значит, снизу опять зовут. Отзовись!",
            _ => "",
        };
        format!("{outro}{load}{answer}")
    }
}

impl GameWorld {
    /// Сколько в этой задаче сделано и сколько нужно.
    pub(super) fn progress(&self, task: &[Station]) -> (i32, i32) {
        let Some(mission) = &self.mission else {
            return (0, 1);
        };
        match task {
            [Arcs] => (self.rainbow.lit() as i32, ARCS.len() as i32),
            [Fuel] => {
                let fuel = self.voyage.fuel();
                let seconds = (fuel * f64::from(TANK)) as i32;
                (if fuel >= 1.0 { TANK } else { seconds }, TANK)
            }
            [Land] => flag(self.land.biome == Biome::Snow && self.voyage.flight.is_none()),
            [Home] if mission.has(Home) => (CREW, CREW),
            [Home] => (mission.party_at_home() as i32, CREW),
            [Defend] => flag(mission.has(Defend) || self.is_fortified()),
            &[station] => {
                let counted = self.mine_progress(mission, station);
                let counted = counted.or_else(|| self.letter_progress(mission, station));
                counted.unwrap_or_else(|| flag(mission.is_done(task)))
            }
            _ => flag(mission.is_done(task)),
        }
    }

    /// Задачи этапа. Глава пройдена — пусто.
    pub fn tasks(&self) -> Vec<Task> {
        let Some(mission) = self.running() else {
            return Vec::new();
        };
        let tasks = mission.episode().map_or(&[][..], |episode| episode.tasks);
        let task = |(i, &task): (usize, &&'static [Station])| {
            let (have, need) = self.progress(task);
            let is_latched = mission.latched >> i & 1 == 1;
            let route = crate::campaign::book::route(task).map(|(label, _)| label);
            let spot = mission.chapter.book().spot(task[0])?;
            Some(Task {
                text: route.unwrap_or(spot.label),
                have: if is_latched {
                    need
                } else {
                    have.clamp(0, need)
                },
                need,
                icon: icon(spot.station, spot.device),
                at: self.arrow_to(mission, task),
            })
        };
        tasks.iter().enumerate().filter_map(task).collect()
    }

    /// Отстал ли хоть кто-то из тех, кого ведут.
    fn is_party_lost(&self, mission: &Mission) -> bool {
        let sees = |at: &Vec2| {
            let mut cats = self.cats().filter(|cat| !cat.is_dead());
            cats.any(|cat| at.distance_to(cat.position) <= PARTY_REACH)
        };
        !mission.party.iter().all(sees)
    }

    /// Куда ведёт стрелка: к станции, а если её черёд не пришёл — к тому, что нужно раньше.
    fn arrow_to(&self, mission: &Mission, task: &[Station]) -> Option<Vec2> {
        let here = self.hero.position;
        if mission.chapter == Chapter::Mine {
            return self.mine_arrow(mission, task[0]);
        }
        match *task {
            [Crust] => return self.crust_ahead(mission),
            [Pit] => return self.pit_ahead(mission),
            [station] if mission.chapter == Chapter::Peak => {
                return mission.peak_arrow(station, here)
            }
            _ => {}
        }
        if task == [Home] {
            let home = mission.place(Home)?;
            let is_late =
                |at: &&Vec2| at.distance_to(home) > HOME && at.distance_to(here) > PARTY_REACH;
            if let Some(&late) = mission.party.iter().find(is_late) {
                return Some(late);
            }
        }
        if let ([Land], Some(rocket)) = (task, &self.voyage.rocket) {
            // В кабине дверца уже позади, и ждёт красная кнопка: в Godot стрелка звала назад, на улицу. Нажали — отсчёт
            // пошёл, а второе нажатие его остановит.
            let button = self.place_in_room(Fixture::Button);
            let is_off = self.voyage.countdown.is_some() || self.voyage.flight.is_some();
            let is_waiting = button.is_some() && is_off;
            return (!is_waiting).then(|| button.unwrap_or(rocket.hatch()));
        }
        // Груз ждут у метки, а сани остались позади: сначала к ним.
        if let (Chapter::Cargo, &[station], [sled, ..]) =
            (mission.chapter, task, &mission.party[..])
        {
            let loads = mission.device(Stop::Station(station)) == Device::Load;
            let is_far = mission
                .place(station)
                .is_some_and(|at| sled.distance_to(at) > LOADS);
            if loads && is_far && mission.is_open(station) && self.is_party_lost(mission) {
                return Some(*sled);
            }
        }
        // Из равных путей — ближний.
        let nearest = |ways: Vec<Vec2>| {
            let mut best: Option<Vec2> = None;
            for way in ways {
                let away = here.distance_squared_to(way);
                if best.is_none_or(|best| away < here.distance_squared_to(best)) {
                    best = Some(way);
                }
            }
            best
        };
        let open = task.iter().filter(|&&station| mission.is_open(station));
        let open = nearest(open.filter_map(|&station| mission.place(station)).collect());
        let before = || {
            let needs = task.iter().flat_map(|&station| mission.needs(station));
            let needs = needs.filter(|need| !mission.is_done(need));
            nearest(
                needs
                    .filter_map(|need| self.arrow_to(mission, need))
                    .collect(),
            )
        };
        open.or_else(before).or_else(|| mission.place(task[0]))
    }

    /// Подсказка под карточкой: что сделать прямо сейчас.
    pub fn story_hint(&self) -> String {
        let Some(mission) = self.running() else {
            return String::new();
        };
        let Some(episode) = mission.episode() else {
            return String::new();
        };
        if let Some(words) = self.special_hint(mission) {
            return words;
        }
        let mut tasks = episode.tasks.iter().enumerate();
        let next = tasks.find(|(i, _)| mission.latched >> i & 1 == 0);
        next.map_or(episode.line, |(_, task)| mission.help(task))
            .into()
    }

    /// Путевой журнал этой главы. `None` — идёт обычная игра.
    pub fn logbook(&self) -> Option<Logbook> {
        let mission = self.mission.as_ref()?;
        let book = mission.chapter.book();
        let (hint, tasks) = (self.story_hint(), self.tasks());
        let words = |task: &Task| match task.need {
            1 => task.text.into(),
            need => format!("{}  {}/{need}", task.text, task.have),
        };
        let mut open = tasks.iter().filter(|task| !task.is_done()).map(words);
        let now = open.next().map(|task| format!("Сейчас — {task}\n{hint}"));
        let mut lines = Vec::new();
        let stage = mission.stage.min(book.episodes.len() - 1);
        let line = book.episodes[stage].line;
        if !tasks.iter().any(Task::is_done) && line != hint {
            lines.push(line.into());
        }
        let rest: Vec<String> = open.collect();
        if !rest.is_empty() {
            lines.push(format!("Ещё в этом этапе\n{}", rest.join("\n")));
        }
        lines.extend(mission.past());
        Some(Logbook {
            title: format!("Путевой журнал · {}", book.title),
            now: now.unwrap_or_default(),
            lines,
        })
    }

    /// Подсказка по тому, что происходит в мире. Она важнее слов этапа.
    fn special_hint(&self, mission: &Mission) -> Option<String> {
        let is_near = |station: Station, far: f64| {
            let place = mission.place(station);
            place.is_some_and(|at| at.distance_to(self.hero.position) < far)
        };
        let words = match (mission.chapter, mission.stage) {
            // Открытку взяли там же, наверху: лиана уже позади.
            (Chapter::Postcard, 3) if is_near(Scope, ISLAND) => {
                "Телескоп рядом, на этом же островке. Подойди к нему и нажми E."
            }
            (Chapter::Cargo, 1) if mission.has(Timber) => {
                "Балки у тебя. Иди за стрелкой к ямам и построй мост: нажми E."
            }
            (Chapter::Cargo, 1) if mission.has(Drain) => {
                "Вода ушла. Иди за стрелкой к нижним воротам и нажми E."
            }
            (Chapter::Cargo, 1 | 2) if self.is_party_lost(mission) => {
                if mission.braked {
                    "Сани стоят на тормозе. Вернись к ним и нажми E."
                } else {
                    "Сани отстали. Вернись к ним — они поедут за тобой."
                }
            }
            (Chapter::Snow, 2) if !mission.has(Home) && self.is_party_lost(mission) => {
                "Котики отстали. Вернись к ним — они пойдут за тобой."
            }
            (Chapter::Launch, _) if mission.trial.is_some() => {
                "Тень рядом! Щёлкай по ней — бей лапой. Импульс (Q) её оглушит."
            }
            (Chapter::Launch, 2) => return self.arc_hint(),
            (Chapter::Launch, 3) if self.place_in_room(Fixture::Button).is_some() => {
                match &self.voyage {
                    voyage if voyage.countdown.is_some() => "Отсчёт уже идёт!",
                    voyage if voyage.flight.is_some() => "Дождись посадки",
                    _ if mission.is_fueled() => "Жми красную кнопку!",
                    _ => return None,
                }
            }
            (Chapter::Radio, 1) => return self.mirror_hint(mission).map(Into::into),
            (Chapter::Mine, _) => self.mine_hint(mission)?,
            (letter, _) if letter.letter().is_some() => return self.letter_hint(mission),
            _ => return None,
        };
        Some(words.into())
    }

    /// Рядом с двором, где пора крутить зеркала.
    fn mirror_hint(&self, mission: &Mission) -> Option<&'static str> {
        let is_near = |&station: &Station| {
            let at = mission.place(station);
            at.is_some_and(|at| self.hero.position.distance_to(at) < YARD)
        };
        // Без луча зеркала не настроить, а выключить горелку просто: E у неё нажимают, чтобы посмотреть.
        let turn = |station: Station| {
            let burner = mission.cell_of(station).map(base::burner);
            let burner = burner.and_then(|cell| self.building_at(cell));
            let is_dark = burner.is_some_and(|i| !self.burns(i));
            if is_dark {
                DARK
            } else {
                TURN
            }
        };
        if !mission.is_done(&[Eaves, Workshop]) {
            return [Eaves, Workshop].into_iter().find(is_near).map(turn);
        }
        let is_time = mission.has(Forge) && !mission.has(Receive);
        let socket = mission
            .cell_of(Receive)
            .filter(|_| is_time && is_near(&Receive))?;
        Some(if self.building_at(socket).is_some() {
            turn(Receive)
        } else {
            "Возьми своё зеркало в лапу и поставь на пустое место у метки."
        })
    }

    /// Какие цвета сейчас горят, а какие ждут в выключенных горелках.
    fn flames(&self) -> (u8, u8) {
        let (mut lit, mut asleep) = (0, 0);
        for (i, building) in self.buildings.iter().enumerate() {
            let Work::Burner(burner) = &building.work else {
                continue;
            };
            if building.kind != Kind::Burner {
                continue;
            } else if self.burns(i) {
                lit |= burner.color;
            } else if burner.left > 0.0 && burner.color != 0 {
                asleep |= burner.color;
            } else {
                asleep |= burner.fuel.first().map_or(0, |stack| flame(stack.item));
            }
        }
        (lit, asleep)
    }

    /// Что для этой задачи нужно в лапе.
    pub(in crate::world) fn story_paw(&self, task: &[Station]) -> Option<Item> {
        match task {
            // Зеркало ставят в пустое место у метки, а потом его только крутят.
            [Receive] => {
                let socket = self.mission.as_ref()?.cell_of(Receive)?;
                self.building_at(socket).is_none().then_some(Item::MIRROR)
            }
            [Defend] => {
                let mut walls = [Item::STEEL_WALL, Item::LAMP].into_iter();
                walls.find(|&item| self.bag.count_of(item) > 0)
            }
            [Arcs] => self.arc_fuel(),
            [Rope] => Some(Item::CABLE),
            [Cage] => Some(Item::GONDOLA),
            [Torch] => Some(Item::FLASHLIGHT),
            _ => None,
        }
    }

    /// Что для этой задачи делают в рюкзаке и есть из чего: рецепт откроет карточка.
    pub(in crate::world) fn story_craft(&self, task: &[Station]) -> Option<Item> {
        const INGOTS: u32 = 2;
        const ORE: u32 = 2;
        let count = |item: Item| self.bag.count_of(item);
        let ingots = count(Item::COPPER_INGOT);
        let has_copper = ingots + count(Item::COPPER_ORE) / ORE >= INGOTS;
        let is_time = task == [Forge] && has_copper && count(Item::GLASS) > 0;
        is_time.then_some(if ingots < INGOTS {
            Item::COPPER_INGOT
        } else {
            Item::MIRROR
        })
    }

    /// Рисунок для карточки и стрелки: о чём дело, видно и без слов. Вместо вещи бывает конверт. В Godot почти у всех дел
    /// один рисунок — фонарь.
    pub(in crate::world) fn story_picture(&self, task: &[Station]) -> Option<Picture> {
        let cargo = self.mission.as_ref()?.cargo;
        let item = match task.first()? {
            Vine | Card | Crew | Manifest | Order => return Some(Picture::Letter),
            Table => Item::PIE,
            Shutter => Item::DOOR,
            Puddle | Drain => Item::BUCKET_WATER,
            Roof | Creek | Scope | Tracks | Lens | West | East => Item::LENS,
            Loft | Timber | Bridge => Item::PLANKS,
            Glass => Item::GLASS,
            Probe | Call | Pipe | Reply => Item::SIGNAL_LAMP,
            Eaves | Workshop | Receive | Forge => Item::MIRROR,
            Fault | Coal | Fuel | Tisha | Stove => Item::COAL,
            Sled => Item::SLED,
            Gate => Item::LEVER,
            Unload | Kit | Hull | Crate => Item::CHEST,
            Shield | Trial => Item::SIREN,
            Defend => Item::STEEL_WALL,
            Arcs => Item::RAINBOW_CORE,
            Land => Item::FIREWORK,
            Prints => Item::SNOW,
            Iva => Item::FLOWER,
            Cross1 | Cross2 => match cargo {
                Cargo::Bridge => Item::PLANKS,
                Cargo::Light => Item::LAMP,
            },
            Ember => Item::EMBER,
            Home => Item::CAT_BED,
            Stair | Ridge | Beacon => Item::PHAROS,
            Wake => Item::CAT_BED,
            Hark => Item::SIREN,
            Drift => Item::SNOW,
            Lid => Item::PYLON,
            Rope => Item::CABLE,
            Cage | Depth | Rise => Item::GONDOLA,
            Torch => Item::FLASHLIGHT,
            Wick => Item::EMBER,
            Rubble => Item::STONE,
            Wall => Item::LIGHT_BUD,
            Bell => Item::GARLAND,
            Tower => Item::PHAROS,
            Lantern => Item::EMBER,
            Flash => Item::SIGNAL_LAMP,
            Glint => Item::LIGHT_BUD,
            Crust => Item::SNOW,
            Herbs => Item::FLOWER,
            Kettle | Sip => Item::CAULDRON,
            Mirror => Item::BALL,
            Riddle => Item::MUSHROOM,
            HouseOne | HouseTwo | HouseThree => Item::ROOF,
            Plate => Item::PLANKS,
            Gust | Cloud | Crest => Item::FEATHER,
            Vista | Ears => Item::LENS,
            Descend => Item::EMBER,
            Shell | Ear | Shout => Item::RAINBOW_CORE,
            Litter => Item::BALL,
            Breath | Yawn | Nest | Lull | Fur => Item::CAT_BED,
            Pit => Item::CLAW_PICK,
            Hush => Item::SIREN,
            Ryzh => return None,
        };
        Some(Picture::Thing(item))
    }

    /// Подбирают ли сейчас цвета для дуг у ядра.
    pub(in crate::world) fn tunes_arcs(&self) -> bool {
        let mission = self.running();
        mission.is_some_and(|mission| (mission.chapter, mission.stage) == (Chapter::Launch, 2))
    }

    /// Топливо для следующей дуги, которым ещё не заправлена ни одна горелка.
    pub(in crate::world) fn arc_fuel(&self) -> Option<Item> {
        let arc = self.rainbow.next_arc().filter(|_| self.tunes_arcs())?;
        let (lit, asleep) = self.flames();
        let lacks = |color: u8| ARCS[arc] & color != 0 && (lit | asleep) & color == 0;
        let mut flames = FLAMES.into_iter().filter(|&(color, ..)| lacks(color));
        flames.next().map(|(_, fuel, _)| fuel)
    }

    /// Какую дугу зажигать следующей и что для этого сделать с горелками.
    fn arc_hint(&self) -> Option<String> {
        let (arc, (lit, asleep)) = (self.rainbow.next_arc()?, self.flames());
        let mut steps = Vec::new();
        let mut switches = false;
        let wanted = |color: u8| ARCS[arc] & color != 0;
        for (color, _, [on, fill, _]) in FLAMES {
            if wanted(color) && lit & color == 0 {
                let is_asleep = asleep & color != 0;
                switches |= is_asleep;
                steps.push(if is_asleep { on } else { fill });
            }
        }
        for (color, _, [.., off]) in FLAMES {
            if lit & color != 0 && !wanted(color) {
                switches = true;
                steps.push(off);
            }
        }
        let name = ARC_NAMES[arc];
        if steps.is_empty() {
            return Some(format!("{name}: свет уже идёт к ядру!"));
        }
        // Рубильник здесь слушается любой лапы, лишь бы в ней не было топлива (`stoke`).
        let how = if switches { " (E)" } else { "" };
        Some(format!("{name}: {}{how}.", steps.join(", ")))
    }
}
