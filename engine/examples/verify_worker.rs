//! Сверка рисунка работников, приказов света и табличек с Godot по свежей выгрузке
//! tools/worker_reference.gd. Котика рисует его место, поэтому место стоит в мире: в каждом крае —
//! по одному каждого вида.
mod common;

use common::Recording;
use mur_glitch_core::{
    art::{Atlas, Style},
    body::{cell_of, center},
    canvas::Canvas,
    catalog::{Catalog, Item, Machine},
    critters,
    inventory::Stack,
    machines::{self, Album, Ladder, Pen},
    math::Vec2,
    ninja::{self, Clan, Figure, Spell},
    skills::Skills,
    terrain::{tile, Biome},
    world::{
        work::{Cast, Duty, Job, Order, Stand, Why, Workplace},
        Critter, GameWorld, Player, Work,
    },
    worldgen::Cell,
};

const DUTIES: [Duty; 6] = [
    Duty::Vacant,
    Duty::Idle,
    Duty::Works,
    Duty::Hungry,
    Duty::Sleeps,
    Duty::Comes,
];
const WHYS: [Why; 9] = [
    Why::NoPay,
    Why::NoChest,
    Why::ChestFull,
    Why::NoTarget,
    Why::NoSource,
    Why::Nothing,
    Why::Done,
    Why::Locked,
    Why::Stop,
];
const PLACES: [Machine; 7] = [
    Machine::Basket,
    Machine::Cart,
    Machine::Bench,
    Machine::Lumber,
    Machine::OrderBox,
    Machine::Rod,
    Machine::Guard,
];
const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn workplace(work: &mut Work) -> &mut Workplace {
    match work {
        Work::Place(place) => place,
        other => unreachable!("не рабочее место: {other:?}"),
    }
}

/// Небо, в котором стоят все рабочие места, и у каждого один и тот же котик.
fn yard(biome: Biome) -> (GameWorld, [Cell; 7]) {
    let mut world = GameWorld::new(31337, biome, PLAYER);
    let cells = [100, 130, 160, 190, 220, 250, 280].map(|x| Cell { x, y: 30 });
    for (kind, cell) in PLACES.into_iter().zip(cells) {
        for y in cell.y - 6..cell.y + 6 {
            for x in cell.x - 8..cell.x + 8 {
                world.set_tile(x, y, tile::AIR);
            }
        }
        world.build(kind, cell).expect("место свободно");
    }
    let (hired, words) = world.hire(center((cells[0].x, cells[0].y)));
    let hired = hired.expect(&words);
    let cat = workplace(&mut world.buildings[hired].work).worker;
    for cell in cells {
        let i = world.building_at(cell).unwrap();
        workplace(&mut world.buildings[i].work).worker = cat;
    }
    (world, cells)
}

fn main() {
    let mut recording = Recording::open();
    recording.slack = 1e-5; // круг звона
    let atlas = Atlas::new(&[Style::default(); 8]);
    let album = Album::new(&atlas, &Catalog::new(Biome::Meadow));
    let mut yards = Biome::ALL.map(yard);
    let mut canvas = Canvas::default();
    let (mut commands, mut signs, mut plates) = (0, 0, 0);
    let views = recording.u16();
    for view in 0..views {
        let mut number = || recording.f64();
        let (place, biome, time) = (number() as usize, number() as usize, number());
        let (world, cells) = &mut yards[biome];
        let (kind, Cell { x, y }) = (PLACES[place], cells[place]);
        let i = world.building_at(cells[place]).unwrap();
        let dir = number() as u8;
        while kind == Machine::Cart && world.beams.placed()[i].dir != dir {
            world.turn(i).unwrap();
        }
        let building = &mut world.buildings[i];
        let place = workplace(&mut building.work);
        let hired = place.worker;
        match number() as u8 {
            0 => place.worker = None,
            name => place.worker.as_mut().unwrap().name = name - 1,
        }
        place.duty = DUTIES[number() as usize];
        place.why = WHYS.get((number() as usize).wrapping_sub(1)).copied();
        place.moved = number() as i64;
        // Сторожу лучи не указ.
        let light = number() as u8 * u8::from(kind != Machine::Guard);
        building.progress = number();
        let returns = building.progress >= 0.5 && place.duty == Duty::Works;
        place.joy = number();
        let carried = Stack::new(Item(number() as u16), 1);
        match &mut place.job {
            Job::Cart(cart) => cart.cargo = carried,
            Job::Box(orders) => orders.errand = carried,
            _ => {}
        }
        let at = Vec2::new(number(), number());
        let (facing, walks, climbs) = (number() as i32, number() > 0., number() > 0.);
        place.stand = Stand {
            at,
            facing,
            walks,
            smokes: false,
            climbs,
            returns,
        };
        let inside = number() > 0.;
        let goods = [(); 4].map(|()| Item(number() as u16));
        let mut ice = Vec::new();
        match &mut place.job {
            Job::Rod(rod) => {
                rod.water = (number() as i32, number() as i32);
                let (across, down) = rod.water;
                ice.extend((1..=number() as i32).map(|up| (x + across, y + down - up)));
                (rod.fish, rod.cap) = (number() as i32, number() as i32);
                rod.is_fed = number() > 0.;
                rod.cast = [Cast::Idle, Cast::Waits(1.), Cast::Bites(1.)][number() as usize];
                rod.splash = number();
            }
            Job::Cart(cart) => cart.only = goods[0],
            Job::Guard(guard) => guard.ring = number(),
            Job::Bench(bench) => {
                bench.queue = goods
                    .into_iter()
                    .filter(|&item| item != Item::NONE)
                    .collect();
                bench.sample = bench.queue.first().copied().unwrap_or(Item::NONE);
            }
            Job::Box(orders) => {
                let chest = building.chest.as_mut().unwrap();
                for (k, item) in goods.into_iter().enumerate() {
                    let (count, lies) = (number() as u32, number() as u32);
                    orders.rows[k] = (item != Item::NONE).then_some(Order {
                        item,
                        count,
                        auto: false,
                    });
                    chest.slots[k] = Stack::new(item, lies);
                }
            }
            _ => {}
        }
        let lift = number() as f32;
        let (feet_x, feet_y) = cell_of((center((x, y)) + at).offset(0., -6.));
        for &(x, y) in &ice {
            world.set_tile(x, y, tile::ICE);
        }
        if inside {
            world.set_tile(feet_x, feet_y, tile::STONE);
        }
        canvas.clear();
        canvas.move_to(Vec2::default());
        Pen::new(&mut canvas, (x, y), time).building(world, i, &album);
        let place = world.workplace(i).unwrap();
        let what = format!("Рисунок {view}: {:?} {place:?}", Biome::ALL[biome]);
        commands += recording.check(&canvas, &what);
        canvas.clear();
        machines::order(&mut canvas, kind, light);
        let drawn = recording.check(&canvas, (view, light));
        signs += usize::from(drawn > 0);
        canvas.clear();
        let mut ladder = Ladder::new(world);
        if let Some((plate, _)) = ladder.plate(i) {
            plate.draw(&mut canvas, album.icon(plate.item), lift);
            plates += 1;
        }
        recording.check(&canvas, (view, kind, goods, lift));
        workplace(&mut world.buildings[i].work).worker = hired;
        for (x, y) in ice.into_iter().chain([(feet_x, feet_y)]) {
            world.set_tile(x, y, tile::AIR);
        }
    }
    let hired = recording.u16();
    for _ in 0..hired {
        let mut number = || recording.f64();
        let biome = Biome::ALL[number() as usize];
        let figure = Figure {
            hired: Some(number() as u8),
            facing: number() as i32,
            speed: number(),
            on_ground: number() > 0.,
            stride: number(),
            breath: number(),
            spell: Spell::Broken(number()),
            aims: false,
            hurt: false,
        };
        canvas.clear();
        ninja::draw(&mut canvas, &figure, &Clan::of(biome));
        commands += recording.check(&canvas, (biome, figure));
    }
    let shoal = recording.u16();
    let mut critter: Critter = yards[0].0.critters.list[0];
    for _ in 0..shoal {
        let mut number = || recording.f64();
        let time = number();
        critter.is_crab = number() > 0.;
        critter.at = Vec2::new(number(), number());
        critter.facing = number() as i32;
        critter.color = number() as u8;
        critter.phase = number();
        canvas.clear();
        critters::draw(&mut canvas, &critter, time);
        commands += recording.check(&canvas, (time, critter));
        let mut number = || recording.f64();
        let at = Vec2::new(number(), number());
        let (fish, cap) = (number() as i32, number() as i32);
        canvas.clear();
        machines::stock(&mut canvas, at, fish, cap);
        commands += recording.check(&canvas, (at, fish, cap));
    }
    recording.finish();
    println!(
        "Godot и Rust совпали. Работников {views}, приказов света {signs}, табличек {plates}, \
         нанятых ниндзя {hired}, живности {shoal}, команд рисования {commands}"
    );
}
