//! Что построить во дворе дальше и как сделать нужную вещь (`FarmGoal._pick`, `_first_step`, `_make`
//! и `_meet` из scripts/world/farm_goal.gd).

use super::{
    super::{make::trunk, middle, Card, Desk},
    Main, Memory, Step,
};
use crate::{
    catalog::{
        balance::{STATUE_COST, WORK_CHEST_CELLS, WORM_DEPTH},
        Item, Machine as Kind,
    },
    lore::CAMP,
    words::capital,
    world::{
        raid::MEND_WITH,
        work::{words::fishes, Lack, Need},
        Building, GameWorld, Plant,
    },
    worldgen::{Cell, Terminal},
};
use alloc::{format, string::String};

/// Зачем камень тому, у кого во дворе помято, а в рюкзаке ни камня, ни хлама.
const MENDS: &str = "Чинят камнем или хламом";
/// Вещь уже в рюкзаке или под лапами, а раньше — лежит в своём сундуке. Сырья на неё всегда меньше.
pub(super) const READY: i32 = 1000;
const LOST: i32 = 900;
const STORED: i32 = 400;

/// Что карточка предлагает, пока её дело стоит.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Offer {
    /// Первая звезда работника: рыбки на неё уже лежат, а дело на одно нажатие.
    School,
    /// Приглашение на ярмарку соседей.
    Fair,
    /// Терминал лагеря, а за ним — неглубокой руины: оттуда берутся чертежи.
    Camp,
    Ruin,
    /// Поставить во дворе такую постройку, если её ещё нет.
    Build(Item),
    /// Схема автоматики: поможет тому, что уже построено.
    Scheme,
}

/// По кругу, от простого к дорогому. Учёба и ярмарка — первыми: новичок их не увидит, обе ждут двора, который уже
/// зарабатывает сам.
const QUEUE: [Offer; 10] = [
    Offer::School,
    Offer::Fair,
    Offer::Build(Item::WORK_ROD),
    Offer::Camp,
    Offer::Build(Item::STALL),
    Offer::Build(Item::STATUE),
    Offer::Build(Item::WORK_BASKET),
    Offer::Build(Item::MAIL_PAD),
    Offer::Ruin,
    Offer::Scheme,
];

/// От постамента до радуги. Индекс — уже отлитая ступень.
const CAST: [&str; STATUE_COST.len()] = [
    "Отлей памятник",
    "Перелей памятник в серебро",
    "Перелей памятник в золото",
    "Сделай памятник радужным",
];

/// Слиток, его руда и что с ними делать.
const SMELTS: [(Item, Item, &str, &str); 3] = [
    (
        Item::COPPER_INGOT,
        Item::COPPER_ORE,
        "Добудь медную руду",
        "Сделай медный слиток",
    ),
    (
        Item::IRON_INGOT,
        Item::IRON_ORE,
        "Добудь железную руду",
        "Сделай железный слиток",
    ),
    (Item::GLASS, Item::SAND, "Добудь песок", "Сделай стекло"),
];

impl Offer {
    /// Место в очереди.
    pub(super) fn place(self) -> usize {
        let place = QUEUE.iter().position(|&offer| offer == self);
        place.unwrap_or_default()
    }
}

/// «Сделай» и зачем собирать на неё сырьё.
fn make_words(item: Item, about: &'static str) -> [&'static str; 2] {
    match item {
        Item::CHEST => ["Сделай сундук", "Из руды — слитки, из слитков — сундук"],
        Item::FISH_PAIL => ["Сделай копилку", "Из руды — слитки, из слитков — копилка"],
        Item::BUCKET => ["Сделай ведро", "Из руды — слитки, из слитков — ведро"],
        Item::WORK_ROD => ["Сделай удочку", "Удочка — из брёвен и медного слитка"],
        Item::STALL => ["Сделай прилавок", about],
        Item::STATUE => ["Сделай памятник", about],
        Item::WORK_BASKET => ["Сделай корзину", about],
        _ => ["Сделай почтовую площадку", about],
    }
}

/// Прилавку место у ящика, где копится урожай.
pub(super) const TO_CROPS: &str = "Поставь прилавок у урожая";

pub(super) fn near_crops() -> String {
    format!("Не дальше {WORK_CHEST_CELLS} клеток от ящика — и покупатели спросят плоды")
}

fn put_words(item: Item) -> &'static str {
    match item {
        Item::WORK_ROD => "Поставь удочку у озера",
        Item::STALL => "Поставь прилавок у базы",
        Item::STATUE => "Поставь памятник у базы",
        Item::WORK_BASKET => "Поставь корзину у деревьев",
        _ => "Поставь почтовую площадку у базы",
    }
}

/// Расстояние между клетками в квадрате: по нему выбирают ближнюю.
fn away(a: Cell, b: Cell) -> i32 {
    (a.x - b.x).pow(2) + (a.y - b.y).pow(2)
}

/// Стоит ли терминал в лагере. Остальные — под землёй, в старых мастерских.
pub(super) fn is_camp(terminal: &Terminal) -> bool {
    let chapter = terminal.chapter.map(usize::from);
    chapter.is_some_and(|chapter| chapter < CAMP)
}

impl Memory {
    /// Первое с нынешнего места очереди, чего у котика нет, что он умеет делать и к чему есть дорога.
    pub(super) fn pick_offer(&self, world: &GameWorld) -> Option<Offer> {
        let mut queue = QUEUE.iter().cycle().skip(self.turn).take(QUEUE.len());
        let is_due = |offer| match offer {
            Offer::Fair if !world.is_fair_card_due() => false,
            // Какую именно, решит [`Memory::make_offer`].
            Offer::Scheme => self.scheme.next(world).is_some(),
            _ => self.offer_step(world, offer).is_some(),
        };
        queue.find(|&&offer| is_due(offer)).copied()
    }

    /// `None` — уже построено или пока не до того.
    pub(super) fn offer_step(&self, world: &GameWorld, offer: Offer) -> Option<Step> {
        match offer {
            Offer::School => world.school_step(),
            Offer::Fair => world.fair_step(),
            Offer::Camp => world.terminal_step(false),
            Offer::Ruin => world.terminal_step(true),
            Offer::Scheme => self.scheme.step(world),
            Offer::Build(Item::STATUE) => world.statue_step(false),
            Offer::Build(item) if world.has_built(item) => None,
            // Рецепт прилавка открывает первое поручение жителя, а рецепт удочки — медный слиток: к ним
            // карточка ведёт сама.
            Offer::Build(Item::STALL) if !world.can_craft(Item::STALL) => {
                // О поручениях карточка и так.
                let is_met = matches!(self.main, Some(Main::Errands(_)));
                let (card, done) = world.meet_card().filter(|_| !is_met)?;
                Some(Step::new(card, done))
            }
            Offer::Build(item) if item != Item::WORK_ROD && !world.can_craft(item) => None,
            Offer::Build(item) => world.build_step(item),
        }
    }
}

impl GameWorld {
    pub(super) fn can_craft(&self, item: Item) -> bool {
        let recipe = self.catalog.recipe_for(item);
        recipe.is_some_and(|recipe| self.catalog.unlocked(recipe, &self.known()))
    }

    /// Чего не хватает двору: сундука, копилки или мальков.
    pub(super) fn need_step(&self, need: &Need) -> Option<Step> {
        let at = middle(self.buildings[need.place].cell);
        let (item, put, title, detail) = match need.lack {
            Lack::Fry => return self.pond_step(need.place),
            Lack::Pail => (
                Item::FISH_PAIL,
                "Поставь копилку у работника",
                "Работники ждут копилку",
                "Поставь копилку рядом с местом работы и положи рыбки".into(),
            ),
            Lack::Chest => {
                let [put, title] = match self.buildings[need.place].kind {
                    Kind::Lumber => ["Поставь сундук у пенька", "Пенёк ждёт сундук"],
                    Kind::Bench => ["Поставь сундук у верстака", "Верстак ждёт сундук"],
                    _ => ["Поставь сундук у корзины", "Корзина ждёт сундук"],
                };
                let near = format!("Сундук — не дальше {WORK_CHEST_CELLS} клеток от места работы");
                (Item::CHEST, put, title, near)
            }
        };
        let step = if self.bag.count_of(item) > 0 {
            Step::new(Card::new(put, item, Some(at)).told(detail), READY)
        } else if let Some(lost) = self.lost(item) {
            Step::new(lost, LOST)
        } else {
            self.make_thing(item)?
        };
        Some(step.toward(item, title))
    }

    // ------------------------------------------------------------------ ПО ОЧЕРЕДИ

    /// Помятое тенями: сперва то, что ближе к дому. Починил одно — минута карточки идёт заново и ведёт к
    /// следующему.
    pub(super) fn mend_step(&self) -> Option<Step> {
        let (ruins, home) = (self.ruins(), self.base_mark());
        let near = ruins
            .iter()
            .min_by_key(|&&i| away(self.buildings[i].cell, home))?;
        let card = self.patch_card(*near, "Почини после налёта")?;
        Some(Step::new(card.titled("Налёт теней"), -(ruins.len() as i32)))
    }

    /// Починить эту постройку. Камень или хлам ляжет в лапу по нажатию на карточку.
    pub(in crate::world::now) fn patch_card(&self, place: usize, text: &str) -> Option<Card> {
        let Building { kind, cell, .. } = self.buildings[place];
        let item = kind.item()?;
        let name = self.catalog.item_name(item);
        let detail = format!("{name} · {MEND_WITH}");
        let card = Card::new(text, item, Some(middle(cell))).told(detail);
        let mut patches = [Item::STONE, Item::SCRAP].into_iter();
        let patch = patches.find(|&patch| self.bag.count_of(patch) > 0);
        // Чинить нечем — сперва за камнем: в Godot карточка звала взять в лапу то, чего в рюкзаке нет.
        match patch {
            _ if self.bell_only => Some(card),
            Some(_) => Some(Card { paw: patch, ..card }),
            None => self.part_card(Item::STONE, 0, 1, &format!("{name} · {MENDS}")),
        }
    }

    /// Рыбок в копилках хватает на первую звезду: карточка откроет доску на строке «Научить».
    pub(super) fn school_step(&self) -> Option<Step> {
        let (name, price) = self.first_lesson()?;
        let card = Card::new("Научи работника", Item::FISH_PAIL, None);
        let gain = format!("{name} станет быстрее: {} из копилок", fishes(price));
        let card = card.told(format!("Нажми на карточку · {gain}"));
        let card = Card {
            desk: Some(Desk::Lesson),
            ..card.titled("Рыбок хватает на учёбу")
        };
        Some(Step::new(card, 0))
    }

    /// Двор уже зарабатывает сам, а на ярмарку его ещё не водили.
    pub(super) fn fair_step(&self) -> Option<Step> {
        if !self.calls_to_fair() {
            return None;
        }
        let card = Card::new("Соседи зовут на ярмарку", Item::FISH_PAIL, None);
        let card = card.told(
            "Нажми на карточку · Кто больше рыбок за смену — ты или соседи? Вступают насовсем.",
        );
        let card = Card {
            desk: Some(Desk::Fair),
            ..card.titled("Ярмарка соседей")
        };
        Some(Step::new(card, 0))
    }

    /// Прочитать терминал: чертёж он даст следующий по порядку, какой терминал ни найди. Прочли — счёт
    /// вырос, и у следующего терминала своё время.
    fn terminal_step(&self, is_ruin: bool) -> Option<Step> {
        let plan = self.next_plan()?;
        let cell = self.unread_terminal(is_ruin)?;
        let mut detail = format!("Чертёж «{}» и подарок", self.catalog.item_name(plan));
        if is_ruin {
            detail = format!("Руина, глубина {} · {detail}", self.below(cell));
        }
        let card = Card::new("Прочитай терминал", plan, Some(middle(cell))).told(detail);
        let card = card.titled("Терминал хранит чертёж");
        Some(Step::new(card, self.tally("tasks_done") as i32))
    }

    /// Ближайший к базе непрочитанный терминал: в лагере, а прочли те — в руине. Глубже ждёт червь, туда
    /// новичка не зовут.
    fn unread_terminal(&self, is_ruin: bool) -> Option<Cell> {
        let terminals = &self.land.terminals;
        if is_ruin && terminals.iter().any(is_camp) {
            return None;
        }
        let shown = terminals.iter().filter(|terminal| {
            is_camp(terminal) != is_ruin && (!is_ruin || self.below(terminal.cell) <= WORM_DEPTH)
        });
        let base = self.base_mark();
        let cells = shown.map(|terminal| terminal.cell);
        cells.min_by_key(|&cell| away(cell, base))
    }

    /// На сколько клеток это ниже травы.
    pub(in crate::world::now) fn below(&self, Cell { x, y }: Cell) -> i32 {
        y - self.land.grass(x)
    }

    /// В очереди достаточно цены отливки. Вне очереди зовём с двойным запасом,
    /// но уже начатое дело продолжается, пока рыбок хватает на следующий шаг.
    pub(super) fn statue_step(&self, early: bool) -> Option<Step> {
        let fish = self.purse.fish?;
        let spare = if early { 2 } else { 1 };
        let item = Item::STATUE;
        if fish < i64::from(STATUE_COST[0]) * spare || !self.can_craft(item) {
            return None;
        }
        // Первая своя незаконченная фигура в порядке постройки. Если все
        // радужные, не предлагаем второй памятник и не ведём к чужому.
        let mut finished = false;
        for (i, building) in self.buildings.iter().enumerate() {
            let Some(s) = self.statue(i).filter(|s| s.is_of(self.uid)) else {
                continue;
            };
            let level = usize::from(s.level);
            let Some(&price) = STATUE_COST.get(level) else {
                finished = true;
                continue;
            };
            if fish < i64::from(price) * spare {
                return None;
            }
            let detail =
                format!("Стоит {price}, а в кошельке у тебя {fish}. Снимешь — рыбки вернутся");
            let mut card = Card::new(CAST[level], item, Some(middle(building.cell)))
                .titled("Памятник тебе")
                .told(detail);
            // HUD Godot открывал рецепт по ключу «Сделай…», даже у радужной отливки. Второй памятник тут ни к чему.
            if self.bell_only && CAST[level].starts_with("Сделай") {
                card.make = Some(item);
            }
            return Some(Step::new(card, READY + 1 + i32::from(s.level)));
        }
        if finished {
            return None;
        }
        self.build_step(item)
    }

    /// Собрать сырьё, сделать постройку и поставить её на место.
    fn build_step(&self, item: Item) -> Option<Step> {
        let at = match item {
            Item::WORK_ROD => middle(self.fish_lake(self.base_mark())?),
            Item::WORK_BASKET => trunk(self.fruit_tree()?),
            _ => middle(self.base_mark()),
        };
        let step = if self.bag.count_of(item) > 0 {
            let card = match self.idle_harvest().filter(|_| item == Item::STALL) {
                Some(chest) => {
                    let at = middle(self.buildings[chest].cell);
                    Card::new(TO_CROPS, item, Some(at)).told(near_crops())
                }
                None => Card::new(put_words(item), item, Some(at)).told(self.catalog.about(item)),
            };
            Step::new(card, READY)
        } else if let Some(lost) = self.lost(item) {
            Step::new(lost, READY)
        } else {
            self.make_thing(item)?
        };
        let title = if item == Item::STATUE {
            "Рыбок хватает на памятник"
        } else {
            "Хозяйство"
        };
        Some(step.toward(item, title))
    }

    /// Ближайшее к клетке дикое озеро, где клюёт: клетка у его воды. Лужа двора — тоже.
    pub(super) fn fish_lake(&self, from: Cell) -> Option<Cell> {
        let lakes = self.waters.list.iter();
        let lakes = lakes.filter(|water| water.lake.is_some() && water.bites());
        let cells = lakes.map(|water| water.cell);
        cells.min_by_key(|&cell| away(cell, from))
    }

    /// Ближайшее к базе плодовое дерево: у него корзине и место.
    fn fruit_tree(&self) -> Option<&Plant> {
        let base = middle(self.base_mark());
        let bears = |plant: &&Plant| {
            let fruit = plant.kind.breed().fruit != Item::NONE;
            fruit && plant.kind.is_tree() && plant.is_grown(self.clock.seconds)
        };
        let far = |plant: &&Plant| plant.root.distance_squared_to(base);
        let trees = self.plants.iter().filter(bears);
        trees.min_by(|a, b| far(a).total_cmp(&far(b)))
    }

    // ------------------------------------------------------------------ СДЕЛАТЬ

    /// Дорога к вещи, которой в рюкзаке нет: взять её или сырьё из своего сундука, а нет их там — собрать,
    /// выплавить и сделать. `None` — рецепт ещё закрыт или в краю нет цветов.
    pub(super) fn make_thing(&self, item: Item) -> Option<Step> {
        if let Some(card) = self.chest_card(item, 1) {
            return Some(Step::new(card, STORED));
        }
        let [make, why] = make_words(item, self.catalog.about(item));
        let recipe = self.catalog.recipe_for(item)?;
        // В Адском и Костяном краю деревья считаные: последние — на склад и груз, а двор подождёт.
        if !self.spares_logs(self.input(item, Item::LOG)) {
            return None;
        }
        let mut parts = recipe.inputs().iter().map(|&(part, need)| {
            let need = u32::from(need);
            (part, self.bag.count_of(part), need)
        });
        let card = match parts.find(|(_, have, need)| have < need) {
            Some((part, have, need)) => self.part_card(part, have, need, why)?,
            None if self.can_craft(item) => Card::craft(make, item),
            None => return None,
        };
        Some(Step::new(card, self.gathered(item)))
    }

    /// Где взять сырьё, которого не хватает.
    fn part_card(&self, part: Item, have: u32, need: u32, why: &str) -> Option<Card> {
        if let Some(card) = self.chest_card(part, need - have) {
            return Some(card.counted(have, need));
        }
        let gather = |text, plant: Option<usize>| {
            let at = plant.map(|plant| trunk(&self.plants[plant]));
            Some(Card::new(text, part, at).told(why).counted(have, need))
        };
        match part {
            // Рубить нечего — двор подождёт, пока деревья подрастут.
            Item::LOG if self.treeless().is_some() => return None,
            Item::LOG => return gather("Собери брёвна", self.near_tree()),
            Item::STONE => return gather("Накопай камня", None),
            Item::FLOWER => return gather("Собери цветы", Some(self.source_plant(part)?)),
            _ => {}
        }
        let (_, ore, dig, smelt) = SMELTS.into_iter().find(|(ingot, ..)| *ingot == part)?;
        let each = self.input(part, ore).max(1);
        let (dug, all) = (self.bag.count_of(ore), (need - have) * each);
        if dug >= each {
            return Some(Card::craft(smelt, part).counted(have, need));
        } else if let Some(card) = self.chest_card(ore, all - dug) {
            return Some(card.counted(dug, all));
        }
        let card = Card::new(dig, ore, self.ore_at(ore)).counted(dug, all);
        // Жилу ещё не видели — важнее, на какой она глубине.
        Some(if self.sees_vein(ore) {
            card.told(why)
        } else {
            card.told(capital(&self.ore_words(ore)))
        })
    }

    /// Сколько собрано на вещь: сама она или брёвна, слитки и руда её рецепта.
    pub(in crate::world::now) fn gathered(&self, item: Item) -> i32 {
        if self.bag.count_of(item) > 0 {
            return READY;
        }
        let recipe = self.catalog.recipe_for(item).into_iter();
        let parts = recipe.flat_map(|recipe| recipe.inputs());
        let done = parts.map(|&(part, need)| {
            let need = u32::from(need);
            let have = self.bag.count_of(part).min(need);
            let ore = SMELTS.iter().find(|(ingot, ..)| *ingot == part);
            // Слиток дороже своей руды на единицу: переплавил — тоже шаг вперёд.
            ore.map_or(have, |&(_, ore, ..)| {
                let each = self.input(part, ore).max(1);
                have * (each + 1) + self.bag.count_of(ore).min((need - have) * each)
            })
        });
        done.sum::<u32>() as i32
    }
}
