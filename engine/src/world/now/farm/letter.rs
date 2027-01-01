//! Следующий кусочек письма Первой семёрки (scripts/world/letter_goal.gd). Два терминала стоят у
//! котолёта, и конверты над ними видно с посадки, а третий кусочек — в старой мастерской под землёй, и где
//! она, не говорил никто. Не сложено письмо — его автор на перекличке молчит.

use super::{super::Card, build::is_camp, middle, Step};
use crate::{
    catalog::{balance::WORM_DEPTH, Item},
    letters::Envelope,
    lore::{letter_title, Page, PARTS},
    world::GameWorld,
    worldgen::Cell,
};
use alloc::{format, string::String};

/// По траве котик пробегает столько клеток, пока под землёй прокопает одну.
const STRIDE: f64 = 6.0;
/// Глубже [`WORM_DEPTH`] ждёт большой червь: такая дорога считается длиннее на столько клеток.
const WORM: f64 = 60.0;
/// Дорога стала короче на столько клеток копки — дело сдвинулось: карточка ведёт ещё минуту. Длиннее
/// [`FAR`] дорог не бывает, а прочитанный кусочек важнее любой.
const STEP: f64 = 3.0;
const FAR: f64 = 900.0;
const PIECE: i32 = 1000;

impl GameWorld {
    /// Дорога к нему: до ближнего терминала, какой ни прочти. `None` — писем тут нет, письмо сложено или
    /// терминалов не осталось.
    pub(super) fn letter_step(&self) -> Option<Step> {
        let page = self.next_letter().filter(|_| self.has_saga())?;
        let Page::Letter { land, .. } = page else {
            return None;
        };
        let terminals = self.land.terminals.iter();
        let ways = terminals.map(|terminal| (terminal, self.dig_way(terminal.cell)));
        let (terminal, way) = ways
            .filter(|&(_, way)| way < FAR)
            .min_by(|(_, a), (_, b)| a.total_cmp(b))?;
        let (text, detail) = if is_camp(terminal) {
            let detail = "Письмо Первой семёрки · над терминалом — конверт";
            ("Прочитай терминал", String::from(detail))
        } else {
            let deep = self.below(terminal.cell);
            let detail = format!("Старая мастерская под землёй, глубина {deep} · ищи конверт");
            ("Найди кусочек письма", detail)
        };
        let found = self.diary.parts(land);
        let card = Card {
            letter: Some(Envelope::Lore),
            ..Card::new(text, Item::NONE, Some(middle(terminal.cell)))
        };
        let card = card.told(detail).titled(letter_title(land));
        let done = i32::from(found) * PIECE + ((FAR - way) / STEP) as i32;
        Some(Step::new(card.counted(found.into(), PARTS.into()), done))
    }

    /// Дорога до клетки в клетках копки: по траве и вниз или напрямик под землёй — что короче.
    fn dig_way(&self, cell: Cell) -> f64 {
        let here = self.here();
        let [side, up] = [cell.x - here.x, cell.y - here.y].map(|away| f64::from(away.abs()));
        let (deep, under) = (self.below(cell), self.below(here).max(0));
        let way = (side / STRIDE + f64::from(deep.max(0) + under)).min(side + up);
        if deep > WORM_DEPTH && under <= WORM_DEPTH {
            way + WORM
        } else {
            way
        }
    }
}
