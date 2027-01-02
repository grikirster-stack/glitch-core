//! Письмо с почты Снега: его взяли — карточка ведёт к тому, кому оно, а отдали — обратно, за маркой. С дальней почтой так же:
//! прилетел — к тому, кто её ждёт, а с флажком — на почту.

use super::{cell_at, middle, Card};
use crate::{
    catalog::Item,
    letters::Envelope,
    world::{lodge::Errand, GameWorld},
};
use alloc::{format, string::String};

impl GameWorld {
    /// Через пару минут она снова о своём, а голубой конверт над головой адресата остаётся. Разведчик живёт в норе, и
    /// туда ведёт лиана: сквозь землю стрелка не показывает.
    pub(super) fn mail_card(&self) -> Option<Card> {
        let (to, at) = self.mail_lead()?;
        let (text, title, detail) = match to {
            Errand::Letter(name) => ("Отнеси письмо", name, "Над ним прыгает голубой конверт"),
            Errand::Stamp => {
                let detail = "Её повесят на дощечку под окном";
                ("Вернись за маркой", "Почта Снега", detail)
            }
            Errand::Flag => ("Отнеси флажок", "Почта Снега", "Его повесят под крышу"),
        };
        // До летающего или спрятанного Мурграда сперва ещё дойти, а из норы сначала вылезают.
        let is_beside = self.way_words(at).is_empty();
        let way = self.land.way_by_burrow(self.here(), cell_at(at));
        let (at, detail) = match way.filter(|&(_, up)| up || is_beside) {
            Some((step, true)) => (middle(step), format!("Вверх по лиане · {detail}")),
            Some((step, false)) => (middle(step), format!("Вниз по лиане · {detail}")),
            None => (at, String::from(detail)),
        };
        let card = Card::new(text, Item::NONE, Some(at));
        Some(Card {
            letter: Some(Envelope::Mail),
            ..card.titled(title).told(detail)
        })
    }
}
