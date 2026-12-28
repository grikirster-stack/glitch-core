//! Соседи держат хозяйство и растут (scripts/world/fair_yards.gd). Обогнал игрок Снежка — тот углубляет пруд, потом
//! ставит почту и нанимает второго рыбака. Ириска сажает сад, а потом заводит пекарню. Постройки, растения,
//! цены и зарплаты у них те же, что у игрока, без прибавок к улову и выручке. Место занято — попробуют на
//! следующем рассвете.

use super::{
    sites::{beside, Bot, Spot, BOWL, FLOOR, POND, STORE},
    GameWorld, Work,
};
use crate::{
    beams::GREEN,
    catalog::{
        balance::{EMBER_FUEL_MAX, MAIL_FUEL, POND_FEED_TIME},
        Item, Machine as Kind,
    },
    cells::WATER_FULL,
    clockwork::Tape,
    fair::FOCUS_MIN,
    godot::Variant,
    inventory::Stack,
    scheme::PAGES,
    terrain::tile::{AIR, PLANKS},
    world::{quests::local, Bake},
    worldgen::{Cell, PlantKind},
};
use alloc::vec::Vec;

/// Яблони Снежка: старая, чтобы подкармливать пруд, и вторая — её он сажает, когда растёт.
pub(super) const TREES: [i32; 2] = [-6, -9];
/// Сад Ириски: он встаёт на свободные клетки настила, до которых достаёт её корзина.
pub(super) const GARDEN: [(i32, PlantKind); 2] = [(-5, PlantKind::Sakura), (-2, PlantKind::Bush)];
/// Дощечка за стенкой пруда — под лапы второму рыбаку.
pub(super) const STEP: Spot = (13, 1);

/// Сундук и площадка почты Снежка.
const FISHER_STORE: Spot = (-5, 0);
const FISHER_PAD: Spot = (-11, 0);
/// Вторая удочка и схема «Пруд дышит» при ней.
const SECOND_ROD: Spot = (12, 0);
const SENSOR: Spot = (11, 0);
const EMBER: Spot = (9, 0);

/// Пекарня Ириски: над пультом столбиком датчик «ПУСТО», мигалка и огонёк, а котик стоит слева от пульта.
const FLOUR_CHEST: Spot = (-10, 0);
const CONSOLE: Spot = (-8, 0);
const OVEN: Spot = (-7, 0);
const PIE_BOX: Spot = (-7, -1);
const PIE_SENSOR: Spot = (-8, -1);
const PIE_BLINKER: Spot = (-8, -2);
const PIE_EMBER: Spot = (-8, -3);
/// Столько пирогов держит ящик, столько плодов лежит у печки и столько остаётся лавке и почте.
const PIES: u32 = 4;
const FRUIT: i64 = 8;
const SPARE: i64 = 15;
/// Мешок припасов: муки, яиц и угля поровну — и сколько рыбок за него платит Ириска.
const SACK: u32 = 4;
const SACK_PRICE: i32 = 2;

/// Режим датчика «ПУСТО».
const LOW: u8 = 5;
/// Такты мигалки замка: две секунды горит, две — нет, а у выросшего соседа — по одной.
const SLOW: u8 = 3;
const FAST: u8 = 2;
/// Излишки сверх стольких рыбок соседи забирают себе.
const BANK: i32 = 14;
/// Меньше стольких рыбок в копилке сосед не тратит: они работникам на зарплату.
const RESERVE: i32 = 3;

/// Замок на копилке: огонёк, мигалка и куда огонёк светит.
fn lock(bot: Bot) -> (Spot, Spot, u8) {
    match bot {
        Bot::Angler => ((-3, 0), (-2, 0), 0),
        // У копилки Ириски по сторонам прилавок и корзина, и замок стоит столбиком над ней.
        Bot::Merchant => ((0, -2), (0, -1), 1),
    }
}

impl GameWorld {
    fn yard_spot(&self, bot: Bot, spot: Spot) -> Option<Cell> {
        self.yard_cell(bot).map(|lot| beside(lot, spot))
    }

    /// Стоит ли там такая постройка.
    fn stands(&self, bot: Bot, spot: Spot, kind: Kind) -> bool {
        self.at_yard(bot, spot, kind).is_some()
    }

    fn at_yard(&self, bot: Bot, spot: Spot, kind: Kind) -> Option<usize> {
        let i = self.building_at(self.yard_spot(bot, spot)?)?;
        (self.buildings[i].kind == kind).then_some(i)
    }

    /// Пусты ли эти клетки двора: ни построек, ни воды.
    fn are_empty(&self, bot: Bot, spots: &[Spot]) -> bool {
        let is_empty = |&spot: &Spot| {
            self.yard_spot(bot, spot)
                .is_some_and(|cell @ Cell { x, y }| {
                    self.cells.tile(x, y) == AIR
                        && self.cells.water_at(x, y) == 0
                        && self.building_at(cell).is_none()
                })
        };
        spots.iter().all(is_empty)
    }

    /// Есть ли на настиле место дереву. Ближе стольких клеток вбок других не должно быть.
    fn has_tree_room(&self, bot: Bot, dx: i32, gap: i32) -> bool {
        let Some(ground) = self.yard_spot(bot, (dx, 1)) else {
            return false;
        };
        let is_planks = self.cells.tile(ground.x, ground.y) == PLANKS;
        let is_open = |up: i32| {
            let above = beside(ground, (0, -up));
            self.cells.tile(above.x, above.y) == AIR && self.building_at(above).is_none()
        };
        let mut trees = self.plants.iter().filter(|plant| plant.alive);
        let is_crowded = trees.any(|plant| {
            let (x, y) = plant.stands();
            (x - ground.x).abs() <= gap && (y - ground.y).abs() <= 2
        });
        is_planks && self.building_at(ground).is_none() && (1..=3).all(is_open) && !is_crowded
    }

    // ------------------------------------------------------------------ СНЕЖОК

    /// Сколько раз Снежок вырос: больше пруд, почта, вторая удочка под светом (`fisher_level`).
    pub fn angler_level(&self) -> usize {
        let floor = self.yard_spot(Bot::Angler, (POND.0, FLOOR));
        let is_deep = floor.is_some_and(|cell| self.cells.tile(cell.x, cell.y) != PLANKS);
        if !is_deep {
            0
        } else if !self.stands(Bot::Angler, FISHER_PAD, Kind::Mail) {
            1
        } else if !self.stands(Bot::Angler, SECOND_ROD, Kind::Rod) {
            2
        } else {
            3
        }
    }

    /// Дно пруда опускается на ряд: двенадцать мест становятся шестнадцатью. И вторая яблоня.
    fn grow_pond(&mut self) -> bool {
        let below: Vec<Spot> = (BOWL[0]..=BOWL[1]).map(|dx| (dx, FLOOR + 1)).collect();
        let (Some(lake), true) = (
            self.yard_cell(Bot::Angler),
            self.are_empty(Bot::Angler, &below) && self.has_tree_room(Bot::Angler, TREES[1], 1),
        ) else {
            return false;
        };
        for (dx, dy) in below {
            let Cell { x, y } = beside(lake, (dx, dy));
            self.set_tile(x, y, PLANKS);
            if !BOWL.contains(&dx) {
                self.set_tile(x, y - 1, AIR);
                self.cells.set_water(x, y - 1, WATER_FULL);
            }
        }
        self.notice();
        self.grow_neighbor(Bot::Angler, TREES[1], PlantKind::Apple);
        true
    }

    /// Почта на краю настила. Работника он к ней не нанимает: урожай носит сам.
    fn grow_mail(&mut self) -> bool {
        if !self.are_empty(Bot::Angler, &[FISHER_STORE, FISHER_PAD]) {
            return false;
        }
        let store = self.put_up(Bot::Angler, Kind::Chest, FISHER_STORE, Vec::new());
        self.put_up(Bot::Angler, Kind::Mail, FISHER_PAD, Vec::new());
        if let Some(store) = store {
            self.stow_goods(store, Item::COAL, 4);
            self.harvest_orchard(store);
        }
        true
    }

    /// Второй рыбак и схема из тетради: вдвоём без неё они выбрали бы пруд почти до дна, а с ней вторая удочка
    /// отдыхает, пока рыбы меньше половины.
    fn grow_light(&mut self) -> bool {
        let between = (SENSOR.0 - 1, 0);
        if !self.are_empty(Bot::Angler, &[SECOND_ROD, SENSOR, between, EMBER, STEP]) {
            return false;
        }
        if let Some(step) = self.yard_spot(Bot::Angler, STEP) {
            self.set_tile(step.x, step.y, PLANKS);
        }
        let ember = Vec::from([("dir", 0.into()), ("coal", 4.into())]);
        self.put_up(Bot::Angler, Kind::Ember, EMBER, ember);
        self.put_up(
            Bot::Angler,
            Kind::Sensor,
            SENSOR,
            Vec::from([("dir", LOW.into())]),
        );
        if let Some(rod) = self.put_up(Bot::Angler, Kind::Rod, SECOND_ROD, Vec::new()) {
            self.staff(rod, 3);
        }
        true
    }

    /// Урожай своих яблонь Снежок несёт в сундук у почты, а чему там нет места, остаётся на ветках.
    fn harvest_orchard(&mut self, store: usize) {
        for number in 0..self.plants.len() {
            if self.orchard_of(&self.plants[number]) != Some(Bot::Angler) {
                continue;
            }
            for _ in 0..16 {
                let fruit = self.shake_down(number);
                if fruit.is_empty() {
                    break;
                }
                let left = self.stow_goods(store, fruit.item, fruit.count);
                if left > 0 {
                    self.plants[number].fruit += left as u8;
                    break;
                }
            }
        }
    }

    // ------------------------------------------------------------------ ИРИСКА

    /// Сколько раз выросла Ириска: сад, пекарня (`shop_level`).
    pub fn merchant_level(&self) -> usize {
        if self.stands(Bot::Merchant, CONSOLE, Kind::Clockwork) {
            2
        } else {
            self.has_garden().into()
        }
    }

    fn has_garden(&self) -> bool {
        let spot = self.yard_spot(Bot::Merchant, (GARDEN[0].0, 1));
        let mut trees = self.plants.iter().filter(|plant| plant.alive);
        spot.is_some_and(|spot| trees.any(|plant| plant.stands() == (spot.x, spot.y)))
    }

    /// Вишня и цветочный куст у корзины: покупатели просят не одни яблоки.
    fn grow_garden(&mut self) -> bool {
        let has_room = GARDEN
            .iter()
            .all(|&(dx, _)| self.has_tree_room(Bot::Merchant, dx, 2));
        if has_room {
            for (dx, kind) in GARDEN {
                self.grow_neighbor(Bot::Merchant, dx, kind);
            }
        }
        has_room
    }

    /// Какой пирог печёт Ириска и из какого плода: из того, что растёт у неё в саду.
    fn her_pie(&self) -> (Bake, Item) {
        let fruit = local(Item::APPLE, self.land.biome);
        if fruit == Item::APPLE {
            (Bake::ApplePie, fruit)
        } else {
            (Bake::Pie, Bake::Pie.parts(self.land.biome)[2].any[0])
        }
    }

    /// Заводная пекарня из тетради игрока: лишние плоды становятся пирогами. Пирогов мало — датчик пускает луч, и
    /// заводной котик несёт плоды в печку. Рыбку за смену он не просит.
    fn grow_bakery(&mut self) -> bool {
        let spots = [
            FLOUR_CHEST,
            CONSOLE,
            OVEN,
            PIE_BOX,
            PIE_SENSOR,
            PIE_BLINKER,
            PIE_EMBER,
            // Клетка котика: в заложенной ему не встать.
            (CONSOLE.0 - 1, 0),
        ];
        if !self.are_empty(Bot::Merchant, &spots) {
            return false;
        }
        let (bake, fruit) = self.her_pie();
        // «Подвоз»: сундук перед котиком, печка с другой стороны пульта.
        let courier = Tape::starter(0).unwrap_or_default();
        let number = |item: Item| i64::from(item.0);
        let order = Variant::from_iter([0, number(bake.item()), PIES.into()]);
        let ember = [
            ("dir", 1.into()),
            ("color", GREEN.into()),
            ("coal", 4.into()),
        ];
        let console = [
            ("dir", 1.into()),
            ("tape", courier.numbers().collect()),
            ("want", number(fruit).into()),
        ];
        let plan: [(Kind, Spot, Vec<(&str, Variant)>); 7] = [
            (Kind::Chest, FLOUR_CHEST, Vec::new()),
            (Kind::Clockwork, CONSOLE, console.into()),
            (
                Kind::Oven,
                OVEN,
                Vec::from([("bake", (bake as i64).into())]),
            ),
            (
                Kind::OrderBox,
                PIE_BOX,
                Vec::from([("orders", Vec::from([order]).into())]),
            ),
            (Kind::Sensor, PIE_SENSOR, Vec::from([("dir", LOW.into())])),
            (
                Kind::Blinker,
                PIE_BLINKER,
                Vec::from([("dir", FAST.into())]),
            ),
            (Kind::Ember, PIE_EMBER, ember.into()),
        ];
        for (kind, spot, own) in plan {
            self.put_up(Bot::Merchant, kind, spot, own);
        }
        self.fill_oven();
        self.feed_bakery();
        true
    }

    /// Мешок припасов — в печку.
    fn fill_oven(&mut self) {
        let biome = self.land.biome;
        let Some(i) = self.at_yard(Bot::Merchant, OVEN, Kind::Oven) else {
            return;
        };
        if let Work::Oven(oven) = &mut self.buildings[i].work {
            for item in [Item::FLOUR, Item::EGG, Item::COAL] {
                oven.add(Stack::new(item, SACK), biome);
            }
        }
    }

    /// Лишние плоды из лавки — в сундук пекарни, а пироги, которым не хватило места в ящике, — в ящик.
    fn feed_bakery(&mut self) {
        let at = |spot, kind| self.at_yard(Bot::Merchant, spot, kind);
        let (Some(store), Some(chest), Some(box_)) = (
            at(STORE, Kind::Chest),
            at(FLOUR_CHEST, Kind::Chest),
            at(PIE_BOX, Kind::OrderBox),
        ) else {
            return;
        };
        let (bake, fruit) = self.her_pie();
        let count = |i: usize, item| self.buildings[i].count_of(item);
        let pie = bake.item();
        let pies = count(chest, pie).min(self.buildings[box_].ordered(pie));
        let lack = FRUIT - i64::from(count(chest, fruit));
        let more = lack.min(i64::from(count(store, fruit)) - SPARE).max(0);
        for (from, to, item, count) in
            [(chest, box_, pie, pies), (store, chest, fruit, more as u32)]
        {
            let taken = self.buildings[from].take_out(Stack::new(item, count));
            self.stow_goods(to, item, taken.count);
        }
    }

    /// Рассвет в пекарне: плоды и пироги — по местам, припасы и уголь — за рыбок из копилки.
    fn tend_bakery(&mut self) {
        self.feed_bakery();
        let oven = self.at_yard(Bot::Merchant, OVEN, Kind::Oven);
        let flour = oven.map(|i| match &self.buildings[i].work {
            Work::Oven(oven) => oven.count_of(Item::FLOUR),
            _ => 0,
        });
        let is_short = flour.is_some_and(|flour| flour <= 1);
        if is_short && self.neighbor_bank(Bot::Merchant) >= SACK_PRICE + 4 {
            self.fill_oven();
            self.spend_neighbor(Bot::Merchant, SACK_PRICE);
        }
        self.tend_lamp(Bot::Merchant, PIE_EMBER);
    }

    // ------------------------------------------------------------------ ЗАМОК

    /// Стоит ли у копилки соседа замок (`has_lock`).
    pub(super) fn has_lock(&self, bot: Bot) -> bool {
        let (ember, blinker, _) = lock(bot);
        self.stands(bot, ember, Kind::Ember) && self.stands(bot, blinker, Kind::Blinker)
    }

    /// Вражда началась: сосед запирает копилку мигающим красным лучом. Днём замок никому не мешает, а ночью он —
    /// игра для вылазки. Остаётся и после мира. Сосед вырос — мигает вдвое быстрее (`build_lock`).
    pub(super) fn build_lock(&mut self, bot: Bot) {
        let (ember, blinker, dir) = lock(bot);
        if !self.has_lock(bot) {
            // Клетки от огонька до самой копилки.
            let way = (ember.0.signum(), ember.1.signum());
            let far = ember.0.abs().max(ember.1.abs());
            let path: Vec<Spot> = (1..=far).map(|k| (way.0 * k, way.1 * k)).collect();
            if !self.are_empty(bot, &path) {
                return;
            }
            let lamp = Vec::from([("dir", dir.into()), ("coal", 4.into())]);
            self.put_up(bot, Kind::Ember, ember, lamp);
            self.put_up(bot, Kind::Blinker, blinker, Vec::new());
        }
        let is_grown = match bot {
            Bot::Angler => self.angler_level() >= 2,
            Bot::Merchant => self.has_garden(),
        };
        let cell = self.yard_spot(bot, blinker).map(crate::world::index);
        if let Some(blinker) = cell.and_then(|cell| self.beams.at_mut(cell)) {
            blinker.dir = if is_grown { FAST } else { SLOW };
        }
    }

    /// Страница тетради ([`PAGES`]) со схемой, которая работает в этой клетке двора: её подсматривают клавишей E
    /// (`scheme_at`).
    pub fn neighbor_scheme(&self, cell: Cell) -> Option<usize> {
        let title = self.neighbor_scheme_title(cell)?;
        PAGES.iter().position(|page| page.title == title)
    }

    fn neighbor_scheme_title(&self, cell: Cell) -> Option<&'static str> {
        let bot = self.yard_at(cell)?;
        let lot = self.yard_cell(bot)?;
        let spot = (cell.x - lot.x, cell.y - lot.y);
        let (ember, blinker, _) = lock(bot);
        if self.has_lock(bot) && spot == ember {
            return Some("Копилка под замком");
        } else if self.has_lock(bot) && spot == blinker {
            return Some("Мигалка");
        }
        match bot {
            Bot::Angler => {
                let is_part = spot == SENSOR || spot == EMBER;
                (is_part && self.angler_level() >= 3).then_some("Пруд дышит")
            }
            Bot::Merchant => {
                let parts = [CONSOLE, OVEN, PIE_BOX, PIE_SENSOR, PIE_BLINKER, PIE_EMBER];
                (parts.contains(&spot) && self.merchant_level() >= 2).then_some("Заводная пекарня")
            }
        }
    }

    // ------------------------------------------------------------------ РАССВЕТ

    /// Сколько раз сосед уже вырос.
    pub fn yard_level(&self, bot: Bot) -> usize {
        match bot {
            Bot::Angler => self.angler_level(),
            Bot::Merchant => self.merchant_level(),
        }
    }

    /// Вырасти с этого шага на следующий. `false` — место занято или расти некуда.
    pub(super) fn grow_yard(&mut self, bot: Bot, step: usize) -> bool {
        match (bot, step) {
            (Bot::Angler, 0) => self.grow_pond(),
            (Bot::Angler, 1) => self.grow_mail(),
            (Bot::Angler, 2) => self.grow_light(),
            (Bot::Merchant, 0) => self.grow_garden(),
            (Bot::Merchant, 1) => self.grow_bakery(),
            _ => false,
        }
    }

    /// Сколько рыбок в копилке соседа.
    fn neighbor_bank(&self, bot: Bot) -> i32 {
        let bank = self.yard_cell(bot).and_then(|cell| self.building_at(cell));
        bank.and_then(|i| self.pail(i)).map_or(0, |pail| pail.fish)
    }

    fn spend_neighbor(&mut self, bot: Bot, fish: i32) {
        let bank = self.yard_cell(bot).and_then(|cell| self.building_at(cell));
        if let Some(Work::Pail(pail)) = bank.map(|i| &mut self.buildings[i].work) {
            pail.take(fish);
        }
    }

    /// Уголь огоньку — за рыбку из копилки: ночью и в пасмурном краю он горит от угля.
    fn tend_lamp(&mut self, bot: Bot, spot: Spot) {
        let Some(i) = self.at_yard(bot, spot, Kind::Ember) else {
            return;
        };
        let is_out = matches!(&self.buildings[i].work, Work::Ember(ember) if ember.coal <= 0);
        if is_out && self.neighbor_bank(bot) > RESERVE {
            self.feed_ember(i, 4);
            self.spend_neighbor(bot, 1);
        }
    }

    /// Уголь ракете на старт — тоже из своей копилки.
    fn fuel_rocket(&mut self, bot: Bot, store: usize) {
        let has_coal = self.buildings[store].count_of(Item::COAL) >= MAIL_FUEL as u32;
        if !has_coal
            && self.neighbor_bank(bot) > RESERVE
            && self.stow_goods(store, Item::COAL, 4) == 0
        {
            self.spend_neighbor(bot, 1);
        }
    }

    /// Соседи забирают излишки и оставляют рыбок на зарплаты. Пруду нужен настоящий плод, ракете — товар и уголь
    /// за выручку (`upkeep`).
    pub(super) fn tend_yards(&mut self) {
        let Some([lake, _]) = self.fair.lots else {
            return;
        };
        for bot in Bot::ALL {
            let fish = self.neighbor_bank(bot);
            if fish > BANK {
                self.spend_neighbor(bot, fish - BANK);
            }
        }
        let store = self.at_yard(Bot::Angler, FISHER_STORE, Kind::Chest);
        let store = store.filter(|_| self.angler_level() >= 2);
        self.feed_pond(beside(lake, POND), store);
        if let Some(store) = store {
            self.harvest_orchard(store);
            self.fuel_rocket(Bot::Angler, store);
            self.tend_lamp(Bot::Angler, EMBER);
        }
        for bot in Bot::ALL {
            self.tend_lamp(bot, lock(bot).0);
        }
        if let Some(store) = self.at_yard(Bot::Merchant, STORE, Kind::Chest) {
            self.fuel_rocket(Bot::Merchant, store);
        }
        if self.merchant_level() >= 2 {
            self.tend_bakery();
        }
    }

    /// Рыбы меньше трёх четвертей пруда — Снежок её подкармливает: с ветки, а с почтой урожай уже в сундуке.
    fn feed_pond(&mut self, cell: Cell, store: Option<usize>) {
        let Some(water) = self.water_body(cell) else {
            return;
        };
        let pond = self.waters.list[water];
        if pond.count() >= pond.cap * 3 / 4 || pond.fed > 0. {
            return;
        }
        let ours = |world: &Self, number: usize| {
            world.orchard_of(&world.plants[number]) == Some(Bot::Angler)
        };
        let fruit = (0..self.plants.len())
            .find(|&number| ours(self, number) && !self.shake_down(number).is_empty());
        let is_fed = fruit.is_some()
            || store.is_some_and(|store| {
                let fruit = local(Item::APPLE, self.land.biome);
                !self.buildings[store]
                    .take_out(Stack::new(fruit, 1))
                    .is_empty()
            });
        if is_fed {
            self.waters.list[water].fed = POND_FEED_TIME;
        }
    }

    /// Ириска ставит на почту, когда рейс в пути обещает ей бонус.
    pub(super) fn expects_mail(&self) -> bool {
        self.expected_fare(Bot::Merchant.owner()) >= FOCUS_MIN
    }
}

const _: () = assert!(4 <= EMBER_FUEL_MAX);
