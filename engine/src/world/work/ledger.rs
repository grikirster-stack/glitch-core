//! Книга рыбок хозяйства (`Farm.ledger` из scripts/world/farm.gd): сколько пришло и ушло сегодня
//! и вчера. Остальное состояние хозяйства — прилавок, почта, праздники — лежит рядом как в файле.

use super::{words, GameWorld, Variant};
use crate::godot::Dictionary;
use alloc::{format, string::String, vec::Vec};

/// Места чисел в книге: прилавок, почта, рыбалка, зарплата и то, что унесли тени.
pub(super) const CATCH: usize = 2;
pub(super) const PAY: usize = 3;
pub(super) const LOST: usize = 4;
const KEYS: usize = 5;
/// Сердечек до каждой звезды прилавка.
pub(super) const HEARTS: [i64; 5] = [0, 4, 12, 24, 40];
const MOST: i64 = 9999;

fn table<const N: usize>(rows: [(&str, Variant); N]) -> Variant {
    let rows = rows.map(|(key, value)| (key.into(), value));
    Variant::Dictionary(Dictionary(rows.into()))
}

fn nobody() -> Variant {
    Variant::Array(Vec::new())
}

fn nothing() -> Variant {
    Variant::Dictionary(Dictionary::default())
}

fn zeros() -> Variant {
    Variant::from_iter([0_i64; KEYS])
}

const NOWHERE: Variant = Variant::Vector2i([-1, -1]);

/// Хозяйство, у которого ещё ничего не было (`Farm.fresh`).
fn fresh() -> Variant {
    let mail = table([
        ("day", (-1).into()),
        ("orders", nobody()),
        ("away", false.into()),
        ("due", 0.into()),
        ("from", nobody()),
        ("till", 0.into()),
        ("waiting", 0.into()),
        ("barter_waiting", 0.into()),
        ("demand", nothing()),
        ("trust", nothing()),
        ("cell", NOWHERE),
        ("sent", 0.into()),
        ("inbox", nobody()),
        ("news", nobody()),
        ("potion", (-1).into()),
        ("brewed", false.into()),
    ]);
    let book = table([
        ("day", (-1).into()),
        ("now", zeros()),
        ("was", zeros()),
        ("raid_now", 0.into()),
        ("raid_was", 0.into()),
    ]);
    table([
        ("hearts", 0.into()),
        ("streak", 0.into()),
        ("half", 0.into()),
        ("day", (-1).into()),
        ("came", 0.into()),
        ("left", 0.into()),
        ("plan", nobody()),
        ("next", nobody()),
        ("next_day", (-1).into()),
        ("sold", 0.into()),
        ("cell", NOWHERE),
        ("mail", mail),
        ("led", book),
        ("best", 0.into()),
        ("goods", nothing()),
        ("gone", nobody()),
        ("fair_told", false.into()),
        ("fair_cards", 0.into()),
        ("fair_card_day", 0.into()),
        ("feasts", 0.into()),
        ("feast_day", (-1).into()),
    ])
}

/// Новая смена: сегодняшние числа становятся вчерашними, а после пропуска смен вчера пусто.
fn turn_page(book: &mut Variant, day: i64) {
    let last = book.int("day", -1);
    if last == day {
        return;
    }
    let next = last == day - 1;
    let (now, raid) = (book.take("now"), book.int("raid_now", 0));
    book.set("was", if next { now } else { zeros() });
    book.set("now", zeros());
    book.set("raid_was", if next { raid } else { 0 });
    book.set("raid_now", 0_i64);
    book.set("day", day);
}

impl GameWorld {
    /// Состояние хозяйства игрока. `None` — хозяйства ещё нет.
    pub(super) fn farm(&self, owner: i64) -> Option<&Variant> {
        let farms = self.rest.get("game")?.get("farm")?.as_dictionary()?;
        let mut farms = farms.0.iter();
        farms.find_map(|(uid, farm)| (uid.as_int() == Some(owner)).then_some(farm))
    }

    /// Поправить состояние хозяйства. Нет его — завести.
    fn edit_farm(&mut self, owner: i64, edit: impl FnOnce(&mut Variant)) {
        let mut game = self.rest.take("game");
        let mut farms = match game.take("farm") {
            Variant::Dictionary(farms) => farms,
            _ => Dictionary::default(),
        };
        let known = farms
            .0
            .iter()
            .position(|(uid, _)| uid.as_int() == Some(owner));
        let known = known.unwrap_or_else(|| {
            farms.0.push((owner.into(), fresh()));
            farms.0.len() - 1
        });
        edit(&mut farms.0[known].1);
        game.set("farm", Variant::Dictionary(farms));
        self.rest.set("game", game);
    }

    /// Записать рыбок в книгу. Отрицательное число убавляет запись. Ничьи постройки книгу не ведут.
    pub(super) fn note_fish(&mut self, owner: Option<i64>, key: usize, count: i32) {
        let (Some(owner), day) = (owner, self.clock.day) else {
            return;
        };
        if count == 0 {
            return;
        }
        self.edit_farm(owner, |farm| {
            let mut book = farm.take("led");
            turn_page(&mut book, day);
            let mut now = book.list("now").to_vec();
            now.resize(KEYS, 0.into());
            let sum = now[key].as_int().unwrap_or(0) + i64::from(count);
            now[key] = sum.clamp(0, MOST).into();
            book.set("now", now);
            farm.set("led", book);
        });
    }

    /// Рыбки с почты уже в кошельке: убрать их из ящика, из полёта и из долга.
    pub(super) fn drain_rocket(&mut self, owner: i64, mut count: i32) {
        self.edit_farm(owner, |farm| {
            let mut mail = farm.take("mail");
            for part in ["till", "waiting", "barter_waiting", "due"] {
                let lies = mail.int(part, 0);
                let used = lies.min(count.into());
                mail.set(part, lies - used);
                count -= used as i32;
            }
            farm.set("mail", mail);
        });
    }

    /// Рассвет: вчерашняя смена хозяйства закрыта, рекорд запомнен, а хозяин слышит итог
    /// (`Farm.close_day`, `Farm.shift_line`).
    pub(in crate::world) fn close_farm_day(&mut self) {
        let day = self.clock.day;
        if self.farm(super::SELF).is_none() {
            return;
        }
        let mut words = None;
        self.edit_farm(super::SELF, |farm| {
            let mut book = farm.take("led");
            turn_page(&mut book, day);
            let was = book.list("was").iter().map(|n| n.as_int().unwrap_or(0));
            let was: Vec<i64> = was.collect();
            if let Ok(was) = <[i64; KEYS]>::try_from(was) {
                let (raid, best) = (book.int("raid_was", 0), farm.int("best", 0));
                let net = net(was, raid);
                if net > best {
                    farm.set("best", net.min(MOST));
                }
                words = shift_line(day - 1, was, raid, best);
            }
            farm.set("led", book);
        });
        self.said.extend(words.filter(|_| !self.is_workshop()));
    }
}

/// Сколько рыбок принесла смена. Меньше нуля — ушло больше, чем пришло.
fn net([stall, mail, fish, pay, lost]: [i64; KEYS], raid: i64) -> i64 {
    stall + mail + fish - pay - lost - raid
}

/// Итог смены: рыбки по книге и прежний рекорд. `None` — за смену хозяйство ничего не делало.
fn shift_line(day: i64, was: [i64; KEYS], raid: i64, best: i64) -> Option<String> {
    if raid <= 0 && was.iter().all(|&count| count <= 0) {
        return None;
    }
    let net = net(was, raid);
    let sign = match net {
        1.. => "+",
        0 => "",
        _ => "−",
    };
    let total = words::fishes(net.abs() as i32);
    let [stall, mail, fish, pay, lost] = was;
    let parts = [
        (stall, format!("прилавок {stall}")),
        (mail, format!("почта {mail}")),
        (fish, format!("рыбалка {fish}")),
        (pay, format!("работникам −{pay}")),
        (lost, format!("тени унесли {lost}")),
        (raid, format!("налёт −{raid}")),
    ];
    let parts = parts.into_iter().filter(|(count, _)| *count > 0);
    let parts: Vec<String> = parts.map(|(_, words)| words).collect();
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
    Some(words)
}
