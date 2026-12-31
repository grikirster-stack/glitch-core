//! Новичок, который только слушается карточки «Сейчас»: от первого дерева через все края и домой. Лапами он умеет то же,
//! что игрок: рубить, копать, трясти, поднимать, делать по рецепту, ставить в рамку, нажимать E. Дорогу к месту пробегает
//! разом, добыл одну штуку — остальные такие же. Карточка, которая ведёт в никуда, его остановит, и тест покажет, на чём.
//! Историю так же проходит котик из tests/story.rs, а световую мастерскую — из tests/light_guide.rs.
use mur_glitch_core::{
    body::{cell_of, center, Walker},
    catalog::{balance::DAY_LENGTH, Item, Tile},
    craft::Line,
    hero::SIZE,
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{Card, Command, GameWorld, Input, Player, Slot, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: true,
};
/// Столько дел хватает новичку от посадки до взлёта: и на груз, и на двор, и на письмо, и на дуги.
const DEEDS: usize = 450;
/// Слова карточки не меняются столько дел подряд — новичок бросает это и занимается своим.
const PATIENCE: usize = 12;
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
    /// Что говорила карточка и что из этого вышло.
    log: Vec<String>,
    /// Последние слова карточки и сколько раз подряд она их повторила.
    said: String,
    same: usize,
}

impl Drop for Newbie {
    /// Не долетел — видно, на чём остановился и что было вокруг.
    fn drop(&mut self) {
        println!(
            "{}\n{}",
            self.log[self.log.len().saturating_sub(80)..].join("\n"),
            self.surroundings()
        );
    }
}

impl Newbie {
    fn new(seed: i64) -> Self {
        let mut world = GameWorld::new(seed, Biome::Meadow, PLAYER);
        world.give_kit();
        world.clock.time = 0.3;
        let mut newbie = Self {
            world,
            log: Vec::new(),
            said: String::new(),
            same: 0,
        };
        newbie.live(0.5);
        newbie
    }

    fn note(&mut self, line: String) {
        self.log.push(line);
    }

    /// Земля вокруг котика: `#` — твердь, `@` — он сам, буква — постройка.
    fn surroundings(&self) -> String {
        let here = self.here();
        let sign = |cell: Cell| match self.world.building_at(cell) {
            _ if cell == here => '@'.to_string(),
            Some(i) => format!("{:?}", self.world.buildings[i].kind)[..1].to_string(),
            None if self.is_solid(cell) => "#".into(),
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

    /// Время идёт: котик бежит, отвлекается, играет.
    fn pass(&mut self, seconds: f64) {
        let clock = &mut self.world.clock;
        clock.seconds += seconds;
        clock.time += seconds / DAY_LENGTH;
        while clock.time >= 1. {
            clock.time -= 1.;
            clock.day += 1;
        }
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
        let reply = self.world.reply;
        self.note(format!("    E: {reply:?}"));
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
            let rest = if self.same >= PATIENCE { STUCK } else { 61. };
            (self.same, self.said) = (0, String::new());
            return self.pass(rest);
        }
        let text = card.text.as_str();
        let begins = |words: &[&str]| words.iter().any(|word| text.starts_with(word));
        // Нечаянно зашёл в домик — выйти.
        let door = self.world.room().map(|room| room.threshold());
        if let Some(door) = door.filter(|_| !begins(&["Жми "])) {
            self.world.hero.teleport(door);
            self.hold(door, STEP);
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
            self.come(cell, 0);
            self.live(1.);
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
            // Лишнее — то, чего больше всего.
            let slots = self.world.bag.slots.iter().enumerate();
            let slots = slots.filter(|(_, slot)| slot.item != card.icon);
            let most = slots.max_by_key(|(_, slot)| slot.count);
            let (slot, count) = most.map(|(i, slot)| (i, slot.count)).unwrap();
            self.world
                .fulfil(Command::ThrowFrom(Slot::Bag(slot), count));
            self.come(cell, 0);
            self.live(1.);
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
        true
    }

    /// Добыть то, о чём карточка: первую штуку — по-настоящему.
    fn gather(&mut self, card: &Card, at: Vec2, cell: Cell) {
        let had = self.world.bag.count_of(card.icon);
        let is_plant = |plant: &mur_glitch_core::world::Plant| plant.root.distance_to(at) < 40.;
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
                self.hold(at, STEP);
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
        } else {
            self.pass(STUCK);
        }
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

    /// Дойти до красной кнопки и дождаться посадки. `pace` — столько секунд игры уходит на каждое дело.
    fn fly(&mut self, pace: f64) {
        let from = self.world.land.biome;
        for _ in 0..DEEDS {
            if self.world.voyage.countdown.is_some() {
                self.live(20.);
                assert_ne!(self.world.land.biome, from, "котолёт прилетел");
                return self.note(format!("======== {from:?} → {:?}", self.world.land.biome));
            }
            let card = self.look();
            self.obey(&card);
            self.pass(pace);
        }
        panic!("из края {from:?} не улетел за {DEEDS} дел");
    }
}

/// Встать лапами на пол клетки.
fn paws_at(x: i32, y: i32) -> Vec2 {
    center((x, y)).offset(0., 7.9 - SIZE.y() * 0.5)
}

/// Кругом планеты: восемь рейсов, и только по словам карточки.
fn go_round(seed: i64, pace: f64) {
    let mut newbie = Newbie::new(seed);
    for _ in Biome::ALL {
        newbie.fly(pace);
    }
    assert_eq!(newbie.world.land.biome, Biome::Meadow, "и домой");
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
