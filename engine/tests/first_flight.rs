//! Новичок, который только слушается карточки «Сейчас»: от первого дерева через все края и домой. Лапами он умеет то же,
//! что игрок: рубить, копать, трясти, поднимать, делать по рецепту, ставить в рамку, нажимать E. Дорогу к месту пробегает
//! разом, добыл одну штуку — остальные такие же. Карточка, которая ведёт в никуда, его остановит, и тест покажет, на чём.
//! Историю так же проходит котик из tests/story.rs, а световую мастерскую — из tests/light_guide.rs.
use mur_glitch_core::{
    body::{cell_of, center, Walker},
    catalog::{
        balance::{NIGHT_END, PLAY_CYCLE},
        Item, Machine, Tile,
    },
    craft::Line,
    hero::SIZE,
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{Answer, Card, Command, GameWorld, Input, Outcome, Player, Purse, Slot, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: true,
};
/// Столько дел хватает новичку от посадки до взлёта: и на груз, и на двор, и на письмо, и на дуги.
const DEEDS: usize = 600;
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

struct Newbie {
    world: GameWorld,
    seed: i64,
    /// Столько секунд игры уходит у него на каждое дело.
    pace: f64,
    /// Что говорила карточка и что из этого вышло.
    log: Vec<String>,
    /// Последние слова карточки и сколько раз подряд она их повторила.
    said: String,
    same: usize,
    /// Дела, которые он бросил: слушался, а карточка всё говорит то же.
    dropped: Vec<String>,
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
    fn new(seed: i64, pace: f64) -> Self {
        let mut world = GameWorld::new(seed, Biome::Meadow, PLAYER);
        world.give_kit();
        world.clock.time = 0.3;
        let mut newbie = Self {
            world,
            seed,
            pace,
            log: Vec::new(),
            said: String::new(),
            same: 0,
            dropped: Vec::new(),
            is_walking: false,
        };
        newbie.live(0.5);
        newbie
    }

    fn note(&mut self, line: String) {
        self.log.push(line);
    }

    /// Земля вокруг котика: `#` — твердь, `@` — он сам, буква — постройка, `т` — растение, `~` — вода, `|` — лиана, `!` —
    /// табличка или вентиляция, а прочее, во что можно войти, — `%`.
    fn surroundings(&self) -> String {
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
        world.hero.hp = world.traits.max_hp;
        world.play(input);
        world.phantoms.clear();
        world.ninjas.clear();
        world.birds.clear();
        world.wilds.clear();
    }

    fn act(&mut self, input: Input, seconds: f64) {
        for _ in 0..(seconds / STEP).round().max(1.) as usize {
            self.play(input);
        }
    }

    fn live(&mut self, seconds: f64) {
        self.act(Input::default(), seconds);
    }

    /// Время идёт: котик бежит, отвлекается, играет. А рассвет — настоящий: всходят деревья, возвращается руда.
    fn pass(&mut self, seconds: f64) {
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

    fn here(&self) -> Cell {
        let (x, y) = cell_of(self.world.hero.position);
        Cell { x, y }
    }

    fn tile(&self, Cell { x, y }: Cell) -> Tile {
        Tile(self.world.cells.tile(x, y))
    }

    fn is_solid(&self, cell: Cell) -> bool {
        self.world.catalog.tile(self.tile(cell)).solid
    }

    /// Встать лапами на пол этой клетки, а мешает земля — прокопаться в неё.
    fn stand(&mut self, Cell { x, y }: Cell) {
        for y in [y - 1, y] {
            if self.is_solid(Cell { x, y }) {
                self.world.set_tile(x, y, Tile::AIR.0);
            }
        }
        self.world.hero.teleport(paws_at(x, y));
        self.live(0.1);
    }

    /// Подойти к клетке, не ближе `least` столбцов: туда, может быть, сейчас встанет вещь.
    fn come(&mut self, goal: Cell, least: i32) {
        let around = (-3..=1).flat_map(|down| (-4..=4).map(move |right| (right, down)));
        let fits = |&(right, down): &(i32, i32)| {
            let place = paws_at(goal.x + right, goal.y + down);
            right.abs() >= least && !self.world.space().blocked(Walker::Hero, place, SIZE)
        };
        let near = around.filter(fits);
        let near = near.min_by_key(|(right, down)| right * right + down * down);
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

    fn hands(&mut self, at: Vec2, dig: bool, place: bool, seconds: f64) {
        let input = Input {
            hands: Hands { at, dig, place },
            ..Input::default()
        };
        self.act(input, seconds);
    }

    /// Показать на эту точку и держать E.
    fn hold(&mut self, at: Vec2, seconds: f64) {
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
    fn dig(&mut self, cell: Cell) {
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

    fn look(&mut self) -> Card {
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

    fn obey(&mut self, card: &Card) {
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
    fn climb(&mut self, card: &Card, at: Cell) -> bool {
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
        self.world.fulfil(Command::Quick(slot));
        self.world.fulfil(Command::CloseBag);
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
    fn fly(&mut self) {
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

/// Кругом планеты: восемь рейсов, и только по словам карточки. Возвращает дела, которые новичок бросил.
fn go_round(seed: i64, pace: f64) -> Vec<String> {
    let mut newbie = Newbie::new(seed, pace);
    for _ in Biome::ALL {
        newbie.fly();
    }
    assert_eq!(newbie.world.land.biome, Biome::Meadow, "и домой");
    std::mem::take(&mut newbie.dropped)
}

/// В этих мирах карточка водила по кругу: у ядра не было места второй горелке или двор вокруг него залило, жила у пещеры
/// Мурграда гоняла по колодцу вверх и вниз, E у дерева доставалась жителю или двери.
#[test]
fn newbies_come_home_where_the_card_used_to_lead_nowhere() {
    let flights = [(7, 0.), (12, 0.), (13, 0.), (16, 150.), (17, 0.)];
    std::thread::scope(|scope| {
        for (seed, pace) in flights {
            scope.spawn(move || go_round(seed, pace));
        }
    });
}

/// Домосед никуда не летит, а двор строит, как велит карточка: от удочки до радужного памятника.
#[test]
fn a_homebody_builds_the_whole_yard_by_the_card_alone() {
    let mut newbie = Newbie::new(3, 60.);
    let purse = Purse {
        fish: Some(0),
        ..Purse::default()
    };
    newbie.world.take_purse(purse, 7);
    let is_rainbow = |world: &GameWorld| {
        let mut statues = (0..world.buildings.len()).filter_map(|i| world.statue(i));
        statues.any(|statue| statue.level == 4)
    };
    // На памятник двор копит долго.
    for _ in 0..3 * DEEDS {
        let card = newbie.look();
        let is_flight = |name: &&str| card.title.starts_with(*name);
        if ["Котолёт → ", "Маршрут в "].iter().any(is_flight) {
            newbie.same = 0;
            newbie.pass(61.);
            continue;
        }
        newbie.obey(&card);
        newbie.pass(newbie.pace);
        if is_rainbow(&newbie.world) {
            break;
        }
    }
    assert!(is_rainbow(&newbie.world), "памятник ещё не радужный");
    let kinds = [
        Machine::Rod,
        Machine::Stall,
        Machine::Mail,
        Machine::Pail,
        Machine::Basket,
    ];
    let stands = |kind| {
        let mut buildings = newbie.world.buildings.iter();
        buildings.any(|building| building.kind == kind)
    };
    assert_eq!(kinds.map(stands), [true; 5], "{kinds:?}");
    assert!(newbie.dropped.is_empty(), "{:?}", newbie.dropped);
}

/// Много миров подряд, по одному новичку на поток: `SEEDS=2..40 cargo test --test first_flight -- --ignored --nocapture`.
/// В конце — кто не долетел и какие дела бросали чаще всего, а полные дневники застрявших — в папке `FLIGHT_LOGS`.
#[test]
#[ignore = "долго"]
fn newbies_go_round_in_many_worlds() {
    let seeds = std::env::var("SEEDS").unwrap_or("2..12".into());
    let (from, to) = seeds.split_once("..").expect("SEEDS=2..40");
    let mut flights = Vec::new();
    for seed in from.parse::<i64>().unwrap()..to.parse().unwrap() {
        flights.extend([(seed, 0.), (seed, 150.)]);
    }
    let next = std::sync::atomic::AtomicUsize::new(0);
    let told = std::sync::Mutex::new((Vec::new(), std::collections::BTreeMap::new()));
    std::thread::scope(|scope| {
        for _ in 0..4 {
            scope.spawn(|| loop {
                let number = next.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                let Some(&(seed, pace)) = flights.get(number) else {
                    return;
                };
                let flight = std::panic::catch_unwind(|| go_round(seed, pace));
                let (stuck, dropped) = &mut *told.lock().unwrap();
                match flight {
                    Ok(deeds) => deeds
                        .into_iter()
                        .for_each(|deed| *dropped.entry(deed).or_insert(0) += 1),
                    Err(_) => stuck.push((seed, pace)),
                }
            });
        }
    });
    let (mut stuck, dropped) = told.into_inner().unwrap();
    let mut dropped: Vec<(String, usize)> = dropped.into_iter().collect();
    dropped.sort_by_key(|(_, count)| std::cmp::Reverse(*count));
    for (deed, count) in dropped.iter().take(60) {
        println!("{count:4}  {deed}");
    }
    stuck.sort_by(|a, b| a.partial_cmp(b).unwrap());
    assert!(stuck.is_empty(), "не долетели: {stuck:?}");
}

#[test]
fn a_quick_newbie_goes_round_the_planet_by_the_card_alone() {
    go_round(0, 0.);
}

/// Этот не спешит, и рядом с рейсом карточка зовёт его ко двору, к письмам и к жителям.
#[test]
fn a_slow_newbie_goes_round_the_planet_too() {
    go_round(1, 150.);
}
