//! Связи хозяйства в проверках: `_read_links` из tools/work_reference.gd складывает рамки и стрелки в такие же строки.

use mur_glitch_core::{
    catalog::Machine,
    godot::Variant,
    world::{
        work::links::{Flow, Links, Reach},
        GameWorld,
    },
    worldgen::Cell,
};

/// Постройки, чьи связи видны ещё в лапе (`FarmLinks.PLAN_KINDS`).
const PLANS: [Machine; 8] = [
    Machine::Chest,
    Machine::OrderBox,
    Machine::Basket,
    Machine::Lumber,
    Machine::Bench,
    Machine::Stall,
    Machine::Mail,
    Machine::Oven,
];

/// Сверить связи всех построек двора. Второе число — сколько было стрелок.
pub fn compare_links(when: &str, expected: &Variant, world: &GameWorld) -> (usize, usize) {
    let Some(Variant::PackedStringArray(godot)) = expected.get("links") else {
        panic!("{when}: связей в выгрузке нет");
    };
    let count = world.buildings.len();
    let (mut failures, mut arrows) = (0, 0);
    let mut check = |line: usize, links: &Links| {
        arrows += links.lines.len();
        let (godot, rust) = (godot.get(line).map(String::as_str), links_line(links));
        if godot != Some(&rust) {
            failures += 1;
            let cell = world.buildings[line / 2].cell;
            eprintln!("{when}, связи у {cell:?}, строка {line}\n  Godot {godot:?}\n  Rust  {rust}");
        }
    };
    for (i, building) in world.buildings.iter().enumerate() {
        check(2 * i, &world.links(i));
        let near = Cell {
            x: building.cell.x + i as i32 % 7 - 3,
            y: building.cell.y - i as i32 % 3,
        };
        let kind = PLANS[(i + count) % PLANS.len()];
        check(2 * i + 1, &world.links_ahead(kind, near));
    }
    (
        failures.min(3) + usize::from(godot.len() != 2 * count),
        arrows,
    )
}

fn links_line(links: &Links) -> String {
    let frames = links.frames.iter().map(|(Cell { x, y }, side, what)| {
        let tint = match what {
            Reach::Chests => "reach",
            Reach::Trees => "trees",
            Reach::Needs => "put",
        };
        format!("{x} {y} ± {side} {tint}")
    });
    let lines = links.lines.iter().map(|(from, into, flow)| {
        let tint = match flow {
            Flow::Takes => "take",
            Flow::Puts => "put",
        };
        format!("{} {} > {} {} {tint}", from.x, from.y, into.x, into.y)
    });
    frames.chain(lines).collect::<Vec<_>>().join("; ")
}
