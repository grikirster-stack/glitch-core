//! Что о рабочих местах, работниках и копилках говорит игра: подсказка у места, ответ на E и подпись
//! над котиком. Слова — из scripts/machines/workplace.gd, его наследников и fish_pail.gd.

use super::{stall::FAR, Bench, Cast, Duty, GameWorld, Job, Orders, Why, Worker, Workplace};
use crate::{
    catalog::{
        balance::{
            BASKET_REACH, FISH_MIN, GUARD_EVERY, GUARD_RADIUS, LUMBER_REACH, POND_MIN_CELLS,
            WORKER_PAY, WORK_CHEST_CELLS,
        },
        Item, Machine as Kind,
    },
    sound::Sound,
    world::{Reply, NPCS},
};
use alloc::{borrow::ToOwned, format, string::String, vec::Vec};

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
pub fn plural<'a>(count: i64, forms: [&'a str; 3]) -> &'a str {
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
/// Число со знаком: «+3», «−1», а ноль — без него.
pub(super) fn signed(count: i32) -> String {
    match count {
        1.. => format!("+{count}"),
        0 => "0".into(),
        _ => format!("−{}", count.unsigned_abs()),
    }
}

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
        Kind::Stall => "прилавок",
        Kind::OrderBox => "ящик заказа",
        _ => "",
    }
}

/// Чем занят работник этого места.
pub(super) fn job(kind: Kind) -> &'static str {
    match kind {
        Kind::Basket => "собирает плоды у корзины",
        Kind::Cart => "возит груз на тележке",
        Kind::Bench => "мастерит у верстака",
        Kind::Lumber => "рубит деревья у пенька",
        Kind::Rod => "ловит рыбу у удочки",
        Kind::OrderBox => "носит заказ в ящик",
        Kind::Guard => "сторожит по ночам у поста",
        Kind::Stall => "стоит за прилавком",
        _ => "",
    }
}

pub(super) fn capital(words: &str) -> String {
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

impl Workplace {
    /// Сколько он сделал за смену. `None` — пока ничего.
    pub(super) fn count_words(&self) -> Option<String> {
        let what = match self.job {
            Job::Box(_) => "принёс за смену",
            Job::Guard(_) => "прогнал теней:",
            Job::Lumber(_) => "брёвен за смену",
            Job::Stall(_) => "продал за смену",
            Job::Basket(_) | Job::Bench(_) | Job::Cart(_) | Job::Rod(_) => "за смену",
        };
        (self.moved > 0).then(|| format!("{what} {}", self.moved))
    }
}

impl GameWorld {
    /// Кличку с этим номером здесь уже знают: её носит житель деревни («Уголёк-разведчик») или сосед нашего мира
    /// (Пончик в Мурграде).
    pub(super) fn is_known_name(&self, name: i64) -> bool {
        let name = NAMES[name as usize];
        let is_villager = (0..NPCS.len()).any(|npc| self.npc_name(npc).contains(name));
        is_villager || self.charter().is_some_and(|keeper| keeper.name == name)
    }

    pub(super) fn has_locked_chest(&self, i: usize) -> bool {
        let cell = self.buildings[i].cell;
        self.buildings.iter().any(|other| {
            let near = |gap: i32| gap.abs() <= WORK_CHEST_CELLS;
            let locked = other.chest.as_ref().is_some_and(|chest| chest.locked);
            locked && near(other.cell.x - cell.x) && near(other.cell.y - cell.y)
        })
    }

    /// Чего месту не хватает, чтобы котик сразу взялся за дело. `None` — всё на месте.
    pub(super) fn setup_words(&self, i: usize) -> Option<&'static str> {
        match self.place(i).job {
            Job::Basket(_) | Job::Bench(_) | Job::Lumber(_) if self.own_chests(i).is_empty() => {
                Some(self.chest_words(i))
            }
            Job::Basket(_) => (!self.has_grove(i)).then_some("рядом нет деревьев и кустов"),
            Job::Lumber(_) => {
                let bare = self.grove(i).next().is_none();
                bare.then_some("рядом нет деревьев")
            }
            Job::Cart(_) if self.cart_source(i).is_none() => Some("сзади нет сундука"),
            Job::Cart(_) => self.cart_target(i).is_none().then_some("везти некуда"),
            Job::Rod(_) => self.rod_setup(i),
            Job::Bench(_) | Job::Box(_) | Job::Guard(_) | Job::Stall(_) => None,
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
    pub(super) fn missing_words(&self, i: usize) -> Option<&'static str> {
        if self.told_stop(i) {
            return Some("красный луч — стой");
        }
        let zone = || self.is_zoneless(i).then_some("вне зон копилок");
        self.setup_words(i).or_else(zone)
    }

    fn sleep_words(&self, i: usize) -> &'static str {
        match (self.told_night(i), self.place(i).why) {
            _ if !self.joins_pool(i) => "спит до заката",
            // Рыбки в копилках есть, а до места зона не дотянулась.
            (true, Some(Why::NoPay)) if self.is_zoneless(i) => "спит: место вне зон копилок",
            (true, Some(Why::NoPay)) => "спит: на ночь мало рыбок",
            (true, Some(_)) => "спит: ночью тут нет дела",
            _ => "спит до рассвета",
        }
    }

    /// Рядом одни ящики заказа, а класть надо не заказанное: поможет сундук. Тележка и носильщик о
    /// таком не говорят.
    fn needs_plain_chest(&self, i: usize) -> bool {
        let stores = matches!(
            self.place(i).job,
            Job::Basket(_) | Job::Bench(_) | Job::Lumber(_)
        );
        stores && self.has_only_orders(i)
    }

    /// Чего работник ждёт.
    fn why_words(&self, i: usize) -> String {
        let place = self.place(i);
        if let Some((_, words)) = self.rod_waits(i) {
            return words.into();
        }
        let words = match (place.why, &place.job) {
            (Some(Why::Nothing), Job::Basket(_)) => "ждёт: плоды ещё зреют",
            (Some(Why::Nothing), Job::Lumber(_)) => "ждёт: деревья ещё растут",
            (Some(Why::Nothing), Job::Box(_)) => "ждёт: в зоне копилки этого нет",
            (Some(Why::Nothing), Job::Stall(_)) => "ждёт покупателей",
            (Some(Why::NoSource), Job::Stall(_)) => "ждёт: в сундуке нет товара",
            (Some(Why::NoTarget), Job::Bench(_)) => "ждёт: выбери образец — E у верстака",
            (Some(Why::Nothing), Job::Bench(bench)) if bench.missing != Item::NONE => {
                return format!("ждёт: не хватает — {}", self.item_word(bench.missing));
            }
            (Some(Why::Nothing), Job::Bench(_)) => "ждёт: в сундуке не хватает припасов",
            (why, _) => self.common_why(i, why),
        };
        words.into()
    }

    fn common_why(&self, i: usize, why: Option<Why>) -> &'static str {
        match why {
            Some(Why::ChestFull) if self.needs_plain_chest(i) => {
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

    /// Возьмёт ли он рыбку за смену сам, когда снова заглянет в копилку.
    pub(super) fn is_pay_ready(&self, i: usize) -> bool {
        self.linked_pail(i).is_some() && self.treasury(self.place(i).owner) >= WORKER_PAY
    }

    /// Чем работник занят сейчас, без имени (`Workplace.state_text`).
    pub(super) fn duty_words(&self, i: usize) -> String {
        let place = self.place(i);
        let words = match place.duty {
            Duty::Sleeps => self.sleep_words(i),
            Duty::Hungry if self.is_pay_ready(i) => "берёт рыбку за смену",
            Duty::Hungry if self.is_zoneless(i) => "ждёт рыбку: вне зон копилок",
            Duty::Hungry => "ждёт рыбку: наполни копилку",
            Duty::Comes => "идёт сюда работать",
            Duty::Idle | Duty::Vacant if place.why.is_some() => return self.why_words(i),
            _ => match &place.job {
                Job::Bench(bench) if bench.sample != Item::NONE => {
                    return format!("делает: {}", self.item_word(bench.sample));
                }
                Job::Box(orders) if orders.errand.item != Item::NONE => {
                    return format!("носит: {}", self.item_word(orders.errand.item));
                }
                Job::Box(_) => "носит заказ",
                Job::Guard(_) => "сторожит",
                Job::Lumber(_) => "рубит дерево",
                Job::Stall(_) => "продаёт",
                Job::Basket(_) | Job::Bench(_) | Job::Cart(_) | Job::Rod(_) => "работает",
            },
        };
        words.into()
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
        if let Some((note, _)) = self.rod_waits(i) {
            return Some(note);
        }
        Some(match place.why? {
            Why::Nothing => match place.job {
                Job::Cart(_) => "нечего везти",
                Job::Basket(_) => "плоды зреют",
                Job::Lumber(_) => "деревья растут",
                Job::Bench(_) => "нет припасов",
                Job::Box(_) | Job::Guard(_) | Job::Rod(_) => "нечего нести",
                // Ждать покупателей — его работа.
                Job::Stall(_) => return None,
            },
            Why::NoSource if self.stall(i).is_some() => "нет товара",
            Why::NoTarget if matches!(place.job, Job::Bench(_)) => "нет образца",
            Why::ChestFull if self.needs_plain_chest(i) => "ящик не берёт",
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

    /// Верстак в плашке говорит о вещи: чего не хватает и что делают.
    fn bench_hint(&self, i: usize) -> Option<String> {
        let bench = self.bench(i)?;
        let place = self.place(i);
        let works = place.duty == Duty::Works || place.duty == Duty::Idle && place.why.is_none();
        let lacks = (bench.missing != Item::NONE).then(|| self.item_word(bench.missing));
        if place.worker.is_none() {
            return match (self.missing_words(i), lacks) {
                _ if bench.queue.is_empty() => Some("Верстак: нет образца".into()),
                (Some(_), _) => None,
                _ if self.is_order_done(bench, i) => Some("Верстак: заказ выполнен".into()),
                (_, lacks) => lacks.map(|item| format!("Верстаку не хватает: {item}")),
            };
        } else if works && bench.sample != Item::NONE {
            let sample = self.item_word(bench.sample);
            return Some(format!("Делает: {sample}, за смену {}", place.moved));
        }
        let waits = place.duty == Duty::Idle && place.why == Some(Why::Nothing);
        let lacks = lacks.filter(|_| waits);
        lacks.map(|item| format!("Мастеру не хватает: {item}"))
    }

    /// Все образцы очереди заказаны, и заказы набраны: делать пока нечего.
    pub(super) fn is_order_done(&self, bench: &Bench, i: usize) -> bool {
        let done = |&item: &Item| self.orders_left(i, item) == Some(0);
        !bench.queue.is_empty() && bench.queue.iter().all(done)
    }

    /// Что держат в ящике: «заказ: стекло 6/10, и ещё 1».
    fn box_hint(&self, i: usize) -> Option<String> {
        let building = &self.buildings[i];
        let orders = building.orders()?;
        let Some(row) = building.shown_row() else {
            return Some("Ящик заказа: выбери, что держать".into());
        };
        let more = orders.rows.iter().flatten().count() - 1;
        let more = if more > 0 {
            format!(", и ещё {more}")
        } else {
            String::new()
        };
        Some(format!("Заказ: {}{more}", self.row_words(i, row)?))
    }

    /// «стекло 6/10»: сколько лежит и сколько просили.
    pub fn row_words(&self, i: usize, row: usize) -> Option<String> {
        let building = &self.buildings[i];
        let order = building.orders()?.rows.get(row)?.as_ref()?;
        let name = self.item_word(order.item);
        Some(format!(
            "{name} {}/{}",
            building.count_of(order.item),
            order.count
        ))
    }

    /// Почему заказ этой строки стоит. `None` — дело идёт или заказывать нечего.
    pub fn row_trouble(&self, i: usize, row: usize) -> Option<String> {
        let building = &self.buildings[i];
        let order = building.orders()?.rows.get(row)?.as_ref()?;
        let is_short = building.count_of(order.item) < order.count;
        let why = self.order_trouble(i, order.item).filter(|_| is_short)?;
        Some(format!("Пока не несут: {why}."))
    }

    /// Что заказано в ящике, одной строкой.
    pub fn orders_line(&self, i: usize) -> String {
        let rows = (0..Orders::ROWS).filter_map(|row| self.row_words(i, row));
        let rows: Vec<String> = rows.collect();
        if rows.is_empty() {
            "В этом ящике пока нет заказов.".into()
        } else {
            format!("Заказано: {}.", rows.join(", "))
        }
    }

    /// Свободная удочка говорит о рыбалке, а не о работнике.
    fn rod_hint(&self, i: usize) -> Option<String> {
        let rod = self.rod(i)?;
        let place = self.place(i);
        let held = self.bag.selected_stack().item;
        if rod.fish > 0 && rod.is_fed && rod.eats(held) {
            return Some("Рыба сыта: растёт вдвое быстрее".into());
        } else if place.worker.is_some() {
            let is_mine = place.owner == Some(self.uid) && rod.cap > 0 && rod.fish < 1;
            return is_mine.then(|| "Рыбы нет".into());
        }
        Some(if rod.water == (0, 0) {
            "Удочке нужна вода рядом".into()
        } else if rod.cap <= 0 {
            format!("Тут мелко: рыбе нужно {POND_MIN_CELLS} клеток воды")
        } else if let Cast::Waits(_) = rod.cast {
            "Жди: поплавок нырнёт — тяни".into()
        } else if let Cast::Bites(_) = rod.cast {
            "Клюёт!".into()
        } else if rod.fish < 1 {
            "Рыбы нет".into()
        } else if f64::from(rod.fish) < FISH_MIN {
            format!("Не клюёт: {}, пусть подрастёт", rod.stock())
        } else {
            capital(&rod.stock())
        })
    }

    /// Одна строка о месте: кого оно ждёт или что с работником.
    pub fn place_hint(&self, i: usize) -> Option<String> {
        let place = self.workplace(i)?;
        if let Some(hint) = self.stall_hint(i) {
            return Some(hint);
        }
        let own = self.box_hint(i).or_else(|| self.bench_hint(i));
        let own = own.or_else(|| self.rod_hint(i));
        if let Some(hint) = own.or_else(|| self.guard_hint(i)) {
            return Some(hint);
        }
        let what = capital(self::place(self.buildings[i].kind));
        let Some(worker) = place.worker else {
            return Some(match self.missing_words(i) {
                Some(lack) => format!("{what}: {lack}"),
                None if self.has_guests() || self.pool_size(place.owner) > 0 => {
                    format!("{what} ждёт работника")
                }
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
        let own = self.bench_status(i).or_else(|| self.guard_status(i));
        if let Some(words) = own.or_else(|| self.stall_status(i)) {
            return words;
        }
        let mut words = match place.worker {
            None if kind == Kind::Rod => self.free_rod_status(i),
            None => {
                let what = capital(self::place(kind));
                let tail = self.missing_words(i);
                let tail = tail.map_or(String::new(), |lack| format!(" А пока: {lack}."));
                if self.pool_size(place.owner) > 0 {
                    format!(
                        "{what}: место свободно. Работник придёт сам, когда тут появится дело, а у \
                         него самого дела не будет.{tail}"
                    )
                } else if self.has_guests() {
                    format!(
                        "{what}: место свободно. На рассвете придёт котик и останется работать.{tail}"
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
        if let Job::Cart(cart) = &place.job {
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

    /// Свободная удочка: рыбачить может и сам котик.
    fn free_rod_status(&self, i: usize) -> String {
        let lack = self.missing_words(i);
        let lack = lack.map_or(String::new(), |lack| format!(" А пока: {lack}."));
        let who = if self.pool_size(self.place(i).owner) > 0 {
            "— или подожди: свободный работник придёт рыбачить сам и"
        } else if self.has_guests() {
            "или подожди: на рассвете придёт котик, останется рыбаком и"
        } else {
            "или расколдуй ночью котика-ниндзя — он останется рыбаком и"
        };
        format!("Удочка: рыбачь своими лапами (E) {who} будет носить рыбки в копилку.{lack}")
    }

    /// Сторож на дежурстве считает теней, а свободный пост ждёт только ниндзя: свои работники сюда не
    /// ходят. Спит сторож или ждёт рыбку, скажет общая строка.
    fn guard_hint(&self, i: usize) -> Option<String> {
        let place = self.guarded(i)?;
        Some(match place.worker {
            None if self.has_guests() => {
                let post = capital(self::place(self.buildings[i].kind));
                format!("{post} ждёт работника")
            }
            None => "Пост ждёт котика-ниндзя".into(),
            Some(guard) => format!("{} сторожит, прогнал {}", guard.nick(), place.moved),
        })
    }

    fn guard_status(&self, i: usize) -> Option<String> {
        let place = self.guarded(i)?;
        let Some(guard) = place.worker else {
            let words = if self.has_guests() {
                "Пост сторожа: место свободно. На рассвете придёт котик — он будет ходить тут с фонарём."
            } else {
                "Пост сторожа: место свободно. Расколдуй ночью котика-ниндзя — он будет ходить тут с \
                 фонарём и звоном прогонять теней."
            };
            return Some(words.into());
        };
        Some(format!(
            "{} сторожит: раз в {} секунд звонит в колокольчик — тени ближе {GUARD_RADIUS} клеток \
             убегают. За ночь прогнал: {}.",
            guard.nick(),
            GUARD_EVERY as i32 + 1,
            place.moved
        ))
    }

    /// Пост, если он свободен или сторож на дежурстве.
    fn guarded(&self, i: usize) -> Option<&Workplace> {
        let place = self.workplace(i)?;
        let is_guard = matches!(place.job, Job::Guard(_));
        let own = is_guard && (place.worker.is_none() || place.is_on_duty());
        own.then_some(place)
    }

    /// Верстак: чего он ждёт или что делает мастер. Спит он или ждёт рыбку, скажет общая строка.
    fn bench_status(&self, i: usize) -> Option<String> {
        let bench = self.bench(i)?;
        let place = self.place(i);
        let queue =
            (bench.queue.len() > 1).then(|| format!("Очередь: {}.", self.item_words(&bench.queue)));
        let Some(worker) = place.worker else {
            let hired = self.pool_size(place.owner) > 0;
            let who = match hired {
                true if self.is_order_done(bench, i) => {
                    "Заказ выполнен: работник придёт, когда вещи в ящике заказа станет меньше."
                }
                true => "Работник придёт сам, когда в сундуках рядом будут припасы.",
                false if self.has_guests() => "На рассвете придёт котик — он останется мастером.",
                false => "Ночью расколдуй котика-ниндзя — он останется мастером.",
            };
            let tail = queue.unwrap_or_else(|| match bench.sample {
                Item::NONE => "Образец выбери заранее: E у верстака.".into(),
                sample => format!("Образец — {}.", self.catalog.item_name(sample)),
            });
            let lack = self.missing_words(i);
            let lack = lack.map_or(String::new(), |lack| format!(" А пока: {lack}."));
            return Some(format!("Верстак: место свободно. {who} {tail}{lack}"));
        };
        let works = place.duty == Duty::Works || place.duty == Duty::Idle && place.why.is_none();
        if !works || bench.sample == Item::NONE {
            return None;
        }
        let left = self.orders_left(i, bench.sample).filter(|&left| left > 0);
        let left = left.map_or(String::new(), |left| format!(" По заказу — ещё {left}."));
        let line = format!(
            "{} делает: {} (нужно: {}).{left} За смену: {}.",
            worker.nick(),
            self.item_word(bench.sample),
            self.needs_words(bench.sample),
            place.moved
        );
        Some(match queue {
            Some(queue) => format!("{line} {queue}"),
            None => line,
        })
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
        } else if self.mail_pad(i).is_some() {
            self.visit_pad(i);
        } else if self.asks_sample(i) {
            return Some(Reply::Foreign(self.buildings[i].cell));
        } else if self.rod(i).is_some() {
            self.visit_rod(i, self.bag.selected_stack().item);
        } else if self.stall(i).is_some() {
            self.visit_stall(i);
        } else {
            self.visit_place(i, self.bag.selected_stack().item);
        }
        None
    }

    /// Из обзора к месту обращаются пустой лапой (Player.edit_use).
    /// Верстак и тележка отвечают без окна образца.
    pub fn editor_visit_place(&mut self, i: usize) -> bool {
        if !self.is_workshop() {
            return false;
        }
        if let Some(place) = self.workplace(i) {
            match place.job {
                Job::Box(_) => return false,
                Job::Stall(_) => self.visit_stall(i),
                Job::Rod(_) => self.visit_rod(i, Item::NONE),
                _ => self.visit_place(i, Item::NONE),
            }
        } else if self.mail_pad(i).is_some() {
            self.visit_pad(i);
        } else if !matches!(self.buildings.get(i), Some(b) if b.kind == Kind::KeeperPost) {
            return false;
        }
        self.hear(Sound::Pickup, -12., 1.2);
        true
    }

    /// Погладить своего работника (`Workplace.pet_by`). Так делает и окно образца, когда его
    /// открывают.
    pub fn greet(&mut self, i: usize) {
        let mine = Some(self.uid);
        let place = self.place_mut(i);
        if place.worker.is_some() && place.owner == mine {
            place.joy = 1.4;
            self.hear_place(i, Sound::CatMeow, -12., 1.4);
        }
    }

    /// Погладить и узнать, чем он занят. Вещь из лапы место может взять образцом.
    pub(super) fn visit_place(&mut self, i: usize, held: Item) {
        if let Some(words) = self.show_sample(i, held) {
            return self.said.push(words);
        }
        self.greet(i);
        let status = self.place_status(i);
        self.said.push(status);
        let place = self.place(i);
        let has_worker = place.worker.is_some() && place.owner == Some(self.uid);
        if place.is_ours(self.uid) && self.setup_words(i) == Some(NO_CHEST) {
            let how = self.chest_how();
            self.said.push(how);
        } else if let Some(advice) = self.advice(i).filter(|_| has_worker) {
            self.said.push(format!("Совет: {advice}."));
        }
    }

    /// Дело идёт, а толку мало — и что с этим сделать (`Workplace.advice`).
    pub(super) fn advice(&self, i: usize) -> Option<String> {
        match self.place(i).job {
            Job::Basket(_) if self.is_grove_cut(i) => Some(format!(
                "плодовые деревья рубит лесоруб — отнеси пенёк от них дальше {LUMBER_REACH} клеток"
            )),
            Job::Basket(_) if self.is_out_of_trade(i) => Some(FAR.into()),
            // Брёвна на заказ рубят не ради рыбок.
            Job::Lumber(_) if self.order_left(i, Item::LOG).is_none() => {
                let short = self.trees_short(i)?;
                Some(format!(
                    "роща мала и не окупает лесоруба — посади у пенька ещё деревьев: {short}"
                ))
            }
            Job::Rod(_) if self.is_overfished(i) => Some(
                "рыбы мало: построй схему «Пруд дышит» из тетради схем — удочка будет ждать, пока \
                 рыба подрастёт"
                    .into(),
            ),
            _ => None,
        }
    }

    /// Рубит ли лесоруб половину растений корзины или больше. Кусты он не трогает.
    fn is_grove_cut(&self, i: usize) -> bool {
        let stumps = self
            .places()
            .filter(|(_, place)| matches!(place.job, Job::Lumber(_)) && place.worker.is_some());
        let stumps = stumps.flat_map(|(stump, _)| self.grove(stump));
        let cut: Vec<usize> = stumps.map(|(plant, ..)| plant).collect();
        let cell = self.buildings[i].cell;
        let (mut all, mut falls) = (0, 0);
        for (number, plant) in self.plants.iter().enumerate() {
            let (x, y) = plant.stands();
            let near = (x - cell.x).abs() <= BASKET_REACH && (y - cell.y).abs() <= BASKET_REACH;
            if near && plant.alive && plant.kind.breed().full > 0 {
                all += 1;
                falls += i32::from(cut.contains(&number));
            }
        }
        falls > 0 && falls * 2 >= all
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

    /// На сколько смен хватит казны.
    pub(super) fn lasts_words(&self, i: usize) -> String {
        match self.shifts_left(i) {
            None => "работников нет".to_owned(),
            Some(0) => "на смену мало".to_owned(),
            Some(left) => format!("на {}", shifts(left)),
        }
    }

    /// Одна строка о копилке.
    pub fn pail_hint(&self, i: usize) -> Option<String> {
        let pail = self.pail(i)?;
        let lasts = self.lasts_words(i);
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
