//! Рыбки за добрые дела (`Game.give_fish`, `Profile.credit_fish`). Кошельки хранятся в профиле.
//! У каждой карты из мастерской свой счёт, а навыки всегда оплачивает общий.

use super::{Cause, GameWorld};
use crate::{
    catalog::balance::{MURO_FISH, NEIGHBOUR_FISH, RAID_FISH, VOLCANO_FISH},
    godot::{Dictionary, Variant},
    state::State,
    worldgen::Cell,
};
use alloc::{borrow::ToOwned, collections::BTreeMap, format, string::String, vec::Vec};

/// Рыбок за каждый рассвет, до которого котик дожил (`Game.FISH_DAWN`).
const DAWN: i32 = 3;
/// За задание жителя, и на столько больше с каждым новым кругом его заданий (`Game.FISH_QUEST`).
const QUEST: i32 = 5;
const QUEST_LAP: i32 = 3;
/// Почтальону за письмо.
const LETTER: i32 = 3;
/// Каждому, кто облетел планету (`Voyage.LAP_FISH`).
pub(super) const LAP: i32 = 5;
/// За кодовый замок звездочёту (`Game.LOCK_QUEST_FISH`).
const LOCK: i32 = 12;
/// Под подушкой в каждом домике.
const SECRET: i32 = 2;

#[derive(Clone, Debug, Default, Eq, PartialEq, State)]
pub struct Purse {
    /// `None` — рыбки тут даром, но и заработать их нельзя: так в мастерской.
    pub fish: Option<i64>,
    /// Балансы карт из профиля по ключам `map_<fish_run>`. Текущий баланс лежит в `fish`.
    pub maps: BTreeMap<String, i64>,
    /// На карте из мастерской — ключ её счёта и остаток общих рыбок.
    pub map: Option<(String, i64)>,
    /// Сколько рыбок пришло на последнем шаге.
    pub earned: i64,
    /// Сколько уже выдала каждая касса каждого мира. По этим распискам кошелёк не возьмёт те же
    /// рыбки второй раз, если игрок вернётся к старой записи мира.
    pub paid: BTreeMap<String, i64>,
    /// За что рыбки пришли и ушли с начала шага.
    #[state(skip)]
    pub flow: Vec<(Cause, i32)>,
}

impl Purse {
    /// Перейти на счёт карты или вернуться к общему (`Game.fish_account`).
    fn select(&mut self, account: Option<String>) {
        if self.map.as_ref().map(|(key, _)| key) == account.as_ref() {
            return;
        }
        if let Some((old, common)) = self.map.take() {
            if let Some(balance) = self.fish.replace(common) {
                self.maps.insert(old, balance);
            }
        }
        if let Some(key) = account {
            let balance = self.maps.get(&key).copied().unwrap_or(0);
            let common = self.fish.replace(balance).unwrap_or(0);
            self.map = Some((key, common));
        }
    }

    /// Сколько рыбок можно потратить на навыки. В мастерской обучение выключено.
    pub fn skill_fish(&self) -> Option<i64> {
        let fish = self.fish?;
        Some(self.map.as_ref().map_or(fish, |(_, common)| *common))
    }

    /// Цену уже проверили в `can_learn`.
    pub(super) fn pay_skill(&mut self, price: u32) {
        if let Some((_, common)) = &mut self.map {
            *common -= i64::from(price);
            self.flow.push((Cause::Skill, -(price as i32)));
        } else {
            self.spend_up_to(price as i32, Cause::Skill);
        }
    }

    pub(super) fn earn(&mut self, count: i32, why: Cause) {
        if let Some(fish) = self.fish.as_mut().filter(|_| count > 0) {
            *fish += i64::from(count);
            self.earned += i64::from(count);
            self.flow.push((why, count));
        }
    }

    /// Взять рыбок по расписке `serial`: она должна быть новее прежней.
    fn credit(&mut self, key: String, serial: i64, count: i32, why: Cause) -> bool {
        let known = self.paid.get(&key).copied().unwrap_or(0);
        let fresh = count > 0 && self.fish.is_some() && serial > known;
        if fresh {
            self.paid.insert(key, serial);
            self.earn(count, why);
        }
        fresh
    }

    /// Рыбки под подушкой этого дома: они там раз на мир. `false` — их уже забрали.
    pub(super) fn find(&mut self, place: &str) -> bool {
        let fresh = self.paid.insert(format!("secret_{place}"), 1).is_none();
        if fresh {
            self.earn(SECRET, Cause::Secret);
        }
        fresh
    }

    /// Рыбок в этом месте уже нашли.
    pub(super) fn has_found(&self, place: &str) -> bool {
        self.paid.contains_key(&format!("secret_{place}"))
    }

    /// Потратить столько рыбок. `false` — столько нет.
    pub(super) fn spend(&mut self, count: i32, why: Cause) -> bool {
        let has_enough = self.fish.is_none_or(|fish| fish >= i64::from(count));
        if has_enough {
            self.spend_up_to(count, why);
        }
        has_enough
    }

    /// Потратить столько рыбок или сколько есть. Возвращает, сколько потрачено.
    pub(super) fn spend_up_to(&mut self, count: i32, why: Cause) -> i32 {
        let Some(fish) = &mut self.fish else {
            return count;
        };
        let spent = i64::from(count).min(*fish).max(0);
        *fish -= spent;
        if spent > 0 {
            self.flow.push((why, -(spent as i32)));
        }
        spent as i32
    }
}

/// Целое число, с минусом или без (`String.is_valid_int`).
fn is_number(word: &str) -> bool {
    let digits = word.strip_prefix(['-', '+']).unwrap_or(word);
    !digits.is_empty() && digits.bytes().all(|byte| byte.is_ascii_digit())
}

impl GameWorld {
    /// Дать миру кошелёк. `run` — случайное число: по нему расписки нового мира отличаются от
    /// расписок другого мира с тем же сидом. Мир из файла свой номер уже знает. Рыбок, которые
    /// кошелёк уже получил, старая запись мира лишается (`Game.restore_cash`).
    pub fn take_purse(&mut self, purse: Purse, run: i64) {
        let game = self.rest.get("game").unwrap_or(&Variant::Nil);
        let run = if self.rest.get("world").is_none() && game.get("fish_run").is_none() {
            format!("{run}")
        } else {
            self.run()
        };
        // Запомним и номер старой игры до перелёта, пока сид края ещё не сменился.
        self.set_game("fish_run", run.as_str().into());
        self.recap.start_income(self.uid, purse.earned);
        self.purse = purse;
        self.pick_account();
        self.open_purses();
    }

    /// У карты из мастерской свой счёт, а в самой мастерской рыбки ни к чему.
    fn pick_account(&mut self) {
        let game = self.rest.get("game").unwrap_or(&Variant::Nil);
        let map = game.flag("handmade", false) && !self.is_workshop();
        let key = map.then(|| format!("map_{}", self.run()));
        self.purse.select(key);
        if self.is_workshop() {
            self.purse.fish = None;
        }
    }

    /// Кошельки легли рядом с кассами мира, который уже знает свой номер.
    pub(super) fn open_purses(&mut self) {
        let before = self.draws();
        let mut draws = Variant::Dictionary(Dictionary::default());
        for (source, total) in before.as_dictionary().map_or(&[][..], |known| &known.0) {
            // Кассы друзей, которых ещё нет, ждут их кошельков.
            let source = source.as_str().unwrap_or_default();
            if self.cash_owner(source).is_some_and(|uid| uid > 0) {
                draws.set(source, total.clone());
            }
        }
        self.set_game("fish_draws", draws);
        self.each_cat(|world| world.settle_receipts(&before));
    }

    /// Друг пришёл со своим кошельком.
    pub(super) fn open_guest_purse(&mut self) {
        self.pick_account();
        self.settle_receipts(&self.draws());
    }

    /// Сколько рыбок уже выдала каждая касса этого мира.
    fn draws(&self) -> Variant {
        let game = self.rest.get("game");
        let draws = game.and_then(|game| game.get("fish_draws"));
        draws.cloned().unwrap_or(Variant::Nil)
    }

    /// Рыбок, которые кошелёк уже получил, старая запись мира лишается. `before` — сколько она выдала сама.
    fn settle_receipts(&mut self, before: &Variant) {
        if self.purse.fish.is_none() {
            return;
        }
        let prefix = self.cash_prefix();
        let receipts = self.purse.paid.iter();
        let receipts = receipts.filter_map(|(key, &total)| {
            let source = key.strip_prefix(&prefix)?;
            (total >= 0).then(|| (source.to_owned(), total))
        });
        let mut draws = self.draws();
        for (source, total) in receipts.collect::<Vec<_>>() {
            self.settle_cash(&source, total - before.int(&source, 0).max(0));
            draws.set(&source, total);
        }
        self.set_game("fish_draws", draws);
    }

    /// Чья это касса.
    fn cash_owner(&self, source: &str) -> Option<i64> {
        let (kind, number) = source.split_once('_')?;
        let number: i64 = number.parse().ok()?;
        match kind {
            "mail" => Some(number),
            _ => self.owner(self.building_at(super::place(usize::try_from(number).ok()?))?),
        }
    }

    /// Убрать из кассы рыбок, которые из неё уже забрали.
    fn settle_cash(&mut self, source: &str, count: i64) {
        let cell = |number: &str| {
            let number: usize = number.parse().ok()?;
            Some(super::place(number))
        };
        let count = i32::try_from(count).unwrap_or(i32::MAX);
        if count <= 0 {
            return;
        }
        if let Some(cell) = source.strip_prefix("pail_").and_then(cell) {
            self.drain_pail(cell, count);
        } else if let Some(cell) = source.strip_prefix("statue_").and_then(cell) {
            self.drain_statue(cell, count);
        } else if let Some(Ok(owner)) = source.strip_prefix("mail_").map(str::parse) {
            self.drain_mail(owner, count);
        }
    }

    /// Начало расписок этого мира (`Game._cash_prefix`).
    fn cash_prefix(&self) -> String {
        let land = &self.land;
        format!("cash_{}_{}_{}_", self.run(), land.seed, land.biome.id())
    }

    /// Номер игры. Копии старого мира, который своего номера не знает, считаются одним миром.
    pub(super) fn run(&self) -> String {
        let saved = self.rest.get("game").and_then(|game| game.get("fish_run"));
        if let Some(Variant::Int(number)) = saved {
            return format!("{number}");
        }
        let run = saved.and_then(Variant::as_str).unwrap_or("");
        if is_number(run) || run.strip_prefix("old_").is_some_and(is_number) {
            run.to_owned()
        } else {
            format!("old_{}", self.land.seed)
        }
    }

    /// Выдать рыбок из кассы мира — из копилки или с почты (`Game.cash_out`). `false` — кошелёк их не
    /// взял, пусть лежат. В мастерской выплат нет, и касса просто пустеет.
    pub(super) fn cash_out(&mut self, source: &str, count: i32) -> bool {
        if self.purse.fish.is_none() {
            return true;
        }
        let game = self.rest.get("game");
        let draws = game.and_then(|game| game.get("fish_draws"));
        let mut draws = draws.cloned().unwrap_or(Variant::Nil);
        let serial = draws.int(source, 0) + i64::from(count);
        let key = format!("{}{source}", self.cash_prefix());
        let is_paid = self
            .purse
            .credit(key, serial, count, Cause::of_cash(source));
        if is_paid {
            draws.set(source, serial);
            self.set_game("fish_draws", draws);
        }
        is_paid
    }

    /// Живой котик встретил рассвет.
    pub(super) fn pay_dawn(&mut self) {
        let key = format!("dawn_{}_{}", self.run(), self.uid);
        if self.purse.credit(key, self.clock.day, DAWN, Cause::Dawn) {
            self.recap.bonus(self.uid, DAWN);
        }
    }

    /// Котик облетел планету. Второй раз за тот же рейс рыбок не будет.
    pub(super) fn pay_lap(&mut self) {
        let key = format!("lap_{}_{}", self.run(), self.uid);
        self.purse.credit(key, self.voyage.flights, LAP, Cause::Lap);
    }

    /// Котик отбил налёт с этим номером. Загрузка перед боем второй раз рыбок не даст.
    pub(super) fn pay_raid(&mut self, number: i64) {
        let key = format!("raid_{}_{}", self.run(), self.uid);
        self.purse.credit(key, number, RAID_FISH, Cause::Raid);
    }
}

impl GameWorld {
    /// Котик отнёс письмо с почты Снега. `done` — какое оно по счёту.
    pub(super) fn pay_mail(&mut self, done: i64) {
        let key = format!("post_{}_{}", self.run(), self.uid);
        self.purse.credit(key, done, LETTER, Cause::Mail);
    }

    /// Сколько рыбок стоит задание. `lap` — какой это круг заданий жителя, считая с нуля.
    pub(super) fn quest_price(lap: i64) -> i32 {
        QUEST + QUEST_LAP * i32::try_from(lap).unwrap_or(0)
    }

    /// Житель принял задание. `done` — сколько их он уже принял вместе с этим.
    pub(super) fn pay_quest(&mut self, npc: usize, done: i64, count: i32) {
        let (run, seed) = (self.run(), self.land.seed);
        let key = format!("quest_{run}_{seed}_{npc}_{}", self.uid);
        self.purse.credit(key, done, count, Cause::Quest);
    }

    /// Упала первая за ночь звезда: котик загадал желание, и в кошельке рыбка. `false` — сегодня
    /// желание уже было.
    pub fn wish(&mut self) -> bool {
        let key = format!("star_{}", self.run());
        self.purse.credit(key, self.clock.day, 1, Cause::Star)
    }

    /// Сегодня желание уже загадано.
    pub(super) fn has_wished(&self) -> bool {
        let last = self.purse.paid.get(&format!("star_{}", self.run()));
        last.is_some_and(|&day| day >= self.clock.day)
    }

    /// Звездочёт принял замок.
    pub(super) fn pay_lock(&mut self) {
        let key = format!("lock_{}", self.run());
        self.purse.credit(key, 1, LOCK, Cause::Lock);
    }

    /// Пушок платит один раз за мир, даже при откате к записи до угощения.
    pub(super) fn pay_neighbour(&mut self) {
        let key = format!("neighbour_{}", self.run());
        self.purse.credit(key, 1, NEIGHBOUR_FISH, Cause::Neighbour);
    }

    /// Котик дошёл до скелета мурозавра.
    pub(super) fn pay_skeleton(&mut self) {
        let key = format!("muro_{}_{}", self.run(), self.uid);
        self.purse.credit(key, 1, MURO_FISH, Cause::Muro);
    }

    /// Расписка переживает откат мира к записи до первого подъёма.
    pub(super) fn pay_volcano(&mut self) {
        let key = format!("volcano_{}_{}", self.run(), self.uid);
        self.purse.credit(key, 1, VOLCANO_FISH, Cause::Volcano);
    }
}

/// Касса копилки в этой клетке.
pub(super) fn pail_source(cell: Cell) -> String {
    format!("pail_{}", super::index(cell))
}
