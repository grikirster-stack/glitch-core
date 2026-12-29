//! Цели с карточки «Сейчас»: сколько висела каждая и на какой он застрял.

use super::{Card, IDLE};
use alloc::{format, string::String, vec::Vec};

#[derive(Clone, Debug)]
pub(super) struct Goal {
    pub text: String,
    /// Сколько шагов она провисела и сколько раз появлялась.
    pub steps: i64,
    pub times: i64,
}

#[derive(Clone, Debug, Default)]
pub(super) struct Goals {
    pub all: Vec<Goal>,
    /// Которая сейчас на карточке и сколько шагов подряд.
    shown: Option<(usize, i64)>,
    /// О которой сказали последней.
    told: Option<usize>,
}

impl Goals {
    /// Ещё шаг с этой карточкой. О новой цели говорим сразу, о прежней — когда она вернулась надолго: две
    /// карточки, которые меняются каждую секунду, всю таблицу не займут.
    pub fn watch(&mut self, card: &Card) -> Option<String> {
        let known = self.all.iter().position(|goal| goal.text == card.text);
        let i = known.unwrap_or_else(|| {
            self.all.push(Goal {
                text: card.text.clone(),
                steps: 0,
                times: 0,
            });
            self.all.len() - 1
        });
        let held = match self.shown {
            Some((shown, held)) if shown == i => held + 1,
            _ => {
                self.all[i].times += 1;
                1
            }
        };
        self.shown = Some((i, held));
        self.all[i].steps += 1;
        let again = match known {
            None => "",
            Some(_) if held == IDLE && self.told != Some(i) => "снова ",
            Some(_) => return None,
        };
        self.told = Some(i);
        let Card { have, need, .. } = card;
        Some(format!("{again}цель: «{}» {have}/{need}", card.text))
    }

    /// Последняя цель, которую показывала карточка.
    pub fn now(&self) -> Option<&str> {
        self.shown.map(|(i, _)| self.all[i].text.as_str())
    }
}
