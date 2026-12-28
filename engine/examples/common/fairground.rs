//! Ярмарка соседей в проверках (tools/fair_reference.gd): ночь вражды в числах на каждом кадре, а в конце секунды
//! книга дворов, места и кнопка, которой в неё вступают.
use super::look::compare_part;
use mur_glitch_core::{
    godot::{Dictionary, Variant},
    world::{Bot, GameWorld},
};
use std::collections::BTreeMap;

/// Что было на ярмарке за все комнаты.
#[derive(Default)]
pub struct Fairground {
    /// Чем кончались дела из журнала.
    deals: BTreeMap<String, u32>,
    /// Сколько кадров шли лазутчики и вылазки.
    spies: u32,
    heists: u32,
    /// Смен закрыто и до какого уровня выросли соседи.
    shifts: u32,
    grown: BTreeMap<(&'static str, usize), u32>,
}

impl Fairground {
    /// Лазутчики и вылазки этого кадра.
    pub fn meet(
        &mut self,
        when: &str,
        world: &GameWorld,
        expected: &Variant,
        frame: usize,
    ) -> bool {
        let Some(Variant::PackedFloat64Array(godot)) = expected.list("nights").get(frame) else {
            return true;
        };
        let [spies, heists] = world.feud_night();
        self.spies += u32::from(!spies.is_empty());
        self.heists += u32::from(heists.len() > 2);
        let rust: Vec<f64> = spies.into_iter().chain([-1.0]).chain(heists).collect();
        if *godot != rust {
            eprintln!("{when}, ночь вражды\n  Godot {godot:?}\n  Rust  {rust:?}");
        }
        *godot == rust
    }

    /// Книга дворов, места и кнопка в конце секунды.
    pub fn compare(&mut self, when: &str, world: &GameWorld, expected: &Variant) -> usize {
        let Some(book) = expected.get("fair") else {
            return 0;
        };
        for act in expected.list("acts") {
            let Some([Variant::String(name), Variant::Int(act), _, Variant::Int(done), _]) =
                act.as_array()
            else {
                continue;
            };
            if name == "fair" {
                let act = ["вступить", "", "дело", "позвать", "принять", "мир", "обмен"]
                    [*act as usize - 1];
                let end = if *done == 1 { "да" } else { "нет" };
                *self.deals.entry(format!("{act}: {end}")).or_default() += 1;
            }
        }
        let empty = Variant::Dictionary(Dictionary::default());
        let ours = world.fair.save().unwrap_or(empty);
        let mut wrong = compare_part(&format!("{when}, книга ярмарки"), book, &ours);
        let ranks = world.fair_ranks().into_iter().map(|rank| {
            let (id, name, place, score) = (rank.id, rank.name, rank.place, rank.score);
            let (count, own) = (rank.history.len(), u8::from(rank.is_own));
            format!("{id} «{name}» {place} {score} {count} {own}")
        });
        // Места видит только тот, кто уже на ярмарке.
        let ranks = ranks.filter(|_| world.my_yard().is_some() && world.has_fair());
        let ranks = Variant::PackedStringArray(ranks.collect());
        wrong += compare_part(
            &format!("{when}, места"),
            expected.get("ranks").unwrap(),
            &ranks,
        );
        let door = world.farm_board().door.is_some();
        if expected.flag("door", false) != door {
            eprintln!("{when}, кнопка «Включить ярмарку»: Rust {door}");
            wrong += 1;
        }
        for bot in Bot::ALL {
            if world.yard_cell(bot).is_some() {
                *self
                    .grown
                    .entry((bot.name(), world.yard_level(bot)))
                    .or_default() += 1;
            }
        }
        let history = world.my_yard().map_or(0, |yard| yard.history.len());
        self.shifts = self.shifts.max(history as u32);
        wrong
    }

    pub fn report(&self) {
        if self.deals.is_empty() {
            return;
        }
        let (deals, grown) = (&self.deals, &self.grown);
        println!("Дела на ярмарке: {deals:?}. Дворы соседей по уровням, секунд: {grown:?}");
        println!(
            "Лазутчики шли {} кадров, вылазки — {}, смен в таблице до {}",
            self.spies, self.heists, self.shifts
        );
    }
}
