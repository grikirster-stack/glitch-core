//! Дела из окон — команды. Записали, что котик делал и когда, — и запись повторяет игру до бита.
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    craft::Line,
    inventory::Stack,
    skills::Skills,
    state::State,
    terrain::Biome,
    world::{Command, GameWorld, Input, Notice, Outcome, Player, Slot},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 14;
const HOME: i32 = 100;

fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Ровный двор в небе, на нём сундук с доской и ящик заказа.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.give_kit();
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.teleport(center((HOME, FLOOR - 1)));
    world.clock.time = 0.2;
    world.build(Machine::Chest, at(1)).unwrap();
    world.build(Machine::OrderBox, at(3)).unwrap();
    let chest = world.building_at(at(1)).unwrap();
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    slots[0] = Stack::new(Item::LOG, 30);
    world
}

/// Что было сделано до шага и что нажато на нём.
struct Turn {
    commands: Vec<Command>,
    input: Input,
}

fn play(world: &mut GameWorld, turn: &Turn) -> Vec<Outcome> {
    let commands = turn.commands.iter().cloned();
    let done = commands.map(|command| world.fulfil(command));
    let done = done.collect();
    world.play(turn.input);
    done
}

#[test]
fn a_record_repeats_the_game_bit_by_bit() {
    let mut script: Vec<(u32, Command)> = vec![
        (10, Command::OpenBag(Some(at(1)))),
        (12, Command::Quick(Slot::Chest(0))),
        (13, Command::Craft(Line::Recipe(0))),
        (20, Command::CloseBag),
        (25, Command::Select(3)),
        (40, Command::OpenBag(Some(at(3)))),
        (
            41,
            Command::ChooseOrder {
                chest: at(3),
                row: 0,
                item: Item::COAL,
            },
        ),
        (
            42,
            Command::StepOrder {
                chest: at(3),
                row: 0,
                more: true,
            },
        ),
        (
            50,
            Command::Click {
                slot: Slot::Bag(0),
                second: false,
            },
        ),
        (55, Command::ThrowHand(1)),
        (60, Command::CloseBag),
        (90, Command::Select(0)),
    ];
    let mut world = yard();
    let start = world.snapshot();
    let mut record = Vec::new();
    let mut answers = Vec::new();
    for step in 0..240 {
        let mut input = Input::default();
        input.keys.right = (100..160).contains(&step);
        input.keys.jump = step % 40 < 8;
        input.hands.at = world.hero.position.offset(18., 14.);
        input.hands.dig = step > 170;
        let mut commands = Vec::new();
        while script.first().is_some_and(|&(when, _)| when == step) {
            commands.push(script.remove(0).1);
        }
        let turn = Turn { commands, input };
        answers.extend(play(&mut world, &turn));
        record.push(turn);
    }
    assert!(script.is_empty());
    assert!(matches!(
        answers[1],
        Outcome::Notice(Some(Notice::Grabbed(Item::LOG, 30)))
    ));
    assert!(matches!(&answers[6], Outcome::Words(said) if said.starts_with("Заказ")));

    let mut again = GameWorld::from_snapshot(&start).unwrap();
    let repeated: Vec<_> = record
        .iter()
        .flat_map(|turn| play(&mut again, turn))
        .collect();
    assert_eq!(repeated, answers);
    assert!(
        again.snapshot() == world.snapshot(),
        "запись повторила игру"
    );
}

/// Пока команда шла, постройку унесли: отвечать некому.
#[test]
fn a_command_to_a_missing_place_does_nothing() {
    let mut world = yard();
    let before = world.digest();
    let gone = at(9);
    let commands = [
        Command::ChooseOrder {
            chest: gone,
            row: 0,
            item: Item::COAL,
        },
        Command::StepOrder {
            chest: gone,
            row: 9,
            more: true,
        },
        Command::ChooseSample {
            place: gone,
            item: Item::GLASS,
        },
    ];
    for command in commands {
        assert_eq!(world.fulfil(command), Outcome::Words(String::new()));
    }
    assert_eq!(world.fulfil(Command::Greet(gone)), Outcome::Done);
    assert_eq!(world.fulfil(Command::Select(99)), Outcome::Done);
    assert_eq!(world.digest(), before);
}

/// По сети команду пришлёт кто угодно, и числа в ней могут быть любые (ADR-041).
#[test]
fn no_command_breaks_the_world() {
    const MACHINES: [Machine; 12] = [
        Machine::Cart,
        Machine::Bench,
        Machine::Neuron,
        Machine::Screen,
        Machine::RequestBox,
        Machine::Storage,
        Machine::Cauldron,
        Machine::Counter,
        Machine::Guard,
        Machine::WormBurrow,
        Machine::WormFeeder,
        Machine::Clockwork,
    ];
    let mut world = yard();
    let mut spots = vec![at(1), at(3)];
    for (i, machine) in MACHINES.into_iter().enumerate() {
        let spot = at(5 + 2 * i as i32);
        world.hero.teleport(center((spot.x - 1, spot.y)));
        if world.build(machine, spot).is_ok() {
            spots.push(spot);
        }
    }
    assert!(spots.len() > 6);
    world.hero.teleport(center((HOME + 6, FLOOR - 1)));
    world.purse.fish = Some(1_000_000);

    let mut dice = 9_u32;
    let mut roll = |sides: u32| {
        dice = dice.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
        (dice >> 16) % sides
    };
    let mut done = [0; 256];
    for step in 0..30_000 {
        let mut bytes = vec![roll(40) as u8];
        while bytes.len() < 40 {
            let spot = spots[roll(spots.len() as u32) as usize];
            match roll(12) {
                0..=4 => bytes.push(roll(4) as u8),
                5 => bytes.push(roll(256) as u8),
                6 => bytes.extend(u64::from(roll(50)).to_le_bytes()),
                7 => bytes.extend(i32::MIN.to_le_bytes()),
                8 => bytes.extend(u64::MAX.to_le_bytes()),
                _ => {
                    bytes.extend(spot.x.to_le_bytes());
                    bytes.extend(spot.y.to_le_bytes());
                }
            }
        }
        if let Some(command) = Command::read(&mut &bytes[..]) {
            done[usize::from(bytes[0])] += 1;
            world.fulfil(command);
        }
        if step % 20 == 0 {
            // Прицел доезжает целым числом четвертей точки, и число тоже может быть любым.
            const FAR: f64 = i32::MAX as f64 / 4.;
            let mut far = || [0., 20., -30., FAR, -FAR][roll(5) as usize];
            let mut input = Input::default();
            input.hands.at = world.hero.position.offset(far(), far());
            let mut on = || roll(3) == 0;
            (input.hands.dig, input.hands.place) = (on(), on());
            (input.touch, input.take, input.pulse) = (on(), on(), on());
            world.play(input);
        }
    }
    let known = done.iter().take_while(|&&count| count > 0).count();
    assert!(known >= 28 && done.iter().sum::<i32>() > 10_000, "{done:?}");
    let again = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    assert_eq!(again.digest(), world.digest());
}

#[test]
fn commands_travel_as_bytes() {
    let sent = [
        Command::Select(4),
        Command::OpenBag(Some(at(1))),
        Command::Click {
            slot: Slot::Bag(7),
            second: true,
        },
        Command::Craft(Line::Free(Item::GLASS)),
        Command::StepOrder {
            chest: at(3),
            row: 2,
            more: false,
        },
        Command::SetCourse(Biome::Snow.into()),
    ];
    let mut bytes = Vec::new();
    sent.iter().for_each(|command| command.write(&mut bytes));
    let mut input = &bytes[..];
    let read = [(); 6].map(|_| Command::read(&mut input).unwrap());
    assert_eq!(read, sent);
    assert!(input.is_empty() && Command::read(&mut input).is_none());
}
