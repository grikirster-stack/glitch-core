//! Торговля на доске: прилавок и его покупатели, почта с заказами других краёв и книга товаров.

use super::{Entry, Mark, Row, Section, Stamp, Yard};
use crate::{
    catalog::{
        balance::{MAIL_FUEL, MAIL_TILL, WORK_CHEST_CELLS},
        Item,
    },
    terrain::Biome,
    world::{
        voyage::words::land,
        work::{
            mail::{Offer, Service},
            market::{self, STARS},
            sample::listed,
            stall::Trade,
            words::fishes,
            GameWorld,
        },
    },
};
use alloc::{borrow::ToOwned, format, string::String, vec, vec::Vec};
use core::cmp::Ordering;

const STALL_HOW: &str = "Выполни задание жителя Мурграда — откроется рецепт прилавка, и \
                                    горожане придут за покупками.";
pub(super) const MAIL_HOW: &str =
    "С прилавком откроется почтовая площадка: ракета возит товары другим \
                                   краям и привозит рыбки.";
/// Столько названий книга товаров перечисляет, остальные — «и ещё N».
const NAMED: usize = 3;

/// «Стекло, Уголь и Фонарь», а длиннее — «Стекло, Уголь, Фонарь и ещё 2».
fn names_words(names: Vec<String>) -> String {
    if names.len() > NAMED + 1 {
        let more = names.len() - NAMED;
        return format!("{} и ещё {more}", names[..NAMED].join(", "));
    }
    listed(names)
}

impl GameWorld {
    fn item_title(&self, item: Item) -> String {
        self.catalog.item_name(item).to_owned()
    }

    // ------------------------------------------------------------------ ПРИЛАВОК

    pub(super) fn stall_section(&self, stall: Option<usize>) -> Section {
        let found = stall.and_then(|i| Some((i, self.stall(i)?)));
        let Some((i, stall)) = found else {
            return Section::new("ПРИЛАВОК", "", vec![self.missing_stall()]);
        };
        let cell = self.buildings[i].cell;
        let place = || Some(self.item_title(Item::STALL));
        let (words, mark) = self.guests_words(i);
        let farm = self
            .household(self.uid)
            .filter(|_| stall.trade != Trade::Nobody);
        let came = farm.filter(|farm| !farm.plan.is_empty());
        let came = came.map(|farm| format!("{} из {}", farm.came, farm.plan.len()));
        let mut rows = vec![Row {
            count: came.unwrap_or_default(),
            place: place(),
            ..Row::new(Item::STALL, "Покупатели", words, mark).at(cell)
        }];
        if let Some(&first) = stall.forecast.first() {
            let words = self.item_titles(&stall.forecast);
            rows.push(Row {
                place: place(),
                ..Row::new(first, "Завтра спросят", words, Mark::Tells).at(cell)
            });
        }
        let note = match market::halves(stall.streak, self.has_seller(i)) {
            4 => format!("серия {}, рыбок ×2", stall.streak),
            3 => format!("серия {}, рыбок ×1,5", stall.streak),
            _ => String::new(),
        };
        Section::new("ПРИЛАВОК", note, rows)
    }

    /// Прилавка во дворе нет. Лежит в рюкзаке, пока копится урожай, — продаст его только лапа хозяина.
    fn missing_stall(&self) -> Row {
        let is_carried = self.bag.count_of(Item::STALL) > 0;
        let Some(chest) = self.idle_harvest().filter(|_| is_carried) else {
            return Row::tip(self.stall_how());
        };
        let words = "лежит в рюкзаке, а урожай копится — поставь его у этого ящика";
        Row {
            is_daily: true,
            ..Row::new(Item::STALL, "Прилавок", words, Mark::Asks).at(self.buildings[chest].cell)
        }
    }

    /// Откуда берётся прилавок и куда его ставят.
    pub(super) fn stall_how(&self) -> String {
        let put = if self.bag.count_of(Item::STALL) > 0 {
            "Прилавок у тебя в рюкзаке: поставь его"
        } else if self.makes(Item::STALL) {
            "Рецепт прилавка уже открыт: сделай прилавок и поставь"
        } else {
            return STALL_HOW.to_owned();
        };
        format!(
            "{put} не дальше {WORK_CHEST_CELLS} клеток от сундука с товаром — и горожане придут за покупками."
        )
    }

    /// Кто у прилавка ждёт. Первым — тот, чьего заказа в сундуках нет: ему нужна лапа хозяина.
    fn guests_words(&self, i: usize) -> (String, Mark) {
        let Some(stall) = self.stall(i) else {
            return (String::new(), Mark::Waits);
        };
        let mut queued = stall.queue.iter().filter(|guest| guest.is_queued());
        let lacking = queued.find(|guest| !guest.ready);
        let (words, mark) = match stall.trade {
            Trade::Spare | Trade::Nobody => {
                ("закрыт: работает только первый твой прилавок", Mark::Waits)
            }
            _ if lacking.or(stall.waiting()).is_some() => {
                let guest = lacking.or(stall.waiting()).into_iter();
                let words = guest.map(|guest| {
                    let order = self.order_words(guest.ware.item, guest.ware.count);
                    format!("{} просит: {order}", guest.name())
                });
                let words: String = words.collect();
                return match lacking {
                    Some(_) => (words, Mark::Asks),
                    None => (words + " — берёт из сундука", Mark::Works),
                };
            }
            Trade::Night => ("прилавок спит до утра", Mark::Sleeps),
            Trade::Done => ("на сегодня все пришли", Mark::Works),
            Trade::Far => (
                "прилавок закрыт: ты далеко, покупатели подождут",
                Mark::Waits,
            ),
            Trade::Closed => ("прилавок закрыт: красный луч", Mark::Waits),
            // Товара оставшихся в сундуках нет, а без хозяина у прилавка они не приходят.
            Trade::Open if stall.calls => {
                let rest = self
                    .household(self.uid)
                    .map_or(&[][..], |farm| farm.waiting());
                let words = format!("ждут тебя у прилавка: {}", self.orders_words(rest));
                return (words, Mark::Waits);
            }
            Trade::Open if !stall.has_chest => (
                "поставь рядом сундук с товаром — будут брать сами",
                Mark::Asks,
            ),
            Trade::Open => ("прилавок открыт: покупатель скоро придёт", Mark::Works),
        };
        (words.to_owned(), mark)
    }

    // ------------------------------------------------------------------ ПОЧТА

    pub(super) fn mail_section(&self, pad: Option<usize>) -> Section {
        let found = pad.and_then(|i| Some((i, self.mail_pad(i)?)));
        let Some((i, pad)) = found else {
            return Section::new("ПОЧТА", "", vec![Row::tip(MAIL_HOW)]);
        };
        let cell = self.buildings[i].cell;
        let ready = pad.board.iter().filter(|offer| offer.is_ready).count();
        let (words, mark) = match pad.service {
            Service::Spare | Service::Nobody => (
                "закрыта: работает только первая твоя площадка".to_owned(),
                Mark::Waits,
            ),
            Service::NoChest => ("поставь рядом сундук для посылок".to_owned(), Mark::Asks),
            _ if pad.away => (
                "в пути: вернётся на рассвете с рыбками и письмом".to_owned(),
                Mark::Works,
            ),
            _ if pad.till >= MAIL_TILL => (
                "ящик полон: забери рыбок или освободи копилку".to_owned(),
                Mark::Asks,
            ),
            _ if ready > 0 => {
                let all = pad.board.len();
                let words = format!("улетит на рассвете: готово заказов {ready} из {all}");
                (words, Mark::Works)
            }
            _ => (
                "ждёт посылок: положи заказанное в сундук рядом".to_owned(),
                Mark::Waits,
            ),
        };
        let mut rows = vec![Row::new(Item::MAIL_PAD, "Ракета", words, mark).at(cell)];
        if pad.till > 0 {
            let words = format!("{}: забери или поставь копилку рядом", fishes(pad.till));
            rows.push(Row {
                why: Some("рыбки ждут"),
                ..Row::new(Item::FISH_PAIL, "Почтовый ящик", words, Mark::Asks).at(cell)
            });
        }
        rows.extend(pad.board.iter().map(|offer| Row {
            place: Some("Ракета".to_owned()),
            ..self.offer_row(offer).at(cell)
        }));
        Section::new("ПОЧТА", "", rows)
    }

    /// Посылка краю: что и сколько, где она лежит и сколько за неё дадут.
    fn offer_row(&self, offer: &Offer) -> Row {
        let parcel = offer.parcel;
        let lies = match offer {
            Offer { is_ready: true, .. } => "уже в сундуке",
            // Без «?»: запас можно держать подальше от ракеты нарочно, чтобы она его не продала.
            Offer {
                is_stored: true, ..
            } => "есть в сундуках хозяйства: донеси к ракете",
            _ => "положи в сундук",
        };
        // Заказ угля не готов: ракете нужен ещё и свой уголь на старт.
        let fuel = if parcel.item == Item::COAL && !offer.is_ready {
            format!(" (и ещё {MAIL_FUEL} угля на старт)")
        } else {
            String::new()
        };
        let order = self.order_words(parcel.item, parcel.count);
        let [to, _] = self.mail_names(parcel.to);
        let price = match offer.price {
            Ordering::Greater => " ▲",
            Ordering::Less => " ▼",
            Ordering::Equal => "",
        };
        let extra = parcel.barter.map_or_else(String::new, |barter| {
            format!(" + {}", self.order_words(barter.item, barter.count))
        });
        let mark = if offer.is_ready {
            Mark::Works
        } else {
            Mark::Waits
        };
        Row {
            count: format!("{}{price}{extra}", fishes(parcel.price)),
            ..Row::new(parcel.item, to, format!("{order} — {lies}{fuel}"), mark)
        }
    }

    // ------------------------------------------------------------------ КНИГА ТОВАРОВ

    /// Что прилавок уже продавал, куда летала ракета — и чего ещё ни разу (`Farm.book_of`).
    pub(super) fn book_section(&self, yard: &Yard) -> Section {
        let stall = yard.stall.map(|i| self.sales_row(i));
        let pad = yard.pad.map(|i| self.parcels_row(i));
        Section::new("КНИГА ТОВАРОВ", "", stall.into_iter().chain(pad).collect())
    }

    fn sales_row(&self, i: usize) -> Row {
        let farm = self.household(self.uid);
        let stars = self.stall(i).map_or(1, |stall| market::stars(stall.hearts));
        let mut goods = market::goods(self.fields(), STARS);
        goods.sort_by_key(|&(_, star)| star);
        let stamps = goods.iter().map(|&(ware, star)| {
            let stamp = if farm.is_some_and(|farm| farm.has_sold(ware.item)) {
                Stamp::Done
            } else if star <= stars {
                Stamp::Open
            } else {
                Stamp::Locked
            };
            (ware.item, star, stamp)
        });
        let stamps: Vec<(Item, usize, Stamp)> = stamps.collect();
        let named = |fits: &dyn Fn(usize, Stamp) -> bool| -> Vec<Item> {
            let fits = stamps.iter().filter(|&&(_, star, stamp)| fits(star, stamp));
            fits.map(|&(item, ..)| item).collect()
        };
        let titles = |items: &[Item]| {
            let names = items.iter().map(|&item| self.item_title(item));
            names_words(names.collect())
        };
        let open = named(&|_, stamp| stamp == Stamp::Open);
        let locked = stamps.iter().filter(|(.., stamp)| *stamp == Stamp::Locked);
        let next = locked.map(|&(_, star, _)| star).min();
        let words = match next {
            _ if !open.is_empty() => format!(
                "ещё не продано: {} — положи в сундук у прилавка, за ними придут",
                titles(&open)
            ),
            Some(next) => format!(
                "всё, что спрашивают сейчас, уже продано; следующая звезда откроет: {}",
                titles(&named(&|star, stamp| star == next && stamp == Stamp::Locked))
            ),
            None => "продано всё, что спрашивают в этом краю".to_owned(),
        };
        let done = named(&|_, stamp| stamp == Stamp::Done).len();
        let strip = stamps
            .iter()
            .map(|&(item, _, stamp)| (Entry::Ware(item), stamp));
        let icon = open.first().copied().unwrap_or(Item::STALL);
        Row {
            count: format!("{done} из {}", goods.len()),
            place: Some(self.item_title(Item::STALL)),
            strip: strip.collect(),
            ..Row::new(icon, self.item_title(Item::STALL), words, Mark::Tells)
                .at(self.buildings[i].cell)
        }
    }

    /// Края, которые уже получили посылку, и те, кто ждёт первую.
    fn parcels_row(&self, i: usize) -> Row {
        let farm = self.household(self.uid);
        let lands = Biome::ALL
            .into_iter()
            .filter(|&land| land != self.land.biome);
        let strip = lands.map(|land| {
            let is_done = farm.is_some_and(|farm| farm.mail.has_sent(land));
            let stamp = if is_done { Stamp::Done } else { Stamp::Open };
            (land, stamp)
        });
        let strip: Vec<(Biome, Stamp)> = strip.collect();
        let waits = strip.iter().filter(|(_, stamp)| *stamp == Stamp::Open);
        let waits: Vec<String> = waits.map(|&(to, _)| land(to)[0].to_owned()).collect();
        let done = strip.len() - waits.len();
        let words = if waits.is_empty() {
            "посылку получил каждый край".to_owned()
        } else {
            format!("ещё ждут первую посылку: {}", names_words(waits))
        };
        let all = strip.len();
        let strip = strip
            .into_iter()
            .map(|(land, stamp)| (Entry::Land(land), stamp));
        Row {
            count: format!("{done} из {all}"),
            place: Some("Ракета".to_owned()),
            strip: strip.collect(),
            ..Row::new(Item::MAIL_PAD, "Почта", words, Mark::Tells).at(self.buildings[i].cell)
        }
    }
}
