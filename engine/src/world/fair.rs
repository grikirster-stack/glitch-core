//! Ярмарка соседей (scripts/world/neighbor_fair.gd, docs/adr/0034-neighbor-rivalry.md). Снежок с прудом, Ириска с
//! лавкой и дворы игроков каждую смену собирают очки, а кто хочет — враждует до двух побед. Книгу двора и
//! счёт ведёт [`crate::fair`], здесь — что с ними делает мир.

mod dawn;
mod feud;
mod first;
mod grow;
mod heist;
mod light;
mod raids;
mod sites;
mod spy;
mod traps;
mod words;

pub use first::{FirstRun, FirstRuns};
pub(super) use heist::Pick;
pub use sites::Bot;
pub(super) use traps::{SEEN_SLACK, STRANGER};

use super::{guests::moving::change, GameWorld, Work};
use crate::{
    catalog::{Item, Machine as Kind},
    fair::{is_drill, Id, Lane, Outcome, Phase, Yard, MERCHANT, MOST_YARDS},
    godot::{Dictionary, Variant},
    inventory::Stack,
    profile::DEFAULT_NICK,
    state::State,
    worldgen::Cell,
};
use alloc::{string::String, vec::Vec};
use core::cmp::Ordering;

const CHANGED: &str = "Ярмарка изменилась. Загляни в журнал.";

/// Есть ли в мире ярмарка. Решают один раз, когда мир создают.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum FairRule {
    /// Мир старше этого правила: каждый решает за себя, один раз и насовсем.
    #[default]
    Open,
    /// Двор входит в неё сам, когда впервые принёс за смену три рыбки.
    Fair,
    /// Ни соседей, ни строк, ни кнопок.
    Off,
}

/// Что двор делает на ярмарке, из журнала.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum FairAct {
    Join,
    /// Дело на завтра.
    Focus(Lane),
    Invite(Id),
    Accept(Id),
    /// Помириться, отклонить вызов или сдаться.
    Peace(Id),
    /// Две пшеницы на яблоко, раз за смену.
    Trade,
    /// Ночью у копилки другого игрока. Адрес и сумму решает мир, а не приславший команду.
    Raid(Id),
    /// Разрешить со следующего сыгранного рассвета или запретить сразу.
    AllowRaids(bool),
}

#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Fair {
    /// Дворы по порядку: Снежок, Ириска и игроки. Пусто — на ярмарке ещё никого.
    yards: Vec<Yard>,
    /// Чей двор: номер профиля и номер двора.
    members: Vec<(i64, Id)>,
    next: Id,
    /// С какого рассвета идёт смена.
    day: i64,
    /// Кто за эту смену уже менял пшеницу, получал детали схемы от кузнеца, звал на вражду и был в налёте.
    traded: Vec<i64>,
    kitted: Vec<i64>,
    invited: Vec<i64>,
    raided: Vec<i64>,
    /// Налёты между игроками этой ночи и ловушки, что их срывают.
    raids: raids::Raids,
    traps: traps::Traps,
    /// Кому за эту смену уже сказали, что он впереди.
    led: Vec<Id>,
    /// Клетки копилок Снежка и Ириски.
    lots: Option<[Cell; 2]>,
    trips: light::Trips,
    /// Ночь вражды с соседом: его лазутчики и ответные вылазки.
    spies: spy::Spies,
    heists: heist::Heists,
    /// Чем закрывались смены раньше. Это память профиля, её даёт тот, кто открыл мир.
    pub first: FirstRuns,
}

/// Номера игроков с этой отметкой. В первых файлах игрок был один, и отметка — просто «да».
fn marked(saved: &Variant, key: &str) -> Vec<i64> {
    if let Some(Variant::Bool(true)) = saved.get(key) {
        return Vec::from([0]);
    }
    let known = saved.list(key).iter().filter_map(|uid| match uid {
        Variant::Int(uid) => Some(*uid),
        _ => None,
    });
    known.collect()
}

impl Fair {
    /// Ярмарка из файла мира. Кривая книга негодна целиком, как в игре.
    pub(super) fn read(game: &Variant, day: i64) -> Self {
        let fair = game.get("neighbor_fair").unwrap_or(&Variant::Nil);
        Self::read_book(fair, day).unwrap_or_default()
    }

    fn read_book(saved: &Variant, day: i64) -> Option<Self> {
        let Some(&Variant::Int(written)) = saved.get("day") else {
            return None;
        };
        let yards = saved.list("yards");
        if written > day || yards.len() > MOST_YARDS {
            return None;
        }
        let yards: Vec<Yard> = yards.iter().map(Yard::read).collect::<Option<_>>()?;
        let members = match saved.get("members") {
            // В первых файлах дворов ровно три, и последний — игрока.
            None if yards.len() == 3 => Vec::from([(0, yards[2].id)]),
            None => Vec::new(),
            Some(members) => {
                let members = members.as_dictionary()?.0.iter();
                let read = |(uid, id): &(Variant, Variant)| match (uid, id) {
                    (Variant::Int(uid), Variant::Int(id)) => Some((*uid, Id::try_from(*id).ok()?)),
                    _ => None,
                };
                members.map(read).collect::<Option<_>>()?
            }
        };
        let last = members.iter().map(|&(_, id)| id).max().unwrap_or(MERCHANT);
        let next = saved.get("next").and_then(Variant::as_int);
        let next = next.and_then(|next| Id::try_from(next).ok());
        // Книга старше мира: её записали по дороге из другого края. Дворы и вражду берём, а отметки давно
        // прошедшей смены — нет.
        let marks = if written < day { &Variant::Nil } else { saved };
        let mut fair = Self {
            yards,
            members,
            next: next.unwrap_or(0).max(last + 1),
            day,
            traded: marked(marks, "traded"),
            kitted: marked(marks, "kitted"),
            invited: marked(marks, "invited"),
            raided: marked(marks, "raided"),
            ..Self::default()
        };
        fair.read_traps(marks);
        for uid in marked(saved, "spy_held") {
            if fair.id_of(uid).is_some() {
                fair.spies.owe(uid);
            }
        }
        if !fair.is_sound() {
            return None;
        }
        // Кто был впереди до записи, тому уже сказали.
        let is_told = |yard: &&Yard| yard.feud.phase == Phase::Play && fair.lead(yard).is_gt();
        fair.led = fair
            .yards
            .iter()
            .filter(is_told)
            .map(|yard| yard.id)
            .collect();
        Some(fair)
    }

    /// Сходятся ли книги: у каждого двора свой хозяин, а у вражды — обе стороны.
    fn is_sound(&self) -> bool {
        let yards = &self.yards;
        if yards.is_empty() {
            return self.members.is_empty();
        }
        let known = |id: Id| yards.iter().filter(|yard| yard.id == id).count() == 1;
        let has_owners = self.members.iter().enumerate().all(|(i, &(uid, id))| {
            let others = &self.members[..i];
            id > MERCHANT
                && known(id)
                && Bot::of_owner(uid).is_none()
                && others
                    .iter()
                    .all(|&(other, yard)| other != uid && yard != id)
        });
        let neighbors = Bot::ALL.map(Bot::id);
        let is_paired = |yard: &Yard| {
            let feud = &yard.feud;
            if feud.rival == 0 {
                return feud.phase == Phase::Free;
            }
            let Some(rival) = self.yard(feud.rival).map(|rival| &rival.feud) else {
                return false;
            };
            let answer = match feud.phase {
                Phase::Free => return false,
                Phase::Sent => Phase::Offer,
                Phase::Offer => Phase::Sent,
                phase => phase,
            };
            // Книга соседа о вражде молчит: ведёт её игрок.
            let is_mirrored = rival.rival == yard.id
                && rival.phase == answer
                && (rival.rounds, rival.wins, rival.losses)
                    == (feud.rounds, feud.losses, feud.wins);
            yard.id > MERCHANT && feud.rival != yard.id && (feud.rival <= MERCHANT || is_mirrored)
        };
        !self.members.is_empty()
            && neighbors.into_iter().all(known)
            && yards.len() == self.members.len() + neighbors.len()
            && has_owners
            && yards.iter().all(is_paired)
    }

    /// Раздел для файла мира. `None` — ярмарки в нём нет.
    pub fn save(&self) -> Option<Variant> {
        let marks = [&self.traded, &self.invited, &self.raided];
        if self.members.is_empty() && marks.iter().all(|uids| uids.is_empty()) {
            return None;
        }
        let list = |uids: &[i64]| uids.iter().copied().collect::<Variant>();
        let members = self.members.iter();
        let members = members.map(|&(uid, id)| (uid.into(), i64::from(id).into()));
        let mut file = Variant::Nil;
        file.set("day", self.day);
        file.set(
            "yards",
            self.yards.iter().map(Yard::save).collect::<Vec<_>>(),
        );
        file.set(
            "members",
            Variant::Dictionary(Dictionary(members.collect())),
        );
        file.set("raided", list(&self.raided));
        file.set("traded", list(&self.traded));
        file.set("invited", list(&self.invited));
        file.set("next", i64::from(self.next));
        self.save_traps(&mut file);
        let some = |uids: &[i64]| (!uids.is_empty()).then(|| list(uids));
        file.set_or_drop("kitted", some(&self.kitted));
        file.set_or_drop("spy_held", some(&self.spies.held()));
        Some(file)
    }

    pub fn yard(&self, id: Id) -> Option<&Yard> {
        self.yards.iter().find(|yard| yard.id == id)
    }

    /// Все дворы: Снежок, Ириска и игроки.
    pub fn yards(&self) -> impl Iterator<Item = &Yard> {
        self.yards.iter()
    }

    /// Менял ли он за эту смену пшеницу и звал ли уже кого на вражду.
    pub fn has_traded(&self, uid: i64) -> bool {
        self.traded.contains(&uid)
    }

    pub fn has_invited(&self, uid: i64) -> bool {
        self.invited.contains(&uid)
    }

    fn yard_mut(&mut self, id: Id) -> &mut Yard {
        let yard = self.yards.iter_mut().find(|yard| yard.id == id);
        yard.expect("двор на ярмарке")
    }

    /// Двор игрока с этим номером профиля.
    pub fn id_of(&self, uid: i64) -> Option<Id> {
        let mut members = self.members.iter();
        members.find_map(|&(owner, id)| (owner == uid).then_some(id))
    }

    /// Двор котика `from` теперь у котика `to`. У того уже есть свой — всё остаётся как было.
    pub(super) fn make_over(&mut self, from: i64, to: i64) {
        if self.id_of(to).is_some() {
            return;
        }
        let members = self.members.iter_mut().map(|(uid, _)| uid);
        let marks = [
            &mut self.traded,
            &mut self.kitted,
            &mut self.invited,
            &mut self.raided,
        ];
        let marks = marks.into_iter().flatten();
        members.chain(marks).for_each(|uid| change(uid, from, to));
        self.spies.make_over(from, to);
        self.traps.make_over(from, to);
    }

    /// Чей это двор. `None` — Снежка или Ириски.
    fn owner(&self, id: Id) -> Option<i64> {
        let mut members = self.members.iter();
        members.find_map(|&(owner, yard)| (yard == id).then_some(owner))
    }

    /// Дворы игроков по порядку.
    fn players(&self) -> Vec<Id> {
        self.members.iter().map(|&(_, id)| id).collect()
    }

    /// Сколько флажков у хозяина этой копилки (`flags_of`).
    pub fn flags_of(&self, owner: i64) -> i32 {
        let yard = self.yard_of(owner).and_then(|id| self.yard(id));
        yard.map_or(0, |yard| yard.flags)
    }

    /// Двор хозяина этих построек, игрока или соседа.
    fn yard_of(&self, owner: i64) -> Option<Id> {
        let neighbor = || Bot::of_owner(owner).map(Bot::id);
        self.id_of(owner).or_else(neighbor)
    }

    /// Никто ещё не вступил.
    pub fn is_empty(&self) -> bool {
        self.members.is_empty()
    }

    /// Край ждал котиков с этого дня: смены с тех пор ещё не закрыты.
    pub(super) fn wait_since(&mut self, day: i64) {
        self.day = day;
    }

    /// Новая смена: сегодняшние отметки — с чистого листа.
    fn turn_page(&mut self, day: i64) {
        self.day = day;
        self.traded.clear();
        self.kitted.clear();
        self.invited.clear();
        self.raided.clear();
        self.raids = raids::Raids::default();
        self.traps.dawn();
        self.led.clear();
    }

    /// Впереди ли двор: раунд, если бы смена кончилась сейчас, а соперник повторил прошлую (`_lead`).
    fn lead(&self, yard: &Yard) -> Ordering {
        let last = self.yard(yard.feud.rival).and_then(Yard::last);
        last.map_or(Ordering::Equal, |last| yard.now().compare(last))
    }
}

impl GameWorld {
    /// Шаг ярмарки (`NeighborFair.tick`).
    pub(super) fn tend_fair(&mut self) {
        self.age_trips();
        self.watch_traps();
        self.run_spies();
        self.run_heists();
        self.run_raids();
    }

    /// Ночь вражды в числах, лазутчики и вылазки: по ним её сверяют с игрой.
    pub fn feud_night(&self) -> [Vec<f64>; 2] {
        [self.fair.spies.numbers(), self.fair.heists.numbers()]
    }

    /// Дворы из файла встают на свои места. В ранних записях у соседей ещё не было построек — место для них
    /// ищут теперь (`Game.load_state`).
    pub(super) fn open_fair(&mut self) {
        let sites = self
            .rest
            .get("game")
            .and_then(|game| game.get("fair_sites"));
        let is_old = sites.is_none() && !self.fair.is_empty() && self.has_fair();
        self.fair.lots = self.read_lots(sites);
        if is_old {
            self.found_fair();
        }
    }

    // ------------------------------------------------------------------ ПРАВИЛО МИРА

    /// Правило летит с котиками в другие края вместе с остальным общим.
    pub fn fair_rule(&self) -> FairRule {
        let game = self.rest.get("game").unwrap_or(&Variant::Nil);
        match game.get("fair_rule") {
            Some(Variant::Int(1)) => FairRule::Fair,
            Some(Variant::Int(2)) => FairRule::Off,
            _ => FairRule::Open,
        }
    }

    /// Выбирают его один раз, для нового мира.
    pub fn set_fair_rule(&mut self, rule: FairRule) {
        self.set_game("fair_rule", (rule as i64).into());
    }

    /// Бывает ли здесь ярмарка (`NeighborFair.available`).
    pub fn has_fair(&self) -> bool {
        let is_free =
            !self.is_workshop() && !self.is_story() && !self.is_beyond() && !self.on_paper;
        self.fair_rule() != FairRule::Off && is_free
    }

    /// Книга двора этого котика. `None` — он ещё не вступал.
    pub fn my_yard(&self) -> Option<&Yard> {
        self.fair.yard(self.fair.id_of(self.uid)?)
    }

    /// Хозяин двора сейчас не в игре.
    pub(super) fn is_yard_deserted(&self, id: Id) -> bool {
        let owner = self.fair.owner(id);
        owner.is_some_and(|uid| self.seat_of(uid).is_none())
    }

    /// Торгует ли прилавок этого хозяина без него: у соседа — всегда, а у того, кто на ярмарке, — пока его нет в
    /// игре.
    pub(super) fn runs_shop(&self, owner: i64) -> bool {
        let is_away = |id| self.is_yard_deserted(id);
        Bot::of_owner(owner).is_some() || self.fair.id_of(owner).is_some_and(is_away)
    }

    /// Можно ли тут налить свой пруд: копит дождевая бочка. В Адском краю ни озера, ни дождя.
    pub(super) fn has_pond_weather(&self) -> bool {
        self.rain() > 0.
    }

    // ------------------------------------------------------------------ КНИГА СМЕНЫ

    /// Рыбки пришли. В зачёт идёт то, что дошло: улов рыбака, продажа из сундука и оплаченный рейс (`record`).
    pub(super) fn note_income(&mut self, owner: Option<i64>, lane: Lane, fish: i32) {
        self.note_cash(owner, fish, |yard, fish| {
            let income = &mut yard.cash.income[lane as usize];
            *income = (*income + fish).min(9999);
        });
    }

    /// Работник взял рыбку за смену.
    pub(super) fn note_wages(&mut self, owner: Option<i64>, fish: i32) {
        self.note_cash(owner, fish, |yard, fish| {
            yard.cash.wages = (yard.cash.wages + fish).min(9999);
        });
    }

    fn note_cash(&mut self, owner: Option<i64>, fish: i32, put: impl FnOnce(&mut Yard, i32)) {
        let id = owner.and_then(|owner| self.fair.yard_of(owner));
        let Some(id) = id.filter(|_| fish > 0 && !self.fair.is_empty() && self.has_fair()) else {
            return;
        };
        put(self.fair.yard_mut(id), fish);
        self.tell_lead(id);
    }

    /// Смена впервые обошла прошлую смену соперника — одна строка за смену. Хозяина нет — скажем, когда он
    /// вернётся и двор заработает ещё (`_tell_lead`).
    fn tell_lead(&mut self, id: Id) {
        let Some(yard) = self.fair.yard(id) else {
            return;
        };
        let feud = &yard.feud;
        let is_racing = !yard.is_neighbor() && yard.is_ready && feud.phase == Phase::Play;
        if !is_racing
            || self.fair.led.contains(&id)
            || self.is_yard_deserted(id)
            || self.fair.lead(yard).is_le()
            || self.first_run().is_some()
        {
            return;
        }
        let words = self.lead_words(yard);
        self.fair.led.push(id);
        self.tell_yard(id, words);
    }

    /// Двор сейчас отстаёт: во вражде — пока смена не обошла прошлую смену соперника, без неё — пока её мало,
    /// чтобы обогнать ближайший двор выше. Первый, новичок до рассвета и чужой не отстают (`behind`).
    pub(super) fn is_behind(&self, owner: i64) -> bool {
        let yard = self.fair.id_of(owner).and_then(|id| self.fair.yard(id));
        let Some(yard) = yard.filter(|yard| yard.is_ready && self.has_fair()) else {
            return false;
        };
        if yard.feud.phase == Phase::Play {
            return self.fair.lead(yard).is_le();
        }
        let mine = yard.rating();
        let others = self.fair.yards.iter().map(Yard::rating);
        let above = others.filter(|&other| other > mine).min();
        above.is_some_and(|above| yard.now().score < crate::fair::shift_goal(&yard.history, above))
    }

    /// Участвует ли хозяин постройки. В мастерской ярмарки нет, а схемы для неё там собирают.
    pub(super) fn takes_part(&self, owner: i64) -> bool {
        self.is_workshop() || self.fair.id_of(owner).is_some()
    }

    /// Сказать хозяину двора. Он не в игре — говорить некому.
    fn tell_yard(&mut self, id: Id, words: String) {
        self.tell(self.fair.owner(id), words);
    }

    // ------------------------------------------------------------------ ВСТУПИТЬ И ВЫЗВАТЬ

    /// Дело на ярмарке. Отказ — словами для котика (`command`).
    pub(super) fn attend_fair(&mut self, act: FairAct) -> Result<&'static str, &'static str> {
        if !self.has_fair() || self.hero.is_dead() {
            return Err(CHANGED);
        }
        let uid = self.uid;
        let Some(id) = self.fair.id_of(uid) else {
            return match act {
                FairAct::Join if self.make_room() => {
                    if !self.found_fair() {
                        return Err("Для двух дворов нет свободного места над землёй.");
                    }
                    self.enter_fair();
                    Ok("")
                }
                _ => Err(CHANGED),
            };
        };
        let feud = self.fair.yard(id).ok_or(CHANGED)?.feud;
        match act {
            FairAct::Join => return Err(CHANGED),
            FairAct::Focus(lane) => {
                let next = &mut self.fair.yard_mut(id).next;
                if core::mem::replace(next, lane) == lane {
                    return Err(CHANGED);
                }
            }
            FairAct::AllowRaids(allow) => self.allow_raids(id, allow)?,
            FairAct::Raid(target) => return self.start_raid(id, target),
            FairAct::Trade => {
                if feud.phase >= Phase::Ready || self.fair.traded.contains(&uid) {
                    return Err(CHANGED);
                }
                if !self.swap_wheat() {
                    return Err("Нужны две пшеницы и место для яблока.");
                }
                self.fair.traded.push(uid);
            }
            FairAct::Invite(rival) => {
                let other = self.fair.yard(rival).filter(|yard| yard.feud.is_free());
                let is_ready = feud.is_free() && !self.fair.invited.contains(&uid);
                let other =
                    other.filter(|_| is_ready && rival != id && !self.is_yard_deserted(rival));
                let other = other.ok_or(CHANGED)?;
                let (shifts, best) = (other.history.len(), crate::fair::best_shift(&other.history));
                self.fair.invited.push(uid);
                let yard = self.fair.yard_mut(id);
                if rival <= MERCHANT {
                    // Сосед согласен сразу, а игрок ещё раз подтвердит.
                    yard.offer(rival, Phase::Offer);
                    yard.feud.is_drill = is_drill(&yard.history, shifts, best);
                } else {
                    yard.offer(rival, Phase::Sent);
                    self.fair.yard_mut(rival).offer(id, Phase::Offer);
                    let words = words::call(&self.yard_name(id));
                    self.tell_yard(rival, words);
                }
            }
            FairAct::Accept(rival) => {
                let is_offered = feud.phase == Phase::Offer && feud.rival == rival;
                let caller = self
                    .fair
                    .yard(rival)
                    .filter(|_| is_offered)
                    .ok_or(CHANGED)?;
                if rival > MERCHANT {
                    let caller = &caller.feud;
                    if caller.phase != Phase::Sent || caller.rival != id {
                        return Err(CHANGED);
                    }
                    self.fair.yard_mut(rival).feud.phase = Phase::Ready;
                    self.tell_yard(rival, words::ACCEPTED.into());
                }
                let feud = &mut self.fair.yard_mut(id).feud;
                (feud.phase, feud.is_called) = (Phase::Ready, false);
            }
            FairAct::Peace(rival) => {
                if feud.phase == Phase::Free || feud.rival != rival {
                    return Err(CHANGED);
                }
                self.fair.cancel_raids(id);
                if feud.forfeits() {
                    self.surrender(id, false);
                } else {
                    self.tell_parted(id, false);
                    let peace = (feud.phase >= Phase::Ready).then_some(Outcome::Peace);
                    self.end_pair(id, peace);
                }
            }
        }
        Ok("")
    }

    /// Мест [`MOST_YARDS`], а выйти с ярмарки нельзя: полна — место уступает двор, хозяина которого нет дольше
    /// всех. Двор во вражде и те, кто в игре, остаются (`_make_room`).
    fn make_room(&mut self) -> bool {
        if self.fair.yards.len() < MOST_YARDS {
            return true;
        }
        let idle = |yard: &&Yard| yard.feud.is_free() && self.is_yard_deserted(yard.id);
        let idle = self.fair.yards.iter().filter(idle);
        let oldest = idle.min_by_key(|yard| yard.gone.unwrap_or(0));
        let Some(id) = oldest.map(|yard| yard.id) else {
            return false;
        };
        self.fair.cancel_raids(id);
        self.tell_parted(id, true);
        self.end_pair(id, None);
        self.fair.yards.retain(|yard| yard.id != id);
        self.fair.members.retain(|&(_, yard)| yard != id);
        true
    }

    /// Двор этого котика — на ярмарке (`_join`).
    fn enter_fair(&mut self) {
        let focus = self.working_lane();
        let fair = &mut self.fair;
        if fair.is_empty() {
            fair.yards = Vec::from([
                Yard::new(Bot::Angler.id(), "", Lane::Pond),
                Yard::new(Bot::Merchant.id(), "", Lane::Stall),
            ]);
            fair.day = self.clock.day;
        }
        let id = fair.next.max(MERCHANT + 1);
        fair.next = id + 1;
        fair.members.push((self.uid, id));
        let nick = self.yard_nick();
        self.fair.yards.push(Yard::new(id, &nick, focus));
    }

    /// Как зовётся двор этого котика. Имя друга приходит по сети и бывает пустым: тогда он «Игрок», как в меню, а не
    /// « вызывает тебя на вражду!».
    pub(super) fn yard_nick(&self) -> String {
        match self.sower.nick.as_str() {
            "" if !self.bell_only => DEFAULT_NICK.into(),
            nick => nick.chars().take(crate::fair::NICK).collect(),
        }
    }

    /// С какого дела двору начать: какое уже работает. Удочке нужен рыбак, а прилавку продавец не нужен.
    fn working_lane(&self) -> Lane {
        let mut lanes = [false; 3];
        for (i, building) in self.buildings.iter().enumerate() {
            if self.owner(i) != Some(self.uid) {
                continue;
            }
            let staffed = self
                .workplace(i)
                .is_some_and(|place| place.worker.is_some());
            match building.kind {
                Kind::Rod if staffed => lanes[Lane::Pond as usize] = true,
                Kind::Stall => lanes[Lane::Stall as usize] = true,
                Kind::Mail => lanes[Lane::Mail as usize] = true,
                _ => {}
            }
        }
        let known = Lane::ALL.into_iter().find(|&lane| lanes[lane as usize]);
        known.unwrap_or(Lane::Pond)
    }

    /// Обмен у ярмарки (scripts/world/yard_truce.gd). `false` — не хватает пшеницы или яблоку некуда лечь.
    fn swap_wheat(&mut self) -> bool {
        const WHEAT: u32 = 2;
        let mut bag = self.bag.clone();
        let is_paid = bag.count_of(Item::WHEAT) >= WHEAT && bag.remove(Item::WHEAT, WHEAT);
        let is_done = is_paid
            && bag
                .add(&self.catalog, Stack::new(Item::APPLE, 1))
                .is_empty();
        if is_done {
            self.bag = bag;
        }
        is_done
    }

    /// Участнику ярмарки кузнец шлёт детали схемы раз за смену, остальным — сколько угодно.
    fn counts_kits(&self) -> bool {
        self.has_fair() && self.fair.id_of(self.uid).is_some()
    }

    /// Пришлёт ли он их сейчас.
    pub(in crate::world) fn can_take_kit(&self) -> bool {
        !self.counts_kits() || !self.fair.kitted.contains(&self.uid)
    }

    /// Кузнец шлёт детали. `false` — сегодня уже слал.
    pub fn take_kit(&mut self) -> bool {
        let can = self.can_take_kit();
        if can && self.counts_kits() {
            self.fair.kitted.push(self.uid);
        }
        can
    }
}
