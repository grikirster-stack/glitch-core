//! Склад, груз и котолёт (`Voyage.card` из scripts/world/voyage.gd): поставить доску и сундук,
//! собрать груз и отнести его, построить котолёт, заправить его дугами ядра и лететь.

use super::{apart, cell_at, farm::Main, light::arc_words, make::trunk, middle, Card, Picto, PART};
use crate::{
    catalog::Item,
    math::{floor, Vec2},
    room::Fixture,
    terrain::Biome,
    words::capital,
    world::{
        garden::CHOP_REACH,
        voyage::{flight::COUNTDOWN, siege::CORE, STORE},
        work::words::plural,
        GameWorld, Line, Port, Rocket, VolcanoPhase,
    },
    worldgen::{Cell, PlantKind},
};
use alloc::{format, string::String, vec::Vec};

/// На другую строку списка карточка перескочит, если нынешняя не росла столько секунд: под
/// землёй камень, уголь и руда идут вперемешку.
const HOLD: f64 = 8.0;
/// Груз не растёт столько секунд — пора нести готовое, даже если склад далеко.
const REMIND: f64 = 60.0;
/// Глубже стольких клеток котик ушёл за рудой, и от неё его не отзывают. Поднялся — ещё столько
/// секунд: у входа в пещеру глубина скачет с каждым прыжком.
const DEEP: i32 = 6;
const RISEN: f64 = 10.0;
/// Ядро стоит у котолёта: в счёте дела это дороже ядра в рюкзаке, и поставить его — шаг вперёд.
const CORE_PLACED: i32 = 2000;
/// Груз стоит столько секунд — предложить посылку за рыбок. Предложение висит минуту и вернётся
/// не раньше, чем через четыре.
const STILL: f64 = 120.0;
const OFFER: f64 = 60.0;
const AGAIN: f64 = 240.0;

/// Понёс груз — несёт до доски. Склад рядом, пока до него не дальше трёх его радиусов: котик прыгал на краю или срывался в
/// шахту под складом, и карточка гоняла его то за камнем, то назад. А полный рюкзак остаётся полным, пока в нём не больше
/// стольких пустых ячеек: по дороге наверх из него ставят ступеньки.
const KEEPS: i32 = 3 * STORE;
const LOOSE: usize = 2;

/// Почему котик несёт груз на склад.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Haul {
    /// Склад рядом, а в рюкзаке полная строка списка.
    Near,
    /// Рюкзак полон.
    Full,
}

/// Что карточка помнит о грузе.
#[derive(Debug)]
pub(super) struct Memory {
    /// Его послали с грузом к складу и ещё не отозвали.
    haul: Option<Haul>,
    /// Пока дуги ядра ждут, двор послал его под землю.
    yard: bool,
    /// Какую строку списка котик собирает и когда она выросла.
    goal: Option<Item>,
    grew: f64,
    /// Сколько чего было при прошлом взгляде и когда выросла хоть одна неполная строка.
    sums: Vec<(Item, u32)>,
    moved: f64,
    /// Когда котик в последний раз был глубоко.
    down: f64,
    /// Когда предложили посылку.
    offered: f64,
}

impl Default for Memory {
    fn default() -> Self {
        Self {
            haul: None,
            yard: false,
            goal: None,
            grew: f64::NEG_INFINITY,
            sums: Vec::new(),
            moved: 0.0,
            down: f64::NEG_INFINITY,
            offered: f64::NEG_INFINITY,
        }
    }
}

impl GameWorld {
    /// Первое знакомство с кратером. Карточка остаётся при извержении, но
    /// до конца фонтана советует переждать внизу.
    pub fn volcano_card(&self) -> Option<Card> {
        let v = self.land.volcano?;
        if !self.eruption.alive || self.is_workshop() || self.volcano_visited() {
            return None;
        }
        let detail = match self.eruption.phase {
            VolcanoPhase::Warn | VolcanoPhase::Erupt => {
                "извержение! подожди внизу, пока гора не затихнет"
            }
            _ => "лава в кратере жжётся — стой на краю",
        };
        let card = Card::new("Поднимись к вулкану", Item::OBSIDIAN, Some(middle(v.rim())));
        Some(card.titled("Адский край").told(detail))
    }

    /// Дело ради перелёта. `None` — перелёт ещё не начат или лететь некуда.
    pub(super) fn voyage_card(&mut self) -> Option<Card> {
        if self.rainbow.hold.is_some() {
            return None;
        }
        let to = self.course();
        let title = to.map_or("Котолёт".into(), |to| {
            format!("Котолёт → «{}»", self.port_name(to))
        });
        let title = if self.laps() {
            "Котолёт: облёт планеты".into()
        } else {
            title
        };
        // Котолёт, который построили здесь, улетел насовсем, и кто остался, тем ждать нечего.
        let is_seen = self.is_in_flight() || self.voyage.rocket.is_some();
        if self.voyage.flight.is_some() && is_seen {
            let card = Card::new("Котолёт в полёте", Item::STORAGE, None).drawn(Picto::Rocket);
            return Some(card.told("Дождись посадки").titled(&title));
        }
        // У некоторых дел название своё.
        let name = |card: Card| match card.title.as_str() {
            "" => card.titled(&title),
            _ => card,
        };
        if self.is_loaded() {
            return Some(name(self.rocket_card()));
        }
        if let Some(card) = self.home_card() {
            return Some(card);
        }
        if self.voyage.helped == 0 {
            if let Some(card) = self.volcano_card() {
                return Some(card);
            }
        }
        if let Some(further) = self.closed_land() {
            // Дальше пускают поручения жителей.
            let errand = self.next_errand()?;
            let done = self.voyage.helped as i32 * 1000 + errand.have as i32;
            let yard = if errand.is_ready() {
                None
            } else {
                self.beside_card(Main::Errands(further), done)
            };
            return Some(yard.unwrap_or_else(|| self.errand_card(&errand, further)));
        }
        let to = to?;
        let card = match self.voyage.board {
            Some(board) => self.store_card(board, to),
            None if self.is_store_due(to) => {
                let yard = self.yard_card();
                yard.unwrap_or_else(|| self.station_card(Item::STORAGE, middle(self.base_mark())))
            }
            None => return None,
        };
        Some(name(card))
    }

    /// Работник нужен, пока ниндзя рядом, схему котик уже строит, а на учёбу зовут раз в день: это не ждёт.
    fn home_card(&mut self) -> Option<Card> {
        let card = self.hire_card().or_else(|| self.ghost_card());
        card.or_else(|| self.early_card())
    }

    /// Заняты ли котики котолётом, а не сигналом. Память экрана тут ни при чём: ответ у всех один.
    pub(super) fn follows_voyage(&self) -> bool {
        let voyage = &self.voyage;
        if self.rainbow.hold.is_some() {
            return false;
        }
        let is_due = |to| voyage.board.is_some() || self.is_store_due(to);
        voyage.flight.is_some()
            || self.is_loaded()
            || self.closed_land().is_some()
            || self.course().is_some_and(is_due)
    }

    /// Следующий край, если туда ещё не пускают, а другого дела у котолёта нет.
    fn closed_land(&self) -> Option<Biome> {
        // С сервера в другой край не улететь, и открывать его незачем.
        if self.is_alone() {
            return None;
        }
        let voyage = &self.voyage;
        let further = self.further().filter(|&further| !self.can_fly(further));
        let is_free = voyage.target.is_none() && voyage.board.is_none();
        further.filter(|_| is_free || self.course().is_none())
    }

    /// Пора ли ставить доску склада. Старый мир, где собирали сигнал, сперва доводят до конца.
    fn is_store_due(&self, to: Port) -> bool {
        let voyage = &self.voyage;
        let built = voyage.rocket.is_some();
        let begun = built || voyage.flights > 0 || self.land.biome != Biome::Meadow;
        // Новых краёв не осталось, а обратно не зовут.
        let been = to.land().is_some_and(|to| voyage.visited.contains(&to));
        let back = !built && voyage.target.is_none() && been;
        (begun || self.leads_voyage()) && !back
    }

    // ------------------------------------------------------------------ КОТОЛЁТ

    /// Груз в трюме: заправить котолёт дугами ядра, отстоять ночь и лететь.
    pub(super) fn rocket_card(&mut self) -> Card {
        let core = Item::RAINBOW_CORE;
        let rocket = self.voyage.rocket.as_ref();
        let place = rocket.map_or(self.land.camp, |rocket| rocket.cell);
        let door = rocket.map_or(middle(place), Rocket::hatch);
        let card = |text: &str, detail| {
            let card = Card::new(text, Item::STORAGE, Some(door));
            card.drawn(Picto::Rocket).told(detail)
        };
        if let Some(left) = self.voyage.countdown {
            let (left, all) = (-floor(-left), COUNTDOWN as i32);
            let text = format!("Отсчёт: {left}…");
            // Стрелка к дверце звала того, кто уже в кабине, нажать E — и отсчёт обрывался.
            let is_ready = self.is_aboard(self.seated()) && !self.bell_only;
            let card = if is_ready {
                Card::new(text, Item::STORAGE, None).told("Держись крепче — летим!")
            } else {
                card(&text, "выскочить — отсчёт остановится")
            };
            return card.counted((all - left) as u32, all as u32);
        }
        if let Some(watch) = self.watch_rocket() {
            let card = Card::new(watch.text, core, Some(watch.at)).told(watch.detail);
            return card.counted(watch.have as u32, watch.need as u32);
        }
        let fuel = self.voyage.fuel();
        // На звезде и в новом мире двора нет: оттуда — только домой.
        let to = self.course().filter(|_| !self.is_beyond());
        if fuel >= 1.0 || self.needs_no_fuel() {
            return if !self.has_sky(place) {
                let card = Card::new("Освободи небо над котолётом", Item::NONE, Some(door));
                card.drawn(Picto::Rocket)
                    .told("Убери блоки над носом котолёта")
            } else if let Some((to, why)) = to.zip(self.shut_course()) {
                let (name, why) = (self.port_name(to), why.words());
                let detail = format!("мир «{name}» сейчас {why} · выбери другой на доске склада");
                Card::new("Рейса пока нет", Item::STORAGE, Some(door)).told(detail)
            } else if self.is_aboard(self.seated()) {
                let ready = card("Жми красную кнопку!", "все на борту").counted(1, 1);
                let button = self.place_in_room(Fixture::Button);
                Card {
                    at: button.or(ready.at),
                    ..ready
                }
            } else {
                // Друзья уже в кабине — ждут только его.
                let is_late = (0..self.players()).any(|who| self.is_aboard(who));
                let to = to.filter(|_| !is_late);
                let other = to.and_then(|to| self.waiting_card(to));
                other.unwrap_or_else(|| card("Садись в котолёт", "Войди через дверцу котолёта"))
            };
        }
        let near = self.rainbow.cell.filter(|_| self.voyage.siege.core);
        let arc = self.rainbow.next_arc();
        let step = near
            .zip(arc)
            .and_then(|(core, arc)| self.arc_card(core, arc));
        // Бак пуст, и никто не нападает: за кристаллом для дуг копают не один день, а дома это время
        // ждут первый работник, учёба и сам двор. Ведём к ним так же, как у склада, — но не посреди дуги.
        let step_near = near.zip(step.as_ref());
        let is_busy = step_near.is_some_and(|(core, step)| self.is_lighting(core, step));
        if !self.voyage.siege.fuels && !is_busy {
            let home = self.home_card();
            if let Some(card) = home.or_else(|| self.yard_by_arcs(to?)) {
                return card;
            }
        }
        let siege = &self.voyage.siege;
        let (have, need) = (siege.arcs, siege.need);
        let Some(cell) = near else {
            return self.core_card(door);
        };
        let card = |text, detail: String| {
            let card = Card::new(text, core, Some(middle(cell))).told(detail);
            card.counted(have, need)
        };
        let Some(arc) = arc else {
            let fort = self.voyage.fort_words();
            let detail = format!("дуг {have}/{need} · потом последняя ночь · {fort}");
            return card("Зажги дуги — заправка".into(), detail);
        };
        step.unwrap_or_else(|| {
            let [name, how] = arc_words(arc);
            let detail = if siege.fuels {
                let tank = (fuel * 100.0) as i32;
                format!("заправка {tank}% — пауза! · {how}")
            } else {
                format!("{how} · потом последняя ночь")
            };
            card(format!("Зажги {name} дугу"), detail)
        })
    }

    /// Двор, пока дуги стоят на месте. Из глубины не отзываем: там копают для них кристалл.
    fn yard_by_arcs(&mut self, to: Port) -> Option<Card> {
        // А послал вниз сам двор — пусть копает: у входа в шахту карточка меняла дело с каждым прыжком.
        let digs = self.focus.cargo.yard && !self.bell_only;
        let calls = digs || !self.is_in_mine(self.here(), DEEP);
        let done = self.arcs_done();
        let card = calls.then(|| self.beside_card(Main::Fuel(to), done));
        let card = card.flatten();
        self.focus.cargo.yard = card.as_ref().is_some_and(|card| self.leads_down(card));
        card
    }

    /// Ведёт ли это дело под землю.
    fn leads_down(&self, card: &Card) -> bool {
        match card.at {
            Some(at) => self.is_in_mine(cell_at(at), DEEP),
            None => card.text.starts_with("Добудь "),
        }
    }

    /// Сколько сделано ради дуг: сырьё на ядро, оно само, горелки, топливо и дуги, что уже горят.
    fn arcs_done(&self) -> i32 {
        let siege = &self.voyage.siege;
        let Some(core) = self.rainbow.cell.filter(|_| siege.core) else {
            return self.gathered(Item::RAINBOW_CORE);
        };
        let burners = self.arc_burners(core).len().min(2) as i32;
        let fuels = [Item::COAL, Item::COPPER_ORE, Item::CRYSTAL];
        let fuels = fuels.map(|fuel| self.bag.count_of(fuel).min(9));
        let packed = self.gathered(Item::BURNER).min(8) + fuels.iter().sum::<u32>() as i32;
        CORE_PLACED + 100 * siege.arcs as i32 + 30 * burners + packed
    }

    /// Ядра рядом с котолётом нет: перенести, поставить, взять из сундука или сделать.
    fn core_card(&self, door: Vec2) -> Card {
        let core = Item::RAINBOW_CORE;
        if let Some(cell) = self.rainbow.cell {
            let card = Card::new("Перенеси ядро к котолёту", core, Some(middle(cell)));
            let detail = format!("Забери ядро и поставь не дальше {CORE} клеток от котолёта");
            return card.told(detail);
        }
        if self.bag.count_of(core) > 0 {
            let fort = self.voyage.fort_words();
            let card = Card::new("Поставь ядро у котолёта", core, Some(door));
            return card.told(format!("Радужное ядро — не дальше {CORE} клеток · {fort}"));
        }
        if let Some(lost) = self.lost(core) {
            return lost;
        }
        if let Some(chest) = self.chest_with(core, self.hero.position) {
            let at = middle(self.buildings[chest].cell);
            let detail = format!("Потом поставь его у котолёта: не дальше {CORE} клеток");
            return Card::new("Возьми ядро из сундука", core, Some(at)).told(detail);
        }
        Card::craft("Сделай Радужное ядро", core)
    }

    // ------------------------------------------------------------------ СКЛАД

    /// Доска склада, а за ней сундук рядом с доской: сделать и поставить в точке `at`.
    fn station_card(&self, item: Item, at: Vec2) -> Card {
        Card {
            aim: Some(item),
            ..self.station_step(item, at)
        }
    }

    fn station_step(&self, item: Item, at: Vec2) -> Card {
        let board = item == Item::STORAGE;
        let either = |yes, no| if board { yes } else { no };
        if self.bag.count_of(item) > 0 {
            let text = either("Поставь доску склада", "Поставь сундук у доски");
            let detail = format!("Доска и сундук — в пределах {STORE} клеток");
            return Card::new(text, item, Some(at)).told(detail);
        }
        let ready = self.lost(item).or_else(|| self.chest_card(item, 1));
        if let Some(card) = ready {
            return card;
        }
        let (wood, metal) = (Item::LOG, Item::COPPER_INGOT);
        let (have, need) = (self.bag.count_of(wood), self.input(item, wood));
        if have < need {
            let stored = self.chest_card(wood, need - have);
            return stored
                .unwrap_or_else(|| self.wood_card())
                .counted(have, need);
        }
        let (have, need) = (self.bag.count_of(metal), self.input(item, metal));
        if have >= need {
            return Card::craft(either("Сделай доску склада", "Сделай сундук"), item);
        }
        if let Some(lost) = self.lost(metal) {
            return lost;
        }
        if let Some(stored) = self.chest_card(metal, need - have) {
            return stored.counted(have, need);
        }
        let each = self.input(metal, Item::COPPER_ORE);
        let (ore, all) = (self.bag.count_of(Item::COPPER_ORE), (need - have) * each);
        if ore >= each {
            return Card::craft("Сделай медный слиток", metal).counted(have, need);
        }
        let stored = self.chest_card(Item::COPPER_ORE, all - ore);
        let card = stored.unwrap_or_else(|| {
            let (ore, why) = (Item::COPPER_ORE, "Из руды сделай слитки для склада");
            // В Godot эта карточка никуда не вела: где медь и как глубоко, знала только строка о грузе.
            let (at, detail) = if self.bell_only {
                (None, why.into())
            } else {
                let how = capital(&self.ore_words(ore));
                (self.ore_at(ore), format!("{how} · {why}"))
            };
            self.gather(Card::new("Добудь медную руду", ore, at).told(detail))
        });
        card.counted(ore, all)
    }

    /// Сколько сырья уходит на одну такую вещь.
    pub(super) fn input(&self, item: Item, raw: Item) -> u32 {
        let recipe = self.catalog.recipe_for(item);
        let mut inputs = recipe.into_iter().flat_map(|recipe| recipe.inputs());
        let input = inputs.find(|(input, _)| *input == raw);
        input.map_or(0, |&(_, count)| count.into())
    }

    /// Срубить ближайшее дерево. Как рубить, говорят, пока котик не срубил первое.
    fn wood_card(&self) -> Card {
        let tree = self.near_tree().map(|tree| &self.plants[tree]);
        let mushroom = tree.is_some_and(|tree| tree.kind == PlantKind::Mushroom);
        let beside = tree.is_some_and(|tree| {
            let away = tree.root.distance_to(self.hero.position);
            self.chopped == 0 && away <= CHOP_REACH
        });
        let text = match (beside, self.focus.touch, mushroom) {
            (false, ..) => "Собери брёвна для склада",
            (true, true, false) => "«Копать» — держи палец на стволе",
            (true, true, true) => "«Копать» — держи палец на грибе",
            (true, false, false) => "Зажми левую кнопку мыши на стволе",
            (true, false, true) => "Зажми левую кнопку мыши на грибе",
        };
        let detail = if mushroom {
            "Сруби гигантский гриб и подбери брёвна"
        } else {
            "Сруби дерево и подбери брёвна"
        };
        if let Some(sow) = self.sow_card() {
            return sow;
        }
        let (detail, at) = self.treeless().unwrap_or((detail, tree.map(trunk)));
        self.gather(Card::new(text, Item::LOG, at).told(detail))
    }

    // ------------------------------------------------------------------ ГРУЗ

    /// Доска стоит: собрать груз на рейс, отнести его и строить котолёт.
    fn store_card(&mut self, board: Cell, to: Port) -> Card {
        let at = middle(board);
        if self.voyage.ready {
            let (main, text) = if self.voyage.rocket.is_some() {
                (Main::Load(to), "Загрузи котолёт у доски")
            } else {
                (Main::Build(to), "Построй котолёт у доски")
            };
            let yard = self.beside_card(main, 0);
            return yard.unwrap_or_else(|| {
                let card = Card::new(text, Item::STORAGE, Some(at)).counted(1, 1);
                card.told("Груз собран · открой доску склада")
            });
        }
        if self.store_chests().is_empty() {
            return self.station_card(Item::CHEST, at);
        }
        let is_port = self.is_port();
        let goal = if is_port { None } else { self.pick_cargo() };
        self.focus.cargo.haul = goal.and_then(|item| self.haul(board, item));
        if let Some(item) = goal.filter(|_| self.focus.cargo.haul.is_none()) {
            let lines = self.voyage.cargo.iter();
            let done: u32 = lines
                .map(|line| self.total_cargo(line).min(line.need))
                .sum();
            if let Some(card) = self.beside_card(Main::Cargo(to), done as i32) {
                return card;
            }
            let still = self.cargo_still();
            let idle = still >= REMIND;
            let sent = idle.then(|| self.send_card(board));
            if let Some(card) = sent.flatten() {
                return card;
            }
            // Полная строка лежит в рюкзаке, а сбор встал: к доске зовут и издалека.
            let mut lines = self.voyage.cargo.iter();
            let packed =
                lines.any(|line| line.short() > 0 && self.bag.count_of(line.item) >= line.short());
            if !(idle && packed) {
                let parcel = self.parcel_card(item, still, at);
                return parcel.unwrap_or_else(|| self.load_card(item));
            }
        } else if let Some(card) = self.send_card(board).filter(|_| !is_port) {
            return card;
        }
        let packed = self.packed_words(None);
        let item = self.missing_cargo();
        let detail = if packed.is_empty() {
            let line = self.cargo_line(item);
            let name = self.catalog.item_name(item);
            format!("В сундук · {name} {}/{}", line.have, line.need)
        } else if is_port {
            format!("В сундук · {packed}")
        } else {
            format!("Открой доску · {packed}")
        };
        // В порту котолёт уже готов, нужен только билет на него.
        let (text, counter) = if is_port {
            ("Неси билет в сундук порта", "Билет")
        } else {
            ("Неси груз на склад", "Груз")
        };
        let card = self.count_cargo_lines(Card::new(text, item, Some(at)).told(detail));
        Card { counter, ..card }
    }

    /// Считать на карточке, сколько строк списка уже на складе.
    fn count_cargo_lines(&self, card: Card) -> Card {
        let all = self.voyage.cargo.len().max(1);
        let card = card.counted(self.cargo_done() as u32, all as u32);
        Card {
            counter: "Груз",
            ..card
        }
    }

    fn cargo_line(&self, item: Item) -> Line {
        let mut lines = self.voyage.cargo.iter();
        let line = lines.find(|line| line.item == item).copied();
        line.unwrap_or(Line {
            item,
            need: 0,
            have: 0,
        })
    }

    /// Сколько ещё этой вещи ждёт склад.
    pub(super) fn short_cargo(&self, item: Item) -> u32 {
        self.cargo_line(item).short()
    }

    /// Первая вещь, которой на складе не хватает.
    fn missing_cargo(&self) -> Item {
        let mut lines = self.voyage.cargo.iter();
        let line = lines.find(|line| line.short() > 0);
        line.map_or(Item::STORAGE, |line| line.item)
    }

    /// Сколько строк закроется, если донести то, что в рюкзаке.
    fn covered_cargo(&self) -> usize {
        let lines = self.voyage.cargo.iter();
        let covered = lines.filter(|line| self.total_cargo(line) >= line.need);
        covered.count()
    }

    /// Груз на складе и в рюкзаке вместе.
    fn total_cargo(&self, line: &Line) -> u32 {
        line.have + self.bag.count_of(line.item)
    }

    /// Сколько этой вещи грузу ещё копать: её нет ни на складе, ни в рюкзаке, ни в своём сундуке
    /// (`Voyage.cargo_to_dig`). 0 — хватает или собирать нечего: склада нет, всё уже на нём или в трюме.
    pub(in crate::world) fn cargo_to_dig(&self, item: Item) -> u32 {
        let voyage = &self.voyage;
        if voyage.board.is_none() || voyage.ready || self.is_loaded() {
            return 0;
        }
        let line = self.cargo_line(item);
        let left = line.need.saturating_sub(self.total_cargo(&line));
        let chest = self.own_chest(item, left).map_or(0, |(_, count)| count);
        left.saturating_sub(chest)
    }

    /// Стоит ли постройка на складе.
    pub(super) fn is_stored(&self, cell: Cell) -> bool {
        let board = self.voyage.board;
        board.is_some_and(|board| apart(cell, board) <= STORE)
    }

    /// Какую строку списка собирать дальше. Карточка идёт за делом игрока: копает камень — считает
    /// камень. `None` — с рюкзаком хватает всего.
    fn pick_cargo(&mut self) -> Option<Item> {
        let now = self.clock.seconds;
        let lines: Vec<(Line, u32)> = {
            let lines = self.voyage.cargo.iter();
            lines.map(|line| (*line, self.total_cargo(line))).collect()
        };
        let board = self.voyage.board.unwrap_or(self.land.camp);
        let growing = self.growing_logs(board);
        let is_bed_busy = self.is_bed_growing();
        let memory = &mut self.focus.cargo;
        if memory.sums.is_empty() {
            memory.moved = now;
        }
        let (mut first, mut other, mut planted) = (None, None, None);
        for &(Line { item, need, .. }, total) in &lines {
            let mut known = memory.sums.iter();
            let was = known.find(|(known, _)| *known == item).map(|&(_, sum)| sum);
            let grown = was.is_some_and(|was| total > was);
            if grown && was.is_some_and(|was| was < need) {
                memory.moved = now;
            }
            if total >= need {
                continue;
            }
            // Посаженного у склада хватит, волокно растёт само — и ждать, пока вырастет, незачем. Грядку в Godot стерегли: карточка
            // звала к ней, пока не наберётся вся строка.
            let is_planted = item == Item::LOG && total + growing >= need;
            if is_planted || item == Item::SPORE_FIBER && is_bed_busy {
                planted = Some(item);
            } else {
                first = first.or(Some(item));
            }
            if grown && memory.goal == Some(item) {
                memory.grew = now;
            } else if grown {
                other = Some(item);
            }
        }
        memory.sums = lines.iter().map(|(line, sum)| (line.item, *sum)).collect();
        let first = first.or(planted);
        let held = now - memory.grew < HOLD;
        let lacking = memory.goal.is_some_and(|goal| {
            let mut lines = lines.iter();
            let short = lines.any(|(line, sum)| line.item == goal && *sum < line.need);
            short && (planted != Some(goal) || first == planted || held)
        });
        if other.is_some() && !(lacking && held) {
            (memory.goal, memory.grew) = (other, now);
        } else if !lacking {
            (memory.goal, memory.grew) = (first, f64::NEG_INFINITY);
        }
        memory.goal
    }

    /// Пора ли нести: у склада — если рюкзак закроет хоть одну строку, а где угодно — если он полон
    /// и в нём есть груз.
    fn haul(&self, board: Cell, item: Item) -> Option<Haul> {
        let before = self.focus.cargo.haul.filter(|_| !self.bell_only);
        let loose = self.bag.slots.iter().take(self.bag.open());
        let loose = loose.filter(|slot| slot.is_empty()).count();
        let full = self.is_full_for(item) || before == Some(Haul::Full) && loose <= LOOSE;
        let reach = if before == Some(Haul::Near) {
            KEEPS
        } else {
            STORE
        };
        let near = apart(self.here(), board) <= reach;
        let mut lines = self.voyage.cargo.iter().filter(|line| line.short() > 0);
        let due = lines.any(|line| {
            let count = self.bag.count_of(line.item);
            count > 0 && (full || count >= line.short())
        });
        let why = if full { Haul::Full } else { Haul::Near };
        (due && (near || full)).then_some(why)
    }

    /// Полон ли рюкзак для этой строки груза: тому, что на неё добывают сейчас, нет места, и разгрузиться рядом негде. В
    /// Godot хватало занятых ячеек: руда ещё ложилась в свою стопку, а карточка гоняла к доске с каждой по одной.
    fn is_full_for(&self, item: Item) -> bool {
        if self.bell_only || !self.bag.is_full() {
            return self.bag.is_full();
        }
        let line = self.cargo_line(item);
        let left = line.need.saturating_sub(self.total_cargo(&line));
        let next = self.next_piece(item, left);
        self.lacks_room(next) && self.unload_card(next).is_none()
    }

    /// Сколько секунд груз не растёт. Под землёй и сразу после подъёма — ноль.
    fn cargo_still(&mut self) -> f64 {
        let (now, here) = (self.clock.seconds, self.here());
        let deep = self.is_in_mine(here, DEEP);
        let memory = &mut self.focus.cargo;
        if deep {
            memory.down = now;
        }
        let risen = (0.0..RISEN).contains(&(now - memory.down));
        if risen {
            0.0
        } else {
            now - memory.moved
        }
    }

    /// Склад далеко, а рядом свой сундук, и вместе с рюкзаком он закроет строку списка: груз уедет
    /// на склад прямо из него.
    fn send_card(&self, board: Cell) -> Option<Card> {
        let (here, (_, near)) = (self.here(), PART);
        if apart(here, board) <= near {
            return None;
        }
        let away = |&i: &usize| apart(self.buildings[i].cell, here);
        let chests = (0..self.buildings.len()).filter(|i| away(i) <= near);
        let chest = chests.filter(|&i| self.closes_cargo(i)).min_by_key(away)?;
        let at = middle(self.buildings[chest].cell);
        let packed = self.packed_words(Some(chest));
        let card = Card::new("Отправь груз на склад", self.missing_cargo(), Some(at))
            .told(format!("Открой сундук: кнопка «Груз на склад» · {packed}"))
            .titled("Открой сундук — там жёлтая кнопка");
        Some(Card {
            send: true,
            ..self.count_cargo_lines(card)
        })
    }

    /// Груз давно не растёт, а рыбок на недостающее хватает.
    fn parcel_card(&mut self, item: Item, still: f64, at: Vec2) -> Option<Card> {
        let now = self.clock.seconds;
        let shown = now - self.focus.cargo.offered;
        if still < STILL || (OFFER..AGAIN).contains(&shown) {
            return None;
        }
        let price = self.parcel_price(item)?;
        if self.parcel_refusal(price).is_some() {
            return None;
        }
        if !(0.0..AGAIN).contains(&shown) {
            self.focus.cargo.offered = now;
        }
        let (name, count) = (self.catalog.item_name(item), self.parcel_size(item));
        let fish = plural(price.into(), ["рыбку", "рыбки", "рыбок"]);
        let detail = format!("{name} ×{count} за {price} {fish} · открой доску");
        let card = Card::new("Докупи груз за рыбки", item, Some(at)).told(detail);
        let (have, need) = (self.covered_cargo(), self.voyage.cargo.len());
        Some(Card {
            counter: "Груз",
            ..card.counted(have as u32, need as u32)
        })
    }

    /// Собрать одну строку списка. Считают её вместе с рюкзаком.
    fn load_card(&self, item: Item) -> Card {
        let line = self.cargo_line(item);
        let total = self.total_cargo(&line);
        let (covered, all) = (self.covered_cargo(), self.voyage.cargo.len());
        let count = format!("собрано {covered}/{all}");
        let text = format!("Собери груз · {}", self.catalog.item_name(item));
        let card = Card::new(text, item, None).counted(total, line.need);
        let left = line.need.saturating_sub(total);
        let Some((chest, stored)) = self.own_chest(item, left) else {
            return self.find(card, &[count], true);
        };
        let how = if self.sends_cargo(chest) {
            "там кнопка «Груз на склад»"
        } else {
            &count
        };
        let at = middle(self.buildings[chest].cell);
        let detail = format!("Лежит в твоём сундуке: {stored} · {how}");
        Card {
            at: Some(at),
            ..card.told(detail)
        }
    }
}
