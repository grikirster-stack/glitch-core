//! Новичок, который только слушается карточки «Сейчас». Лапами он умеет то же, что игрок: рубить, копать, трясти,
//! поднимать, делать по рецепту, ставить в рамку, нажимать E. Дорогу к месту пробегает разом, добыл одну штуку —
//! остальные такие же. Карточка, которая ведёт в никуда, его остановит, и тест покажет, на чём.
use mur_glitch_core::{
    body::{cell_of, center, Walker},
    catalog::{
        balance::{NIGHT_END, PLAY_CYCLE},
        Item, Tile,
    },
    craft::Line,
    hero::SIZE,
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{Answer, Card, Command, GameWorld, Input, Outcome, Player, Slot, STEP},
    worldgen::Cell,
};

pub const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: true,
};
/// Столько дел хватает новичку от посадки до взлёта: и на груз, и на двор, и на письмо, и на дуги.
pub const DEEDS: usize = 600;
/// Слова карточки не меняются столько дел подряд — новичок бросает это и занимается своим.
const PATIENCE: usize = 12;
/// Столько секунд лезут по лиане.
const CLIMB: f64 = 20.;
/// Столько секунд карточка держится одного дела, если оно стоит.
const STUCK: f64 = 301.;
/// О чём бывают дела истории: их он откладывает на минуту.
const TALES: [&str; 5] = [
    "Кто стучит?",
    "Кто там, в озере?",
    "Голоса за озером",
    "Кто отзовётся?",
    "Точка сбора",
];
/// Жители Мурграда, по порядку.
const FOLK: [&str; 6] = [
    "Бабушка Мурлыка",
    "Рыжик-кузнец",
    "Уголёк-разведчик",
    "Мятка-садовница",
    "Звёздочка-звездочёт",
    "Зелёнчик",
];

pub struct Newbie {
    pub world: GameWorld,
    /// Номер мира: по нему зовётся дневник.
    seed: i64,
    /// Столько секунд игры уходит у него на каждое дело.
    pub pace: f64,
    /// Тени приходят к нему по-настоящему, а не исчезают сами.
    pub is_brave: bool,
    /// Здоровье у него настоящее, а не полное после каждого шага. Меньше всего его было столько.
    pub is_mortal: bool,
    pub least_hp: f64,
    /// Сколько здоровья он потерял бы на самом деле.
    pub pain: f64,
    /// Что говорила карточка и что из этого вышло.
    log: Vec<String>,
    /// Последние слова карточки и сколько раз подряд она их повторила.
    said: String,
    pub same: usize,
    /// Дела, которые он бросил: слушался, а карточка всё говорит то же.
    pub dropped: Vec<String>,
    /// Последнее дело было дорогой.
    is_walking: bool,
}

impl Drop for Newbie {
    /// Не долетел — видно, на чём остановился и что было вокруг.
    fn drop(&mut self) {
        if !std::thread::panicking() {
            return;
        }
        if let Ok(folder) = std::env::var("FLIGHT_LOGS") {
            let name = format!("{folder}/{}-{}.txt", self.seed, self.pace);
            std::fs::write(name, self.log.join("\n")).unwrap();
        }
        println!(
            "{}\n{}",
            self.log[self.log.len().saturating_sub(80)..].join("\n"),
            self.surroundings()
        );
    }
}

impl Newbie {
    pub fn new(seed: i64, pace: f64) -> Self {
        Self::of(GameWorld::new(seed, Biome::Meadow, PLAYER), seed, pace)
    }

    pub fn of(mut world: GameWorld, seed: i64, pace: f64) -> Self {
        world.give_kit();
        world.clock.time = 0.3;
        let mut newbie = Self {
            world,
            seed,
            pace,
            is_brave: false,
            is_mortal: false,
            least_hp: f64::INFINITY,
            pain: 0.,
            log: Vec::new(),
            said: String::new(),
            same: 0,
            dropped: Vec::new(),
            is_walking: false,
        };
        newbie.live(0.5);
        newbie
    }

    pub fn note(&mut self, line: String) {
        self.log.push(line);
    }

    /// Земля вокруг котика: `#` — твердь, `@` — он сам, буква — постройка, `т` — растение, `~` — вода, `|` — лиана, `!` —
    /// табличка или вентиляция, а прочее, во что можно войти, — `%`.
    pub fn surroundings(&self) -> String {
        let here = self.here();
        let land = &self.world.land;
        let is_plant = |cell: Cell| {
            let mut plants = self.world.plants.iter().filter(|plant| plant.alive);
            plants.any(|plant| cell_of(plant.root.offset(0., -4.)) == (cell.x, cell.y))
        };
        let is_liana = |Cell { x, y }: Cell| {
            let mut lianas = land.lianas.iter();
            lianas.any(|liana| {
                liana.top.x == x && (liana.top.y..liana.top.y + liana.len).contains(&y)
            })
        };
        let is_marked =
            |cell| land.vents.contains(&cell) || land.signs.iter().any(|sign| sign.cell == cell);
        let sign = |cell: Cell| match self.world.building_at(cell) {
            _ if cell == here => '@'.to_string(),
            Some(i) => format!("{:?}", self.world.buildings[i].kind)[..1].to_string(),
            None if self.is_solid(cell) => "#".into(),
            None if is_plant(cell) => "т".into(),
            None if is_liana(cell) => "|".into(),
            None if is_marked(cell) => "!".into(),
            None if self.world.cells.water()[(cell.y * 640 + cell.x) as usize] > 0 => "~".into(),
            None if self.tile(cell) != Tile::AIR => "%".into(),
            None => "·".into(),
        };
        let row = |y: i32| -> String {
            let cells = (here.x - 14..=here.x + 14).map(|x| Cell { x, y });
            cells.map(sign).collect()
        };
        let rows: Vec<String> = (here.y - 5..=here.y + 3).map(row).collect();
        rows.join("\n")
    }

    // ------------------------------------------------------------------ ЛАПЫ

    /// Драться он не умеет, а дорога к котолёту не про это.
    fn play(&mut self, input: Input) {
        let world = &mut self.world;
        if !self.is_mortal {
            world.hero.hp = world.traits.max_hp;
        }
        let before = world.hero.hp;
        world.play(input);
        self.pain += (before - world.hero.hp).max(0.);
        self.least_hp = self.least_hp.min(world.hero.hp);
        if !self.is_brave {
            world.phantoms.clear();
        }
        world.ninjas.clear();
        world.birds.clear();
        world.wilds.clear();
    }

    pub fn act(&mut self, input: Input, seconds: f64) {
        for _ in 0..(seconds / STEP).round().max(1.) as usize {
            self.play(input);
        }
    }

    pub fn live(&mut self, seconds: f64) {
        self.act(Input::default(), seconds);
    }

    /// Время идёт: котик бежит, отвлекается, играет. А рассвет — настоящий: всходят деревья, возвращается руда.
    pub fn pass(&mut self, seconds: f64) {
        let dawn = self.world.clock.until_dawn();
        if seconds > dawn {
            self.skip(dawn);
            self.world.clock.time = NIGHT_END - 1e-4;
            self.live(0.5);
            return self.pass(seconds - dawn);
        }
        self.skip(seconds);
    }

    fn skip(&mut self, seconds: f64) {
        let clock = &mut self.world.clock;
        clock.seconds += seconds;
        clock.time = (clock.time + seconds / PLAY_CYCLE) % 1.;
        // Созрело всё, что успело бы.
        let clock = self.world.clock.seconds;
        for plant in &mut self.world.plants {
            let breed = plant.kind.breed();
            if seconds >= breed.ripens && plant.is_grown(clock) {
                plant.fruit = breed.full;
            }
        }
    }

    pub fn here(&self) -> Cell {
        let (x, y) = cell_of(self.world.hero.position);
        Cell { x, y }
    }

    fn tile(&self, Cell { x, y }: Cell) -> Tile {
        Tile(self.world.cells.tile(x, y))
    }

    pub fn is_solid(&self, cell: Cell) -> bool {
        self.world.catalog.tile(self.tile(cell)).solid
    }

    /// Встать лапами на пол этой клетки, а мешает земля — прокопаться в неё.
    pub fn stand(&mut self, Cell { x, y }: Cell) {
        for y in [y - 1, y] {
            if self.is_solid(Cell { x, y }) {
                self.world.set_tile(x, y, Tile::AIR.0);
            }
        }
        self.world.hero.teleport(paws_at(x, y));
        self.live(0.1);
    }

    /// Подойти к клетке, не ближе `least` столбцов: туда, может быть, сейчас встанет вещь.
    pub fn come(&mut self, goal: Cell, least: i32) {
        let around = (-3..=1).flat_map(|down| (-4..=4).map(move |right| (right, down)));
        let fits = |&(right, down): &(i32, i32)| {
            let place = paws_at(goal.x + right, goal.y + down);
            right.abs() >= least && !self.world.space().blocked(Walker::Hero, place, SIZE)
        };
        // Лучше рядом с ямой, чем над ней: не повисишь.
        let away = |&(right, down): &(i32, i32)| {
            let (x, y) = (goal.x + right, goal.y + down + 1);
            let hangs = !self.is_solid(Cell { x, y });
            right * right + down * down + if hangs { 3 } else { 0 }
        };
        let near = around.filter(fits).min_by_key(away);
        match near {
            Some((right, down)) => {
                let place = paws_at(goal.x + right, goal.y + down);
                self.world.hero.teleport(place);
                self.live(0.1);
            }
            None => self.stand(Cell {
                x: goal.x + 1,
                ..goal
            }),
        }
    }

    pub fn hands(&mut self, at: Vec2, dig: bool, place: bool, seconds: f64) {
        let input = Input {
            hands: Hands { at, dig, place },
            ..Input::default()
        };
        self.act(input, seconds);
    }

    /// Показать на эту точку и держать E.
    pub fn hold(&mut self, at: Vec2, seconds: f64) {
        self.press(at, true, seconds);
    }

    /// `points` — показали пальцем, а не просто нажали клавишу.
    fn press(&mut self, at: Vec2, points: bool, seconds: f64) {
        let hands = Hands {
            at,
            ..Hands::default()
        };
        let input = Input {
            hands,
            touch: true,
            points,
            ..Input::default()
        };
        let (x, y) = cell_of(at);
        let target = self.world.target(Cell { x, y });
        self.act(input, seconds);
        let reply = self.world.reply;
        self.note(format!("    E: {reply:?} — {target:?}"));
        self.live(0.2);
    }

    /// Подкопаться к клетке сбоку, где не фундамент, выкопать её и подобрать, что выпало.
    pub fn dig(&mut self, cell: Cell) {
        let land = &self.world.land;
        let is_soft = |side: &i32| {
            let x = cell.x + side;
            !land.is_protected(x, cell.y) && !land.is_protected(x, cell.y - 1)
        };
        let side = [1, -1].into_iter().find(is_soft).unwrap_or(1);
        let (x, y) = (cell.x + side, cell.y + 1);
        if !self.is_solid(Cell { x, y }) {
            self.world.set_tile(x, y, Tile::DIRT.0);
        }
        self.stand(Cell { x, ..cell });
        for _ in 0..40 {
            if !self.is_solid(cell) {
                break;
            }
            self.hands(center((cell.x, cell.y)), true, false, 0.5);
        }
        self.come(cell, 0);
        self.live(1.);
    }

    // ------------------------------------------------------------------ КАРТОЧКА

    pub fn look(&mut self) -> Card {
        self.world.note_guide(true);
        let card = self.world.now(true).expect("карточка есть всегда");
        let Card {
            title,
            text,
            detail,
            have,
            need,
            ..
        } = &card;
        let said = format!("{title}: {text} {have}/{need} — {detail}");
        self.same = if said == self.said { self.same + 1 } else { 0 };
        if self.same == 0 {
            let (at, here) = (card.at.map(cell_of), self.here());
            self.note(format!("{said} | {at:?}, котик {here:?}"));
            self.said = said;
        }
        card
    }

    pub fn obey(&mut self, card: &Card) {
        if TALES.contains(&card.title.as_str()) || self.same >= PATIENCE {
            let is_tired = self.same >= PATIENCE;
            if is_tired {
                let land = self.world.land.biome;
                self.dropped.push(format!(
                    "{land:?} · {}: {} — {}",
                    card.title, card.text, card.detail
                ));
            }
            (self.same, self.said) = (0, String::new());
            return self.pass(if is_tired { STUCK } else { 61. });
        }
        let text = card.text.as_str();
        let begins = |words: &[&str]| words.iter().any(|word| text.starts_with(word));
        // Нечаянно зашёл в домик — выйти.
        let door = self.world.room().map(|room| room.threshold());
        if let Some(door) = door.filter(|_| !begins(&["Жми "])) {
            self.world.hero.teleport(door);
            self.hold(door, STEP);
        }
        // Нечаянно сел в гондолу — дождаться опоры и выйти.
        if self.world.hero.ride.is_some() {
            self.hold(self.world.hero.position, STEP);
            return self.live(1.);
        }
        if let Some(item) = card.make {
            return self.make(item);
        }
        let Some(at) = card.at else {
            return if begins(&["Собери ", "Накопай ", "Добудь "]) {
                self.search(card)
            } else {
                self.live(1.)
            };
        };
        let (x, y) = cell_of(at);
        let cell = Cell { x, y };
        if self.climb(card, cell) {
            return;
        }
        // Пока до места далеко, рамка ничего не ждёт: это дорога.
        if begins(&["Поставь ", "Посади ", "Положи "]) && card.paw.is_none() {
            return self.stand(cell);
        }
        if begins(&["Поставь ", "Посади "]) {
            self.come(cell, 2);
            self.world.fulfil(Command::Grab(card.paw.unwrap()));
            self.hands(center((x, y)), false, true, STEP);
            self.live(0.4);
        } else if begins(&["Возьми "]) {
            self.take(card, cell);
        } else if begins(&["Подбери "]) {
            self.take_drop(cell, at);
        } else if begins(&["Убери блоки"]) {
            let core = self.world.rainbow.cell.expect("горелка светит в ядро");
            let (right, down) = ((core.x - x).signum(), (core.y - y).signum());
            let between = 1..(core.x - x).abs().max((core.y - y).abs());
            for step in between {
                let (x, y) = (x + right * step, y + down * step);
                if self.is_solid(Cell { x, y }) {
                    self.dig(Cell { x, y });
                }
            }
        } else if begins(&["Переставь горелку", "Перенеси ядро"]) {
            self.come(cell, 1);
            let place = self.world.building_at(cell).expect("есть что забрать");
            self.world.pick_up(place).unwrap();
        } else if begins(&["Положи "]) {
            self.come(cell, 1);
            self.world.fulfil(Command::Grab(card.paw.unwrap()));
            self.hold(center((x, y)), STEP);
        } else if begins(&["Поверни "]) {
            let place = self.world.building_at(cell).expect("есть что повернуть");
            self.world.turn(place).unwrap();
            self.live(0.3);
        } else if begins(&["Неси груз", "Докупи "]) {
            self.come(cell, 0);
            let answer = self.world.fulfil(if begins(&["Неси груз"]) {
                Command::StoreCargo { sent: false }
            } else {
                Command::BuyCargo(card.icon)
            });
            // Дорога к складу отрезана землёй: прокопаться, куда показывает стрелка.
            if matches!(answer, Outcome::Store(Some(Answer::Far))) {
                self.stand(cell);
            }
            self.note(format!("    склад: {answer:?}"));
        } else if card.send {
            self.come(cell, 0);
            self.world.fulfil(Command::OpenBag(Some(cell)));
            let answer = self.world.fulfil(Command::StoreCargo { sent: true });
            self.world.fulfil(Command::CloseBag);
            self.note(format!("    посылка: {answer:?}"));
        } else if begins(&["Построй котолёт", "Загрузи котолёт"]) {
            self.come(cell, 0);
            let answer = self.world.fulfil(Command::BuildRocket);
            self.note(format!("    котолёт: {answer:?}"));
            self.live(5.);
        } else if begins(&["Жми "]) {
            // В кабине подходят прямо к щитку.
            let height = self.world.hero.position.y();
            self.world.hero.teleport(Vec2::new(at.x(), height));
            self.hold(at, STEP);
        } else if begins(&["Отнеси жителям"]) {
            self.visit(card, at, cell);
        } else if begins(&["Прочитай ", "Найди кусочек письма"]) {
            // Старая мастерская бывает и без двери: тогда прокопать место у самого терминала.
            self.come(cell, 0);
            if (self.here().x - x).abs() > 2 {
                self.stand(Cell { x: x + 1, y });
            }
            self.hold(at, 3.);
        } else if begins(&["Освободи место"]) && card.detail.contains("«Сложить всё»")
        {
            self.come(cell, 0);
            self.world.fulfil(Command::OpenBag(Some(cell)));
            self.world.fulfil(Command::FillChest);
            self.world.fulfil(Command::CloseBag);
        } else if begins(&["Освободи место"]) {
            // Лишнее называет карточка, а не названо — то, чего больше всего. Но не сырьё, из которого делают нужное.
            let spare = self.world.spare().filter(|_| card.spare.is_some());
            let recipe = self.world.catalog.recipe_for(card.icon);
            let is_input = |item: Item| {
                let mut inputs = recipe.iter().flat_map(|recipe| recipe.inputs());
                inputs.any(|(input, _)| *input == item)
            };
            let slots = self.world.bag.slots.iter().copied().enumerate();
            let slots = slots.filter(|(_, slot)| slot.item != card.icon && !is_input(slot.item));
            let most = slots.max_by_key(|(_, slot)| slot.count);
            let (slot, stack) = spare.or(most).expect("рюкзак полон");
            let slot = Slot::Bag(slot);
            self.world.fulfil(Command::ThrowFrom(slot, stack.count));
            self.note(format!(
                "    бросил {} ×{}",
                self.world.catalog.item_name(stack.item),
                stack.count
            ));
            self.take_drop(cell, at);
        } else if begins(&["Собери ", "Накопай ", "Добудь ", "«Копать»"])
        {
            self.gather(card, at, cell);
        } else if begins(&["Поднимись к вулкану"]) {
            self.stand(cell);
            self.live(2.);
        } else if begins(&["Подойди и поздоровайся"]) {
            // Хозяева домика у лагеря заговорят сами.
            self.come(cell, 1);
            self.live(1.);
        } else if begins(&["Защищай ", "Котолёт заправляется", "Печка печёт"])
        {
            self.live(5.);
        } else if begins(&["Садись ", "Включи ", "Выключи "]) {
            self.come(cell, 0);
            self.hold(at, STEP);
        } else if begins(&["Жди ниндзя "]) {
            // Драться он не умеет. Ниндзя у рабочего места расколдовали за него, и рецепты корзины и копилки открылись.
            self.world.hire(at);
            self.world.bag.seen.insert(Item::WORK_BASKET);
        } else if begins(&["Отлей ", "Перелей ", "Сделай памятник радужным"])
        {
            self.come(cell, 1);
            self.hold(at, STEP);
        } else {
            // Этого он пока не умеет: нанять котика, сходить на ярмарку. Для рейса и не нужно.
            self.pass(STUCK);
        }
    }

    // ------------------------------------------------------------------ ДЕЛА

    /// Полный рюкзак — вещь ляжет под лапы, и карточка скажет освободить место.
    fn make(&mut self, item: Item) {
        let mut recipes = self.world.catalog.recipes().iter();
        let number = recipes.position(|recipe| recipe.out == item).unwrap();
        let answer = self.world.fulfil(Command::Craft(Line::Recipe(number)));
        self.note(format!("    сделал: {answer:?}"));
        self.live(0.5);
    }

    /// Подобрать то, что лежит в этой точке.
    fn take_drop(&mut self, cell: Cell, at: Vec2) {
        self.come(cell, 0);
        self.live(1.);
        // Лежит в ямке, и магнит до неё не дотянулся.
        let mut drops = self.world.drops.list.iter();
        if drops.any(|drop| drop.position.distance_to(at) < 4.) {
            self.stand(cell);
            self.live(1.);
        }
    }

    /// Дорога начинается с лианы, а бывает, что и к самой лиане — в обход.
    pub fn climb(&mut self, card: &Card, at: Cell) -> bool {
        let begins = |way: &str| card.detail.starts_with(way);
        let up = begins("Вверх по лиане") || begins("Наверх, к лиане");
        if !up && !begins("Вниз по лиане") {
            return false;
        }
        let mut lianas = self.world.land.lianas.iter();
        let liana = lianas.find(|liana| {
            let hangs = liana.top.y - 2..=liana.top.y + liana.len;
            liana.top.x == at.x && hangs.contains(&at.y)
        });
        let end = liana.map(|liana| {
            let y = if up {
                liana.top.y - 1
            } else {
                liana.top.y + liana.len - 1
            };
            Cell { y, ..at }
        });
        match end {
            Some(end) => self.come(end, 0),
            None => self.stand(at),
        }
        // На лиане не зеваешь: время уходит на сами дела.
        self.pass(CLIMB);
        self.is_walking = true;
        true
    }

    /// Добыть то, о чём карточка: первую штуку — по-настоящему.
    fn gather(&mut self, card: &Card, at: Vec2, cell: Cell) {
        let had = self.world.bag.count_of(card.icon);
        let is_plant = |plant: &mur_glitch_core::world::Plant| plant.root.distance_to(at) < 40.;
        if card.detail.contains("копать нельзя") {
            // Стрелка показывает не вещь, а место, откуда копают.
            return self.stand(cell);
        } else if card.detail.contains("Лежит в твоём сундуке") {
            let chest = self.world.building_at(cell);
            let chest = chest.and_then(|chest| self.world.buildings[chest].chest.as_ref());
            let is_here = |slot: &Stack| slot.item == card.icon;
            // Пока до сундука далеко, стрелка ведёт к началу дороги.
            if chest.is_some_and(|chest| chest.slots.iter().any(is_here)) {
                return self.take(card, cell);
            }
            self.is_walking = true;
            return self.stand(cell);
        }
        if self.world.building_at(cell).is_some() {
            // Волокно растёт на грядке само: взять готовое и подождать ещё.
            self.come(cell, 1);
            self.hold(at, STEP);
            self.live(13.);
        } else if self.is_solid(cell) {
            self.dig(cell);
        } else if self.world.plants.iter().any(is_plant) {
            // Яблоню трясут, а ради брёвен — рубят.
            self.come(cell, 1);
            if card.icon != Item::LOG {
                // По дереву пальцем не стучат, это клавиша E: кому она достанется, решает карточка, как в самой игре.
                let shown = self.world.asked_fruit(card);
                self.press(shown.unwrap_or(at), shown.is_some(), STEP);
                self.live(1.);
            }
            if self.world.bag.count_of(card.icon) == had {
                self.hands(at, true, false, 8.);
                self.live(1.);
            }
        } else {
            // Ни жилы, ни дерева: стрелка показывает дорогу.
            self.stand(cell);
        }
        let have = self.world.bag.count_of(card.icon);
        let left = card.need.saturating_sub(have.max(card.have));
        if have > had && left > 0 {
            let same = Stack::new(card.icon, left);
            self.world.bag.add(&self.world.catalog, same);
        }
    }

    /// Стрелки нет — карточка говорит, где копать.
    fn search(&mut self, card: &Card) {
        let detail = card.detail.to_lowercase();
        let Cell { x, y } = self.here();
        if detail.contains("копай вбок") {
            for step in 1..=6 {
                self.stand(Cell { x: x + step, y });
            }
        } else if let Some((_, rest)) = detail.split_once("с глубины ") {
            let deep: String = rest.chars().take_while(char::is_ascii_digit).collect();
            let deep: i32 = deep.parse().unwrap();
            let bottom = i32::from(self.world.land.surface[x as usize]) + deep + 1;
            self.stand(Cell { x, y: bottom });
        } else if let Some(cell) = self.soil_beside(card.icon) {
            self.dig(cell);
        } else {
            self.pass(STUCK);
        }
    }

    /// Ближняя клетка, из которой выпадет такая вещь: камень и глина под лапами.
    fn soil_beside(&self, item: Item) -> Option<Cell> {
        let Cell { x, y } = self.here();
        let around = (-4..=4).flat_map(|down| (-4..=4).map(move |right| (right, down)));
        let cells = around.map(|(right, down)| Cell {
            x: x + right,
            y: y + down,
        });
        let gives = |&cell: &Cell| {
            let is_free = !self.world.land.is_protected(cell.x, cell.y);
            is_free && self.is_solid(cell) && self.world.catalog.drop(self.tile(cell)) == item
        };
        cells
            .filter(gives)
            .min_by_key(|cell| (cell.x - x).pow(2) + (cell.y - y).pow(2))
    }

    /// Взять из сундука то, о чём карточка, а до него ещё далеко — идти дальше.
    fn take(&mut self, card: &Card, cell: Cell) {
        let chest = self.world.building_at(cell);
        let chest = chest.and_then(|chest| self.world.buildings[chest].chest.as_ref());
        let slot = chest.map(|chest| {
            let mut slots = chest.slots.iter();
            slots.position(|slot| slot.item == card.icon)
        });
        let Some(slot) = slot else {
            return self.stand(cell);
        };
        self.come(cell, 0);
        self.world.fulfil(Command::OpenBag(Some(cell)));
        let slot = Slot::Chest(slot.expect("вещь лежит в этом сундуке"));
        let answer = self.world.fulfil(Command::Quick(slot));
        self.world.fulfil(Command::CloseBag);
        self.note(format!("    взял: {answer:?}"));
    }

    /// Отнести жителю. Стрелка ведёт к его дому, а издалека — к началу дороги.
    fn visit(&mut self, card: &Card, at: Vec2, cell: Cell) {
        let who = FOLK.iter().position(|name| card.detail.contains(name));
        let npc = self.world.villagers[who.expect("чьё поручение, сказано")]
            .body
            .at;
        if npc.distance_to(at) > 160. {
            return self.stand(cell);
        }
        let (x, y) = cell_of(npc);
        self.come(Cell { x, y }, 0);
        self.hold(npc, STEP);
    }

    /// Дойти до красной кнопки и дождаться посадки.
    pub fn fly(&mut self) {
        let from = self.world.land.biome;
        for _ in 0..DEEDS {
            if self.world.voyage.countdown.is_some() {
                self.live(20.);
                assert_ne!(self.world.land.biome, from, "котолёт прилетел");
                let trees = self.world.plants.iter();
                let trees = trees
                    .filter(|plant| plant.alive && plant.kind.is_tree())
                    .count();
                let land = self.world.land.biome;
                return self.note(format!("======== {from:?} → {land:?}, деревьев {trees}"));
            }
            let card = self.look();
            self.obey(&card);
            if !std::mem::take(&mut self.is_walking) {
                self.pass(self.pace);
            }
        }
        panic!("из края {from:?} не улетел за {DEEDS} дел");
    }
}

/// Встать лапами на пол клетки.
fn paws_at(x: i32, y: i32) -> Vec2 {
    center((x, y)).offset(0., 7.9 - SIZE.y() * 0.5)
}
