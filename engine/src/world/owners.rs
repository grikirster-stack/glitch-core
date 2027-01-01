//! Чужое на сервере (scripts/net/net_lapse.gd, scripts/core/lock_signs.gd): чью постройку не снять и из чьего сундука
//! не взять. Дома, за одним столом, договорятся и так, поэтому правила есть только в мире на сервере.
//!
//! Новый сундук открыт всем. Хозяин вешает на него замок — три значка. Кто их угадал, тот пользуется сундуком, пока
//! хозяин значки не сменит. Ящики червя и заказа слушаются только хозяина. Положить в чужое можно, взять — нет.
//!
//! Каждый мир решает сам (ADR-041), поэтому значки лежат во всех. Переделанная игра их прочтёт, но это и не сейф:
//! 64 варианта честный гость переберёт за минуту.

mod absent;
mod friends;
mod lapse;

use super::{building::is_fair_neighbor, GameWorld, Notice};
use crate::{
    catalog::Machine as Kind,
    godot::Variant,
    rng::Rng,
    state::State,
    worldgen::{Area, Cell},
};
use alloc::{format, string::String, vec::Vec};
pub(super) use friends::{Farm, Nicks};
use lapse::Lapse;
pub use lapse::FARM_TERM;

/// Значок на замке. Порядок — как в файле мира.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Sign {
    #[default]
    Paw,
    Fish,
    Star,
    Moon,
}

impl Sign {
    pub const ALL: [Self; 4] = [Self::Paw, Self::Fish, Self::Star, Self::Moon];

    pub const fn name(self) -> &'static str {
        match self {
            Self::Paw => "лапка",
            Self::Fish => "рыбка",
            Self::Star => "звезда",
            Self::Moon => "луна",
        }
    }

    /// Следующий значок, а с `back` — предыдущий.
    pub const fn next(self, back: bool) -> Self {
        Self::ALL[(self as usize + if back { 3 } else { 1 }) % 4]
    }
}

/// Значки замка по местам.
pub type Signs = [Sign; 3];

/// Сколько замков бывает.
pub const LOCKS: usize = 64;
/// Столько угадавших помнит один замок. Остальные угадают заново.
const SOLVERS: usize = 16;
/// Столько секунд замок щёлкает после каждой попытки.
const CLICK: f64 = 1.0;

/// Замок со значками на сундуке.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Padlock {
    /// Хозяин о нём ещё не решал: таких замков дома нет, а файл бывает старше их.
    #[default]
    Unset,
    /// Хозяин оставил сундук открытым для всех.
    Off,
    On(Signs),
}

impl Padlock {
    /// Из файла мира: номер замка с единицы, ноль — замка нет.
    pub(super) fn read(code: Option<i64>) -> Self {
        let Some(code) = code else {
            return Self::Unset;
        };
        let signs = usize::try_from(code - 1).ok().filter(|&rest| rest < LOCKS);
        signs.map_or(Self::Off, |rest| {
            Self::On([1, 4, 16].map(|step| Sign::ALL[rest / step % 4]))
        })
    }

    pub(super) fn code(self) -> Option<i64> {
        match self {
            Self::Unset => None,
            Self::Off => Some(0),
            Self::On([a, b, c]) => Some(1 + a as i64 + b as i64 * 4 + c as i64 * 16),
        }
    }

    /// Замок наугад. Три одинаковых значка пробуют первыми, поэтому их не бывает.
    fn random(rng: &mut Rng) -> Self {
        loop {
            let signs = [(); 3].map(|()| Sign::ALL[rng.int(0, 3) as usize]);
            if signs != [signs[0]; 3] {
                return Self::On(signs);
            }
        }
    }
}

/// Что мир на сервере помнит о чужом.
#[derive(Clone, Debug, Default, State)]
pub(super) struct Owners {
    /// О чём уже сказано.
    told: Vec<Told>,
    /// Хозяева и друзья, с которыми они делят хозяйство, и как их всех зовут в остальных краях.
    farms: Vec<Farm>,
    nicks: Nicks,
    lapse: Lapse,
}

/// О чём говорят один раз.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
enum Told {
    /// Постройка не взяла из запертого сундука.
    Refused { taker: Cell, chest: Cell },
    /// Хозяйство ушедшего обошло чужую постройку.
    Skipped { home: Cell, other: Cell },
    /// Котик подошёл к вещи, которая ждёт не его.
    Waits { cat: i64, owner: i64 },
}

/// Кто угадал значки, из файла мира.
pub(super) fn solvers(saved: &[Variant]) -> Vec<i64> {
    let mut solvers = Vec::new();
    for uid in saved.iter().filter_map(Variant::as_int) {
        if uid > 0 && !solvers.contains(&uid) && solvers.len() < SOLVERS {
            solvers.push(uid);
        }
    }
    solvers
}

/// Что вышло с замком.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum LockNews {
    Hung,
    Removed,
    /// Значки угадали.
    Right,
    Wrong,
    /// Замок ещё щёлкает после прошлой попытки.
    Slow,
    /// Угадывать нечего.
    Free,
    /// На такой сундук замок не вешают.
    Fixed,
    /// Его вешает хозяин.
    Foreign,
}

impl LockNews {
    pub const fn words(self) -> &'static str {
        match self {
            Self::Hung => "Замок повешен: кто угадает три значка, тот и пользуется",
            Self::Removed => "Замок снят: сундук открыт всем",
            Self::Right => "Щёлк! Значки верные: теперь сундук открыт и для тебя",
            Self::Wrong => "Не подошло — попробуй другие значки",
            Self::Slow => "Замок ещё щёлкает — подожди секунду",
            Self::Free => "Сундук и так открыт",
            Self::Fixed => "На этот сундук замок со значками не вешают",
            Self::Foreign => "Замок вешает хозяин сундука",
        }
    }
}

impl GameWorld {
    /// Берёт ли котик `uid` из хозяйства котика `owner`, как из своего: он хозяин или друг.
    pub(super) fn may_take(&self, owner: i64, uid: i64) -> bool {
        uid > 0 && (uid == owner || self.is_farm_friend(owner, uid))
    }

    /// Как зовут котика с этим номером: он играет, его рюкзак ждёт в файле мира или он знаком другому краю. Пусто — не
    /// знаем.
    pub fn nick_by(&self, uid: i64) -> &str {
        let known = match self.seat_of(uid) {
            Some(who) => self.nick_of(who),
            None => self.parked_nick(uid),
        };
        let far = || match self.far_friend(uid) {
            Some(friend) => &friend.nick,
            None => self.owners.nicks.get(&uid).map_or("", String::as_str),
        };
        if known.is_empty() {
            far()
        } else {
            known
        }
    }

    // ------------------------------------------------------------------ СУНДУКИ

    /// Заперт ли сундук для чужих. Чужое у соседей по ярмарке и запас соседа по миру заперты везде.
    fn is_locked_up(&self, i: usize) -> bool {
        let building = &self.buildings[i];
        let Some(chest) = &building.chest else {
            return false;
        };
        if self.is_neighbors(building) {
            return true;
        }
        let is_shut = building.kind != Kind::Chest || matches!(chest.padlock, Padlock::On(_));
        chest.owner.is_some_and(|owner| {
            is_fair_neighbor(owner) || owner > 0 && is_shut && self.is_served()
        })
    }

    /// Открыт ли запертый сундук котику `uid`: он хозяин или угадал значки.
    fn opens_to(&self, i: usize, uid: i64) -> bool {
        self.buildings[i].chest.as_ref().is_some_and(|chest| {
            chest.owner.is_some_and(|owner| self.may_take(owner, uid))
                || chest.solvers.contains(&uid)
        })
    }

    /// Чужой ли это сундук: положить в него можно, а взять — нет (`Chest.locked_to`).
    pub fn is_foreign_chest(&self, i: usize) -> bool {
        self.is_locked_up(i) && !self.opens_to(i, self.uid)
    }

    /// Висит ли на нём замок со значками.
    pub fn has_signs(&self, i: usize) -> bool {
        let chest = self.buildings[i].chest.as_ref();
        chest.is_some_and(|chest| matches!(chest.padlock, Padlock::On(_))) && self.is_locked_up(i)
    }

    /// Отдаст ли сундук вещи постройке этого котика (`Chest.gives_to`). Чья постройка, иногда неизвестно — такая
    /// берёт: иначе у хозяина встало бы то, что он поставил, пока этого не записывали.
    pub(super) fn gives_to(&self, chest: usize, keeper: i64) -> bool {
        let stock = self.buildings[chest].chest.as_ref();
        stock.is_some_and(|stock| stock.shares_yard(keeper))
            && (keeper <= 0 || !self.is_locked_up(chest) || self.opens_to(chest, keeper))
    }

    /// Чья это постройка: её хозяина, а у построек без хозяина — того, кто поставил. Ноль — неизвестно.
    pub(super) fn keeper_of(&self, i: usize) -> i64 {
        let owner = self.owner(i).filter(|&uid| uid > 0);
        owner.unwrap_or(self.buildings[i].builder)
    }

    /// Постройка не получила вещи из запертого сундука. Её хозяину говорим об этом один раз: иначе раздатчик у
    /// чужого сундука просто молчал бы (`NetLapse.tell_refused`).
    pub(super) fn tell_refused(&mut self, chest: usize, taker: usize) {
        let keeper = self.keeper_of(taker);
        let stock = self.buildings[chest].chest.as_ref();
        let owner = stock.and_then(|stock| stock.owner.filter(|_| stock.shares_yard(keeper)));
        let Some(owner) = owner.filter(|_| self.is_served()) else {
            return;
        };
        let about = Told::Refused {
            taker: self.buildings[taker].cell,
            chest: self.buildings[chest].cell,
        };
        self.tell_once(keeper, about, |world| {
            let what = world.name_building(world.buildings[taker].kind);
            match (world.nick_by(owner), world.seat_of(owner)) {
                _ if world.has_signs(chest) => format!(
                    "{what}: на сундуке рядом замок, из него не берёт. Угадай значки — и возьмёт."
                ),
                ("", Some(_)) => format!("{what}: сундук рядом чужой — из него не берёт."),
                ("", None) => format!(
                    "{what}: сундук рядом заперт, пока его хозяина нет в мире, — из него не берёт."
                ),
                (name, Some(_)) => {
                    format!("{what}: сундук котика {name} чужой — из него не берёт.")
                }
                (name, None) => format!(
                    "{what}: сундук котика {name} заперт, пока его нет в мире, — из него не берёт."
                ),
            }
        });
    }

    /// Чей это ящик, если котику, чей ход, его настроек не менять. `None` — менять можно.
    pub(super) fn box_master(&self, i: usize) -> Option<i64> {
        let owner = self.buildings[i].chest.as_ref()?.owner?;
        (self.is_foreign_chest(i) && !is_fair_neighbor(owner)).then_some(owner)
    }

    /// Почему не менять настроек в ящике этого котика (`Chest.settings_pack`).
    pub fn settings_words(&self, owner: i64) -> String {
        let words = match (self.nick_by(owner), self.seat_of(owner)) {
            ("", Some(_)) => "Это чужой ящик: настройки меняет только хозяин.".into(),
            ("", None) => "Хозяина этого ящика сейчас нет в мире: настройки менять нельзя.".into(),
            (name, Some(_)) => format!("Это ящик котика {name}: настройки меняет только он."),
            (name, None) => {
                format!("Это ящик котика {name}, а его сейчас нет в мире: настройки менять нельзя.")
            }
        };
        words + &self.soon_words(owner, "он станет общим")
    }

    /// Чем ответить лапе, которая берёт из запертого сундука.
    pub(super) fn locked_words(&self, i: usize) -> String {
        let owner = self.owner(i).filter(|&uid| !is_fair_neighbor(uid));
        let Some(owner) = owner.filter(|_| !self.is_neighbors(&self.buildings[i])) else {
            return match self.is_neighbors(&self.buildings[i]) {
                true => {
                    "Это запас соседа: положить можно, взять — нет. Своё вернёт кнопка «Забрать своё»."
                }
                false => super::bag::words::LOCKED,
            }
            .into();
        };
        let words = match (self.nick_by(owner), self.seat_of(owner)) {
            ("", _) if self.has_signs(i) => {
                "На сундуке замок: угадай три значка — и он откроется.".into()
            }
            (name, _) if self.has_signs(i) => {
                format!("На сундуке котика {name} замок: угадай три значка — и он откроется.")
            }
            ("", Some(_)) => super::bag::words::LOCKED.into(),
            ("", None) => {
                "Хозяина этого сундука сейчас нет в мире: положить можно, взять — нет.".into()
            }
            (name, Some(_)) => {
                format!("Это сундук котика {name}: положить можно, взять — нет.")
            }
            (name, None) => format!(
                "Это сундук котика {name}, а его сейчас нет в мире: положить можно, взять — нет."
            ),
        };
        words + &self.soon_words(owner, "он станет общим")
    }

    // ------------------------------------------------------------------ ЗАМОК СО ЗНАЧКАМИ

    /// Мир теперь на сервере. Сундуки, которые старше замков, раньше никто чужой не открывал: на них висит замок
    /// наугад, а хозяин его сменит или снимет (`NetLapse.adopt_locks`).
    pub(super) fn adopt_chests(&mut self) {
        for building in &mut self.buildings {
            let is_plain = building.kind == Kind::Chest;
            let Some(chest) = building.chest.as_mut().filter(|_| is_plain) else {
                continue;
            };
            if chest.padlock == Padlock::Unset {
                let is_own = chest
                    .owner
                    .is_some_and(|uid| uid > 0 && !is_fair_neighbor(uid));
                chest.padlock = if is_own {
                    Padlock::random(&mut self.rng)
                } else {
                    Padlock::Off
                };
            }
        }
    }

    /// Котик, чей ход, поставил на сервере сундук. Он открыт всем, и об этом говорят один раз.
    pub(super) fn open_new_chest(&mut self, i: usize) {
        if !self.is_served() {
            return;
        }
        if let Some(chest) = &mut self.buildings[i].chest {
            chest.padlock = Padlock::Off;
        }
        if !core::mem::replace(&mut self.lessons.open_chest, true) {
            let words = "Этот сундук открыт всем. Хочешь замок — нажми «Значки» в его окне.";
            self.said.push(words.into());
        }
    }

    /// Вешает ли котик, чей ход, замок на открытый сундук.
    fn check_padlock(&self, i: usize) -> Result<(), LockNews> {
        let building = &self.buildings[i];
        let is_plain = building.kind == Kind::Chest
            && !building.permanent
            && Some(building.cell) != self.camp_chest();
        let owner = building.chest.as_ref().and_then(|chest| chest.owner);
        if !is_plain || !self.is_served() {
            Err(LockNews::Fixed)
        } else if owner == Some(self.uid) {
            Ok(())
        } else {
            Err(LockNews::Foreign)
        }
    }

    /// Есть ли у окна сундука кнопка «Значки».
    pub fn can_hang_signs(&self) -> bool {
        self.opened().is_some_and(|i| self.check_padlock(i).is_ok())
    }

    /// Надо ли угадывать значки открытого сундука.
    pub fn must_guess(&self) -> bool {
        self.opened()
            .is_some_and(|i| self.has_signs(i) && self.is_foreign_chest(i))
    }

    /// Значки на открытом сундуке. Знает их тот, кому он и так открыт.
    pub fn known_signs(&self) -> Option<Signs> {
        let i = self.opened()?;
        match self.buildings[i].chest.as_ref()?.padlock {
            Padlock::On(signs) if !self.is_foreign_chest(i) => Some(signs),
            _ => None,
        }
    }

    /// Кто уже угадал значки открытого сундука.
    pub fn solvers(&self) -> Vec<&str> {
        let chest = self.opened().and_then(|i| self.buildings[i].chest.as_ref());
        let solvers = chest.map_or(&[][..], |chest| &chest.solvers);
        let names = solvers.iter().map(|&uid| self.nick_by(uid));
        names.filter(|name| !name.is_empty()).collect()
    }

    /// Повесить на открытый сундук замок с этими значками. `None` — снять.
    pub(super) fn hang_signs(&mut self, signs: Option<Signs>) -> Option<Notice> {
        let i = self.opened()?;
        if let Err(why) = self.check_padlock(i) {
            return Some(Notice::Signs(why));
        }
        let chest = self.buildings[i].chest.as_mut()?;
        let padlock = signs.map_or(Padlock::Off, Padlock::On);
        if chest.padlock != padlock {
            chest.padlock = padlock;
            chest.solvers.clear();
        }
        Some(Notice::Signs(match signs {
            Some(_) => LockNews::Hung,
            None => LockNews::Removed,
        }))
    }

    /// Попробовать значки на открытом сундуке.
    pub(super) fn try_signs(&mut self, signs: Signs) -> Option<Notice> {
        let i = self.opened()?;
        let now = self.talk.time;
        if !self.must_guess() {
            return Some(Notice::Signs(LockNews::Free));
        } else if now - self.guessed < CLICK {
            return Some(Notice::Signs(LockNews::Slow));
        }
        self.guessed = now;
        let uid = self.uid;
        let chest = self.buildings[i].chest.as_mut()?;
        if chest.padlock != Padlock::On(signs) {
            return Some(Notice::Signs(LockNews::Wrong));
        }
        if chest.solvers.len() >= SOLVERS {
            chest.solvers.remove(0);
        }
        chest.solvers.push(uid);
        let owner = chest.owner;
        let words = match self.nick_by(uid) {
            "" => "Кто-то угадал значки твоего сундука! Смени их в его окне.".into(),
            name => {
                format!("Котик {name} угадал значки твоего сундука! Смени их в его окне.")
            }
        };
        self.tell(owner, words);
        Some(Notice::Signs(LockNews::Right))
    }

    // ------------------------------------------------------------------ РАЗБОР

    /// Чья это постройка (`NetLapse.builder_of`). У проката хозяин меняется, поэтому спрашиваем, кто поставил, а у
    /// сундуков и рабочих мест — только хозяина: стало ничьим — ничьё и есть.
    pub(super) fn builder_of(&self, i: usize) -> Option<i64> {
        let building = &self.buildings[i];
        let uid = if building.has_owner() {
            self.owner(i)
        } else {
            Some(building.builder)
        };
        uid.filter(|&uid| uid > 0)
    }

    /// Чья это постройка, если котику, чей ход, её не снять: снимает только тот, кто поставил, пока его срок не вышел.
    pub(super) fn barred_by(&self, i: usize) -> Option<i64> {
        let keeper = self.builder_of(i).filter(|&uid| self.keeps(uid));
        keeper.filter(|&uid| !self.may_take(uid, self.uid))
    }

    /// Чьи постройки в этих клетках мешают взрыву котика `by` (`Blast.foreign_owner`).
    pub(super) fn farm_within(&self, area: &Area, by: i64) -> Option<i64> {
        if !self.is_served() {
            return None;
        }
        let near = self.buildings.iter().enumerate();
        let near = near.filter(|(_, building)| area.contains(building.cell.x, building.cell.y));
        let mut owners = near.filter_map(|(i, _)| self.builder_of(i));
        owners.find(|&uid| self.keeps(uid) && !self.may_take(uid, by))
    }

    /// Почему не снять постройку этого котика.
    pub fn barred_words(&self, owner: i64) -> String {
        let words = match self.nick_by(owner) {
            "" => "Это чужая постройка: забрать её может только хозяин.".into(),
            name => format!("Это постройка котика {name}: забрать её может только он."),
        };
        words + &self.soon_words(owner, "она станет общей")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_number_of_a_padlock_is_the_one_from_the_godot_file() {
        use Sign::{Fish, Moon, Paw, Star};
        for (code, signs) in [
            (1, [Paw; 3]),
            (2, [Fish, Paw, Paw]),
            (5, [Paw, Fish, Paw]),
            (64, [Moon; 3]),
            (1 + 2 + 4 * 3 + 16, [Star, Moon, Fish]),
        ] {
            assert_eq!(Padlock::read(Some(code)), Padlock::On(signs));
            assert_eq!(Padlock::On(signs).code(), Some(code));
        }
        for code in [0, -1, 65, i64::MAX, i64::MIN + 1] {
            assert_eq!(Padlock::read(Some(code)), Padlock::Off);
        }
        assert_eq!(Padlock::read(None), Padlock::Unset);
        assert_eq!(
            (Padlock::Off.code(), Padlock::Unset.code()),
            (Some(0), None)
        );
    }

    #[test]
    fn signs_turn_both_ways_and_a_random_padlock_is_not_the_first_guess() {
        for sign in Sign::ALL {
            assert_eq!(sign.next(false).next(true), sign);
        }
        assert_eq!(Sign::Moon.next(false), Sign::Paw);
        let mut rng = Rng::new(7);
        for _ in 0..200 {
            let Padlock::On([a, b, c]) = Padlock::random(&mut rng) else {
                unreachable!()
            };
            assert!(a != b || b != c);
        }
    }
}
