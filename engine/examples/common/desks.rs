//! Пульты заводного котика в проверках: числа каждого кадра, слова о задачках и рисунки
//! (tools/clockwork_reference.gd).
use super::common::Recording;
use mur_glitch_core::{
    art::{Atlas, Style},
    canvas::Canvas,
    catalog::Catalog,
    clockwork::tasks::Solved,
    godot::Variant,
    machines::{Album, Pen},
    terrain::Biome,
    world::{GameWorld, Phase},
    worldgen::Cell,
};
use std::collections::BTreeMap;

/// Что было с котиками за все комнаты.
#[derive(Default)]
pub struct Desks {
    /// Решённые задачки котика этой комнаты.
    solved: Solved,
    phases: BTreeMap<(i32, i32), Phase>,
    /// Чем кончались ленты и сколько раз.
    ends: BTreeMap<String, u32>,
    tasks: u32,
    album: Option<Album>,
    commands: usize,
}

impl Desks {
    /// Новая комната: задачки у её котика с самого начала.
    pub fn enter(&mut self) {
        self.solved = Solved::default();
        self.phases.clear();
    }

    /// Пульты в числах и что сказано о задачках в этом кадре.
    pub fn meet(
        &mut self,
        when: &str,
        world: &GameWorld,
        expected: &Variant,
        frame: usize,
    ) -> bool {
        let Some(Variant::PackedFloat64Array(godot)) = expected.list("desks").get(frame) else {
            return true;
        };
        let mut rust = Vec::new();
        for (i, building) in world.buildings.iter().enumerate() {
            let Some(console) = world.console(i) else {
                continue;
            };
            let (feet, facing) = world.clockwork_cat(i).unwrap();
            rust.extend(console.numbers());
            rust.extend([feet.x(), feet.y(), facing.into()]);
            let Cell { x, y } = building.cell;
            let before = self.phases.insert((x, y), console.phase);
            if before.is_some_and(|before| before != console.phase) && console.phase != Phase::Runs
            {
                let end = format!("{:?}", console.phase);
                *self.ends.entry(end).or_default() += 1;
            }
        }
        let mut same = *godot == rust;
        if !same {
            let wide = rust.len() / self.phases.len().max(1);
            let rows = |numbers: &[f64]| {
                let rows = numbers
                    .chunks(wide.max(1))
                    .map(|row| format!("    {row:?}\n"));
                rows.collect::<String>()
            };
            eprintln!(
                "{when}, пульты\n  Godot\n{}  Rust\n{}",
                rows(godot),
                rows(&rust)
            );
        }
        let said = self.solved.note(world.solved);
        self.tasks += said
            .iter()
            .filter(|words| words.starts_with("Задачка"))
            .count() as u32;
        let words = &expected.list("tasks")[frame];
        if words.as_str() != Some(&said.join("\n")) {
            eprintln!("{when}, задачки\n  Godot {words:?}\n  Rust  {said:?}");
            same = false;
        }
        same
    }

    /// Рисунок каждого пульта на мониторе и на телефоне.
    pub fn draw(&mut self, when: &str, world: &GameWorld, expected: &Variant) {
        let Some(sketch) = expected.get("sketch").and_then(Variant::as_bytes) else {
            return;
        };
        let album = self.album.get_or_insert_with(|| {
            let atlas = Atlas::new(&[Style::default(); 8]);
            Album::new(&atlas, &Catalog::new(Biome::Meadow))
        });
        let mut pages = Recording::read(sketch.to_vec());
        for (i, building) in world.buildings.iter().enumerate() {
            if world.console(i).is_none() || pages.u8() == 0 {
                continue;
            }
            let (Cell { x, y }, time) = (building.cell, pages.f64());
            for phone in [false, true] {
                let mut canvas = Canvas::default();
                let mut pen = Pen::new(&mut canvas, (x, y), time).for_phone(phone);
                pen.building(world, i, album);
                let what = format!("{when}, пульт {x} {y}, на телефоне: {phone}");
                self.commands += pages.check(&canvas, what);
            }
        }
        pages.finish();
    }

    pub fn report(&self) {
        if self.commands > 0 {
            let (ends, tasks, commands) = (&self.ends, self.tasks, self.commands);
            println!("Чем кончались ленты: {ends:?}. Задачек решено {tasks}, команд рисования {commands}");
        }
    }
}
