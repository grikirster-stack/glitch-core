//! Раздел «Заводные котики»: кто идёт по ленте, кто её прошёл, а кто встал (`FarmBoard._consoles`).

use super::{Mark, Row, Section};
use crate::{
    catalog::Item,
    clockwork::Why,
    world::{Console, GameWorld, Phase},
};
use alloc::{format, string::String, vec::Vec};

impl GameWorld {
    /// Хозяина у пульта нет, поэтому на доску они идут, только пока котик играет один.
    pub(super) fn known_consoles(&self) -> Vec<usize> {
        if self.is_open_to_friends() {
            return Vec::new();
        }
        let has_tape = |i: &usize| {
            self.console(*i)
                .is_some_and(|console| !console.tape.is_empty())
        };
        let mut known: Vec<usize> = (0..self.buildings.len()).filter(has_tape).collect();
        known.sort_by_key(|&i| (self.buildings[i].cell.x, self.buildings[i].cell.y));
        known
    }

    pub(super) fn consoles_section(&self, consoles: &[usize]) -> Section {
        let mut running = 0;
        let rows = consoles.iter().filter_map(|&i| {
            let console = self.console(i)?;
            running += usize::from(console.phase == Phase::Runs);
            let (text, mark) = describe(console);
            let row = Row::new(Item::CLOCKWORK, "Заводной котик", text, mark);
            Some(row.at(self.buildings[i].cell))
        });
        let rows: Vec<Row> = rows.collect();
        let note = match running {
            0 => String::new(),
            _ => format!("идут: {running}"),
        };
        Section::new("ЗАВОДНЫЕ КОТИКИ", note, rows)
    }
}

/// Зовёт хозяина только тот, кого без него не сдвинуть. Пройденная лента и пустой сундук — не затор: котик
/// ждёт пуска или груза.
fn describe(console: &Console) -> (String, Mark) {
    let why = match console.phase {
        Phase::Runs => return (console.status(), Mark::Works),
        Phase::Done => return ("лента пройдена: ждёт пуска".into(), Mark::Waits),
        Phase::Idle => return (format!("ждёт пуска: {}", console.status()), Mark::Waits),
        Phase::Stuck(why) => why,
    };
    if matches!(why, Why::Empty | Why::NoSuch) {
        return (format!("ждёт груз: {}", why.words()), Mark::Waits);
    }
    let cell = console.now.map_or(0, |now| now + 1);
    // Лента цела, дело за сундуком у пульта: в нём кончились блоки или нет места выкопанному.
    let help = match why {
        Why::NoBlock | Why::Full => "загляни в сундук у пульта",
        _ => "поправь ленту",
    };
    (
        format!("встал на команде {cell} — {}: {help}", why.words()),
        Mark::Asks,
    )
}
