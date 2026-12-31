//! Чужое в сундуке соседа (ADR-009, § 21). Положить туда можно что угодно, а взять — только своё: запас он добывал сам. Своё
//! — это блоки котика, которые сосед снял со своих построек, и то, что котик положил сам, пока сосед не пустил это в дело.
//! Что соседу не пригодится, он через двадцать секунд выставляет к табличке: сундук — не чужой склад.

use super::{add, count_of, rules::Print, spend, Counts, Keeper, Post};
use crate::{
    catalog::{Item, Place, Tile},
    drops::MAGNET,
    inventory::Stack,
    paws::Event,
    world::{guests::moving::change, Chest, GameWorld},
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};
use core::{cmp::Reverse, mem::take};

/// Столько секунд ненужное лежит в сундуке: до этого «Забрать своё» вернёт всё разом.
pub(super) const JUNK: f64 = 20.0;
/// Столько видов вещей называет строка «твоё: …», остальное — числом.
const SHOWN: usize = 3;
/// На стольких клетках своих построек он помнит, чей там блок.
const PLACED: usize = 512;
/// Котик у таблички, если выставленное тут же прыгнет ему в лапы. Запас — вещь падает не точно в середину.
const BESIDE: f64 = 0.75;

/// Счёт: номер котика и что за ним числится.
pub(super) type Book = Vec<(i64, Counts)>;

/// За котиком числится больше.
pub(super) fn owe(book: &mut Book, uid: i64, item: Item, count: u32) {
    let known = book.iter().position(|&(known, _)| known == uid);
    let i = known.unwrap_or_else(|| {
        book.push((uid, Counts::new()));
        book.len() - 1
    });
    add(&mut book[i].1, item, count);
}

/// За котиком числится меньше.
fn repay(book: &mut Book, uid: i64, item: Item, count: u32) {
    if let Some((_, counts)) = book.iter_mut().find(|(known, _)| *known == uid) {
        spend(counts, item, count);
    }
    book.retain(|(_, counts)| !counts.is_empty());
}

fn owed(book: &Book, item: Item) -> u32 {
    book.iter().map(|(_, counts)| count_of(counts, item)).sum()
}

fn debts(book: &Book, uid: i64) -> Counts {
    let known = book.iter().find(|(known, _)| *known == uid);
    known.map_or_else(Counts::new, |(_, counts)| counts.clone())
}

impl Keeper {
    /// Что он числил за котиком `from`, теперь за котиком `to`.
    pub(in crate::world) fn make_over(&mut self, from: i64, to: i64) {
        for book in [&mut self.finds_of, &mut self.back, &mut self.lent] {
            for (item, count) in debts(book, from) {
                repay(book, from, item, count);
                owe(book, to, item, count);
            }
        }
        for (_, uid, _) in &mut self.placed {
            change(uid, from, to);
        }
    }

    /// Чужой блок снят с его постройки. Кто его поставил, известно — вещь числится за ним, а нет — это находка соседа.
    pub(super) fn keep_find(&mut self, cell: Cell, have: Tile, find: Item) {
        if find == Item::NONE {
            return;
        }
        let known = self.placed.iter().position(|&(known, ..)| known == cell);
        match known.map(|i| self.placed.remove(i)) {
            Some((_, uid, tile)) if tile == have.0 => owe(&mut self.finds_of, uid, find, 1),
            _ => add(&mut self.finds, find, 1),
        }
    }
}

impl GameWorld {
    /// Чем сосед располагает сам: блоки игроков, которые он для них бережёт, не в счёт (`own_stock`).
    pub(super) fn own_stock(&self, keeper: &Keeper, post: Cell) -> Counts {
        let mut stock = self.keeper_stock(post);
        for (item, count) in &mut stock {
            *count = count.saturating_sub(owed(&keeper.back, *item));
        }
        stock
    }

    /// Положить вещи в его сундук, а чему нет места — на землю у таблички. Сколько легло в сундук (`_stow`).
    pub(super) fn keeper_stows(&mut self, post: &Post, item: Item, count: u32) -> u32 {
        let parcel = Stack::new(item, count);
        let left = match self.keeper_chest(post.cell) {
            Some(chest) => self.buildings[chest].stow(&self.catalog, parcel),
            None => parcel,
        };
        self.lay_out(post, item, left.count, None);
        count - left.count
    }

    /// Положить вещи у таблички. Чью вещь он вернул, того она и ждёт (`_lay_out`).
    pub(super) fn lay_out(&mut self, post: &Post, item: Item, count: u32, owner: Option<i64>) {
        if count == 0 || item == Item::NONE {
            return;
        }
        let at = post.middle().offset(0.0, -4.0);
        let parcel = Stack::new(item, count);
        self.spill(parcel, at, owner.is_some());
        self.drops.hold_last(owner.map_or(0, |uid| uid.max(0)));
    }

    /// Счёт чужого — не больше того, что лежит в сундуке. Чего не хватает, то он пустил в дело: у того, за кем числится
    /// больше, и убывает (`_owes_fit`).
    pub(super) fn settle_debts(&mut self, keeper: &mut Keeper, post: &Post) {
        if keeper.back.is_empty() && keeper.lent.is_empty() {
            return;
        }
        let mut room = self.keeper_stock(post.cell);
        let mut spent = Book::new();
        for is_lent in [false, true] {
            let book = if is_lent {
                &mut keeper.lent
            } else {
                &mut keeper.back
            };
            let mut items: Vec<Item> = Vec::new();
            for &(item, _) in book.iter().flat_map(|(_, counts)| counts) {
                if !items.contains(&item) {
                    items.push(item);
                }
            }
            for item in items {
                let mut over = owed(book, item).saturating_sub(count_of(&room, item));
                while over > 0 {
                    let most = book
                        .iter()
                        .map(|(uid, counts)| (count_of(counts, item), Reverse(*uid)));
                    let Some((1.., Reverse(uid))) = most.max() else {
                        break;
                    };
                    repay(book, uid, item, 1);
                    if is_lent {
                        owe(&mut spent, uid, item, 1);
                    }
                    over -= 1;
                }
                // Что числится в этом счёте, следующему не достаётся.
                let left = count_of(&room, item).saturating_sub(owed(book, item));
                room.retain(|&(known, _)| known != item);
                room.push((item, left));
            }
        }
        for (uid, counts) in spent {
            let (name, goods) = (&post.charter.name, self.list_pack(&counts));
            let words = format!("{name} пустил в дело твоё: {goods}. Спасибо за помощь!");
            self.tell_one(uid, &words);
        }
    }

    /// «Камень ×5, Доски ×3 и ещё 2 шт»: сначала то, чего больше (`list_pack`).
    fn list_pack(&self, counts: &Counts) -> String {
        let mut rows = counts.clone();
        rows.sort_by_key(|&(item, count)| (Reverse(count), item.0));
        let shown = rows.iter().take(SHOWN);
        let shown =
            shown.map(|&(item, count)| format!("{} ×{count}", self.catalog.item_name(item)));
        let mut words = shown.collect::<Vec<String>>().join(", ");
        let rest: u32 = rows.iter().skip(SHOWN).map(|(_, count)| count).sum();
        if rest > 0 {
            words += &format!(" и ещё {rest} шт");
        }
        words
    }

    /// Прыгнет ли выложенное у таблички прямо ему в лапы.
    fn is_beside_post(&self, uid: i64, post: &Post) -> bool {
        self.seat_of(uid).is_some_and(|who| {
            let reach = MAGNET * self.traits_of(who).magnet * BESIDE;
            !self.bag_of(who).is_full()
                && self.cat(who).position.distance_to(post.middle()) <= reach
        })
    }

    /// Блоки игроков, снятые с построек соседа: нужные ему лежат в сундуке и числятся за хозяевами, остальные ждут их у
    /// таблички.
    pub(super) fn return_blocks(&mut self, keeper: &mut Keeper, post: &Post, print: &Print) {
        for (uid, counts) in take(&mut keeper.finds_of) {
            let (mut kept, mut laid) = (Counts::new(), Counts::new());
            for (item, count) in counts {
                if !print.wanted.contains(item) {
                    self.lay_out(post, item, count, Some(uid));
                    add(&mut laid, item, count);
                    continue;
                }
                let stowed = self.keeper_stows(post, item, count);
                if stowed > 0 {
                    owe(&mut keeper.back, uid, item, stowed);
                    add(&mut kept, item, stowed);
                }
            }
            if !kept.is_empty() {
                let goods = self.list_pack(&kept);
                let words = format!("Твои блоки с постройки соседа — в его сундуке: {goods}. Вернёт кнопка «Забрать своё».");
                self.tell_one(uid, &words);
            }
            if !laid.is_empty() {
                let goods = self.list_pack(&laid);
                let words = if self.is_beside_post(uid, post) {
                    format!("Твои блоки с постройки соседа вернулись тебе в рюкзак: {goods}.")
                } else {
                    format!("Твои блоки с постройки соседа лежат у его таблички: {goods}.")
                };
                self.tell_one(uid, &words);
            }
        }
    }

    /// Что игроки положили, а ему не пригодится, — к табличке (`_junk_out`).
    pub(super) fn put_junk_out(&mut self, keeper: &mut Keeper, post: &Post) {
        keeper.junk = None;
        let Some(chest) = self
            .keeper_chest(post.cell)
            .filter(|_| !keeper.lent.is_empty())
        else {
            return;
        };
        self.settle_debts(keeper, post);
        let print = self.keeper_print(keeper, post);
        for (uid, counts) in keeper.lent.clone() {
            let mut laid = Counts::new();
            for (item, count) in counts {
                if print.wanted.contains(item) {
                    continue;
                }
                let taken = self.buildings[chest]
                    .take_out(Stack::new(item, count))
                    .count;
                if taken > 0 {
                    self.lay_out(post, item, taken, Some(uid));
                    repay(&mut keeper.lent, uid, item, taken);
                    add(&mut laid, item, taken);
                }
            }
            if laid.is_empty() {
                continue;
            }
            let goods = self.list_pack(&laid);
            let words = if self.is_beside_post(uid, post) {
                format!("Соседу это не пригодится — вернулось тебе в рюкзак: {goods}.")
            } else {
                format!("Соседу это не пригодится — лежит у его таблички: {goods}.")
            };
            self.tell_one(uid, &words);
        }
    }

    // ------------------------------------------------------------------ КОТИК У СУНДУКА

    /// Номер таблички, если сундук `i` — соседа.
    fn post_of_chest(&self, i: usize) -> Option<usize> {
        let post = self.keeper_post()?;
        (self.keeper_chest(self.buildings[post].cell) == Some(i)).then_some(post)
    }

    /// Запас соседа: сундук у его таблички, который никому не забрать (`Chest.neighbour`).
    pub(in crate::world) fn keeper_store(&self) -> Option<usize> {
        let post = self.buildings[self.keeper_post()?].cell;
        let chest = self.keeper_chest(post);
        chest.filter(|&i| self.buildings[i].permanent)
    }

    /// Открыт ли сундук соседа: «Забрать всё» в его окне — «Забрать своё».
    pub fn opens_keeper_chest(&self) -> bool {
        self.opened().and_then(|i| self.post_of_chest(i)).is_some()
    }

    /// Что лежит в открытом сундуке соседа, пока котик не положил туда своего. `None` — открыт не он.
    pub(in crate::world) fn keeper_goods_now(&self) -> Option<Vec<(Item, u32)>> {
        let post = self.opened().and_then(|i| self.post_of_chest(i))?;
        Some(self.keeper_stock(self.buildings[post].cell))
    }

    /// Котик, чей ход, положил вещи сам: они числятся за ним, пока сосед не пустит их в дело (`note_put`).
    pub(in crate::world) fn note_put(&mut self, before: Option<Vec<(Item, u32)>>) {
        let (Some(before), Some(i)) = (before, self.keeper_post()) else {
            return;
        };
        let (uid, nick) = (self.uid, self.sower.nick.clone());
        self.with_keeper(i, |world, keeper, post| {
            let print = world.keeper_print(keeper, post);
            let mut help = 0;
            for (item, count) in world.keeper_stock(post.cell) {
                let more = count.saturating_sub(count_of(&before, item));
                if more == 0 {
                    continue;
                }
                owe(&mut keeper.lent, uid, item, more);
                if print.wanted.contains(item) {
                    help += i64::from(more);
                } else {
                    keeper.junk = Some(JUNK);
                }
            }
            world.note_help(keeper, &nick, help);
        });
    }

    /// Помощь соседу — в хронику мира, за вычетом взятого назад: положить и забрать — не помощь. Он строит — она идёт и на
    /// табличку этой постройки (`_note_help`).
    fn note_help(&mut self, keeper: &mut Keeper, nick: &str, more: i64) {
        if nick.is_empty() || more == 0 {
            return;
        }
        let tally = |list: &mut Vec<(String, i64)>| {
            let known = list.iter().position(|(known, _)| known == nick);
            known.unwrap_or_else(|| {
                list.push((nick.into(), 0));
                list.len() - 1
            })
        };
        let gave = tally(&mut keeper.gave);
        keeper.gave[gave].1 += more;
        let noted = tally(&mut keeper.noted);
        let short = keeper.gave[gave].1.max(0) - keeper.noted[noted].1;
        if short != 0 {
            let day = self.clock.day;
            keeper.noted[noted].1 += self.chronicle.gift(day, nick, short);
        }
        if keeper.library.is_busy || keeper.is_inventing() {
            let helps = tally(&mut keeper.build_help);
            let count = &mut keeper.build_help[helps].1;
            *count = (*count + more).max(0);
            keeper.build_help.retain(|&(_, count)| count > 0);
        }
    }

    /// Сколько нужных блоков принёс соседу этот котик, если верить хронике. Прибавилось — звёздочка в
    /// [паспорт](crate::passport).
    pub fn gifts_to_keeper(&self) -> i64 {
        self.chronicle.gifts_of(&self.sower.nick)
    }

    /// Котик, чей ход, поставил на последнем шаге блоки. На клетках построек соседа тот запомнит, чьи они (`note_block`).
    pub fn note_blocks(&mut self) {
        let Some(i) = self.keeper_post() else {
            return;
        };
        let placed = self.paws.events.iter().filter_map(|event| {
            let &Event::Used { cell: (x, y), item } = event else {
                return None;
            };
            match self.catalog.item(item).place {
                Place::Tile(tile) => Some((Cell { x, y }, tile)),
                _ => None,
            }
        });
        for (cell, tile) in placed.collect::<Vec<(Cell, Tile)>>() {
            self.note_block(i, cell, tile);
        }
    }

    fn note_block(&mut self, i: usize, cell: Cell, tile: Tile) {
        let uid = self.uid;
        self.with_keeper(i, |world, keeper, post| {
            if !world.keeper_print(keeper, post).holds(cell) {
                return;
            }
            if keeper.placed.len() >= PLACED {
                keeper.placed.clear();
            }
            keeper.placed.retain(|&(known, ..)| known != cell);
            keeper.placed.push((cell, uid, tile.0));
        });
    }

    /// Что в сундуке соседа числится за котиком, чей ход (`mine_of`).
    pub fn own_in_keeper_chest(&self) -> Vec<(Item, u32)> {
        let Some((keeper, post)) = self.keeper().zip(self.keeper_post()) else {
            return Vec::new();
        };
        let stock = self.keeper_stock(self.buildings[post].cell);
        let mut own = Counts::new();
        for book in [&keeper.back, &keeper.lent] {
            for (item, count) in debts(book, self.uid) {
                add(&mut own, item, count);
            }
        }
        for (item, count) in &mut own {
            *count = (*count).min(count_of(&stock, *item));
        }
        own.retain(|&(_, count)| count > 0);
        own
    }

    /// Сколько вещей в каждой ячейке открытого сундука соседа — котика, чей ход: своё раскладывается по стопкам по порядку
    /// (`chest_mine_marks`).
    pub fn own_in_slots(&self) -> [u32; Chest::SIZE] {
        let mut own = [0; Chest::SIZE];
        let opened = self.opened().filter(|_| self.opens_keeper_chest());
        let Some(chest) = opened.and_then(|i| self.buildings[i].chest.as_ref()) else {
            return own;
        };
        let mut left = self.own_in_keeper_chest();
        for (own, stack) in own.iter_mut().zip(&chest.slots) {
            *own = count_of(&left, stack.item).min(stack.count);
            spend(&mut left, stack.item, *own);
        }
        own
    }

    /// «Забрать своё»: сначала блоки с построек соседа, потом то, что котик положил сам, — сколько влезет в рюкзак. Ответ —
    /// слова для окна (`take_mine`).
    pub(in crate::world) fn take_own(&mut self) -> Option<String> {
        let i = self.keeper_post()?;
        let (uid, nick) = (self.uid, self.sower.nick.clone());
        self.with_keeper(i, |world, keeper, post| {
            world.settle_debts(keeper, post);
            let print = world.keeper_print(keeper, post);
            let chest = world.keeper_chest(post.cell)?;
            let (mut got, mut help, mut waits) = (Counts::new(), 0, false);
            for is_lent in [false, true] {
                let book = if is_lent { &keeper.lent } else { &keeper.back };
                for (item, count) in debts(book, uid) {
                    let count = count.min(world.buildings[chest].count_of(item));
                    let left = world.bag.add(&world.catalog, Stack::new(item, count)).count;
                    waits |= left > 0;
                    let taken = count - left;
                    if taken == 0 {
                        continue;
                    }
                    world.buildings[chest].take_out(Stack::new(item, taken));
                    let book = if is_lent {
                        &mut keeper.lent
                    } else {
                        &mut keeper.back
                    };
                    repay(book, uid, item, taken);
                    add(&mut got, item, taken);
                    if is_lent && print.wanted.contains(item) {
                        help += i64::from(taken);
                    }
                }
            }
            // Взятое назад — уже не помощь.
            world.note_help(keeper, &nick, -help);
            let goods = world.list_pack(&got);
            Some(match (got.is_empty(), waits) {
                (false, false) => format!("Твоё из сундука соседа: {goods}."),
                (false, true) => {
                    format!("Твоё из сундука соседа: {goods}. Рюкзак полон — остальное подождёт.")
                }
                (true, true) => "Рюкзак полон: твоё подождёт в сундуке соседа.".into(),
                (true, false) => {
                    "Твоего тут нет: это запас соседа. Положить можно, взять — только своё.".into()
                }
            })
        })
        .flatten()
    }

    /// Что сказать котику, который открыл сундук соседа (`chest_note`).
    pub(in crate::world) fn keeper_chest_words(&self) -> String {
        let own = self.own_in_keeper_chest();
        if own.is_empty() {
            return "Сундук соседа: положить можно, взять — только своё.".into();
        }
        let goods = self.list_pack(&own);
        format!("В сундуке соседа лежит твоё: {goods}. Вернёт кнопка «Забрать своё».")
    }
}
