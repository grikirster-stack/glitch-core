//! Зов закрытой игры (docs/adr/0018-farmilka-calls.md, § 2): когда позвать игрока уведомлением и о чём. Здесь только
//! расчёт (scripts/core/call_plan.gd): часы и само уведомление — дело клиента.
//!
//! Зовём о деле, которое игрок запустил сам и которое теперь ждёт его: червь съел лакомства или наполнил ящик, цветок
//! света раскрылся. Не сразу, как дело кончилось, а на следующий день в привычный час — в тот, когда игру открывали в
//! прошлый раз. В будни это с 15:00 до 19:30, в выходные — с 10:00.
//!
//! Без игрока мир живёт не дольше 48 минут, а звать раньше чем через восемь часов нельзя. К часу зова все дела уже
//! кончились, поэтому за один уход уведомление одно.

use crate::{
    catalog::balance::{
        CALL_GAP_HOURS, CALL_TOLD_MAX, CALL_UNTIL, CALL_WEEKDAY_FROM, CALL_WEEKEND_FROM,
    },
    godot::{ConfigFile, Dictionary, Variant},
};
use alloc::{string::String, vec, vec::Vec};

/// Раздел профиля: те же поля пишет и версия на Godot.
pub const SECTION: &str = "calls";
const DAY: i64 = 86_400;
/// У каждого события столько текстов. Они идут по кругу: один и тот же дважды подряд не приходит.
pub const TEXTS: usize = 3;

/// Что случилось без игрока.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Event {
    /// Червь съел все лакомства.
    Treats,
    /// Червь наполнил ящик.
    Full,
    /// Раскрылся цветок света.
    Bloom,
}

impl Event {
    pub const ALL: [Self; 3] = [Self::Treats, Self::Full, Self::Bloom];

    /// Так событие зовут в профиле, и так начинается номер дела.
    pub fn key(self) -> &'static str {
        match self {
            Self::Treats => "treats",
            Self::Full => "full",
            Self::Bloom => "bloom",
        }
    }
}

/// Дело, которое ждёт игрока.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Deed {
    pub event: Event,
    /// Что и где: у каждого случая свой номер. Второй голод того же червя — новое дело.
    pub key: String,
    /// Кличка червя. У цветка её нет.
    pub who: &'static str,
    /// Сколько рейсов червь сходил без хозяина.
    pub trips: i64,
}

/// Уведомление, которое ждёт своего часа.
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct Call {
    /// Секунды Unix.
    pub at: i64,
    pub event: Event,
    /// Каким текстом звать: от нуля до [`TEXTS`].
    pub text: usize,
    /// О каких делах.
    pub keys: Vec<String>,
}

/// Память зова.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Memory {
    /// Звать ли. Включает это сам игрок.
    pub is_on: bool,
    /// Игра уже спрашивала. Второй раз не спросит.
    pub is_asked: bool,
    /// Дела, о которых уже звали.
    pub told: Vec<String>,
    /// Каким текстом звали в последний раз о каждом событии.
    last: [Option<usize>; 3],
    /// Что поставлено сейчас.
    pub plan: Option<Call>,
}

/// Когда звать, если игру открыли и закрыли в эти секунды Unix. `zone` — на сколько секунд местные часы впереди
/// гринвичских.
pub fn hour(opened: i64, closed: i64, zone: i64) -> i64 {
    let ready = closed + i64::from(CALL_GAP_HOURS) * 3600;
    let usual = (opened + zone).rem_euclid(DAY) / 60;
    // Привычный час выпал на школу или вечер — ближайший разрешённый того же дня.
    let slot = |day: i64| {
        // Нулевой день, 1 января 1970, — четверг.
        let is_weekend = (day + 3).rem_euclid(7) >= 5;
        let from = if is_weekend {
            CALL_WEEKEND_FROM
        } else {
            CALL_WEEKDAY_FROM
        };
        day * DAY + usual.clamp(from.into(), CALL_UNTIL.into()) * 60 - zone
    };
    let tomorrow = (opened + zone).div_euclid(DAY) + 1;
    let day = tomorrow.max((ready + zone).div_euclid(DAY));
    let at = slot(day);
    if at < ready {
        slot(day + 1)
    } else {
        at
    }
}

impl Memory {
    /// Поле с чужим типом значит то же, что отсутствующее.
    pub fn read(config: &ConfigFile) -> Self {
        let get = |key| config.get(SECTION, key);
        let flag = |key| matches!(get(key), Some(Variant::Bool(true)));
        let keys = |list: &[Variant]| {
            let keys = list.iter().filter_map(Variant::as_str);
            keys.map(String::from).collect::<Vec<_>>()
        };
        let text = |value: i64| usize::try_from(value).ok().filter(|&text| text < TEXTS);
        let last = |event: Event| text(get("last")?.get(event.key())?.as_int()?);
        let plan = || {
            let call = get("plan")?.as_array()?.first()?;
            Some(Call {
                at: call.get("at")?.as_int()?,
                event: Event::ALL
                    .into_iter()
                    .find(|event| call.text("kind", "") == event.key())?,
                text: text(call.int("pick", 0))?,
                keys: keys(call.list("keys")),
            })
        };
        Self {
            is_on: flag("on"),
            is_asked: flag("asked"),
            told: keys(get("told").and_then(Variant::as_array).unwrap_or(&[])),
            last: Event::ALL.map(last),
            plan: plan(),
        }
    }

    /// Поля раздела [`SECTION`].
    pub fn fields(&self) -> [(&'static str, Variant); 5] {
        let keys =
            |keys: &[String]| Variant::Array(keys.iter().map(|key| key.as_str().into()).collect());
        let mut last = Variant::Dictionary(Dictionary::default());
        for (event, text) in Event::ALL.into_iter().zip(self.last) {
            last.set_or_drop(event.key(), text.map(|text| text as i64));
        }
        let plan = self.plan.iter().map(|call| {
            let mut plan = Variant::Dictionary(Dictionary::default());
            plan.set("at", call.at);
            plan.set("keys", keys(&call.keys));
            plan.set("kind", call.event.key());
            plan.set("pick", call.text as i64);
            plan
        });
        [
            ("on", Variant::Bool(self.is_on)),
            ("asked", Variant::Bool(self.is_asked)),
            ("told", keys(&self.told)),
            ("last", last),
            ("plan", Variant::Array(plan.collect())),
        ]
    }

    /// Игру закрывают: какое уведомление поставить в этот час. О прежних делах второй раз не зовём, а новых нет —
    /// тишина. Говорит первое дело, остальные ждут вместе с ним.
    pub fn plan<'a>(&'a mut self, at: i64, deeds: &'a [Deed]) -> Option<(&'a Call, &'a Deed)> {
        self.plan = None;
        if !self.is_on {
            return None;
        }
        let mut fresh = deeds.iter().filter(|deed| !self.told.contains(&deed.key));
        let lead = fresh.next()?;
        let mut keys = vec![lead.key.clone()];
        keys.extend(fresh.map(|deed| deed.key.clone()));
        let last = self.last[lead.event as usize];
        let call = Call {
            at,
            event: lead.event,
            text: last.map_or(0, |last| (last + 1) % TEXTS),
            keys,
        };
        Some((self.plan.insert(call), lead))
    }

    /// Игрок вернулся в эту секунду Unix. Успело прозвучать — об этих делах больше не зовём, не успело — позовём ещё.
    pub fn settle(&mut self, now: i64) {
        let Some(call) = self.plan.take().filter(|call| call.at <= now) else {
            return;
        };
        self.last[call.event as usize] = Some(call.text);
        for key in call.keys {
            if !self.told.contains(&key) {
                self.told.push(key);
            }
        }
        // Старые дела давно решены, их номера больше не встретятся.
        let extra = self.told.len().saturating_sub(CALL_TOLD_MAX as usize);
        self.told.drain(..extra);
    }

    /// Включить или выключить зов. Больше игра об этом не спросит.
    pub fn switch(&mut self, is_on: bool) {
        (self.is_on, self.is_asked) = (is_on, true);
        if !is_on {
            self.plan = None;
        }
    }
}
