//! Рюкзак, сундук и крафт лапками (scripts/core/inventory.gd, item_stack.gd,
//! ячейки и крафт из scripts/net/inv_ops.gd). Здесь только сами вещи. Слова для
//! игрока, расстояние до сундука и его замок проверяет тот, кто зовёт.

use crate::catalog::{Catalog, Item, ItemSet, Known, Recipe};
use crate::state::State;
use alloc::vec::Vec;

/// Стопка предметов. Пустая ячейка — EMPTY.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Stack {
    pub item: Item,
    pub count: u32,
    /// ДНК дерева, которую помнит семечко. Стопки с разной памятью не складываются.
    pub dna: i64,
    /// Сколько плодов в стопке точно принёс сборщик с грядки. Нужно соревнованию
    /// хозяйств (ADR-034), поэтому живёт только в сундуке.
    pub crop: u32,
}

impl Stack {
    pub const EMPTY: Self = Self {
        item: Item::NONE,
        count: 0,
        dna: 0,
        crop: 0,
    };

    pub fn new(item: Item, count: u32) -> Self {
        Self::with_dna(item, count, 0)
    }

    pub fn with_dna(item: Item, count: u32, dna: i64) -> Self {
        let stack = Self {
            item,
            count,
            dna,
            crop: 0,
        };
        if stack.is_empty() {
            Self::EMPTY
        } else {
            stack
        }
    }

    pub fn is_empty(&self) -> bool {
        self.item == Item::NONE || self.count == 0
    }

    pub(crate) fn same(&self, other: &Self) -> bool {
        self.item == other.item && self.dna == other.dna
    }

    /// Те же вещи без отметки урожая. Взятое в лапы её теряет.
    fn plain(self) -> Self {
        Self { crop: 0, ..self }
    }

    /// Берёт до amount предметов. Какие именно плоды ушли, неизвестно, поэтому
    /// отметок урожая становится меньше на столько же.
    pub fn take(&mut self, amount: u32) -> Self {
        let taken = Self {
            count: amount.min(self.count),
            ..self.plain()
        };
        self.count -= taken.count;
        self.crop = self.crop.saturating_sub(taken.count);
        if self.count == 0 {
            *self = Self::EMPTY;
        }
        taken
    }

    /// Докладывает из parcel, пока стопка не полна.
    fn fill(&mut self, parcel: &mut Self, limit: u32) {
        let moved = limit.saturating_sub(self.count).min(parcel.count);
        let crop = parcel.crop.min(moved);
        self.count += moved;
        self.crop += crop;
        parcel.count -= moved;
        parcel.crop -= crop;
    }
}

fn limit(world: &Catalog, item: Item) -> u32 {
    world.item(item).stack.into()
}

/// Раскладывает вещи по ячейкам. Сначала докладывает в такие же неполные стопки,
/// потом занимает пустые. Возвращает то, чему не хватило места.
pub fn stow(world: &Catalog, slots: &mut [Stack], mut parcel: Stack) -> Stack {
    if parcel.is_empty() {
        return Stack::EMPTY;
    }
    let limit = limit(world, parcel.item);
    for slot in &mut *slots {
        if slot.same(&parcel) {
            slot.fill(&mut parcel, limit);
        }
    }
    for slot in slots.iter_mut().filter(|slot| slot.is_empty()) {
        if parcel.count == 0 {
            break;
        }
        *slot = Stack {
            count: 0,
            crop: 0,
            ..parcel
        };
        slot.fill(&mut parcel, limit);
    }
    if parcel.count == 0 {
        Stack::EMPTY
    } else {
        parcel
    }
}

/// Перекладывает до amount предметов из одной ячейки в другую. В пустую — сколько
/// просили, в такую же стопку — сколько влезет. Другой предмет меняется местами
/// целой стопкой, если просили swap. Возвращает, сколько ушло из from.
pub fn transfer(world: &Catalog, from: &mut Stack, to: &mut Stack, amount: u32, swap: bool) -> u32 {
    if from.is_empty() || amount == 0 {
        0
    } else if to.is_empty() {
        *to = from.take(amount);
        to.count
    } else if to.same(from) {
        let room = limit(world, to.item).saturating_sub(to.count);
        let taken = from.take(amount.min(room));
        to.count += taken.count;
        taken.count
    } else if swap && amount >= from.count {
        let moved = from.count;
        (*from, *to) = (to.plain(), from.plain());
        moved
    } else {
        0
    }
}

/// Итог перекладывания стопок: сколько ушло и сколько осталось на месте.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Moved {
    pub count: u32,
    pub left: u32,
}

impl Moved {
    fn stow(&mut self, world: &Catalog, from: &mut Stack, to: &mut [Stack]) {
        let left = stow(world, to, from.plain()).count;
        self.count += from.take(from.count - left).count;
        self.left += left;
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum CraftCheck {
    Ready,
    /// Рецепт ещё не открыт.
    Locked,
    Missing,
}

/// Рюкзак героя. Первые hotbar ячеек — хотбар. Ячейки от open и дальше заперты,
/// туда не кладут, но то, что в них лежит со старого сохранения, можно забрать.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Inventory {
    pub slots: [Stack; Self::SIZE],
    hotbar: usize,
    open: usize,
    pub selected: usize,
    /// Что уже побывало в рюкзаке за этот забег.
    pub seen: ItemSet,
}

impl Inventory {
    pub const SIZE: usize = 36;
    /// Хотбар телефона и хотбар ПК. Других не бывает.
    pub const HOTBARS: [usize; 2] = [6, 10];

    pub fn new(hotbar: usize) -> Self {
        Self {
            slots: [Stack::EMPTY; Self::SIZE],
            hotbar: Self::clamp_hotbar(hotbar),
            open: Self::SIZE,
            selected: 0,
            seen: ItemSet::default(),
        }
    }

    /// Битое число из профиля приводится к ближайшему из двух.
    fn clamp_hotbar(size: usize) -> usize {
        let [phone, desktop] = Self::HOTBARS;
        if size < (phone + desktop) / 2 {
            phone
        } else {
            desktop
        }
    }

    pub fn hotbar(&self) -> usize {
        self.hotbar
    }

    pub fn open(&self) -> usize {
        self.open
    }

    pub fn is_open(&self, slot: usize) -> bool {
        slot < self.open
    }

    /// Навык «Большой рюкзак» открывает ячейки рядами.
    pub fn set_open(&mut self, slots: usize) {
        self.open = slots.clamp(self.hotbar, Self::SIZE);
    }

    pub fn selected_stack(&self) -> Stack {
        self.slots.get(self.selected).copied().unwrap_or_default()
    }

    /// Берёт в лапу вещь из хотбара, если она там есть.
    pub fn hold(&mut self, item: Item) {
        let bar = &self.slots[..self.hotbar];
        if let Some(slot) = bar.iter().position(|slot| slot.item == item) {
            self.selected = slot;
        }
    }

    /// Берёт в лапу вещь, где бы в рюкзаке она ни лежала: из глубины меняет местами с той, что в
    /// лапе (`Player._take_in_hand`).
    pub fn grab(&mut self, item: Item) {
        if self.selected_stack().item == item {
            return;
        }
        let slots = &self.slots[..self.open.max(self.hotbar)];
        match slots.iter().position(|slot| slot.item == item) {
            Some(slot) if slot < self.hotbar => self.selected = slot,
            Some(slot) => self.swap(self.selected, slot),
            None => {}
        }
    }

    /// Тратит одну вещь из лапы.
    pub fn spend_held(&mut self) {
        if let Some(slot) = self.slots.get_mut(self.selected) {
            slot.take(1);
        }
    }

    /// Ступень лучшей кирки в рюкзаке. В лапу её не берут.
    pub fn pick_tier(&self) -> usize {
        let tiers = self.slots.iter().map(|slot| slot.item.pick_tier());
        tiers.max().unwrap_or(0)
    }

    /// Кладёт вещи в рюкзак и возвращает то, чему не хватило места. Новая находка
    /// попадает в seen, по нему открываются рецепты.
    pub fn add(&mut self, world: &Catalog, parcel: Stack) -> Stack {
        let left = stow(world, &mut self.slots[..self.open], parcel);
        if left.count < parcel.count {
            self.seen.insert(parcel.item);
        }
        left
    }

    /// То же, но мимо хотбара.
    pub fn pack(&mut self, world: &Catalog, parcel: Stack) -> Stack {
        let bag = self.hotbar.min(self.open)..self.open;
        let left = stow(world, &mut self.slots[bag], parcel);
        if left.count < parcel.count {
            self.seen.insert(parcel.item);
        }
        left
    }

    pub fn count_of(&self, item: Item) -> u32 {
        let same = self.slots.iter().filter(|slot| slot.item == item);
        same.map(|slot| slot.count).sum()
    }

    pub fn in_hotbar(&self, item: Item) -> bool {
        self.slots[..self.hotbar].iter().any(|s| s.item == item)
    }

    pub fn is_full(&self) -> bool {
        !self.slots[..self.open].iter().any(Stack::is_empty)
    }

    /// Тратит предметы на крафт или задание. false — столько нет, рюкзак не тронут.
    /// Семечки с памятью уходят последними.
    pub fn remove(&mut self, item: Item, mut amount: u32) -> bool {
        if self.count_of(item) < amount {
            return false;
        }
        for plain in [true, false] {
            for slot in &mut self.slots {
                if slot.item == item && (slot.dna == 0) == plain {
                    amount -= slot.take(amount).count;
                }
            }
        }
        true
    }

    /// Меняет ячейки местами. В запертую не кладут, из неё можно только забрать.
    pub fn swap(&mut self, a: usize, b: usize) {
        let accepts = |to: usize, from: usize| self.is_open(to) || self.slots[from].is_empty();
        if a.max(b) < Self::SIZE && accepts(a, b) && accepts(b, a) {
            self.slots.swap(a, b);
        }
    }

    /// Меняет размер хотбара. Лишние ячейки узкого хотбара переезжают в рюкзак,
    /// возвращается то, что не влезло и падает под ноги.
    pub fn set_hotbar(&mut self, world: &Catalog, size: usize) -> Vec<Stack> {
        let next = Self::clamp_hotbar(size);
        let (bar, bag) = self.slots[..self.open.max(self.hotbar)].split_at_mut(self.hotbar);
        let mut spilled = Vec::new();
        for slot in bar.iter_mut().skip(next) {
            let left = stow(world, bag, slot.plain());
            if !left.is_empty() {
                spilled.push(left);
            }
            *slot = Stack::EMPTY;
        }
        self.hotbar = next;
        self.selected = self.selected.min(next - 1);
        spilled
    }

    /// Быстро убирает стопку из хотбара в рюкзак или обратно.
    pub fn quick_move(&mut self, world: &Catalog, slot: usize) -> Moved {
        let mut moved = Moved::default();
        if slot >= Self::SIZE {
            return moved;
        }
        let mut stack = self.slots[slot];
        // После расширения хотбара открытых ячеек может быть меньше, чем в нём.
        let bag = self.hotbar.min(self.open)..self.open;
        let target = if slot < self.hotbar {
            bag
        } else {
            0..self.hotbar
        };
        moved.stow(world, &mut stack, &mut self.slots[target]);
        self.slots[slot] = stack;
        moved
    }

    /// Быстро кладёт стопку в сундук. None — прокатное, его в сундук не кладут.
    pub fn put(&mut self, world: &Catalog, slot: usize, chest: &mut [Stack]) -> Option<Moved> {
        let mut moved = Moved::default();
        if let Some(stack) = self.slots.get_mut(slot) {
            if stack.item.is_rented() {
                return None;
            }
            moved.stow(world, stack, chest);
        }
        Some(moved)
    }

    /// «Сложить всё» — рюкзак без хотбара и прокатного уходит в сундук.
    pub fn put_all(&mut self, world: &Catalog, chest: &mut [Stack]) -> Moved {
        let mut moved = Moved::default();
        for stack in &mut self.slots[self.hotbar..] {
            if !stack.item.is_rented() {
                moved.stow(world, stack, chest);
            }
        }
        moved
    }

    /// Забирает стопки из сундука — одну ячейку или, для «Забрать всё», весь сундук.
    pub fn take(&mut self, world: &Catalog, chest: &mut [Stack]) -> Moved {
        let mut moved = Moved::default();
        for stack in chest {
            let left = self.add(world, stack.plain()).count;
            moved.count += stack.take(stack.count - left).count;
            moved.left += left;
        }
        moved
    }

    /// Можно ли сделать вещь. Находки берутся из рюкзака, остальное о команде — из team.
    pub fn check_craft(&self, world: &Catalog, recipe: &Recipe, team: &Known) -> CraftCheck {
        let known = Known {
            seen: self.seen,
            ..*team
        };
        if !world.unlocked(recipe, &known) {
            CraftCheck::Locked
        } else if recipe
            .inputs()
            .iter()
            .any(|&(i, n)| self.count_of(i) < n.into())
        {
            CraftCheck::Missing
        } else {
            CraftCheck::Ready
        }
    }

    /// Делает вещь лапками. Возвращает то, чему не хватило места, оно падает под ноги.
    /// Перед этим check_craft должен ответить Ready.
    pub fn craft(&mut self, world: &Catalog, recipe: &Recipe) -> Stack {
        for &(item, count) in recipe.inputs() {
            self.remove(item, count.into());
        }
        self.add(world, Stack::new(recipe.out, recipe.amount.into()))
    }
}
