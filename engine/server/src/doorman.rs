//! Привратник: пишет в журнал, кого сервер не впустил и почему (docs/server.md, «Кого мир не впустил»). На экране у гостя
//! чаще всего «Мир не отвечает», а чинить можно только то, у чего есть причина. Ни ников, ни адресов здесь нет.

use mur_glitch_net::{Rebuff, Refusal};
use std::{collections::BTreeMap, mem::take};

/// О первом таком госте говорим сразу, а о следующих не чаще, чем раз в столько секунд: стучаться можно и без конца.
const PAUSE: f64 = 600.;

#[derive(Default)]
pub struct Doorman {
    /// Кто ещё не попал в журнал.
    untold: BTreeMap<Rebuff, u32>,
    /// Когда о такой причине говорили в последний раз, секунды часов сервера.
    told: BTreeMap<Rebuff, f64>,
}

impl Doorman {
    /// Прибавить новых и сказать о тех, о ком пора.
    pub fn step(&mut self, rebuffs: BTreeMap<Rebuff, u32>, clock: f64) -> Vec<String> {
        self.count(rebuffs);
        let is_due = |why: &Rebuff| {
            let told = self.told.get(why);
            told.is_none_or(|&told| clock - told >= PAUSE)
        };
        let due: Vec<Rebuff> = self.untold.keys().copied().filter(is_due).collect();
        let say = |why| {
            self.told.insert(why, clock);
            line(why, self.untold.remove(&why).unwrap_or_default())
        };
        due.into_iter().map(say).collect()
    }

    /// Сервер выключают: сказать обо всех, о ком ещё не сказано.
    pub fn close(mut self, rebuffs: BTreeMap<Rebuff, u32>) -> Vec<String> {
        self.count(rebuffs);
        let untold = take(&mut self.untold).into_iter();
        untold.map(|(why, count)| line(why, count)).collect()
    }

    fn count(&mut self, rebuffs: BTreeMap<Rebuff, u32>) {
        for (why, count) in rebuffs {
            let untold = self.untold.entry(why).or_default();
            *untold = untold.saturating_add(count);
        }
    }
}

/// По этой строке считает и `constellation.py status`.
fn line(why: Rebuff, count: u32) -> String {
    format!("ДВЕРЬ: отказов {count} — {}", words(why))
}

fn words(why: Rebuff) -> &'static str {
    match why {
        Rebuff::Refused(Refusal::Build) => "у гостя другая версия игры",
        Rebuff::Refused(Refusal::Full) => "все места заняты",
        Rebuff::Refused(Refusal::Same) => "этот котик уже играет",
        Rebuff::Refused(Refusal::Gone) => "с таким номером профиля мир не пускает",
        Rebuff::Refused(Refusal::Barred) => "вход закрыт владельцем",
        Rebuff::Refused(Refusal::Stranger) => "этот котик приходил с другого устройства",
        Rebuff::Crowd => "в дверях толпа, стук не услышан",
        Rebuff::Vanished => "гость постучался и пропал",
        Rebuff::Garbled => "гость прислал то, чего сервер не понимает",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const FULL: Rebuff = Rebuff::Refused(Refusal::Full);
    const BUILD: Rebuff = Rebuff::Refused(Refusal::Build);

    #[test]
    fn the_first_rebuff_is_told_at_once_and_a_crowd_of_them_in_one_line() {
        let mut doorman = Doorman::default();
        let none = BTreeMap::new;
        assert!(doorman.step(none(), 1.).is_empty());
        assert_eq!(
            doorman.step([(BUILD, 1)].into(), 2.),
            ["ДВЕРЬ: отказов 1 — у гостя другая версия игры"]
        );
        // О другой причине говорим сразу, об этой же молчим, но считаем.
        assert_eq!(
            doorman.step([(BUILD, 2), (FULL, 1)].into(), 3.),
            ["ДВЕРЬ: отказов 1 — все места заняты"]
        );
        for second in 4..600 {
            let rebuffs = [(BUILD, 1)].into();
            assert!(doorman.step(rebuffs, second.into()).is_empty());
        }
        assert_eq!(
            doorman.step(none(), 602.),
            ["ДВЕРЬ: отказов 598 — у гостя другая версия игры"]
        );
        assert!(doorman.step(none(), 1300.).is_empty());
        // Сервер выключают: ничего не пропало.
        assert!(doorman.step([(FULL, 4)].into(), 1301.).len() == 1);
        assert!(doorman.step([(FULL, 4)].into(), 1302.).is_empty());
        assert_eq!(
            doorman.close([(FULL, 1), (Rebuff::Vanished, 1)].into()),
            [
                "ДВЕРЬ: отказов 5 — все места заняты",
                "ДВЕРЬ: отказов 1 — гость постучался и пропал",
            ]
        );
    }
}
