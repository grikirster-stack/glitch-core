//! Что о рабочих местах, работниках и копилках говорит игра: подсказка у места, ответ на E и подпись
//! над котиком. Слова — из scripts/machines/workplace.gd, work_basket.gd, work_cart.gd и fish_pail.gd.

use super::{Duty, GameWorld, Job, Why, Worker, SELF};
use crate::{
    catalog::{balance::WORK_CHEST_CELLS, Item, Machine as Kind},
    sound::Sound,
    world::Reply,
};
use alloc::{borrow::ToOwned, format, string::String};

/// Клички работников по номеру.
pub const NAMES: [&str; 16] = [
    "Уголёк",
    "Тишка",
    "Шорох",
    "Сумрак",
    "Плюш",
    "Мурзик",
    "Кексик",
    "Пончик",
    "Дымок",
    "Лапка",
    "Черныш",
    "Барсик",
    "Орешек",
    "Сверчок",
    "Топтыжка",
    "Ниндзюк",
];

const NO_CHEST: &str = "поставь сундук рядом";
const LOCKED_CHEST: &str = "сундук рядом с замочком";

/// «1 рыбка», «3 рыбки», «5 рыбок»: слово по числу.
pub(super) fn plural(count: i64, forms: [&'static str; 3]) -> &'static str {
    match (count % 10, count % 100) {
        (1, rest) if rest != 11 => forms[0],
        (2..=4, rest) if !(12..=14).contains(&rest) => forms[1],
        _ => forms[2],
    }
}

fn many(count: i32, forms: [&'static str; 3]) -> String {
    format!("{count} {}", plural(count.into(), forms))
}

pub fn fishes(count: i32) -> String {
    many(count, ["рыбка", "рыбки", "рыбок"])
}

/// На столько смен.
pub(super) fn shifts(count: i32) -> String {
    many(count, ["смену", "смены", "смен"])
}

pub fn steps(count: i32) -> String {
    many(count, ["шаг", "шага", "шагов"])
}

pub(super) fn stranger(nick: &str) -> &str {
    if nick.is_empty() {
        "другого игрока"
    } else {
        nick
    }
}

/// Имя места с маленькой буквы.
pub(super) fn place(kind: Kind) -> &'static str {
    match kind {
        Kind::Basket => "корзина",
        Kind::Cart => "тележка",
        Kind::Bench => "верстак",
        Kind::Rod => "удочка",
        Kind::Lumber => "пенёк",
        Kind::Guard => "пост",
        _ => "",
    }
}

/// Чем занят работник этого места.
pub(super) fn job(kind: Kind) -> &'static str {
    match kind {
        Kind::Basket => "собирает плоды у корзины",
        Kind::Cart => "возит груз на тележке",
        _ => "",
    }
}

fn capital(words: &str) -> String {
    let mut letters = words.chars();
    let first = letters.next().into_iter().flat_map(char::to_uppercase);
    first.chain(letters).collect()
}

impl Worker {
    pub fn nick(&self) -> &'static str {
        NAMES[usize::from(self.name)]
    }

    /// Имя для таблички. У учёного — со звёздами.
    pub fn tag(&self) -> String {
        let nick = self.nick();
        if self.stars == 0 {
            return nick.to_owned();
        }
        format!("{nick} {}", "★".repeat(self.stars.into()))
    }
}

impl GameWorld {
    fn has_locked_chest(&self, i: usize) -> bool {
        let cell = self.buildings[i].cell;
        self.buildings.iter().any(|other| {
            let near = |gap: i32| gap.abs() <= WORK_CHEST_CELLS;
            let locked = other.chest.as_ref().is_some_and(|chest| chest.locked);
            locked && near(other.cell.x - cell.x) && near(other.cell.y - cell.y)
        })
    }

    /// Чего месту не хватает, чтобы котик сразу взялся за дело. `None` — всё на месте.
    fn setup_words(&self, i: usize) -> Option<&'static str> {
        match self.place(i).job {
            Job::Basket(_) if self.own_chests(i).is_empty() => Some(self.chest_words(i)),
            Job::Basket(_) => (!self.has_grove(i)).then_some("рядом нет деревьев и кустов"),
            Job::Cart(_) if self.cart_source(i).is_none() => Some("сзади нет сундука"),
            Job::Cart(_) => self.cart_target(i).is_none().then_some("везти некуда"),
            Job::Unready => None,
        }
    }

    fn chest_words(&self, i: usize) -> &'static str {
        if self.has_locked_chest(i) {
            LOCKED_CHEST
        } else {
            NO_CHEST
        }
    }

    /// То же, а ещё красный луч и зона копилок.
    fn missing_words(&self, i: usize) -> Option<&'static str> {
        if self.told_stop(i) {
            return Some("красный луч — стой");
        }
        let zone = || self.is_zoneless(i).then_some("вне зон копилок");
        self.setup_words(i).or_else(zone)
    }

    fn sleep_words(&self, i: usize) -> &'static str {
        match (self.told_night(i), self.place(i).why) {
            // Рыбки в копилках есть, а до места зона не дотянулась.
            (true, Some(Why::NoPay)) if self.is_zoneless(i) => "спит: место вне зон копилок",
            (true, Some(Why::NoPay)) => "спит: на ночь мало рыбок",
            (true, Some(_)) => "спит: ночью тут нет дела",
            _ => "спит до рассвета",
        }
    }

    /// Чего работник ждёт.
    fn why_words(&self, i: usize) -> &'static str {
        let place = self.place(i);
        let basket = matches!(place.job, Job::Basket(_));
        match place.why {
            Some(Why::Nothing) if basket => "ждёт: плоды ещё зреют",
            Some(Why::ChestFull) if basket && self.has_only_orders(i) => {
                "ждёт: ящик не берёт — поставь сундук рядом"
            }
            Some(Why::NoChest) if self.has_locked_chest(i) => "ждёт: сундук рядом с замочком",
            Some(Why::NoChest) => "ждёт: поставь сундук рядом",
            Some(Why::ChestFull) => "ждёт: сундук полон",
            Some(Why::NoTarget) => "ждёт: некуда везти",
            Some(Why::NoSource) => "ждёт: нет сундука за спиной",
            Some(Why::Nothing) => "ждёт: пока нечего нести",
            Some(Why::Done) => "ждёт: заказ выполнен",
            Some(Why::Locked) => "ждёт: сундук заперт",
            Some(Why::Stop) => "стоит: красный луч",
            Some(Why::NoPay) | None => "работает",
        }
    }

    /// Подпись над именем котика: чего он ждёт, двумя-тремя словами. `None` — работает или спит.
    pub fn note_over(&self, i: usize) -> Option<&'static str> {
        let place = self.workplace(i)?;
        match place.duty {
            Duty::Hungry => return Some("жду рыбку"),
            Duty::Comes => return Some("иду работать"),
            Duty::Idle => {}
            _ => return None,
        }
        let cart = matches!(place.job, Job::Cart(_));
        Some(match place.why? {
            Why::Nothing if cart => "нечего везти",
            Why::Nothing => "плоды зреют",
            Why::ChestFull if !cart && self.has_only_orders(i) => "ящик не берёт",
            Why::NoChest if self.has_locked_chest(i) => "сундук с замочком",
            Why::NoChest => "нет сундука",
            Why::ChestFull => "сундук полон",
            Why::NoTarget => "некуда везти",
            Why::NoSource => "нет сундука сзади",
            Why::Done => "заказ выполнен",
            Why::Locked => "сундук заперт",
            Why::Stop => "красный: стой",
            Why::NoPay => return None,
        })
    }

    /// Одна строка о месте: кого оно ждёт или что с работником.
    pub fn place_hint(&self, i: usize) -> Option<String> {
        let place = self.workplace(i)?;
        let what = capital(self::place(self.buildings[i].kind));
        let Some(worker) = place.worker else {
            return Some(match self.missing_words(i) {
                Some(lack) => format!("{what}: {lack}"),
                None if self.pool_size(place.owner) > 0 => format!("{what} ждёт работника"),
                None => format!("{what} ждёт котика-ниндзя"),
            });
        };
        let who = worker.nick();
        Some(match place.duty {
            Duty::Sleeps => format!("{who} {}", self.sleep_words(i)),
            Duty::Hungry if self.is_zoneless(i) => {
                format!("{who} ждёт рыбку: вне зон копилок")
            }
            Duty::Hungry => format!("{who} ждёт рыбку: наполни копилку"),
            Duty::Comes => format!("{who} идёт сюда работать"),
            _ if place.duty == Duty::Works || place.why.is_none() => {
                format!("{who} работает, за смену {}", place.moved)
            }
            _ => format!("{who} {}", self.why_words(i)),
        })
    }

    /// Что сейчас с местом — полной фразой: на клавишу E и в окне образца.
    pub fn place_status(&self, i: usize) -> String {
        let place = self.place(i);
        let kind = self.buildings[i].kind;
        let mut words = match place.worker {
            None => {
                let what = capital(self::place(kind));
                let tail = self.missing_words(i);
                let tail = tail.map_or(String::new(), |lack| format!(" А пока: {lack}."));
                if self.pool_size(place.owner) > 0 {
                    format!(
                        "{what}: место свободно. Работник придёт сам, когда тут появится дело, а у \
                         него самого дела не будет.{tail}"
                    )
                } else {
                    format!(
                        "{what}: место свободно. Ночью отбей звёздочку котика-ниндзя или ударь его \
                         дважды — расколдуешь, и он останется работать.{tail}"
                    )
                }
            }
            Some(worker) => self.duty_status(i, worker.nick()),
        };
        if let Job::Cart(cart) = place.job {
            let waits = place.worker.is_some() && place.duty == Duty::Idle;
            match place.why.filter(|_| waits) {
                Some(Why::NoTarget | Why::NoSource) => {
                    words += " Тележку можно повернуть: стрелка на столбике — куда везти.";
                }
                Some(Why::Locked) => {
                    return words
                        + " Сундук за тележкой чужой: взять из него нельзя. Поставь за ней свой \
                           сундук.";
                }
                _ => {}
            }
            if cart.only == Item::NONE {
                words += " Чтобы возила одно — нажми E у тележки и выбери груз.";
            } else {
                let only = self.catalog.item_name(cart.only).to_lowercase();
                words += &format!(" Возит только: {only}.");
            }
        }
        words
    }

    fn duty_status(&self, i: usize, who: &str) -> String {
        let place = self.place(i);
        match place.duty {
            Duty::Sleeps => format!("{who} {}.", self.sleep_words(i)),
            Duty::Hungry if self.is_zoneless(i) => format!(
                "{who} ждёт рыбку за смену: место вне зон копилок. Поставь копилку ближе или открой \
                 к ней проход."
            ),
            Duty::Hungry => {
                format!("{who} ждёт рыбку за смену: положи рыбки в копилку рядом.")
            }
            Duty::Comes => {
                format!("{who} идёт сюда работать: на прежнем месте дела не было.")
            }
            _ if place.duty == Duty::Works || place.why.is_none() => {
                format!("{who} работает. За смену: {}.", place.moved)
            }
            _ => format!("{who} {}. За смену: {}.", self.why_words(i), place.moved),
        }
    }

    /// Клавиша E у рабочего места и у копилки. Откуда взять образец груза, если в лапе его нет,
    /// решает окно клиента.
    pub(in crate::world) fn visit(&mut self, i: usize) -> Option<Reply> {
        if self.pail(i).is_some() {
            self.feed_pail(i);
        } else if self.asks_sample(i) {
            return Some(Reply::Foreign(self.buildings[i].cell));
        } else {
            self.visit_place(i);
        }
        None
    }

    /// Погладить своего работника (`Workplace.pet_by`). Так делает и окно образца, когда его
    /// открывают.
    pub fn greet(&mut self, i: usize) {
        let place = self.place_mut(i);
        if place.worker.is_some() && place.owner == Some(SELF) {
            place.joy = 1.4;
            self.hear_place(i, Sound::CatMeow, -12., 1.4);
        }
    }

    /// Погладить и узнать, чем он занят. С вещью из сундука за тележкой в лапе — возить только её.
    fn visit_place(&mut self, i: usize) {
        let held = self.bag.selected_stack().item;
        let owner = self.place(i).owner;
        let mine = owner == Some(SELF);
        if self.samples(i, held) && (mine || owner.is_none()) {
            self.choose_cargo(i, held);
            let only = match self.place(i).job {
                Job::Cart(cart) if cart.only != Item::NONE => cart.only,
                _ => return self.said.push("Тележка снова возит всё подряд.".into()),
            };
            let name = self.catalog.item_name(only).to_lowercase();
            return self.said.push(format!(
                "Тележка возит только: {name}. Покажи ту же вещь ещё раз — и она снова повезёт всё \
                 подряд."
            ));
        }
        self.greet(i);
        let status = self.place_status(i);
        self.said.push(status);
        let lacks_chest = self.setup_words(i) == Some(NO_CHEST);
        if lacks_chest && (mine || owner.is_none()) {
            let how = self.chest_how();
            self.said.push(how);
        }
    }

    /// Где взять сундук: что для него уже лежит в рюкзаке.
    fn chest_how(&self) -> String {
        const REACH: i32 = WORK_CHEST_CELLS;
        let count = |item| self.bag.count_of(item);
        let needs = |item, of| {
            let mut parts = self.catalog.recipe_for(item)?.inputs().iter();
            parts
                .find(|(part, _)| *part == of)
                .map(|&(_, count)| u32::from(count))
        };
        let need = needs(Item::CHEST, Item::COPPER_INGOT).unwrap_or(3);
        let per = needs(Item::COPPER_INGOT, Item::COPPER_ORE)
            .unwrap_or(2)
            .max(1);
        let (ingots, ore) = (count(Item::COPPER_INGOT), count(Item::COPPER_ORE));
        if count(Item::CHEST) > 0 {
            format!("Сундук у тебя в рюкзаке: поставь его не дальше {REACH} клеток отсюда.")
        } else if ingots >= need {
            format!(
                "Сундук делают лапками из медных слитков (нужно {need}): рюкзак, раздел \
                 «Хозяйство». Поставь его не дальше {REACH} клеток отсюда."
            )
        } else if ingots + ore / per >= need {
            format!(
                "Сундук делают из медных слитков (нужно {need}), слиток — из медной руды (по \
                 {per}), руды хватает. Рюкзак, раздел «Хозяйство»; сундук поставь не дальше {REACH} \
                 клеток."
            )
        } else {
            format!(
                "Сундук делают из медных слитков (нужно {need}), слиток — из медной руды (по \
                 {per}). Руду копают в жилах под землёй. Сундук поставь не дальше {REACH} клеток."
            )
        }
    }

    /// Одна строка о копилке.
    pub fn pail_hint(&self, i: usize) -> Option<String> {
        let pail = self.pail(i)?;
        let lasts = match self.shifts_left(i) {
            None => "работников нет".to_owned(),
            Some(0) => "на смену мало".to_owned(),
            Some(left) => format!("на {}", shifts(left)),
        };
        let most = crate::catalog::balance::PAIL_CAP;
        Some(if self.bag.selected_stack().item == Item::FISH_PAIL {
            if pail.is_grown() {
                format!("Копилка самая большая: зона — {}", steps(pail.reach()))
            } else {
                format!(
                    "Копилка, уровень {}. Зона — {}",
                    pail.level,
                    steps(pail.reach())
                )
            }
        } else if pail.room() == 0 {
            format!("Копилка полна: {}, {lasts}", fishes(pail.fish))
        } else {
            format!("В копилке {} из {most}, {lasts}", pail.fish)
        })
    }
}
