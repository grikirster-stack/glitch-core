//! Работники на доске: кто чем занят, чего ждёт место, на что учить котиков и праздник двора.

use super::{Deal, Mark, Row, Section, Yard};
use crate::{
    catalog::{
        balance::{PAIL_CAP, WORKER_SKILL_PRICE, YARD_FEAST_PRICE},
        Item, Machine as Kind,
    },
    world::work::{
        school::lesson_gain,
        words::{capital, fishes, place},
        Duty, GameWorld, Job, Why,
    },
};
use alloc::{borrow::ToOwned, format, string::String, vec::Vec};

const HOW: &str = "Поставь корзину, тележку, удочку или верстак и расколдуй ночью \
                   котика-ниндзя — он останется работать.";
/// То же там, где котики приходят сами.
const HOW_GUESTS: &str = "Поставь корзину, тележку, удочку или верстак — на рассвете придёт \
                          котик и останется работать.";
/// Столько процентов смены без дела — работник лишний, а двое таких — уже совет.
const SPARE_IDLE: i32 = 60;
const SPARE_HANDS: usize = 2;

/// Чья постройка: по этой вещи её узнают.
fn icon(kind: Kind) -> Item {
    match kind {
        Kind::Cart => Item::WORK_CART,
        Kind::Rod => Item::WORK_ROD,
        Kind::Bench => Item::WORKBENCH,
        Kind::Guard => Item::GUARD_POST,
        Kind::Stall => Item::STALL,
        Kind::Lumber => Item::WORK_LUMBER,
        _ => Item::WORK_BASKET,
    }
}

impl GameWorld {
    /// С чего начинаются работники.
    pub(super) fn crew_how(&self) -> &'static str {
        if self.has_guests() {
            HOW_GUESTS
        } else {
            HOW
        }
    }

    pub(super) fn crew_section(&self, yard: &Yard) -> Section {
        let rows = yard.places.iter().map(|&i| match self.place(i).worker {
            Some(_) => self.worker_row(i),
            None => self.vacancy_row(i),
        });
        let mut rows: Vec<Row> = rows.collect();
        if rows.is_empty() {
            rows.push(Row::tip(self.crew_how()));
        }
        rows.extend(self.school_row());
        rows.extend(self.feast_row());
        rows.extend(self.spare_hands(yard).map(Row::tip));
        let note = format!("{} из {}", yard.hired, self.staff_limit());
        Section::new("РАБОТНИКИ", note, rows)
    }

    /// Свободное место: кто на него придёт и чего там не хватает уже сейчас.
    fn vacancy_row(&self, i: usize) -> Row {
        let kind = self.buildings[i].kind;
        let row = |text: String, mark| Row {
            cell: Some(self.buildings[i].cell),
            ..Row::new(icon(kind), capital(place(kind)), text, mark)
        };
        // Свободный работник придёт сам. Сторожевому посту нужен свой сторож.
        let pooled = self.joins_pool(i) && self.pool_size(self.place(i).owner) > 0;
        let who = if pooled {
            "работник придёт сам"
        } else if self.has_guests() {
            "котик придёт на рассвете"
        } else {
            "ждёт котика-ниндзя"
        };
        let lack = self.missing_words(i);
        let words = match (&self.place(i).job, lack) {
            (Job::Rod(_), Some(lack)) => {
                format!("рыбачь своими лапами; чтобы рыбачил работник — {lack}")
            }
            (Job::Rod(_), None) => {
                let who = if pooled || self.has_guests() {
                    who
                } else {
                    "расколдуй котика-ниндзя"
                };
                format!("свободна: рыбачь своими лапами — или {who}")
            }
            (_, Some(lack)) if self.told_stop(i) => format!("свободно; а пока — {lack}"),
            // Всё на месте, кроме копилки: место вне зон, и сам сюда никто не пойдёт.
            (_, Some(lack)) if pooled && self.setup_words(i).is_none() => {
                let words = format!("{lack}: поставь копилку ближе или открой к ней проход");
                return row(words, Mark::Asks);
            }
            (_, Some(lack)) => {
                let who = if pooled { "свободно" } else { who };
                format!("{who}; а пока — {lack}")
            }
            (Job::Bench(bench), None) if !bench.queue.is_empty() => {
                let made = self.item_words(&bench.queue);
                // Мастер ушёл туда, где есть дело, а припасов для этого верстака так и нет.
                if pooled && bench.missing != Item::NONE {
                    let lack = self.item_word(bench.missing);
                    let words = format!("образец — {made}: не хватает — {lack}");
                    return row(words, Mark::Asks);
                }
                let who = if self.is_order_done(bench, i) {
                    "заказ выполнен"
                } else {
                    who
                };
                format!("образец — {made}; {who}")
            }
            (_, None) => format!("место свободно: {who}"),
        };
        row(words, Mark::Waits)
    }

    /// Работник: что делает, а толку от этого мало — и совет.
    fn worker_row(&self, i: usize) -> Row {
        let (building, place) = (&self.buildings[i], self.place(i));
        let kind = building.kind;
        let tag = place.worker.map_or(String::new(), |worker| worker.tag());
        let mut words = self.duty_words(i);
        if let Some(advice) = self.advice(i) {
            words += &format!(". {}", capital(&advice));
        }
        let name = format!("{tag} · {}", self::place(kind));
        let idle = place.idle_share(self.clock.day);
        let idle = idle.map(|share| format!("без дела {share} %"));
        let count: Vec<String> = place.count_words().into_iter().chain(idle).collect();
        Row {
            count: count.join(" · "),
            // Класть некуда — затор мигает: дозрел плод — зов, плодов нет — тишина.
            is_daily: place.duty == Duty::Idle && place.why == Some(Why::ChestFull),
            ..Row::new(icon(kind), name, words, self.duty_mark(i)).at(building.cell)
        }
    }

    /// Спит, ждёт рыбку или сундук, стоит без дела. Рыбку, которая в копилке есть, он возьмёт сам через
    /// пару секунд, а припасы верстаку принесёт хозяин.
    fn duty_mark(&self, i: usize) -> Mark {
        let place = self.place(i);
        match (place.duty, place.why) {
            (Duty::Sleeps, _) => Mark::Sleeps,
            (Duty::Hungry, _) if self.is_pay_ready(i) => Mark::Works,
            (Duty::Hungry, _) => Mark::Asks,
            (Duty::Works, _) | (_, None) => Mark::Works,
            (_, Some(Why::Done | Why::Stop)) => Mark::Waits,
            (_, Some(Why::Nothing)) if !matches!(place.job, Job::Bench(_)) => Mark::Waits,
            _ => Mark::Asks,
        }
    }

    /// Учёба: кого научить следующим, а рыбок мало — сколько ещё нужно.
    fn school_row(&self) -> Option<Row> {
        let worker = self.pupil()?;
        let pails = self.pails(Some(self.uid)).count() as i32;
        if pails == 0 {
            return None;
        }
        let (name, stars) = (worker.nick(), worker.stars + 1);
        let price = WORKER_SKILL_PRICE[usize::from(worker.stars)];
        let (need, have) = (
            price + self.wages(Some(self.uid)),
            self.treasury(Some(self.uid)),
        );
        let goal = format!("{name} → {}", "★".repeat(stars.into()));
        if have < need {
            let words = if pails * PAIL_CAP < need {
                format!("нужно рыбок: {need} — поставь ещё одну копилку")
            } else {
                format!("рыбок в копилках: {have} из {need} — вместе с зарплатой на рассвете")
            };
            return Some(Row::button(format!("Учёба: {goal}"), words, None));
        }
        let gain = if usize::from(stars) == WORKER_SKILL_PRICE.len() {
            "мастер: ночью под белым лучом — даром".to_owned()
        } else {
            format!("ходка быстрее на {} %", lesson_gain(stars))
        };
        let words = format!("{} из копилок · {gain}", fishes(price));
        let lesson = Deal::Lesson {
            name: worker.name,
            stars,
        };
        Some(Row::button(format!("Научить: {goal}"), words, Some(lesson)))
    }

    /// Праздник двора: учёба важнее, поэтому сначала — первая звезда хоть у одного работника.
    fn feast_row(&self) -> Option<Row> {
        if !self.has_taught() {
            return None;
        } else if self.has_feasted() {
            let held = self.feasts();
            let words = format!("сегодня уже был, следующий — на рассвете · всего: {held}");
            return Some(Row::button("Праздник двора".to_owned(), words, None));
        }
        let need = YARD_FEAST_PRICE + self.wages(Some(self.uid));
        (self.treasury(Some(self.uid)) >= need).then(|| {
            let price = fishes(YARD_FEAST_PRICE);
            let words = format!("{price} из копилок · салют над двором, раз в день");
            Row::button(
                "Устроить праздник двора".to_owned(),
                words,
                Some(Deal::Feast),
            )
        })
    }

    /// Работников больше, чем дел, а лишнее продать некому: прилавок есть, почты нет.
    fn spare_hands(&self, yard: &Yard) -> Option<String> {
        if yard.stall.is_none() || yard.pad.is_some() {
            return None;
        }
        let is_idle = |&&i: &&usize| {
            let share = self.place(i).idle_share(self.clock.day);
            share.is_some_and(|share| share >= SPARE_IDLE)
        };
        let idle = yard.places.iter().filter(is_idle).count();
        (idle >= SPARE_HANDS).then(|| {
            format!(
                "Работников без дела: {idle} — прилавок столько не продаёт. Поставь почтовую площадку: \
                 ракета увезёт лишнее за рыбки."
            )
        })
    }
}
