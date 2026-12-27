//! Что говорит прилавок (scripts/machines/stall.gd): подсказка, ответ на E, строки о покупателях,
//! звёздах и товарах, которые впервые купили.

use super::{
    super::{
        gap,
        household::Sale,
        market::{self, Ware, STARS},
        words::plural,
        Duty, GameWorld, Why, SELF,
    },
    Guest, Trade,
};
use crate::catalog::{
    balance::{STALL_STREAK, WORKER_PAY, WORK_CHEST_CELLS},
    Item,
};
use alloc::{format, string::String, vec::Vec};

/// Имена покупателей по номеру.
pub const GUESTS: [&str; 16] = [
    "Сметанка",
    "Пузырёк",
    "Вафелька",
    "Барон",
    "Муся",
    "Клубочек",
    "Зефирка",
    "Васька",
    "Ватрушка",
    "Капелька",
    "Лучик",
    "Карандашик",
    "Мармеладка",
    "Башмачок",
    "Кисточка",
    "Чашечка",
];
/// Что открывает каждая звезда.
const GIFTS: [&str; STARS] = [
    "",
    "ещё один работник, навес и товары подороже: стекло и медные слитки",
    "ещё один работник, вывеска и новые товары",
    "ещё один работник, фонарики и товары мастера",
    "ещё один работник и золотая вывеска",
];
pub(super) const TILL: &str =
    "Выручку продавец кладёт в копилку: из неё работники берут рыбку за смену. \
                               Копилки полны — рыбки идут тебе.";
/// Чем помочь урожаю, до которого прилавок не достаёт.
pub(in crate::world::work) const FAR: &str =
    "урожай лежит далеко, прилавок его не видит. Сними прилавок и поставь рядом с ящиком урожая";
/// Столько заказов называют, когда зовут хозяина.
const NAMED: usize = 2;

pub(super) fn first_day(is_night: bool) -> &'static str {
    if is_night {
        "Ночью покупатели спят. Утром придёт первый — подожди его у прилавка."
    } else {
        "Прилавок открыт! Первый покупатель уже идёт — подожди его рядом."
    }
}

impl Guest {
    fn name(&self) -> &'static str {
        GUESTS[usize::from(self.who)]
    }
}

/// Товар чужому прилавку отдали из лап.
pub(super) fn thanks(guest: &Guest) -> String {
    let name = guest.name();
    format!("{name}: спасибо! Рыбки — тебе, сердечко — прилавку.")
}

/// Шестеро довольных подряд.
fn series(streak: i64) -> String {
    format!("Серия {streak}! Твои продажи ×2, у продавца ×1,5.")
}

/// «Звёзд 2 из 5, до следующей — 3 сердечка.» и серия, если она есть.
fn stars_words(hearts: i64, streak: i64) -> String {
    let mut words = format!("Звёзд {} из {STARS}", market::stars(hearts));
    if let Some(left) = market::hearts_left(hearts) {
        let hearts = plural(left, ["сердечко", "сердечка", "сердечек"]);
        words += &format!(", до следующей — {left} {hearts}");
    }
    words += ".";
    match market::halves(streak, false) {
        4 => words + " " + &series(streak),
        3 => words + &format!(" Серия {streak}: рыбок в полтора раза больше."),
        _ => words,
    }
}

impl GameWorld {
    /// «Яблоко × 5».
    pub(in crate::world::work) fn order_words(&self, item: Item, count: u32) -> String {
        format!("{} × {count}", self.catalog.item_name(item))
    }

    fn ware_words(&self, ware: &Ware) -> String {
        self.order_words(ware.item, ware.count)
    }

    /// Хозяин рядом, а оставшихся покупателей встречать некому. В первый раз — и что с этим делать.
    pub(super) fn call_words(&self, orders: &[Ware], is_taught: bool) -> String {
        let orders = orders.iter().take(NAMED).map(|ware| self.ware_words(ware));
        let orders = orders.collect::<Vec<_>>().join(", ");
        if is_taught {
            format!("У прилавка ждут тебя: просят {orders}.")
        } else {
            format!(
                "Покупатели ждут тебя у прилавка: просят {orders}. Положи товар в сундук рядом — \
                 придут и без тебя."
            )
        }
    }

    /// Пришёл тот, чьего заказа в сундуках нет. До первой продажи — и что делать.
    pub(super) fn arrival_words(&self, owner: i64, guest: &Guest) -> String {
        let (name, order) = (guest.name(), self.ware_words(&guest.ware));
        let is_new = self.household(owner).is_some_and(|farm| farm.sold == 0);
        let has = self.bag.count_of(guest.ware.item) >= guest.ware.count;
        let hint = if is_new && has {
            " У тебя это есть — подойди и отдай!"
        } else {
            ""
        };
        format!("У прилавка {name}: просит {order}.{hint}")
    }

    pub(super) fn loss_words(&self, guest: &Guest, streak: i64, is_hurt: bool) -> String {
        let (name, order) = (guest.name(), self.ware_words(&guest.ware));
        let mut words = format!("{name} ушёл без покупки: не дождался {order}.");
        if streak >= STALL_STREAK[0].into() {
            words += " Серия оборвалась.";
        }
        if is_hurt {
            words += " За день ушли трое — минус сердечко.";
        }
        words
    }

    /// Что сказать о продаже: звезда важнее серии, а серия — первой покупки и новой отметки в книге.
    pub(super) fn sale_words(
        &self,
        owner: i64,
        sale: &Sale,
        item: Item,
        is_green: bool,
        is_opening: bool,
    ) -> Option<String> {
        let farm = self.household(owner)?;
        let [some, many] = STALL_STREAK.map(i64::from);
        let mark = sale.is_first.then(|| self.mark_words(owner, item));
        if let Some(star) = sale.star {
            let gift = GIFTS[star - 1];
            return Some(format!(
                "Прилавок получил звезду {star} из {STARS}! Открылось: {gift}."
            ));
        } else if is_green && farm.streak == some {
            return Some(format!(
                "Серия {some}! Рыбок теперь в полтора раза больше — не упусти покупателя."
            ));
        } else if is_green && farm.streak == many {
            return Some(series(many));
        } else if is_opening {
            return Some(
                "Первая покупка! Успевай, пока полоска зелёная: сердечки ведут к звезде, а три \
                 довольных подряд — рыбок в полтора раза больше."
                    .into(),
            );
        } else if is_green {
            return mark;
        }
        let late = "Покупатель заждался: рыбки есть, а сердечка нет.";
        Some(mark.map_or(late.into(), |mark| format!("{late} {mark}")))
    }

    /// «Новая отметка в книге товаров: Стекло (8 из 21).»
    fn mark_words(&self, owner: i64, item: Item) -> String {
        let all = market::goods(self.land.biome, STARS);
        let farm = self.household(owner);
        let known = all
            .iter()
            .filter(|(ware, _)| farm.is_some_and(|farm| farm.has_sold(ware.item)));
        let name = self.catalog.item_name(item);
        let (known, all) = (known.count(), all.len());
        format!("Новая отметка в книге товаров: {name} ({known} из {all}).")
    }

    /// Заказ, который котик отдаст из рюкзака на клавишу E.
    pub fn handout_words(&self, i: usize) -> Option<String> {
        let guest = &self.stall(i)?.queue[self.handout(i)?];
        Some(self.ware_words(&guest.ware))
    }

    /// Одна строка о прилавке. Заказ, который можно отдать прямо сейчас, важнее чужих.
    pub(in crate::world::work) fn stall_hint(&self, i: usize) -> Option<String> {
        let stall = self.stall(i)?;
        let words = match stall.trade {
            Trade::Nobody => "Прилавок ничей: сними и поставь заново",
            Trade::Spare => "Прилавок закрыт: работает другой твой",
            trade => {
                if let Some(order) = self.handout_words(i) {
                    return Some(format!("Отдать: {order}"));
                } else if let Some(guest) = stall.waiting() {
                    return Some(format!("Просят: {}", self.ware_words(&guest.ware)));
                }
                match trade {
                    Trade::Far => "Прилавок закрыт: хозяин далеко",
                    Trade::Night | Trade::Done => "Что спросят завтра",
                    Trade::Closed => "Прилавок закрыт: красный луч",
                    _ if stall.calls => "Покупатели ждут хозяина у прилавка",
                    _ if !stall.has_chest => "Поставь рядом сундук с товаром",
                    _ => return Some(self.open_hint(i)),
                }
            }
        };
        Some(words.into())
    }

    /// Прилавок открыт, и у него пока никого.
    fn open_hint(&self, i: usize) -> String {
        let place = self.place(i);
        let far = self.far_harvest(i).filter(|_| place.owner == Some(SELF));
        if let Some(n) = far {
            let away = gap(self.buildings[i].cell, self.buildings[n].cell);
            let cells = plural(away.into(), ["клетка", "клетки", "клеток"]);
            return format!("Урожай далеко: {away} {cells}, а надо до {WORK_CHEST_CELLS}");
        }
        match place.worker.filter(|_| place.duty != Duty::Comes) {
            Some(seller) => format!("За прилавком {}, ждём покупателя", seller.nick()),
            None => "Прилавок открыт, ждём покупателя".into(),
        }
    }

    /// Что сейчас с прилавком — полной фразой, на клавишу E.
    pub fn stall_status(&self, i: usize) -> Option<String> {
        let (place, stall) = (self.place(i), self.stall(i)?);
        let seller = place.worker.map(|seller| seller.nick());
        match stall.trade {
            Trade::Nobody => {
                return Some(
                    "Прилавок ничей. Сними его и поставь заново — тогда к тебе придут покупатели."
                        .into(),
                );
            }
            Trade::Spare => {
                return Some(
                    "Работает только один твой прилавок — тот, что поставлен первым. Этот закрыт."
                        .into(),
                );
            }
            _ => {}
        }
        if let Some(guest) = stall.waiting() {
            let (name, order) = (guest.name(), self.ware_words(&guest.ware));
            let how = match seller {
                Some(seller) => format!("{seller} отдаст"),
                None => "возьмёт сам".into(),
            };
            return Some(format!(
                "{name} просит {order}. Положи товар в сундук рядом — {how}, или принеси в рюкзаке и \
                 отдай здесь."
            ));
        }
        let stars = stars_words(stall.hearts, stall.streak);
        let forecast = self.forecast_words(&stall.forecast);
        Some(match (stall.trade, seller) {
            (Trade::Far, _) => "Прилавок закрыт: хозяин далеко. Покупатели приходят, пока он рядом — или \
                                пока за прилавок может встать работник."
                .into(),
            (Trade::Night, _) => format!("Прилавок спит до утра. {forecast} {stars}"),
            (Trade::Done, _) => {
                format!("На сегодня покупатели кончились. {forecast} {stars}")
            }
            (Trade::Closed, _) => format!(
                "Прилавок закрыт: на него светит красный луч. Погаснет — покупатели придут. {stars}"
            ),
            _ if stall.calls => format!(
                "Покупатели ждут хозяина у прилавка: их товара в сундуках рядом нет. Товар в сундуке — \
                 придут и без хозяина. {stars}"
            ),
            _ if !stall.has_chest => format!(
                "Прилавок открыт. Поставь рядом сундук с товаром — покупатели будут брать сами. {stars}"
            ),
            (_, Some(seller)) => {
                let does = self.seller_words(i);
                format!("Прилавок открыт, за ним {seller}: {does}. {stars}")
            }
            _ => format!(
                "Прилавок открыт: покупатель скоро придёт. Свободный работник сам встанет за прилавок. \
                 {stars}"
            ),
        })
    }

    /// Чем занят продавец.
    fn seller_words(&self, i: usize) -> &'static str {
        let place = self.place(i);
        let is_rich = self.linked_pail(i).is_some() && self.treasury(place.owner) >= WORKER_PAY;
        match (place.duty, place.why) {
            (Duty::Sleeps, _) => "спит до рассвета",
            (Duty::Hungry, _) if is_rich => "берёт рыбку за смену",
            (Duty::Hungry, _) if self.is_zoneless(i) => "ждёт рыбку: вне зон копилок",
            (Duty::Hungry, _) => "ждёт рыбку: наполни копилку",
            (Duty::Comes, _) => "идёт сюда работать",
            (Duty::Idle, Some(Why::Nothing)) => "ждёт покупателей",
            (Duty::Idle, Some(Why::NoSource)) => "ждёт: в сундуке нет товара",
            (Duty::Idle, Some(Why::Stop)) => "стоит: красный луч",
            _ => "продаёт",
        }
    }

    /// «Завтра спросят: Яблоко, Уголь и Стекло.»
    fn forecast_words(&self, items: &[Item]) -> String {
        let names = items.iter().map(|&item| self.catalog.item_name(item));
        let names: Vec<&str> = names.collect();
        match names.split_last() {
            None => String::new(),
            Some((last, [])) => format!("Завтра спросят: {last}."),
            Some((last, rest)) => format!("Завтра спросят: {} и {last}.", rest.join(", ")),
        }
    }
}
