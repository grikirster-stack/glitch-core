//! Повтор tools/scheme_reference.gd: страницы тетради и их повороты, потом дворы, где котик строит по призраку, —
//! сверка та же, что в `verify_play`, — и мастерская, где каждая схема встаёт целиком.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

use mur_glitch_core::{
    beams::Device,
    catalog::{Catalog, Item, Machine},
    clockwork::Tape,
    godot::Variant,
    legacy_save::LegacySave,
    math::Vec2,
    scheme::{pack_neuron, Pose, Scheme, PAGES},
    skills::Skills,
    terrain::Biome,
    world::{Command, GameWorld, Input, Outcome, Player, Work},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn main() {
    let path = std::env::args().nth(1).expect("Укажите файл эталона");
    let file = std::fs::read(path).expect("Не удалось прочитать эталон");
    let dump = Variant::decode(&file).expect("Эталон не читается");
    let pages = dump.list("pages");
    assert_eq!(pages.len(), PAGES.len());
    let turns: usize = PAGES
        .iter()
        .zip(pages)
        .map(|(page, theirs)| {
            let scheme = page.scheme();
            let [Variant::String(title), Variant::String(line), steps, Variant::Bool(is_quest), turns] =
                theirs.as_array().unwrap()
            else {
                panic!("страница {theirs:?}");
            };
            assert_eq!((title, line), (&scheme.title, &scheme.line));
            assert_eq!(steps, &words(&scheme.steps), "{title}");
            assert_eq!(*is_quest, page.is_quest, "{title}");
            check_turns(&scheme, turns.as_array().unwrap())
        })
        .sum();
    let blocks = check_workshop(dump.get("workshops").unwrap());
    play::check("scheme");
    println!(
        "Тетрадь: страниц {}, поворотов {turns}, в мастерской встало блоков {blocks}",
        pages.len()
    );
}

fn words(lines: &[String]) -> Variant {
    lines.iter().cloned().map(Variant::String).collect()
}

fn row(numbers: [i64; 5]) -> Variant {
    Variant::from_iter(numbers)
}

/// Сколько поворотов у схемы.
fn check_turns(scheme: &Scheme, turns: &[Variant]) -> usize {
    let catalog = Catalog::new(Biome::Meadow);
    let mut count = 0;
    for (pose, theirs) in Pose::ALL.into_iter().zip(turns) {
        let ours = scheme.posed(&catalog, pose);
        let title = &scheme.title;
        let [cells, beams] = theirs.as_array().unwrap() else {
            assert_eq!(ours, None, "{title}, {pose:?}");
            continue;
        };
        let ours = ours.unwrap_or_else(|| panic!("{title} не повернулась: {pose:?}"));
        let rays = ours.beams.iter().map(|ray| {
            let [(x, y), (to_x, to_y)] = [ray.from, ray.to];
            row([
                x.into(),
                y.into(),
                to_x.into(),
                to_y.into(),
                ray.color.into(),
            ])
        });
        assert_eq!(*beams, rays.collect(), "{title}, {pose:?}");
        let theirs = cells.as_array().unwrap();
        assert_eq!(theirs.len(), ours.parts.len(), "{title}, {pose:?}");
        for (theirs, part) in theirs.iter().zip(&ours.parts) {
            // Блок без положения и режима в игре короче на два числа.
            let theirs = theirs.as_array().unwrap();
            let int = |i: usize| theirs.get(i).map_or(-1, |value| value.as_int().unwrap());
            let godot = (int(0), int(1), int(2), int(4), int(5));
            let rust = (
                part.x.into(),
                part.y.into(),
                part.item.0.into(),
                part.dir,
                part.mode,
            );
            assert_eq!(godot, rust, "{title}, {pose:?}");
            assert_eq!(theirs[3].as_str(), Some(&*part.tag), "{title}, {pose:?}");
        }
        count += 1;
    }
    count
}

/// Каждая схема целиком, одна за другой в одном мире. Возвращает, сколько блоков встало.
fn check_workshop(case: &Variant) -> usize {
    let file = case.get("file").and_then(Variant::as_bytes).unwrap();
    let save = LegacySave::read(file).expect("файл читается");
    let mut world = GameWorld::open(save, PLAYER).expect("мир открывается");
    let mut count = 0;
    for page in case.list("pages") {
        let [Variant::Int(page), Variant::Vector2([x, y]), Variant::Int(facing), said, built] =
            page.as_array().unwrap()
        else {
            panic!("схема {page:?}");
        };
        let title = PAGES[*page as usize].title;
        world.hero.position = Vec2 { x: *x, y: *y };
        world.hero.facing = *facing as i32;
        let command = Command::StartGhost(*page as usize);
        let Outcome::Told(mut told) = world.fulfil(command) else {
            panic!("тетрадь ответила не строками");
        };
        world.play(Input::default());
        // О готовой схеме в игре говорит кнопка, а здесь — первый шаг призрака.
        told.splice(0..0, world.said.iter().cloned());
        assert_eq!(*said, words(&told), "{title}");
        let ghost = world.ghost_of(0).expect("призрак стоит");
        let stands: Variant = ghost.cells.iter().map(|spot| spot.cell).collect();
        let built = built.as_array().unwrap();
        let theirs: Variant = built
            .iter()
            .map(|spot| spot.as_array().unwrap()[0].clone())
            .collect();
        assert_eq!(theirs, stands, "{title}, котик в {x} {y}, смотрит {facing}");
        for spot in built {
            let [Variant::Vector2i([x, y]), Variant::Int(item), stands, dir, mode, coal] =
                spot.as_array().unwrap()
            else {
                panic!("клетка {spot:?}");
            };
            let cell = Cell { x: *x, y: *y };
            let ghost = world.ghost_at(cell).expect("клетка призрака");
            assert_eq!(ghost.item, Item(*item as u16), "{title}, {cell:?}");
            assert_eq!(*stands, ghost.is_done.into(), "{title}, {cell:?}");
            count += usize::from(ghost.is_done);
            let ours = world.building_at(cell).map_or([-1; 3], |i| look(&world, i));
            let ours = ours.map(Variant::Int);
            assert_eq!([dir, mode, coal], ours.each_ref(), "{title}, {cell:?}");
        }
        world.fulfil(Command::DropGhost);
    }
    count
}

/// Положение и режим постройки, как их пишет в схему `GhostPlan`, и уголь. Кусочек, который огонёк зажёг на первом
/// же шаге, тоже в счёт.
fn look(world: &GameWorld, i: usize) -> [i64; 3] {
    let (building, placed) = (&world.buildings[i], &world.beams.placed()[i]);
    let dir = if building.turns() {
        placed.dir.into()
    } else {
        -1
    };
    let starter = |tape: &Tape| (0..4).find(|&n| Tape::starter(n).as_ref() == Some(tape));
    let mode = match placed.device {
        _ if building.kind == Machine::Clockwork => {
            let console = world.console(i).unwrap();
            starter(&console.tape).unwrap_or(-1)
        }
        Device::Shutter { yes, .. } => yes.into(),
        Device::Ember { color, .. } => color.into(),
        Device::Glass { filter, .. } => filter.into(),
        Device::Mirror { split: true } => 1,
        Device::Neuron {
            weights, threshold, ..
        } => pack_neuron(weights, threshold),
        _ => -1,
    };
    let coal = match &building.work {
        Work::Ember(ember) => (ember.coal + i32::from(ember.left > 0.0)).into(),
        _ => -1,
    };
    [dir, mode, coal]
}
