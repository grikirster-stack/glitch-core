//! Домик проката и сроки снаряжения в одиночной игре (SkiRental, Player._tick_rent).
use super::{work::SELF, Denial, GameWorld};
use crate::{
    catalog::{
        balance::{
            RENTALS_LIMIT, RENTALS_MAX, RENT_COAST, RENT_EXTEND_AT, RENT_GRACE, RENT_ITEM,
            RENT_MINUTES, RENT_MINUTES_MAX, RENT_REACH, RENT_WARN,
        },
        Item, Machine,
    },
    godot::Variant,
    inventory::Stack,
    math::ceil,
    sound::Sound,
    state::State,
};
use alloc::{format, string::String, vec, vec::Vec};

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Rental {
    Claimed,
    /// Обычный предмет, например лыжи. В рюкзаке — его прокатная копия.
    Taken(Item),
    TooEarly(Item),
    Full,
    Far,
    Unknown,
}

/// Одна запись на вид снаряжения. Отрицательный остаток — время докатиться.
#[derive(State)]
struct Term {
    gear: Item,
    left: f64,
    warned: bool,
    coasting: bool,
}

#[derive(State)]
pub(super) struct Rentals {
    /// В порядке выдачи, чтобы совпадал порядок сообщений и записей в файле.
    terms: Vec<Term>,
    sweep: f64,
    minutes: i32,
    limit: i32,
}

impl Default for Rentals {
    fn default() -> Self {
        Self {
            terms: Vec::new(),
            sweep: 0.,
            minutes: RENT_MINUTES,
            limit: RENTALS_MAX,
        }
    }
}

fn copy_of(gear: Item) -> Option<Item> {
    RENT_ITEM
        .iter()
        .find(|&&(id, _)| id == gear)
        .map(|&(_, item)| item)
}

impl Rentals {
    fn set(&mut self, gear: Item, left: f64) {
        let term = Term {
            gear,
            left,
            warned: false,
            coasting: false,
        };
        if let Some(old) = self.terms.iter_mut().find(|t| t.gear == gear) {
            *old = term;
        } else {
            self.terms.push(term);
        }
    }

    pub(super) fn read(player: &Variant) -> Self {
        let mut out = Self::default();
        for row in player.list("rent").iter().filter_map(Variant::as_array) {
            let [id, seconds, ..] = row else { continue };
            let Some(id) = id.as_int().and_then(|id| u16::try_from(id).ok()) else {
                continue;
            };
            let Some(left) = seconds.as_float() else {
                continue;
            };
            if left.is_finite() && left > 0. && copy_of(Item(id)).is_some() {
                out.set(Item(id), left);
            }
        }
        out
    }

    pub(super) fn save(&self) -> Variant {
        self.terms
            .iter()
            .filter(|t| t.left > 0.)
            .map(|t| Variant::Array(vec![t.gear.0.into(), t.left.into()]))
            .collect()
    }

    fn duration(&self) -> f64 {
        f64::from(self.minutes) * 60.
    }
}

pub fn rental_clock(sec: f64) -> String {
    let n = ceil(sec.clamp(0., f64::from(i32::MAX)));
    format!("{}:{:02}", n / 60, n % 60)
}

/// Мастерская хранит отказ на весь мазок как статическую строку.
pub fn rental_limit_words(cap: i32) -> &'static str {
    macro_rules! limits {
        ($($n:literal),*) => {
            match cap {
                $($n => concat!("На карте уже ", stringify!($n), " прокатов — это предел. Ничей прокат можно занять — подойди и нажми E"),)*
                _ => "Достигнут предел прокатов на карте.",
            }
        };
    }
    match cap {
        ..=0 => "В этой игре прокаты не ставят: так решил хозяин игры",
        1 => "Прокат на карте уже есть, а больше одного нельзя. Ничей прокат можно занять — подойди и нажми E",
        _ => limits!(2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20),
    }
}

impl GameWorld {
    pub fn set_rental_rules(&mut self, limit: i32, minutes: i32) {
        self.rentals.limit = limit.clamp(0, RENTALS_LIMIT);
        self.rentals.minutes = minutes.clamp(1, RENT_MINUTES_MAX);
    }

    pub(super) fn check_rental_limit(&self) -> Result<(), Denial> {
        let count = self
            .buildings
            .iter()
            .filter(|b| b.kind == Machine::SkiRental)
            .count();
        if count < self.rentals.limit as usize {
            Ok(())
        } else {
            Err(Denial::RentalLimit(self.rentals.limit))
        }
    }

    pub fn rental_gear(&self, i: usize) -> Item {
        RENT_ITEM[usize::from(self.beams.placed()[i].dir) % RENT_ITEM.len()].0
    }

    /// В одиночной игре хозяин из чужого мира отсутствует. Такой
    /// прокат, как и новый домик курорта, можно занять.
    pub fn owns_rental(&self, i: usize) -> bool {
        self.buildings
            .get(i)
            .is_some_and(|b| b.kind == Machine::SkiRental && b.record.int("owner_uid", -1) == SELF)
    }

    pub fn rental_hint(&self, i: usize, touch: bool) -> String {
        if !self.owns_rental(i) {
            return if touch {
                "[E] — занять прокат"
            } else {
                "[E] — занять прокат: он ничей"
            }
            .into();
        }
        let name = self.catalog.item(self.rental_gear(i)).name.to_lowercase();
        let turn = if touch {
            ""
        } else {
            " · ПКМ — выбрать"
        };
        format!("[E] — {name} бесплатно{turn}")
    }

    pub fn rental_words(&self, outcome: Rental) -> String {
        let name = |gear| self.catalog.item(gear).name.to_lowercase();
        match outcome {
            Rental::Claimed => "Прокат теперь твой: катайся бесплатно, рыбки гостей — тебе. Выбьешься из сил — прокат освободится".into(),
            Rental::Taken(gear) => format!("Прокат: {} на {} мин бесплатно, прокат твой — катись с горки!", name(gear), self.rentals.minutes),
            Rental::TooEarly(gear) => format!("Прокат: {} ещё на {}. Продлить можно, когда останется меньше {}", name(gear), rental_clock(self.rent_seconds(gear)), rental_clock(self.rentals.duration()*RENT_EXTEND_AT)),
            Rental::Full => "Рюкзак полон — прокатное некуда положить".into(),
            Rental::Far => "Прокат далеко".into(),
            Rental::Unknown => "В прокате такого нет".into(),
        }
    }

    /// E сначала занимает ничей домик. В своём прокате не платят рыбок.
    pub fn rent(&mut self, i: usize) -> Rental {
        let Some(shop) = self
            .buildings
            .get(i)
            .filter(|b| b.kind == Machine::SkiRental)
        else {
            return Rental::Unknown;
        };
        if self.hero.is_dead() || self.away(shop.cell) >= RENT_REACH {
            return Rental::Far;
        }
        if !self.owns_rental(i) {
            let file = &mut self.buildings[i].record;
            file.set("owner_uid", SELF);
            file.set("owner_nick", self.sower.nick.as_str());
            self.hear(Sound::Coin, -6., 1.);
            return Rental::Claimed;
        }
        let gear = self.rental_gear(i);
        if let Err(denial) = self.rent_take(gear) {
            return denial;
        }
        self.bag.hold(copy_of(gear).unwrap());
        self.hear(Sound::Coin, -6., 1.);
        Rental::Taken(gear)
    }

    pub fn rent_seconds(&self, gear: Item) -> f64 {
        self.rentals
            .terms
            .iter()
            .find(|t| t.gear == gear)
            .map_or(0., |t| t.left.max(0.))
    }

    /// Player.rent_take. При продлении оставшееся время прибавляется
    /// к новому сроку. Второго предмета в рюкзаке не появляется.
    pub fn rent_take(&mut self, gear: Item) -> Result<(), Rental> {
        let item = copy_of(gear).ok_or(Rental::Unknown)?;
        let left = self.rent_seconds(gear);
        let duration = self.rentals.duration();
        if left > duration * RENT_EXTEND_AT {
            return Err(Rental::TooEarly(gear));
        }
        if self.bag.count_of(item) == 0
            && self.hand.item != item
            && !self.bag.add(&self.catalog, Stack::new(item, 1)).is_empty()
        {
            return Err(Rental::Full);
        }
        self.rentals.set(gear, left + duration);
        Ok(())
    }

    /// Убираем также копию за курсором в открытом рюкзаке.
    pub(super) fn return_gear(&mut self, gear: Item) {
        if let Some(item) = copy_of(gear) {
            self.bag.remove(item, self.bag.count_of(item));
            if self.hand.item == item {
                self.hand = Stack::EMPTY;
            }
        }
        self.rentals.terms.retain(|t| t.gear != gear);
    }

    pub(super) fn release_rentals(&mut self) {
        for (gear, _) in RENT_ITEM {
            self.return_gear(gear);
        }
        let mut freed = false;
        for b in &mut self.buildings {
            if b.kind == Machine::SkiRental && b.record.int("owner_uid", -1) == SELF {
                b.record.set_or_drop("owner_uid", None::<i64>);
                b.record.set_or_drop("owner_nick", None::<&str>);
                freed = true;
            }
        }
        if freed {
            let who = if self.sower.nick.is_empty() {
                "Котик"
            } else {
                &self.sower.nick
            };
            self.said.push(format!(
                "{who} отдыхает — прокат теперь ничей. Кто первый нажмёт E у проката, тот и хозяин"
            ));
        }
    }

    /// Срок идёт только во время игры котиком. В воздухе или на
    /// скорости можно докатиться, но не дольше RENT_GRACE.
    pub fn tick_rent(&mut self, dt: f64) {
        let warn = self.rentals.duration() > RENT_WARN * 2.;
        let mut i = 0;
        while i < self.rentals.terms.len() {
            let t = &mut self.rentals.terms[i];
            t.left -= dt;
            let gear = t.gear;
            let name = || self.catalog.item(gear).name.to_lowercase();
            if t.left > 0. {
                if warn && t.left <= RENT_WARN && !t.warned {
                    t.warned = true;
                    self.said.push(format!(
                        "Прокат: {} — осталась минута. Продлить можно у проката",
                        name()
                    ));
                }
            } else if self.hero.mount(
                &crate::body::Space {
                    catalog: &self.catalog,
                    tiles: self.cells.tiles(),
                },
                self.bag.selected_stack().item.ski_gear(),
            ) == Some(gear)
                && (!self.hero.on_ground || self.hero.velocity.x().abs() > RENT_COAST)
                && -t.left < RENT_GRACE
            {
                if !t.coasting {
                    t.coasting = true;
                    self.said.push(format!(
                        "Срок проката вышел. Докатись — и прокат заберёт {}",
                        name()
                    ));
                }
            } else {
                self.said
                    .push(format!("Срок проката вышел: прокат забрал {}", name()));
                self.return_gear(gear);
                continue;
            }
            i += 1;
        }
        self.rentals.sweep -= dt;
        if self.rentals.sweep <= 0. {
            self.rentals.sweep = 1.;
            for (gear, item) in RENT_ITEM {
                if !self.rentals.terms.iter().any(|t| t.gear == gear)
                    && (self.bag.count_of(item) > 0 || self.hand.item == item)
                {
                    self.return_gear(gear);
                    let name = self.catalog.item(gear).name.to_lowercase();
                    self.said
                        .push(format!("Прокат забрал {name}: срок не оплачен"));
                }
            }
        }
    }
}
