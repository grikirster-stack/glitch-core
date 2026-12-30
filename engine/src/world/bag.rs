//! Вещи под курсором: рюкзак, открытый сундук и стопка в лапе. Окно рисует и ловит нажатия
//! клиент, а здесь — что из них выходит. Правила — scripts/net/inv_ops.gd и клики из
//! scripts/ui/inventory_panel.gd.

pub mod words;

use super::{pack::HostKit, Building, Chest, GameWorld, LockNews, Memo};
use crate::{
    body::center,
    catalog::{
        balance::{
            ROOM_KIT_DOORS, ROOM_KIT_PANELS, ROOM_KIT_SHEATH, STARTER_COPPER_INGOT, STARTER_GLASS,
            STARTER_LOG,
        },
        Item, Known, Machine as Kind,
    },
    craft::{Book, Line},
    godot::Variant,
    inventory::{stow, transfer, CraftCheck, Moved, Stack},
    math::Vec2,
    sort::sort_custom,
    state::State,
    worldgen::Cell,
};
use alloc::{string::String, vec::Vec};

/// Дальше стольких пикселей от героя «Разложить» сундука не видит.
const SORT_REACH: f64 = 192.0;
/// Сколько разных вещей видно над закрытым сундуком (`Chest.PEEK_KINDS`).
const PEEK_KINDS: usize = 5;

/// Содержимое для плашки. Пустой срез означает «пусто». Допуск тот же, что у «Разложить».
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct ChestPeek {
    items: [(Item, u64); PEEK_KINDS],
    len: usize,
    /// Сколько других видов осталось в сундуке.
    pub more: usize,
}

impl ChestPeek {
    /// Самые частые вещи с количеством, при равенстве — по номеру предмета.
    pub fn items(&self) -> &[(Item, u64)] {
        &self.items[..self.len]
    }

    fn new(chest: &Chest) -> Self {
        // Плашка меняется прямо в кадре, когда постройка берёт или кладёт вещи.
        // Достаточно места под 24 вида. Разная память семечек здесь роли не играет.
        let mut sums = [(Item::NONE, 0_u64); Chest::SIZE];
        let mut kinds = 0;
        for stack in chest.slots.iter().filter(|s| !s.is_empty()) {
            let count = u64::from(stack.count);
            if let Some((_, n)) = sums[..kinds].iter_mut().find(|(id, _)| *id == stack.item) {
                *n += count;
            } else {
                sums[kinds] = (stack.item, count);
                kinds += 1;
            }
        }
        sums[..kinds].sort_unstable_by_key(|&(item, n)| (core::cmp::Reverse(n), item.0));
        Self {
            items: core::array::from_fn(|i| sums[i]),
            len: kinds.min(PEEK_KINDS),
            more: kinds.saturating_sub(PEEK_KINDS),
        }
    }
}

/// Что герой берёт в новую игру (`StarterKit.list`).
const KIT: [(Item, i32); 7] = [
    (Item::LAMP, 3),
    (Item::COAL, 6),
    (Item::STONE, 4),
    (Item::CLAY, 4),
    (Item::PANEL, ROOM_KIT_PANELS),
    (Item::DOOR, ROOM_KIT_DOORS),
    (Item::LOG, STARTER_LOG),
];
/// А это лежит мимо быстрого ряда.
const PACKED: [(Item, i32); 3] = [
    (Item::SHEATH, ROOM_KIT_SHEATH),
    (Item::COPPER_INGOT, STARTER_COPPER_INGOT),
    (Item::GLASS, STARTER_GLASS),
];
/// Чертежи, с которыми начинают игру (`main._grant_starter_blueprints`).
const PLANS: [Item; 2] = [Item::COLLECTOR, Item::SPORE_BED];

/// Ячейка окна.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Slot {
    Bag(usize),
    /// Ячейка открытого сундука.
    Chest(usize),
}

/// Где теперь вещь.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Side {
    Bag,
    Hotbar,
    Chest,
    /// Под ногами у героя.
    Ground,
}

/// Что окно отвечает игроку. Словами это скажет [`Notice::words`].
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Notice {
    /// Ячейку откроет навык.
    Shut,
    /// Прокатное в сундук не кладут.
    Rented,
    /// Сундук чужой: положить можно, а взять — нет.
    Locked,
    /// Стопка из сундука ушла в рюкзак. Ноль — он полон.
    Grabbed(Item, u32),
    /// Стопка из рюкзака ушла сюда. Ноль — здесь ей нет места.
    Moved(Item, u32, Side),
    /// «Забрать всё».
    Emptied(Moved),
    /// «Сложить всё».
    Filled(Moved),
    /// «Разложить». `None` — своего сундука рядом нет.
    Sorted(Option<Moved>),
    Thrown(Item, u32),
    /// Прокатное не выбрасывают, его забирает прокат.
    Returned(Item),
    /// Вещь сделана.
    Made(Item, u32, Side),
    /// В мастерской взяли столько. `full` — влезло не всё.
    Given {
        item: Item,
        count: u32,
        full: bool,
    },
    /// На рецепт с этим номером не хватает вещей.
    Lack(usize),
    /// Замочек повесили или сняли.
    Lock(bool),
    /// Замок со значками.
    Signs(LockNews),
    /// Сундук стал меткой базы.
    Marked,
    /// А этот не станет.
    Unmarked(Marking),
}

/// Станет ли сундук меткой базы. От неё считают, какие постройки база: туда и идёт налёт теней.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Marking {
    Ready,
    /// Уже она.
    Here,
    /// Лагерь и так метка, пока другой нет.
    Camp,
    /// Запас соседа по миру тени не трогают.
    Neighbor,
    Foreign,
}

impl Marking {
    /// Подпись кнопки.
    pub const fn words(self) -> &'static str {
        match self {
            Self::Ready => "Сделать меткой базы",
            Self::Here => "Это метка базы",
            Self::Camp => "Сундук лагеря меткой не становится",
            Self::Neighbor => "Сундук соседа меткой не становится",
            Self::Foreign => "Чужой — метку ставит хозяин",
        }
    }

    /// То же коротко: для кнопки, куда вся подпись не входит.
    pub const fn brief(self) -> &'static str {
        match self {
            Self::Ready => "Метка базы",
            Self::Here => "Это метка",
            Self::Camp | Self::Neighbor => "Меткой не станет",
            Self::Foreign => "Метку ставит хозяин",
        }
    }
}

/// Что команда знает по записи мира: чертежи и помощь деревне.
pub(super) fn team(game: &Variant) -> Known {
    let helped = |quest: &Variant| {
        let level = quest.as_array()?.first()?.as_int()?;
        Some(level > 0)
    };
    Known {
        blueprints: plans(game)
            .iter()
            .filter_map(|name| Known::blueprint(name))
            .collect(),
        helped_village: game
            .list("village")
            .iter()
            .filter_map(helped)
            .any(|yes| yes),
        ..Known::default()
    }
}

/// Имена чертежей команды.
fn plans(game: &Variant) -> &[String] {
    match game.get("blueprints") {
        Some(Variant::PackedStringArray(names)) => names,
        _ => &[],
    }
}

impl GameWorld {
    /// Что знают герой и его команда: по этому открываются рецепты.
    pub fn known(&self) -> Known {
        Known {
            seen: self.bag.seen,
            cure: self.hero.shape.curse,
            in_mission: self.is_story(),
            ..self.team
        }
    }

    /// Мастерская: вещей сколько угодно, и ничего не грозит.
    pub fn is_workshop(&self) -> bool {
        self.clock.pace.is_workshop()
    }

    /// Список рецептов для окна, которое только что открыли.
    pub fn book(&self) -> Book {
        if self.is_workshop() {
            return Book::workshop(&self.catalog);
        }
        let mut book = Book::default();
        book.refresh(&self.catalog, &self.known());
        book
    }

    /// Вещи стартового набора (`main.give_starter_kit`), а в главе — её собственного. Чертежи команды
    /// остаются прежними.
    pub(super) fn give_starter_items(&mut self) {
        if self.is_story() {
            return self.give_chapter_kit();
        }
        let [held, packed] = self.starter_kit();
        for (item, count) in held {
            self.bag.add(&self.catalog, Stack::new(item, count as u32));
        }
        for (item, count) in packed {
            self.bag.pack(&self.catalog, Stack::new(item, count as u32));
        }
    }

    /// Стартовый набор этого мира (`StarterKit.list`): что ложится в быстрый ряд, а что мимо него.
    fn starter_kit(&self) -> [Vec<(Item, i32)>; 2] {
        let HostKit { own, extra } = self.host_kit();
        match own {
            // Набор хозяина мира — вместо обычного.
            Some(own) => [[own, extra].concat(), Vec::new()],
            // Без него обычный, но добавка ложится первой.
            None => [[&extra[..], &KIT].concat(), PACKED.into()],
        }
    }

    /// В рюкзаке ровно стартовый набор.
    pub(super) fn has_only_kit(&self) -> bool {
        let kit = self.starter_kit().concat();
        let whole: i32 = kit.iter().map(|(_, count)| count).sum();
        let held: u32 = self.bag.slots.iter().map(|slot| slot.count).sum();
        // Одна и та же вещь бывает и в обычном наборе, и в добавке.
        let given = |item: Item| {
            let same = kit.iter().filter(|(other, _)| *other == item);
            same.map(|(_, count)| *count as u32).sum::<u32>()
        };
        let is_whole = |&(item, _): &(Item, i32)| self.bag.count_of(item) == given(item);
        held == whole as u32 && kit.iter().all(is_whole)
    }

    /// В новом мире вместе с набором выдаются первые чертежи.
    pub fn give_kit(&mut self) {
        self.give_starter_items();
        for plan in PLANS {
            self.learn_plan(plan);
        }
    }

    /// Выдать команде чертёж. В файле они лежат в том порядке, в каком их получили.
    pub(super) fn learn_plan(&mut self, item: Item) {
        let game = self.rest.get("game").unwrap_or(&Variant::Nil);
        let mut names = plans(game).to_vec();
        let name = Known::blueprint_name(item);
        let Some(name) = name.filter(|&name| names.iter().all(|known| known != name)) else {
            return;
        };
        names.push(name.into());
        self.team.blueprints.insert(item);
        self.set_game("blueprints", Variant::PackedStringArray(names));
    }

    /// Записать в раздел игры то, для чего у ядра ещё нет своего поля.
    pub(super) fn set_game(&mut self, key: &str, value: Variant) {
        if self.rest.get("game").is_none() {
            self.rest.set("game", Variant::Nil);
        }
        if let Some(game) = self.rest.get_mut("game") {
            game.set(key, value);
        }
    }

    /// Открыть рюкзак, а с клеткой — и сундук в ней. Стопка из прежнего окна возвращается.
    pub fn open_bag(&mut self, chest: Option<Cell>) {
        self.close_bag();
        self.chest = chest;
        if self.opens_keeper_chest() {
            let words = self.keeper_chest_words();
            self.said.push(words);
        }
    }

    /// Дело в окне рюкзака. Что котик положил при этом в сундук соседа, за ним и числится.
    fn in_window<T>(&mut self, act: impl FnOnce(&mut Self) -> T) -> T {
        let before = self.keeper_goods_now();
        let done = act(self);
        self.note_put(before);
        done
    }

    /// Закрыть окно. Стопка из лапы ложится в рюкзак, не влезла — в открытый сундук, а нет места
    /// и там — под ноги.
    pub fn close_bag(&mut self) {
        self.in_window(|world| {
            let hand = core::mem::take(&mut world.hand);
            let mut left = world.bag.add(&world.catalog, hand);
            if let Some(i) = world.opened().filter(|_| !hand.item.is_rented()) {
                left = stow(&world.catalog, world.buildings[i].slots(), left);
            }
            world.spill(left, world.hero.position, false);
            world.chest = None;
        });
    }

    /// Номер постройки, чьи ячейки открыты в окне. Сломанный сундук закрывается сам.
    pub fn opened(&self) -> Option<usize> {
        let i = self.building_at(self.chest?)?;
        self.buildings[i].chest.is_some().then_some(i)
    }

    /// Открыт ли сейчас чужой сундук.
    pub fn opens_foreign(&self) -> bool {
        self.opened().is_some_and(|i| self.is_foreign_chest(i))
    }

    /// Вынесло бы нажатие чужое: взяло стопку из запертого сундука или обменяло на неё свою
    /// (`InvOps._takes_from_locked`).
    fn takes_foreign(&self, slot: Slot) -> bool {
        let (Slot::Chest(slot), true) = (slot, self.opens_foreign()) else {
            return false;
        };
        let chest = self.opened().and_then(|i| self.buildings[i].chest.as_ref());
        let there = chest.and_then(|chest| chest.slots.get(slot));
        there.is_some_and(|there| !there.is_empty() && !there.same(&self.hand))
    }

    /// Нажать на ячейку. Левая кнопка берёт стопку, кладёт её или меняет на ту, что в ячейке,
    /// правая (`second`) берёт половину и кладёт по одной.
    pub fn click(&mut self, slot: Slot, second: bool) -> Option<Notice> {
        self.in_window(|world| world.press_slot(slot, second))
    }

    fn press_slot(&mut self, slot: Slot, second: bool) -> Option<Notice> {
        if self.takes_foreign(slot) && !self.hand.item.is_rented() {
            return Some(Notice::Locked);
        }
        let opened = self.opened();
        let hand = &mut self.hand;
        let (cell, swap) = match slot {
            Slot::Bag(i) if !self.bag.is_open(i) && !hand.is_empty() => return Some(Notice::Shut),
            Slot::Bag(i) => (self.bag.slots.get_mut(i)?, !second),
            Slot::Chest(_) if hand.item.is_rented() => return Some(Notice::Rented),
            Slot::Chest(i) => (self.buildings[opened?].slots().get_mut(i)?, true),
        };
        if hand.is_empty() {
            let half = cell.count.div_ceil(2);
            let amount = if second { half } else { cell.count };
            transfer(&self.catalog, cell, hand, amount, false);
        } else {
            let one = second && (cell.is_empty() || cell.same(hand));
            let amount = if one { 1 } else { hand.count };
            transfer(&self.catalog, hand, cell, amount, swap);
        }
        None
    }

    /// Щелчок с Shift: вся стопка едет в сундук или обратно, а без сундука — в быстрый ряд
    /// или из него.
    pub fn quick(&mut self, slot: Slot) -> Option<Notice> {
        self.in_window(|world| world.send_slot(slot))
    }

    fn send_slot(&mut self, slot: Slot) -> Option<Notice> {
        if matches!(slot, Slot::Chest(_)) && self.opens_foreign() {
            return Some(Notice::Locked);
        }
        let chest = self.opened().map(|i| self.buildings[i].slots());
        let (bag, catalog) = (&mut self.bag, &self.catalog);
        let notice = match (slot, chest) {
            (Slot::Chest(i), chest) => {
                let stack = chest?.get_mut(i)?;
                let item = stack.item;
                let moved = bag.take(catalog, core::slice::from_mut(stack));
                Notice::Grabbed(item, moved.count)
            }
            (Slot::Bag(i), Some(chest)) => {
                let item = bag.slots.get(i)?.item;
                match bag.put(catalog, i, chest) {
                    Some(moved) => Notice::Moved(item, moved.count, Side::Chest),
                    None => Notice::Rented,
                }
            }
            (Slot::Bag(i), None) => {
                let item = bag.slots.get(i)?.item;
                let to = if i < bag.hotbar() {
                    Side::Bag
                } else {
                    Side::Hotbar
                };
                Notice::Moved(item, bag.quick_move(catalog, i).count, to)
            }
        };
        // В пустой ячейке перекладывать нечего.
        let empty = matches!(
            notice,
            Notice::Grabbed(Item::NONE, _) | Notice::Moved(Item::NONE, ..)
        );
        (!empty).then_some(notice)
    }

    /// «Забрать всё».
    pub fn empty_chest(&mut self) -> Option<Notice> {
        let opened = self.opened()?;
        if self.is_foreign_chest(opened) {
            return Some(Notice::Locked);
        }
        let slots = self.buildings[opened].slots();
        Some(Notice::Emptied(self.bag.take(&self.catalog, slots)))
    }

    /// «Сложить всё». Быстрый ряд остаётся при герое.
    pub fn fill_chest(&mut self) -> Option<Notice> {
        let opened = self.opened()?;
        self.in_window(|world| {
            let slots = world.buildings[opened].slots();
            Some(Notice::Filled(world.bag.put_all(&world.catalog, slots)))
        })
    }

    /// Свои сундуки и ящики заказа рядом с героем, ближний — первым.
    pub fn homes(&self) -> Vec<usize> {
        let away = |i: usize| self.buildings[i].middle() - self.hero.position;
        let near = |i: &usize| {
            let at = self.buildings[*i].middle();
            at.distance_to(self.hero.position) <= SORT_REACH
        };
        let all = 0..self.buildings.len();
        let mut homes: Vec<_> = all.filter(near).filter(|&i| self.is_home(i)).collect();
        let square = |Vec2 { x, y }: Vec2| x * x + y * y;
        sort_custom(&mut homes, |&a, &b| square(away(a)) < square(away(b)));
        homes
    }

    /// Что показать над целью E (`Chest.peek_for`). У ящиков заказа и червя, чужих
    /// сундуков и тайников такой подсказки нет.
    pub fn chest_peek(&self, cell: Cell) -> Option<ChestPeek> {
        let i = self.building_at(cell)?;
        let building = &self.buildings[i];
        if building.kind != Kind::Chest || !self.is_home(i) {
            return None;
        }
        building.chest.as_ref().map(ChestPeek::new)
    }

    /// Свой ли это склад: сундук или ящик заказа, который поставил герой, ничей сундук или
    /// сундук лагеря (`Chest.home_for`).
    fn is_home(&self, i: usize) -> bool {
        let building = &self.buildings[i];
        let Building { kind, cell, .. } = *building;
        let chest = building.chest.as_ref();
        chest.is_some_and(|chest| {
            let own = match chest.owner {
                Some(owner) => owner == self.uid,
                None => !self.is_treasure(cell),
            };
            kind != Kind::RequestBox
                && (Some(cell) == self.camp_chest() || own && !building.permanent && !building.kept)
        })
    }

    /// В старой карте поле отсутствует, тогда сундук на обычном месте.
    /// Явное (-1, -1) означает, что автор карты его убрал.
    pub fn camp_chest(&self) -> Option<Cell> {
        if let Some(saved) = self
            .rest
            .get("world")
            .and_then(|w| w.get("camp_chest_cell"))
        {
            return super::cell(saved);
        }
        let camp = self.land.camp;
        super::inside(i64::from(camp.x) - 10, camp.y.into())
    }

    /// Тайник руины или небесный: что в нём, узнают, только открыв.
    pub(super) fn is_treasure(&self, cell: Cell) -> bool {
        let ruins = self.land.ruins.iter().map(|ruin| ruin.chest);
        let sky = self.land.sky_cache.iter().map(|cache| cache.chest);
        ruins.chain(sky).any(|chest| chest == cell)
    }

    /// «Разложить»: вещи рюкзака расходятся по своим сундукам рядом. Сначала в ящики заказа,
    /// сколько там не хватает, потом туда, где такая вещь уже лежит.
    pub fn sort_bag(&mut self) -> Notice {
        self.close_bag();
        let homes = self.homes();
        if homes.is_empty() {
            return Notice::Sorted(None);
        }
        let mut total = Moved::default();
        let past = self.bag.hotbar();
        for stack in &mut self.bag.slots[past..] {
            let Stack { item, dna, .. } = *stack;
            if stack.is_empty() || item.is_rented() {
                continue;
            }
            let mut left = stack.count;
            for &i in &homes {
                let building = &mut self.buildings[i];
                // Семечко с памятью в заказ не идёт.
                let room = if dna == 0 { building.ordered(item) } else { 0 };
                let parcel = Stack::new(item, room.min(left));
                left -= parcel.count - stow(&self.catalog, building.slots(), parcel).count;
            }
            for &i in &homes {
                let building = &mut self.buildings[i];
                let kind = building.kind;
                let slots = building.slots();
                if kind == Kind::Chest && slots.iter().any(|slot| slot.item == item) {
                    let parcel = Stack::with_dna(item, left, dna);
                    left = stow(&self.catalog, slots, parcel).count;
                }
            }
            total.count += stack.take(stack.count - left).count;
            total.left += left;
        }
        Notice::Sorted(Some(total))
    }

    /// Бросить из лапы столько штук вперёд, дальше, чем они притягиваются.
    pub fn throw_hand(&mut self, count: u32) -> Option<Notice> {
        let mut stack = self.hand;
        let notice = self.throw(&mut stack, count);
        self.hand = stack;
        notice
    }

    /// Бросить столько штук прямо из ячейки.
    pub fn throw_from(&mut self, slot: Slot, count: u32) -> Option<Notice> {
        let mut stack = *self.stack_at(slot)?;
        let is_foreign = matches!(slot, Slot::Chest(_)) && self.opens_foreign();
        if is_foreign && !stack.is_empty() {
            return Some(Notice::Locked);
        }
        let notice = self.throw(&mut stack, count);
        *self.stack_at(slot)? = stack;
        notice
    }

    fn stack_at(&mut self, slot: Slot) -> Option<&mut Stack> {
        match slot {
            Slot::Bag(i) => self.bag.slots.get_mut(i),
            Slot::Chest(i) => {
                let opened = self.opened()?;
                self.buildings[opened].slots().get_mut(i)
            }
        }
    }

    fn throw(&mut self, stack: &mut Stack, count: u32) -> Option<Notice> {
        let parcel = stack.take(count);
        let item = parcel.item;
        if parcel.is_empty() {
            return None;
        } else if !item.is_rented() {
            self.drops.throw(self.uid, &self.hero, parcel);
            return Some(Notice::Thrown(item, parcel.count));
        }
        // Прокат забирает все копии и закрывает срок.
        *stack = Stack::EMPTY;
        let gear = item.ski_gear().unwrap_or(item);
        self.return_gear(gear);
        Some(Notice::Returned(gear))
    }

    /// Сделать вещь лапками, а в мастерской — просто взять. `None` — рецепт ещё закрыт или в списке
    /// такого нет.
    pub fn craft(&mut self, line: Line) -> Option<Notice> {
        let is_listed = match line {
            Line::Recipe(number) => number < self.catalog.recipes().len(),
            Line::Free(_) => self.is_workshop(),
        };
        if !is_listed {
            return None;
        }
        let (item, count) = line.output(&self.catalog);
        let Line::Recipe(number) = line else {
            // Под ноги мастерская не сыплет: вещей там сколько угодно.
            let left = self.bag.add(&self.catalog, Stack::new(item, count)).count;
            let (count, full) = (count - left, left > 0);
            return Some(Notice::Given { item, count, full });
        };
        let recipe = self.catalog.recipes()[number];
        match self.bag.check_craft(&self.catalog, &recipe, &self.known()) {
            CraftCheck::Ready => {}
            CraftCheck::Missing => return Some(Notice::Lack(number)),
            CraftCheck::Locked => return None,
        }
        let left = self.bag.craft(&self.catalog, &recipe);
        let game = self.rest.get("game").unwrap_or(&Variant::Nil);
        let made = game.int("stats_crafted", 0) + 1;
        self.set_game("stats_crafted", Variant::Int(made));
        self.jot(Memo::Made(item, count));
        self.note_effort();
        let at = if !left.is_empty() {
            Side::Ground
        } else if self.bag.in_hotbar(item) {
            Side::Hotbar
        } else {
            Side::Bag
        };
        self.spill(left, self.hero.position, false);
        Some(Notice::Made(item, count, at))
    }

    /// Чего не хватает на рецепт и сколько.
    pub fn lack(&self, recipe: usize) -> Vec<(Item, u32)> {
        let inputs = self.catalog.recipes()[recipe].inputs().iter();
        let short = inputs.map(|&(item, need)| {
            let need = u32::from(need);
            (item, need.saturating_sub(self.bag.count_of(item)))
        });
        short.filter(|&(_, count)| count > 0).collect()
    }

    /// Вешают ли на открытый сундук замочек: только на свой, обычный (`Chest.stash_pack`).
    pub fn can_lock(&self) -> bool {
        self.opened().is_some_and(|i| {
            let building = &self.buildings[i];
            let owner = building.chest.as_ref().and_then(|chest| chest.owner);
            building.kind == Kind::Chest
                && !building.permanent
                && Some(building.cell) != self.camp_chest()
                && owner.is_none_or(|owner| owner == self.uid)
        })
    }

    /// Повесить замочек или снять его.
    pub fn switch_lock(&mut self) -> Option<Notice> {
        let i = self.opened().filter(|_| self.can_lock())?;
        let chest = self.buildings[i].chest.as_mut()?;
        chest.locked = !chest.locked;
        Some(Notice::Lock(chest.locked))
    }

    /// Станет ли меткой базы открытый сундук. У ящиков заказа и червя такой кнопки нет.
    pub fn marking(&self) -> Option<Marking> {
        let building = &self.buildings[self.opened()?];
        let chest = building.chest.as_ref()?;
        if building.kind != Kind::Chest {
            return None;
        }
        Some(if self.marked_chest() == Some(building.cell) {
            Marking::Here
        } else if Some(building.cell) == self.camp_chest() {
            Marking::Camp
        } else if self.is_neighbors(building) {
            Marking::Neighbor
        } else if chest.owner.is_some_and(|owner| owner != self.uid) {
            Marking::Foreign
        } else {
            Marking::Ready
        })
    }

    /// Сделать открытый сундук меткой базы.
    pub fn mark_base(&mut self) -> Option<Notice> {
        let marking = self.marking()?;
        if marking != Marking::Ready {
            return Some(Notice::Unmarked(marking));
        }
        let cell = self.buildings[self.opened()?].cell;
        self.move_mark(cell);
        Some(Notice::Marked)
    }
}

impl Building {
    fn middle(&self) -> Vec2 {
        center((self.cell.x, self.cell.y))
    }

    /// Ячейки сундука или ящика. У остальных построек их нет.
    pub(super) fn slots(&mut self) -> &mut [Stack] {
        let chest = self.chest.as_mut();
        chest.map_or(&mut [], |Chest { slots, .. }| slots)
    }
}
