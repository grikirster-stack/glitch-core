//! Сверка рисунка работников и приказов света с Godot по свежей выгрузке
//! tools/worker_reference.gd. Котика рисует его место, поэтому место стоит в мире: в каждом крае —
//! своя корзина и своя тележка.
mod common;

use common::Recording;
use mur_glitch_core::{
    art::{Atlas, Style},
    body::{cell_of, center},
    canvas::Canvas,
    catalog::{Catalog, Item, Machine},
    inventory::Stack,
    machines::{self, Album, Pen},
    math::Vec2,
    ninja::{self, Clan, Figure, Spell},
    skills::Skills,
    terrain::{tile, Biome},
    world::{
        work::{Duty, Job, Stand, Why},
        GameWorld, Player, Work,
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
const PLACES: [Machine; 2] = [Machine::Basket, Machine::Cart];
const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

/// Небо, в котором стоят корзина и тележка, и по котику у каждой.
fn yard(biome: Biome) -> (GameWorld, [Cell; 2]) {
    let mut world = GameWorld::new(31337, biome, PLAYER);
    let cells = [100, 130].map(|x| Cell { x, y: 30 });
    for (kind, cell) in PLACES.into_iter().zip(cells) {
        for y in cell.y - 6..cell.y + 6 {
            for x in cell.x - 8..cell.x + 8 {
                world.set_tile(x, y, tile::AIR);
            }
        }
        world.build(kind, cell).expect("место свободно");
        let (hired, words) = world.hire(center((cell.x, cell.y)));
        assert_eq!(hired, world.building_at(cell), "{words}");
    }
    (world, cells)
}

fn main() {
    let mut recording = Recording::open();
    let atlas = Atlas::new(&[Style::default(); 8]);
    let album = Album::new(&atlas, &Catalog::new(Biome::Meadow));
    let mut yards = Biome::ALL.map(yard);
    let mut canvas = Canvas::default();
    let (mut commands, mut signs) = (0, 0);
    let views = recording.u16();
    for view in 0..views {
        let mut number = || recording.f64();
        let (is_cart, biome, time) = (number() as usize, number() as usize, number());
        let (world, cells) = &mut yards[biome];
        let Cell { x, y } = cells[is_cart];
        let i = world.building_at(cells[is_cart]).unwrap();
        let dir = number() as u8;
        while is_cart == 1 && world.beams.placed()[i].dir != dir {
            world.turn(i).unwrap();
        }
        let Work::Place(place) = &mut world.buildings[i].work else {
            unreachable!("тут рабочее место");
        };
        let hired = place.worker;
        match number() as u8 {
            0 => place.worker = None,
            name => place.worker.as_mut().unwrap().name = name - 1,
        }
        place.duty = DUTIES[number() as usize];
        place.why = WHYS.get((number() as usize).wrapping_sub(1)).copied();
        place.moved = number() as i64;
        let light = number() as u8;
        let returns = number() >= 0.5 && place.duty == Duty::Works;
        place.joy = number();
        let carried = Stack::new(Item(number() as u16), 1);
        if let Job::Cart(cart) = &mut place.job {
            cart.cargo = carried;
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
        let (feet_x, feet_y) = cell_of((center((x, y)) + at).offset(0., -6.));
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
        machines::order(&mut canvas, light);
        let drawn = recording.check(&canvas, (view, light));
        signs += usize::from(drawn > 0);
        let Work::Place(place) = &mut world.buildings[i].work else {
            unreachable!("тут рабочее место");
        };
        place.worker = hired;
        world.set_tile(feet_x, feet_y, tile::AIR);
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
    recording.finish();
    println!(
        "Godot и Rust совпали. Работников {views}, приказов света {signs}, нанятых ниндзя \
         {hired}, команд рисования {commands}"
    );
}
