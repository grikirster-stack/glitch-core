//! Ручные черви на доске.

use super::{Mark, Row, Section};
use crate::{
    catalog::Item,
    world::{
        work::GameWorld,
        worm::{Lack, Mood},
    },
};
use alloc::{borrow::ToOwned, format, string::String};

pub(super) const HOW: &str =
    "Приручи червя лакомством и поставь ему нору — он будет носить руду из-под земли в ящик червя.";

impl GameWorld {
    pub(super) fn worms_section(&self, homes: &[usize]) -> Section {
        let living = homes.iter().filter(|&&i| self.lodger(i).is_some()).count();
        let note = if living > 0 {
            format!("{living}")
        } else {
            String::new()
        };
        let rows = homes.iter().map(|&i| {
            let cell = self.buildings[i].cell;
            self.worm_row(i).at(cell)
        });
        Section::new("ЧЕРВИ", note, rows.collect())
    }

    fn worm_row(&self, i: usize) -> Row {
        let Some(worm) = self.burrow(i).and_then(|home| home.worm.as_ref()) else {
            let words = "пуста: приручи червя лакомством или позови своего";
            return Row::new(Item::WORM_BURROW, "Нора", words, Mark::Waits);
        };
        let (words, mark) = match worm.mood {
            Mood::Home => ("дома, доволен".to_owned(), Mark::Works),
            Mood::Away => ("в рейсе под землёй".to_owned(), Mark::Works),
            Mood::Sleeps => {
                // Плоды могла забрать постройка, которая стоит на пути тележки раньше.
                let miss = self.worm_feeder(i).and_then(|n| self.bypass_words(n));
                let why = miss.unwrap_or("положи лакомство в кормушку".into());
                (format!("голоден и спит: {why}"), Mark::Asks)
            }
            Mood::Waits => {
                // Набрал, сколько просили держать, — это не затор.
                let is_enough = worm.lack == Some(Lack::Nothing);
                let mark = if is_enough { Mark::Waits } else { Mark::Asks };
                (format!("ждёт: {}", self.worm_lack(i)), mark)
            }
        };
        Row {
            count: format!("рейсов {}", worm.trips),
            ..Row::new(
                Item::WORM_BURROW,
                format!("{} · червь", worm.nick()),
                words,
                mark,
            )
        }
    }
}
