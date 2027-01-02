//! Новичок, который ходит, копает и лазает сам, а что делать, узнаёт только с карточки «Сейчас». Слова её он понимает так же,
//! как ребёнок: «Накопай» — копать там, куда показывает стрелка, «Поставь» — поставить в рамку, остальное — нажать E.
use super::road::{holds, is_solid, Place, Road, Step};
use mur_glitch_core::{
    body::{cell_of, center},
    catalog::{Item, Tile},
    craft::Line,
    hero::{Hurt, Keys},
    math::Vec2,
    paws::{Hands, REACH},
    skills::Skills,
    terrain::Biome,
    world::{Card, Command, FairRule, GameWorld, Heading, Input, Player, Purse, Slot, STEP},
    worldgen::Cell,
};
use std::collections::VecDeque;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: true,
};
/// Одна минута, секунды.
pub const MINUTE: f64 = 60.;
/// Столько секунд он ищет дорогу сам. Не нашёл — идёт дальше уже с места: проверяем не лапы, а карточку.
const LOST: f64 = 45.;
/// Столько секунд держится одного шага дороги и столько не ищет новую, если не нашёл.
const TRIES: f64 = 5.;
const RESTS: f64 = 4.;
/// Столько раз подряд пробует то, о чём просят, а карточка всё говорит то же.
const PUZZLED: u32 = 40;
/// Так близко он подбирает вещи и дерётся.
const LITTER: f64 = 90.;
const FIGHT: f64 = 60.;

/// Что случилось с новичком и на какой секунде игры.
#[derive(Clone, Debug, PartialEq)]
pub enum Beat {
    /// Карточка заговорила о новом деле: ради чего и что сделать.
    Card(String, String),
    /// Строка в ленте.
    Said(String),
    Heading(Heading),
    Fell(Option<Hurt>),
    /// Не нашёл дороги к этой клетке.
    Lost(Place),
    /// Сделал, что просят, а карточка просит снова.
    Puzzled(String),
}

pub struct Kid {
    pub world: GameWorld,
    pub diary: Vec<(f64, Beat)>,
    /// Последнее дело, его счёт и сколько раз он за него брался.
    deed: (String, String),
    count: u32,
    tries: u32,
    headings: usize,
    deaths: i64,
    /// Куда он идёт, сколько оставалось, когда был ближе всего, и сколько секунд ближе не становится.
    goal: Option<Vec2>,
    best: f64,
    stale: f64,
    /// Дорога, сколько секунд он на нынешнем шаге и до какого времени новой не ищет.
    road: VecDeque<Step>,
    spent: f64,
    rests: f64,
}

impl Kid {
    pub fn new(seed: i64, land: Biome) -> Self {
        let mut world = GameWorld::new(seed, land, PLAYER);
        world.sower.nick = "Мура".into();
        world.give_kit();
        world.set_fair_rule(FairRule::Fair);
        let purse = Purse {
            fish: Some(20),
            ..Purse::default()
        };
        world.take_purse(purse, 42);
        Self {
            world,
            diary: Vec::new(),
            deed: Default::default(),
            count: 0,
            tries: 0,
            headings: 0,
            deaths: 0,
            goal: None,
            best: f64::MAX,
            stale: 0.,
            road: VecDeque::new(),
            spent: 0.,
            rests: 0.,
        }
    }

    pub fn now(&self) -> f64 {
        self.world.clock.seconds
    }

    /// Играть до этой минуты или пока не случится то, чего ждали.
    pub fn play(&mut self, minutes: f64, is_over: impl Fn(&GameWorld) -> bool) {
        while self.now() < minutes * MINUTE && !is_over(&self.world) {
            self.obey();
        }
    }

    /// На какой минуте это случилось в первый раз.
    pub fn minute(&self, what: impl Fn(&Beat) -> bool) -> Option<f64> {
        let first = self.diary.iter().find(|(_, beat)| what(beat));
        first.map(|(at, _)| at / MINUTE)
    }

    pub fn count(&self, what: impl Fn(&Beat) -> bool) -> usize {
        self.diary.iter().filter(|(_, beat)| what(beat)).count()
    }

    fn here(&self) -> Vec2 {
        self.world.hero.position
    }

    fn write(&mut self, beat: Beat) {
        self.diary.push((self.now(), beat));
    }

    // ------------------------------------------------------------------ ЛАПЫ

    fn act(&mut self, input: Input, seconds: f64) {
        for _ in 0..(seconds / STEP).round().max(1.) as usize {
            self.world.play(input);
            for line in std::mem::take(&mut self.world.said) {
                self.write(Beat::Said(line));
            }
            if self.world.deaths != self.deaths {
                self.deaths = self.world.deaths;
                self.write(Beat::Fell(self.world.hero.hurt));
            }
            let headings = self.world.story_headings().unwrap_or_default();
            for heading in headings.iter().skip(self.headings) {
                self.write(Beat::Heading(*heading));
            }
            self.headings = self.headings.max(headings.len());
        }
    }

    fn wait(&mut self, seconds: f64) {
        self.act(Input::default(), seconds);
    }

    fn hands(&mut self, at: Vec2, dig: bool, place: bool, seconds: f64) {
        let input = Input {
            hands: Hands { at, dig, place },
            ..Input::default()
        };
        self.act(input, seconds);
    }

    /// Показать на эту точку и столько секунд держать E.
    fn hold(&mut self, at: Vec2, seconds: f64) {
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
        self.act(input, seconds);
        self.wait(0.5);
    }

    fn order(&mut self, command: Command) {
        self.world.fulfil(command);
        self.wait(1.);
    }

    /// Открыть сундук, сделать в нём дело и закрыть.
    fn in_chest(&mut self, chest: Cell, command: Command) {
        self.world.fulfil(Command::OpenBag(Some(chest)));
        self.world.fulfil(command);
        self.world.fulfil(Command::CloseBag);
        self.wait(1.);
    }

    // ------------------------------------------------------------------ ДОРОГА

    /// Немного пройти к этой точке.
    fn walk(&mut self, at: Vec2) {
        if self.goal.is_none_or(|goal| goal.distance_to(at) > 8.) {
            (self.goal, self.best, self.stale) = (Some(at), f64::MAX, 0.);
            (self.rests, self.road) = (0., VecDeque::new());
        }
        let started = self.now();
        let (here, cell) = (self.here(), cell_of(self.here()));
        let away = here.distance_to(at);
        if away < self.best - 6. {
            (self.best, self.stale) = (away, 0.);
        }
        // Пройденное — с плеч, а сорвался или унесло — дорога новая.
        if let Some(done) = self.road.iter().rposition(|step| step.to == cell) {
            self.road.drain(..=done);
            self.spent = 0.;
        }
        let hero = &self.world.hero;
        let is_steady = hero.on_ground || hero.climbing;
        if is_steady && self.road.front().is_some_and(|step| is_off(step, cell)) {
            (self.rests, self.road) = (0., VecDeque::new());
        }
        let is_over = self.road.is_empty() || self.spent > TRIES;
        if is_over && started >= self.rests {
            let road = Road::new(&self.world).find(cell, cell_of(at));
            self.road = road.unwrap_or_default();
            self.spent = 0.;
            if self.road.is_empty() {
                self.rests = started + RESTS;
            }
        }
        match self.road.front().cloned() {
            // Дороги нет, или он уже рядом: прямо к цели.
            None => self.lean(at, 0, 0.25),
            Some(step) => {
                let mut walls = step.digs.iter().copied();
                match walls.find(|&cell| is_solid(&self.world, cell)) {
                    Some(wall) => self.hands(center(wall), true, false, 0.1),
                    None => self.lean(center(step.to), step.side, 0.05),
                }
            }
        }
        let took = self.now() - started;
        self.spent += took;
        self.stale += took;
        if self.stale >= LOST {
            self.write(Beat::Lost(cell_of(at)));
            self.world.hero.teleport(at.offset(0., -3.));
            self.goal = None;
        }
    }

    /// Держать клавиши к этой точке: бежать вбок, прыгать вверх, лезть по лиане, а со `side` — по стене с этой стороны.
    fn lean(&mut self, at: Vec2, side: i32, seconds: f64) {
        let here = self.here();
        let (aside, down) = (at.x() - here.x(), at.y() - here.y());
        let (x, y) = cell_of(here);
        let way = aside.signum() as i32;
        let hangs = aside.abs() < 8. && holds(&self.world, (x, y));
        let is_level = down < 12.;
        // Упёрся — выступ ещё выше лап. И яма впереди.
        let is_blocked = aside.abs() > 3. && is_level && self.world.hero.velocity.x().abs() < 1.;
        let gap = aside.abs() > 20. && is_level && !is_solid(&self.world, (x + way, y + 1));
        // В узкую яму проваливаются, встав ровно над ней: последние точки — по шажку.
        let slack = if down > 8. { 1. } else { 3. };
        let seconds = if side == 0 && aside.abs() < 6. {
            STEP
        } else {
            seconds
        };
        // Прыжок отпускают, чтобы прыгнуть снова.
        let rises = self.now() % 0.6 < 0.5;
        let keys = Keys {
            left: side < 0 || side == 0 && aside < -slack,
            right: side > 0 || side == 0 && aside > slack,
            up: hangs && down < -6.,
            down: hangs && down > 6.,
            jump: rises && (side != 0 || down < -4. || gap || is_blocked),
            ..Keys::default()
        };
        let input = Input {
            keys,
            ..Input::default()
        };
        self.act(input, seconds);
    }

    // ------------------------------------------------------------------ ГЛАЗА

    fn look(&mut self) -> Option<Card> {
        let card = self.world.now(false)?;
        let deed = (card.title.clone(), card.text.clone());
        if deed != self.deed {
            self.write(Beat::Card(deed.0.clone(), deed.1.clone()));
            (self.deed, self.tries) = (deed, 0);
        } else if card.have != self.count {
            self.tries = 0;
        }
        self.count = card.have;
        Some(card)
    }

    /// Враг, до которого достаёт лапа.
    fn foe(&self) -> Option<Vec2> {
        let world = &self.world;
        let shades = world.phantoms.iter().map(|shade| shade.position);
        let foes = shades.chain(world.ninjas.iter().map(|ninja| ninja.position));
        nearest(foes, self.here(), FIGHT)
    }

    /// Вещь, что лежит рядом и влезет в рюкзак. Своё, брошенное, он не подбирает.
    fn litter(&self) -> Option<Vec2> {
        let (bag, catalog) = (&self.world.bag, &self.world.catalog);
        let fits = |item: Item| {
            let most = u32::from(catalog.item(item).stack);
            let mut slots = bag.slots.iter().take(bag.open());
            slots.any(|slot| slot.is_empty() || slot.item == item && slot.count < most)
        };
        let drops = self.world.drops.list.iter().filter(|drop| {
            let lies = drop.delay <= 0. && drop.grounded && !drop.thrown;
            lies && fits(drop.stack.item)
        });
        nearest(drops.map(|drop| drop.position), self.here(), LITTER)
    }

    /// Просят накопать, а стрелки нет: ближняя клетка, из которой выпадет такая вещь. А сказано, с какой глубины искать, —
    /// прямо вниз.
    fn soil(&self, card: &Card) -> Option<Vec2> {
        let detail = card.detail.to_lowercase();
        if !format!("{} {detail}", card.text).contains("опай") && !detail.contains("с глубины")
        {
            return None;
        }
        let (x, y) = cell_of(self.here());
        let gives = |&(x, y): &Place| {
            let tile = Tile(self.world.cells.tile(x, y));
            let is_free = tile != Tile::AIR && !self.world.land.is_protected(x, y);
            is_free && self.world.catalog.drop(tile) == card.icon
        };
        let around = (-12..=12).flat_map(|down| (-20..=20).map(move |right| (right, down)));
        let cells = around
            .map(|(right, down)| (x + right, y + down))
            .filter(gives);
        let seen = cells.min_by_key(|&(right, down)| (right - x).abs() + 2 * (down - y).abs());
        let deeper = detail.contains("с глубины").then_some((x, y + 6));
        seen.or(deeper).map(center)
    }

    // ------------------------------------------------------------------ ДЕЛА

    fn obey(&mut self) {
        let card = self.look();
        if let Some(foe) = self.foe() {
            return self.hands(foe, true, false, 0.25);
        } else if let Some(at) = self.litter() {
            return self.walk(at);
        }
        let Some(card) = card else {
            return self.wait(1.);
        };
        if let Some(item) = card.make {
            return self.make(item);
        }
        let Some(at) = card.at.or_else(|| self.soil(&card)) else {
            return self.wait(1.);
        };
        let begins = |words: &[&str]| words.iter().any(|word| card.text.starts_with(word));
        let tells = |words: &[&str]| words.iter().any(|word| card.detail.contains(word));
        let (x, y) = cell_of(at);
        let cell = Cell { x, y };
        let fells = begins(&["Сруби", "Зажми", "Собери брёвна"]) || tells(&["Сруби"]);
        let stored = tells(&["Лежит в твоём сундуке"]);
        let digs = !stored
            && (begins(&["Накопай", "Добудь"])
                || tells(&["Копай", "копай", "Жила уже видна", "с глубины"]));
        let puts = begins(&["Поставь", "Посади"]) && card.paw.is_some();
        let near = if digs || puts { REACH - 24. } else { 30. };
        if self.here().distance_to(at) > near {
            return self.walk(at);
        }
        self.tries += 1;
        if self.tries == PUZZLED {
            let (deed, reply) = (self.world.target(cell), self.world.reply);
            let stands = cell_of(self.here());
            self.write(Beat::Puzzled(format!(
                "{}: {} | котик {stands:?}, цель {cell:?}, E достаётся {deed:?}, ответ {reply:?}",
                card.text, card.detail
            )));
        }
        if tells(&["Возьми в лапу камень"]) {
            let has = |item: &Item| self.world.bag.count_of(*item) > 0;
            let stone = [Item::STONE, Item::SCRAP].into_iter().find(has);
            self.feed(stone.unwrap_or(Item::STONE), at);
        } else if let Some(fruit) = self.world.asked_fruit(&card) {
            self.hold(fruit, STEP);
        } else if fells {
            self.hands(at, true, false, 0.5);
        } else if stored || begins(&["Возьми из сундука", "Возьми ядро из сундука"])
        {
            self.take_out(card.icon, cell);
        } else if begins(&["Неси груз", "Неси билет"]) {
            self.order(Command::StoreCargo { sent: false });
        } else if begins(&["Докупи"]) {
            self.order(Command::BuyCargo(card.icon));
        } else if card.send {
            self.in_chest(cell, Command::StoreCargo { sent: true });
        } else if begins(&["Построй котолёт", "Загрузи котолёт"]) {
            self.order(Command::BuildRocket);
            self.wait(4.);
        } else if tells(&["«Сложить всё»"]) {
            self.in_chest(cell, Command::FillChest);
        } else if begins(&["Освободи место"]) {
            self.throw_away(&card);
        } else if digs {
            if self.world.cells.tile(x, y) == Tile::AIR.0 {
                self.walk(at);
            } else {
                self.hands(at, true, false, 0.5);
            }
        } else if puts {
            self.put(card.paw.unwrap_or(card.icon), at);
        } else if begins(&["Положи"]) {
            self.feed(card.paw.unwrap_or(card.icon), at);
        } else {
            // У терминала E держат, у остального — нажимают.
            let holds = begins(&["Прочитай", "Найди кусочек"]) || self.tries % 4 == 3;
            self.hold(at, if holds { 2.5 } else { STEP });
        }
    }

    fn make(&mut self, item: Item) {
        let mut recipes = self.world.catalog.recipes().iter();
        match recipes.position(|recipe| recipe.out == item) {
            Some(number) => self.order(Command::Craft(Line::Recipe(number))),
            None => self.wait(1.),
        }
    }

    /// Поставить вещь в рамку, а сам он в рамке — сперва отойти.
    fn put(&mut self, item: Item, at: Vec2) {
        self.world.fulfil(Command::Grab(item));
        if self.here().distance_to(at) < 20. {
            let side = if self.tries.is_multiple_of(2) {
                40.
            } else {
                -40.
            };
            (0..8).for_each(|_| self.lean(at.offset(side, 0.), 0, 0.1));
        }
        self.hands(at, false, true, STEP);
        self.wait(0.4);
    }

    /// Взять вещь в лапку и нажать E.
    fn feed(&mut self, item: Item, at: Vec2) {
        self.world.fulfil(Command::Grab(item));
        self.hold(at, STEP);
    }

    fn take_out(&mut self, item: Item, cell: Cell) {
        let chest = self.world.building_at(cell);
        let chest = chest.and_then(|i| self.world.buildings[i].chest.as_ref());
        let slots = chest.iter().flat_map(|chest| &chest.slots);
        let slot = slots.into_iter().position(|slot| slot.item == item);
        match slot {
            Some(slot) => self.in_chest(cell, Command::Quick(Slot::Chest(slot))),
            // Вещь назвали словами: в сундуке лежит сырьё, а на рисунке то, что из него выйдет.
            None => self.in_chest(cell, Command::EmptyChest),
        }
    }

    /// Бросить лишнее: то, что назвала карточка, а молчит она — то, чего больше всего.
    fn throw_away(&mut self, card: &Card) {
        let named = self.world.spare().filter(|_| card.spare.is_some());
        let slots = self.world.bag.slots.iter().copied().enumerate();
        let other = slots.filter(|(_, slot)| slot.item != card.icon);
        let most = other.max_by_key(|(_, slot)| slot.count);
        let (slot, stack) = named.or(most).expect("рюкзак полон");
        self.order(Command::ThrowFrom(Slot::Bag(slot), stack.count));
    }
}

/// Не там ли котик, где его ждёт этот шаг.
fn is_off(step: &Step, (x, y): Place) -> bool {
    let [left, right] = [step.from.0.min(step.to.0), step.from.0.max(step.to.0)];
    let [top, bottom] = [step.from.1.min(step.to.1), step.from.1.max(step.to.1)];
    !(left - 1..=right + 1).contains(&x) || !(top - 3..=bottom + 1).contains(&y)
}

/// Ближайшая из этих точек, если она не дальше стольких.
fn nearest(places: impl Iterator<Item = Vec2>, here: Vec2, reach: f64) -> Option<Vec2> {
    let near = places.filter(|at| at.distance_to(here) < reach);
    near.min_by(|a, b| a.distance_to(here).total_cmp(&b.distance_to(here)))
}
