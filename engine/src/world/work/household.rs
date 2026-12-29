//! Хозяйство котика (`Farm.state` из scripts/world/farm.gd): сердечки и серия прилавка, заказы дня, книга
//! рыбок и книга товаров. Одно на все его постройки: снял прилавок и поставил заново — день и серия с
//! начала не идут.

use super::{
    mail::Mail,
    market::{self, top_items, Ware, MOST_HEARTS},
    words, Cell, GameWorld, Variant,
};
use crate::{
    catalog::{balance::STALL_LEFT_PENALTY, Item},
    godot::Dictionary,
    state::State,
    world::{cell, item},
};
use alloc::{format, string::String, vec::Vec};

/// Места чисел в книге рыбок: прилавок, почта, рыбалка, зарплата и то, что унесли тени.
pub(super) const TRADE: usize = 0;
pub(super) const MAIL: usize = 1;
pub(super) const CATCH: usize = 2;
pub(super) const PAY: usize = 3;
pub(super) const LOST: usize = 4;
const KEYS: usize = 5;
const MOST: i64 = 9999;
/// Столько заказов бывает в плане и столько разных вещей помнит список тех, кто ушёл ни с чем.
const ORDERS: usize = 8;
/// Столько товаров помнит книга.
const BOOK: usize = 64;
/// Столько вещей называет причина недобора.
const SHORT: usize = 2;

/// Книга рыбок: сколько пришло и ушло сегодня и вчера и сколько унёс налёт.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub(super) struct Ledger {
    day: i64,
    pub now: [i64; KEYS],
    pub was: [i64; KEYS],
    pub raid_now: i64,
    pub raid_was: i64,
}

/// Чего не хватило: сколько рыбок за это заплатили бы и сколько покупателей ушли без покупки.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub(super) struct Missed {
    pub item: Item,
    pub count: i64,
    pub fish: i64,
    pub guests: i64,
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Household {
    /// Сердечки покупателей. Из них складываются звёзды.
    pub hearts: i64,
    /// Довольных покупателей подряд.
    pub streak: i64,
    /// Половинка рыбки, которая осталась от прошлой продажи.
    half: i64,
    /// Смена, на которую составлен план, и сколько покупателей за неё пришло и ушло ни с чем.
    pub(super) day: i64,
    pub(super) came: usize,
    left: i64,
    pub(super) plan: Vec<Ware>,
    /// Заказы на завтра: их обещает прогноз, и до утра они не меняются.
    next: Vec<Ware>,
    next_day: i64,
    pub(super) sold: i64,
    /// Прилавок, который работает. Остальные прилавки хозяина — запасные.
    pub(super) stall: Option<Cell>,
    /// Сколько покупателей унесли каждый товар.
    goods: Vec<(Item, i64)>,
    missed: Vec<Missed>,
    /// Лучший итог за смену.
    pub(super) best: i64,
    ledger: Ledger,
    pub(super) mail: Mail,
    /// Сколько было праздников двора и в какую смену последний.
    pub(super) feasts: i64,
    pub(super) feast_day: i64,
    /// Знает ли хозяин, что его двор зовут на ярмарку. Сколько раз туда звала карточка «Сейчас» и в какую смену —
    /// в последний.
    pub(in crate::world) is_invited: bool,
    pub(in crate::world) fair_calls: i64,
    pub(in crate::world) fair_day: i64,
    /// Запись как в файле: чего ядро в ней не знает, вернётся туда же.
    rest: Variant,
}

/// Что покупатель заплатил.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) struct Sale {
    pub fish: i32,
    /// Новая звезда.
    pub star: Option<usize>,
    /// Такой товар купили впервые.
    pub is_first: bool,
}

pub(super) fn table<const N: usize>(rows: [(&str, Variant); N]) -> Variant {
    let rows = rows.map(|(key, value)| (key.into(), value));
    Variant::Dictionary(Dictionary(rows.into()))
}

pub(super) const NOWHERE: Variant = Variant::Vector2i([-1, -1]);

fn number(row: &[Variant], i: usize) -> Option<i64> {
    row.get(i)?.as_int()
}

fn read_plan(saved: &Variant, key: &str) -> Vec<Ware> {
    let rows = saved.list(key).iter().filter_map(|row| {
        let row = row.as_array()?;
        Some(Ware {
            item: Some(item(number(row, 0)?)).filter(|&item| item != Item::NONE)?,
            count: number(row, 1)?.clamp(1, 99) as u32,
            price: number(row, 2)?.clamp(1, 9) as i32,
        })
    });
    rows.take(ORDERS).collect()
}

fn save_plan(plan: &[Ware]) -> Variant {
    let row = |ware: &Ware| {
        let numbers = [ware.item.0.into(), ware.count.into(), ware.price.into()];
        Variant::from_iter::<[i64; 3]>(numbers)
    };
    plan.iter().map(row).collect::<Vec<_>>().into()
}

impl Default for Ledger {
    fn default() -> Self {
        Self {
            day: -1,
            now: [0; KEYS],
            was: [0; KEYS],
            raid_now: 0,
            raid_was: 0,
        }
    }
}

impl Ledger {
    fn read(saved: &Variant) -> Self {
        let page = |key| {
            let numbers = saved.list(key);
            core::array::from_fn(|i| number(numbers, i).unwrap_or(0).clamp(0, MOST))
        };
        Self {
            day: saved.int("day", -1),
            now: page("now"),
            was: page("was"),
            raid_now: saved.int("raid_now", 0).clamp(0, MOST),
            raid_was: saved.int("raid_was", 0).clamp(0, MOST),
        }
    }

    fn save(&self) -> Variant {
        table([
            ("day", self.day.into()),
            ("now", Variant::from_iter(self.now)),
            ("was", Variant::from_iter(self.was)),
            ("raid_now", self.raid_now.into()),
            ("raid_was", self.raid_was.into()),
        ])
    }

    /// Новая смена: сегодняшние числа становятся вчерашними, а после пропуска смен вчера пусто.
    fn turn_page(&mut self, day: i64) {
        if self.day == day {
            return;
        }
        let is_next = self.day == day - 1;
        *self = Self {
            day,
            was: if is_next { self.now } else { [0; KEYS] },
            raid_was: if is_next { self.raid_now } else { 0 },
            ..Self::default()
        };
    }

    /// Сколько рыбок пришло за вчерашнюю смену.
    fn earned(&self) -> i64 {
        self.was[..PAY].iter().sum()
    }

    /// Сколько рыбок принесла вчерашняя смена. Меньше нуля — ушло больше, чем пришло.
    fn yesterday(&self) -> i64 {
        self.earned() - self.was[PAY] - self.was[LOST] - self.raid_was
    }

    /// Из чего она сложилась: «прилавок 14», «работникам −3».
    fn parts(&self) -> Vec<String> {
        let ([stall, mail, fish, pay, lost], raid) = (self.was, self.raid_was);
        let parts = [
            (stall, format!("прилавок {stall}")),
            (mail, format!("почта {mail}")),
            (fish, format!("рыбалка {fish}")),
            (pay, format!("работникам −{pay}")),
            (lost, format!("тени унесли {lost}")),
            (raid, format!("налёт −{raid}")),
        ];
        let parts = parts.into_iter().filter(|(count, _)| *count > 0);
        parts.map(|(_, words)| words).collect()
    }
}

impl Default for Household {
    /// Хозяйство, у которого ещё ничего не было (`Farm.fresh`).
    fn default() -> Self {
        Self::read(&Variant::Dictionary(Dictionary::default()))
    }
}

impl Household {
    /// Итог хозяйства за смену, которую уже закрыли на рассвете.
    pub fn yesterday(&self) -> i64 {
        self.ledger.yesterday()
    }

    /// Все хозяйства мира: номер хозяина и его дела.
    pub(in crate::world) fn read_all(saved: &Variant) -> Vec<(i64, Self)> {
        let farms = saved.as_dictionary().map(|farms| &farms.0[..]);
        let farms = farms.unwrap_or_default().iter();
        let read = |(owner, farm): &(Variant, Variant)| Some((owner.as_int()?, Self::read(farm)));
        farms.filter_map(read).collect()
    }

    pub(in crate::world) fn save_all(farms: &[(i64, Self)]) -> Variant {
        let rows = farms
            .iter()
            .map(|(owner, farm)| ((*owner).into(), farm.save()));
        Variant::Dictionary(Dictionary(rows.collect()))
    }

    fn read(saved: &Variant) -> Self {
        let plan = read_plan(saved, "plan");
        let sold = saved.get("goods").and_then(Variant::as_dictionary);
        let sold = sold.map(|goods| &goods.0[..]).unwrap_or_default();
        let goods = sold.iter().filter_map(|(good, count)| {
            let good = Some(item(good.as_int()?)).filter(|&item| item != Item::NONE)?;
            let count = count.as_int().filter(|&count| count > 0)?;
            Some((good, count.min(99_999)))
        });
        let missed = saved.list("gone").iter().filter_map(|row| {
            let row = row.as_array()?;
            Some(Missed {
                item: Some(item(number(row, 0)?)).filter(|&item| item != Item::NONE)?,
                count: number(row, 1)?.clamp(0, MOST),
                fish: number(row, 2)?.clamp(0, MOST),
                guests: number(row, 3)?.clamp(1, 999),
            })
        });
        Self {
            hearts: saved.int("hearts", 0).clamp(0, MOST_HEARTS),
            streak: saved.int("streak", 0).clamp(0, 999),
            half: saved.int("half", 0).clamp(0, 1),
            day: saved.int("day", -1),
            came: saved.int("came", 0).clamp(0, plan.len() as i64) as usize,
            left: saved.int("left", 0),
            plan,
            next: read_plan(saved, "next"),
            next_day: saved.int("next_day", -1),
            sold: saved.int("sold", 0),
            stall: saved.get("cell").and_then(cell),
            goods: goods.take(BOOK).collect(),
            missed: missed.take(ORDERS).collect(),
            best: saved.int("best", 0).clamp(0, MOST),
            ledger: Ledger::read(saved.get("led").unwrap_or(&Variant::Nil)),
            mail: match saved.get("mail") {
                Some(mail) => Mail::read(mail),
                None => Mail::default(),
            },
            feasts: saved.int("feasts", 0).clamp(0, MOST),
            feast_day: saved.int("feast_day", -1).max(-1),
            is_invited: saved.get("fair_told") == Some(&Variant::Bool(true)),
            fair_calls: saved.int("fair_cards", 0).max(0),
            fair_day: saved.int("fair_card_day", 0).max(0),
            rest: saved.clone(),
        }
    }

    fn save(&self) -> Variant {
        let goods = self.goods.iter();
        let goods = goods.map(|&(good, count)| (i64::from(good.0).into(), count.into()));
        let missed = self.missed.iter().map(|missed| {
            let Missed {
                item,
                count,
                fish,
                guests,
            } = *missed;
            Variant::from_iter([item.0.into(), count, fish, guests])
        });
        let mut file = self.rest.clone();
        file.set("hearts", self.hearts);
        file.set("streak", self.streak);
        file.set("half", self.half);
        file.set("day", self.day);
        file.set("came", self.came as i64);
        file.set("left", self.left);
        file.set("plan", save_plan(&self.plan));
        file.set("next", save_plan(&self.next));
        file.set("next_day", self.next_day);
        file.set("sold", self.sold);
        file.set("cell", self.stall.map_or(NOWHERE, Into::into));
        file.set("goods", Variant::Dictionary(Dictionary(goods.collect())));
        file.set("gone", missed.collect::<Vec<_>>());
        file.set("best", self.best);
        file.set("led", self.ledger.save());
        file.set("mail", self.mail.save());
        file.set("feasts", self.feasts);
        file.set("feast_day", self.feast_day);
        file.set("fair_told", self.is_invited);
        file.set("fair_cards", self.fair_calls);
        file.set("fair_card_day", self.fair_day);
        file
    }

    pub fn stars(&self) -> usize {
        market::stars(self.hearts)
    }

    /// Уносили ли такой товар хоть раз.
    pub(super) fn has_sold(&self, item: Item) -> bool {
        self.goods.iter().any(|&(good, _)| good == item)
    }

    /// Книга рыбок на эту смену.
    pub(super) fn ledger_on(&self, day: i64) -> Ledger {
        let mut ledger = self.ledger;
        ledger.turn_page(day);
        ledger
    }

    /// Праздник двора в эту смену. Возвращает, который он по счёту.
    pub(super) fn celebrate(&mut self, day: i64) -> i64 {
        self.feasts = (self.feasts + 1).min(MOST);
        self.feast_day = day;
        self.feasts
    }

    // ------------------------------------------------------------------ ДЕНЬ У ПРИЛАВКА

    /// Заказы этого дня уже составлены: их обещал прогноз.
    pub(super) fn has_promised(&self, day: i64) -> bool {
        self.next_day == day && !self.next.is_empty()
    }

    pub(super) fn promise(&mut self, day: i64, plan: Vec<Ware>) {
        (self.next_day, self.next) = (day, plan);
    }

    /// Что спросят завтра, до трёх вещей.
    pub(super) fn forecast(&self) -> Vec<Item> {
        top_items(&self.next)
    }

    /// Новая смена. Без нового плана в силе тот, что обещали вчера.
    pub(super) fn open_day(&mut self, day: i64, plan: Option<Vec<Ware>>) {
        let promised = core::mem::take(&mut self.next);
        self.plan = plan.unwrap_or(promised);
        self.next_day = -1;
        (self.day, self.came, self.left) = (day, 0, 0);
        self.missed.clear();
    }

    /// Сколько половинок рыбки покупатель заплатит сейчас, вместе с остатком от прошлой продажи.
    pub(super) fn price_halves(&self, price: i32, by_seller: bool) -> i64 {
        i64::from(price) * market::halves(self.streak, by_seller) + self.half
    }

    /// Покупатель расплатился. `green` — успели, пока полоска зелёная: в плюс сердечко и серия.
    pub(super) fn sell(&mut self, ware: Ware, green: bool, by_seller: bool) -> Sale {
        let stars = self.stars();
        let halves = self.price_halves(ware.price, by_seller);
        self.half = halves % 2;
        self.sold += 1;
        if green {
            self.streak += 1;
            self.hearts = (self.hearts + 1).min(MOST_HEARTS);
        }
        let known = self.goods.iter_mut().find(|(item, _)| *item == ware.item);
        let is_first = known.is_none();
        match known {
            Some((_, count)) => *count = (*count + 1).min(99_999),
            None => self.goods.push((ware.item, 1)),
        }
        Sale {
            fish: (halves / 2) as i32,
            star: Some(self.stars()).filter(|&now| now > stars),
            is_first,
        }
    }

    /// Покупатель не дождался: серии конец, а каждый третий за день уносит сердечко. Возвращает,
    /// какой была серия и ушло ли сердечко.
    pub(super) fn disappoint(&mut self, ware: Ware) -> (i64, bool) {
        let streak = core::mem::take(&mut self.streak);
        self.half = 0;
        self.left += 1;
        let known = self.missed.iter().position(|row| row.item == ware.item);
        let known = known.unwrap_or_else(|| {
            self.missed.push(Missed {
                item: ware.item,
                count: 0,
                fish: 0,
                guests: 0,
            });
            self.missed.len() - 1
        });
        let row = &mut self.missed[known];
        row.count = (row.count + i64::from(ware.count)).min(MOST);
        row.fish = (row.fish + i64::from(ware.price)).min(MOST);
        row.guests = (row.guests + 1).min(999);
        self.missed.truncate(ORDERS);
        let hurt = self.left % i64::from(STALL_LEFT_PENALTY) == 0 && self.hearts > 0;
        self.hearts -= i64::from(hurt);
        (streak, hurt)
    }

    /// Прилавок сняли с очередью: серия начнётся заново.
    pub(super) fn break_streak(&mut self) {
        (self.streak, self.half) = (0, 0);
    }

    /// Заказы дня, за которыми ещё не приходили.
    pub(super) fn waiting(&self) -> &[Ware] {
        self.plan.get(self.came..).unwrap_or_default()
    }
}

impl GameWorld {
    /// Хозяйство игрока. `None` — его ещё нет.
    pub fn household(&self, owner: i64) -> Option<&Household> {
        let mut farms = self.farms.iter();
        farms.find_map(|(uid, farm)| (*uid == owner).then_some(farm))
    }

    /// То же, а если хозяйства нет, оно заводится.
    pub(in crate::world) fn household_mut(&mut self, owner: i64) -> &mut Household {
        let known = self.farms.iter().position(|(uid, _)| *uid == owner);
        let known = known.unwrap_or_else(|| {
            self.farms.push((owner, Household::default()));
            self.farms.len() - 1
        });
        &mut self.farms[known].1
    }

    /// Записать рыбок в книгу. Отрицательное число убавляет запись. Ничьи постройки книгу не ведут, а
    /// смены, которые прошли без игрока, — не смены игры.
    pub(super) fn note_fish(&mut self, owner: Option<i64>, key: usize, count: i32) {
        let (Some(owner), day) = (owner, self.clock.day) else {
            return;
        };
        if count == 0 || self.on_paper {
            return;
        }
        if key == PAY {
            self.note_wages(Some(owner), count);
        }
        let ledger = &mut self.household_mut(owner).ledger;
        ledger.turn_page(day);
        ledger.now[key] = (ledger.now[key] + i64::from(count)).clamp(0, MOST);
    }

    /// Налёт игрока — расход в книге хозяйства, но не на ярмарке. Возврат от тени его не уменьшает.
    pub(in crate::world) fn note_raid(&mut self, owner: i64, amount: i32) {
        if amount <= 0 || self.on_paper {
            return;
        }
        let day = self.clock.day;
        let ledger = &mut self.household_mut(owner).ledger;
        ledger.turn_page(day);
        ledger.raid_now = (ledger.raid_now + i64::from(amount)).min(MOST);
    }

    /// Сколько рыбок пропало из копилок хозяина за эту смену и за прошлую: тени и налёты (`Farm.led_losses`).
    pub(in crate::world) fn pail_losses(&self, owner: i64) -> [i64; 2] {
        let ledger = self
            .household(owner)
            .map(|farm| farm.ledger_on(self.clock.day));
        ledger.map_or([0; 2], |ledger| {
            [
                ledger.now[LOST] + ledger.raid_now,
                ledger.was[LOST] + ledger.raid_was,
            ]
        })
    }

    /// Рыбку из копилки унесли, а меньше нуля — вернули.
    pub(in crate::world) fn note_theft(&mut self, owner: i64, count: i32) {
        self.note_fish(Some(owner), LOST, count);
    }

    /// Сколько рыбок за вчерашнюю смену принесло хозяйство и сколько из них — прилавок.
    pub(in crate::world) fn earned_yesterday(&self, owner: i64) -> [i64; 2] {
        let ledger = self
            .household(owner)
            .map(|farm| farm.ledger_on(self.clock.day));
        ledger.map_or([0; 2], |ledger| [ledger.earned(), ledger.was[TRADE]])
    }

    /// Рассвет: вчерашняя смена хозяйства закрыта, рекорд запомнен. Возвращает, что сказать об этом хозяину: итог, а
    /// если двор впервые заработал сам — и приглашение на ярмарку (`Game._farm_shifts`).
    pub(in crate::world) fn close_farm_day(&mut self) -> Vec<String> {
        let day = self.clock.day;
        if self.household(self.uid).is_none() {
            return Vec::new();
        }
        let farm = self.household_mut(self.uid);
        farm.ledger.turn_page(day);
        let (net, best) = (farm.ledger.yesterday(), farm.best);
        if net > best {
            farm.best = net.min(MOST);
        }
        // План дня ещё вчерашний: новый прилавок составит сам.
        let missed = if farm.day == day - 1 {
            farm.missed.clone()
        } else {
            Vec::new()
        };
        let ledger = farm.ledger;
        let short = self.mail_shortage(self.uid);
        if self.is_workshop() {
            return Vec::new();
        }
        let words = self.shift_line(day - 1, &ledger, best, &missed, &short);
        words.into_iter().chain(self.invite_to_fair()).collect()
    }

    /// Итог смены: рыбки по книге, прежний рекорд и чего не хватило. `None` — за смену хозяйство
    /// ничего не делало.
    fn shift_line(
        &self,
        day: i64,
        ledger: &Ledger,
        best: i64,
        missed: &[Missed],
        short: &[Missed],
    ) -> Option<String> {
        let parts = ledger.parts();
        if parts.is_empty() && missed.is_empty() {
            return None;
        }
        let net = ledger.yesterday();
        let sign = match net {
            1.. => "+",
            0 => "",
            _ => "−",
        };
        let total = words::fishes(net.abs() as i32);
        let mut words = format!("Хозяйство за день {day}: {sign}{total}");
        if !parts.is_empty() {
            words += &format!(" — {}", parts.join(", "));
        }
        words += ".";
        if net > best {
            words += " Новый рекорд!";
            if best > 0 {
                words += &format!(" Прошлый — +{best}.");
            }
        } else if best > 0 {
            words += &format!(" Рекорд — +{best}.");
        }
        // Причина одна — та, что стоила дороже. Заказ края крупнее, поэтому поровну — о нём.
        let cost = |rows: &[Missed]| rows.iter().map(|row| row.fish).sum::<i64>();
        if !short.is_empty() && cost(short) >= cost(missed) {
            words += &format!(" Краям не хватило: {}.", self.missed_words(short));
        } else if !missed.is_empty() {
            let guests: i64 = missed.iter().map(|row| row.guests).sum();
            let who = words::plural(guests, ["покупатель", "покупателя", "покупателей"]);
            let lacks = self.missed_words(missed);
            words += &format!(" Ушли без покупки: {guests} {who} — ждали {lacks}.");
        }
        Some(words)
    }

    /// Что хозяйство принесло за эту смену и сколько рыбок в копилках: «прилавок 14, почта 6; в копилках 18».
    /// `None` — хозяйства у котика ещё нет.
    pub(in crate::world) fn farm_words(&self, day: i64) -> Option<String> {
        let farm = self.household(self.uid)?;
        // На следующей странице книги эта смена уже вчерашняя.
        let parts = farm.ledger_on(day + 1).parts();
        let saved = self.treasury(Some(self.uid));
        let work = match parts.is_empty() {
            true if saved == 0 => return None,
            true => "без дела".into(),
            false => parts.join(", "),
        };
        Some(format!("{work}; в копилках {saved}"))
    }

    /// «Бревно × 12, Стекло × 5»: дорогое первым.
    fn missed_words(&self, missed: &[Missed]) -> String {
        let mut rows = missed.to_vec();
        rows.sort_by_key(|row| core::cmp::Reverse((row.fish, row.count)));
        let rows = rows.iter().take(SHORT);
        let rows = rows.map(|row| self.order_words(row.item, row.count as u32));
        rows.collect::<Vec<_>>().join(", ")
    }
}
