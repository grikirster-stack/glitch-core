//! Прилетел в новый край — первым делом к тем, кто живёт у самого лагеря (docs/adr/0039-answer-me.md, «Второй час глазами
//! новичка»). Они встречают, дарят карту и рассказывают, что тут интересного. Раньше о них говорила одна строчка ленты, а
//! карточка в ту же секунду звала рубить деревья, и новичок убегал, не познакомившись.

use super::{apart, cell_at, Card, Picto};
use crate::{catalog::Item, world::GameWorld};

/// Ушёл дальше стольких клеток от домика — значит, дело у него своё, и карточка о хозяевах молчит.
const BESIDE: i32 = 60;

impl GameWorld {
    /// Познакомиться с хозяевами домика. В Godot их нет.
    pub(super) fn lodgers_card(&self) -> Option<Card> {
        let pair = self.lodgers()?;
        let site = self.lodge.site.filter(|_| self.lodge.is_out)?;
        let at = site.hearth();
        // Пока стучат, хозяева слушают и сами молчат.
        let is_busy = self.lodge.has_met() || self.knock.is_ringing();
        if is_busy || apart(self.here(), cell_at(at)) > BESIDE {
            return None;
        }
        let (text, at) = if self.lodge.line().is_some() {
            ("Послушай, что расскажут", None)
        } else {
            ("Подойди и поздоровайся", Some(at))
        };
        let card = Card::new(text, Item::NONE, at).drawn(Picto::Friend);
        Some(card.titled(pair.both).told("Они живут у самого лагеря"))
    }
}
