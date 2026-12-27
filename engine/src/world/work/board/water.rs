//! Вода у удочек и цветы света на доске.

use super::{Mark, Row, Section};
use crate::{
    catalog::{balance::FISH_MIN, Item},
    world::{
        fish::{buckets_short, is_crowded, stock},
        petal,
        work::{Cell, GameWorld, Rod, Work},
        Bud, Building, COLORS,
    },
};
use alloc::{format, string::String, vec::Vec};

/// По стольку клеток вода считается одной, если у удочек одинаковый запас, а где пруд, они не знают.
const SPAN: i32 = 24;

/// По чему две удочки узнают, что вода у них одна.
#[derive(Clone, Copy, Eq, PartialEq)]
enum Pond {
    Known(Cell),
    Alike(i32, i32, i32),
}

impl GameWorld {
    fn pond_at(&self, i: usize, rod: &Rod) -> Pond {
        let known = rod.pond.filter(|_| rod.water != (0, 0));
        let span = self.buildings[i].cell.x / SPAN;
        known.map_or(Pond::Alike(rod.fish, rod.cap, span), Pond::Known)
    }

    /// Сколько рыбы в воде у удочек. Две на одном берегу — одна строка.
    pub(super) fn waters_section(&self, places: &[usize]) -> Section {
        let rods = places.iter().filter_map(|&i| Some((i, self.rod(i)?)));
        let ponds: Vec<_> = rods
            .map(|(i, rod)| (i, rod, self.pond_at(i, rod)))
            .collect();
        let rows = ponds.iter().enumerate().filter_map(|(n, &(i, rod, pond))| {
            if ponds[..n].iter().any(|&(.., other)| other == pond) {
                return None;
            }
            let hired = |&&(i, _, other): &&(usize, &Rod, Pond)| {
                other == pond && self.place(i).worker.is_some()
            };
            let fishers = ponds.iter().filter(hired).count() as i32;
            Some(self.water_row(i, rod, fishers))
        });
        Section::new("РЫБА", "", rows.collect())
    }

    fn water_row(&self, i: usize, rod: &Rod, fishers: i32) -> Row {
        let stock = stock(rod.fish, rod.cap);
        let (words, mark, why) = if rod.water == (0, 0) {
            let words = "рядом нет воды: переставь удочку к берегу";
            (words.into(), Mark::Asks, None)
        } else if rod.cap <= 0 {
            let words = "мелко, рыбе негде жить: нужен водоём побольше";
            (words.into(), Mark::Asks, None)
        } else if rod.fish < 1 {
            // Пустой пруд сам не оживёт: ждать у него нечего.
            let words =
                format!("{stock}: подойди к удочке и выпусти двух рыбок из копилки — расплодятся");
            (words, Mark::Asks, Some("пруд пуст"))
        } else if f64::from(rod.fish) < FISH_MIN {
            let words = format!("{stock}: не клюёт — дай подрасти или покорми плодом");
            (words, Mark::Asks, Some("не клюёт"))
        } else if rod.is_fed {
            let words = format!("{stock}, подкормлена: растёт вдвое быстрее");
            (words, Mark::Works, None)
        } else {
            let advice = self.pond_advice(i, rod, fishers);
            (stock + &advice, Mark::Works, None)
        };
        Row {
            why,
            ..Row::new(Item::WORK_ROD, "Вода у удочки", words, mark).at(self.buildings[i].cell)
        }
    }

    /// Рыба есть, рыбак ловит, а двору ничего не остаётся: почему и что сделать. Пусто — всё хорошо.
    fn pond_advice(&self, i: usize, rod: &Rod, fishers: i32) -> String {
        let Cell { x, y } = self.buildings[i].cell;
        let float = Cell {
            x: x + rod.water.0,
            y: y + rod.water.1,
        };
        let short = buckets_short(rod.cap);
        if fishers < 1 {
            String::new()
        } else if is_crowded(rod.cap, fishers) {
            format!(
                ": рыбаков здесь {fishers}, а рыбы хватает на одного — остальным найди другое дело"
            )
        } else if short <= 0 {
            String::new()
        } else if self
            .lake_at(float, 0)
            .is_some_and(|lake| self.is_puddle(lake))
        {
            ": лужа мала, почти весь улов уходит рыбаку за работу — переставь удочку к озеру".into()
        } else {
            format!(
                ": пруд мал, почти весь улов уходит рыбаку за работу — долей воды, вёдер: {short}"
            )
        }
    }

    // ------------------------------------------------------------------ ЦВЕТЫ СВЕТА

    pub(super) fn buds_section(&self, buds: &[usize]) -> Section {
        let buds = buds.iter().filter_map(|&i| match &self.buildings[i].work {
            Work::Bud(bud) => Some((&self.buildings[i], bud)),
            _ => None,
        });
        let buds: Vec<(&Building, &Bud)> = buds.collect();
        let open = buds.iter().filter(|(_, bud)| bud.bloom != 0).count();
        let note = if open > 0 {
            format!("раскрылось: {open}")
        } else {
            String::new()
        };
        let rows = buds
            .iter()
            .map(|&(building, bud)| bud_row(bud, building.broken).at(building.cell));
        Section::new("ЦВЕТЫ СВЕТА", note, rows.collect())
    }
}

/// Росток: растёт, ждёт луч, помят или раскрылся. Зовёт, когда луч погас посреди роста, когда его помял
/// налёт и пока хозяин не видел цветка. Тот, что луча ещё не видел, не зовёт: его только посадили.
fn bud_row(bud: &Bud, broken: bool) -> Row {
    if bud.bloom != 0 {
        let [color, _] = COLORS[usize::from(bud.bloom)];
        let (words, mark, why) = if bud.seen {
            (format!("цветёт и светит: {color}"), Mark::Works, None)
        } else {
            let words = format!("раскрылся ({color}): сорви лепестки");
            (words, Mark::Asks, Some("раскрылся"))
        };
        return Row {
            why,
            ..Row::new(petal(bud.bloom), "Цветок света", words, mark)
        };
    }
    let grown = bud.percent();
    let (words, mark, why) = if broken {
        let words = "помят налётом: почини камнем".into();
        (words, Mark::Asks, Some("помят"))
    } else if bud.lit != 0 {
        let [_, beam] = COLORS[usize::from(bud.lit)];
        let words = format!("растёт под {beam} лучом: {grown} %");
        (words, Mark::Works, None)
    } else if bud.grow > 0. {
        let words = format!("темно: луч погас, выросло {grown} %");
        (words, Mark::Asks, Some("темно"))
    } else {
        ("ждёт первого луча".into(), Mark::Waits, None)
    };
    Row {
        why,
        ..Row::new(Item::LIGHT_BUD, "Росток света", words, mark)
    }
}
