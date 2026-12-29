//! Налёт теней на базу: кого он выбирает, что его держит и чем кончается. Покадрово его сверяет
//! examples/verify_raid.rs.
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{
        GameWorld, Input, Marking, Notice, Player, RaidStage, Record, Reply, Sight, Tap, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 14;
const HOME: i32 = 100;
/// Совет после налёта, помявшего сундук.
const MEND: &str = "Почини: сундук. Возьми в лапу камень или хлам";

/// Клетка над полом, столько клеток вправо от середины двора.
fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Ночь третьего дня, ровный двор в небе. Котик стоит на дальнем краю, посередине сундук-метка.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.is_idle = true; // Проверяем тишину до налёта, звонок пролога подождёт.
    for x in HOME - 60..=HOME + 60 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.teleport(place(-55));
    world.clock.day = 3;
    world.clock.time = 0.7;
    world.purse.fish = Some(0);
    chest(&mut world, 0);
    assert_eq!(mark(&mut world, 0), Some(Notice::Marked));
    world
}

fn place(right: i32) -> Vec2 {
    let Cell { x, y } = at(right);
    center((x, y))
}

fn chest(world: &mut GameWorld, right: i32) {
    world.build(Machine::Chest, at(right)).unwrap();
}

fn mark(world: &mut GameWorld, right: i32) -> Option<Notice> {
    world.open_bag(Some(at(right)));
    let notice = world.mark_base();
    world.close_bag();
    notice
}

/// Дом вокруг сундука, дверь справа.
fn house(world: &mut GameWorld, wall: Tile, door: Tile) {
    for right in -4..=4 {
        for up in 0..5 {
            let Cell { x, y } = at(right);
            let tile = match (right, up) {
                (4, 0 | 1) => door,
                (-4 | 4, _) | (_, 4) => wall,
                _ => continue,
            };
            world.set_tile(x, y - up, tile.0);
        }
    }
}

/// Прожить столько секунд. Ночью приходят и другие тени, здесь они ни к чему.
fn live(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    let mut said = Vec::new();
    for _ in 0..(seconds / STEP).round() as usize {
        world.hero.hp = world.traits.max_hp;
        world.play(Input::default());
        world.phantoms.retain(|shade| shade.is_raider());
        world.ninjas.clear();
        world.birds.clear();
        said.append(&mut world.said);
    }
    said
}

/// Прожить, пока не станет так. Дольше минуты и четверти налёт не идёт.
fn until(world: &mut GameWorld, done: impl Fn(&GameWorld) -> bool) {
    for _ in 0..75 * 60 {
        if done(world) {
            return;
        }
        live(world, STEP);
    }
    panic!("не дождались: {:?}", world.raid);
}

fn over(world: &mut GameWorld) -> String {
    until(world, |world| world.raid.stage == RaidStage::Over);
    world.raid_words().unwrap()
}

fn gnaws(world: &GameWorld) -> bool {
    world.gnawed().is_some()
}

fn is_broken(world: &GameWorld, right: i32) -> bool {
    let i = world.building_at(at(right)).unwrap();
    world.buildings[i].broken
}

fn reopen(world: &GameWorld) -> GameWorld {
    GameWorld::open(LegacySave { data: world.save() }, PLAYER).unwrap()
}

#[test]
fn a_raid_is_announced_once_a_night_after_the_quiet_ones() {
    let mut world = yard();
    world.clock.day = 2;
    assert!(live(&mut world, 2.0).is_empty() && world.raid_words().is_none());

    let mut world = yard();
    let said = live(&mut world, 0.1);
    let words = world.raid_words().unwrap();
    assert_eq!(said, [words.as_str()]);
    assert!([
        "Налёт с востока, цель — сундук",
        "Налёт с запада, цель — сундук"
    ]
    .contains(&&*words));
    assert_eq!(world.raid.target, Some(at(0)));
    // Двадцать пять секунд на сборы и ещё две — пар на месте выхода.
    live(&mut world, 24.8);
    assert_eq!(world.raid.stage, RaidStage::Warned);
    live(&mut world, 0.2);
    assert!(world.raid.stage == RaidStage::On && world.phantoms.is_empty());
    live(&mut world, 2.0);
    assert!(world.phantoms.len() == 1 && world.phantoms[0].is_raider());

    over(&mut world);
    live(&mut world, 8.1);
    assert_eq!(world.raid_words().unwrap(), MEND, "итог уже был на плашке");
    live(&mut world, 8.0);
    assert_eq!(
        (world.raid.stage, world.raid_words()),
        (RaidStage::Quiet, None)
    );
}

#[test]
fn a_closed_door_holds_and_an_open_one_lets_in() {
    let mut world = yard();
    house(&mut world, Tile::PLANKS, Tile::DOOR);
    assert!(over(&mut world).ends_with(" не дошёл"));
    assert!(!is_broken(&world, 0));

    let mut world = yard();
    house(&mut world, Tile::PLANKS, Tile::DOOR_OPEN);
    until(&mut world, gnaws);
    assert_eq!(
        world.raid_words().unwrap(),
        "Тень грызёт постройку — прогони её!"
    );
    assert_eq!(world.gnawed().unwrap(), (at(0), 1.0));
    assert!(over(&mut world).ends_with(". Почини: сундук"));
    assert!(is_broken(&world, 0) && world.phantoms.is_empty());
    let pages: Vec<_> = world.chronicle.pages("", true).collect();
    assert_eq!(pages[0].1, ["Налётов с поломками: 1"]);
    assert_eq!(world.purse.fish, Some(0));
}

#[test]
fn panels_take_the_blow_and_grow_back() {
    let mut world = yard();
    house(&mut world, Tile::ROOM_PANEL, Tile::DOOR_OPEN);
    let panels = |world: &GameWorld| {
        let tiles = world.cells.tiles().iter();
        tiles.filter(|&&tile| tile == Tile::ROOM_PANEL.0).count()
    };
    let whole = panels(&world);
    assert!(over(&mut world).ends_with(": участок встанет за сутки"));
    assert!(!is_broken(&world, 0));
    assert_eq!(panels(&world), whole - 1);
    // Участок встанет, даже если игру за это время закрыли.
    let mut world = reopen(&world);
    live(&mut world, 239.0);
    assert_eq!(panels(&world), whole - 1);
    live(&mut world, 1.1);
    assert_eq!(panels(&world), whole);
}

#[test]
fn the_one_who_defends_is_paid_once() {
    let scrap = |world: &GameWorld| world.bag.count_of(Item::SCRAP);
    // Котика рядом нет: двор отстоял себя сам, и награждать некого.
    let mut world = yard();
    until(&mut world, gnaws);
    world.scare(place(0), 100.0, 20.0);
    assert!(over(&mut world).ends_with(" отбит"));
    assert_eq!((scrap(&world), world.purse.fish), (0, Some(0)));

    let mut world = yard();
    world.hero.teleport(place(-3));
    until(&mut world, gnaws);
    let before = reopen(&world);
    let win = |world: &mut GameWorld| {
        for _ in 0..12 {
            world.hero.pulse = 0.0;
            world
                .hero
                .teleport(world.phantoms[0].position.offset(-20.0, 0.0));
            let pulse = Input {
                pulse: true,
                ..Input::default()
            };
            world.play(pulse);
            if world.raid.stage == RaidStage::Over {
                return;
            }
        }
        panic!("тень ещё цела");
    };
    win(&mut world);
    assert!(world.raid_words().unwrap().ends_with(" отбит"));
    // Две рыбки за налёт и ещё одна за саму тень.
    assert_eq!((scrap(&world), world.purse.fish), (2, Some(3)));
    // Вернулся к записи перед боем: расписка за этот налёт в кошельке уже лежит.
    let mut again = before;
    again.purse = world.purse.clone();
    win(&mut again);
    assert_eq!((scrap(&again), again.purse.fish), (2, Some(4)));

    // В полный рюкзак лом не влез и ждёт у лап.
    let mut world = yard();
    world.hero.teleport(place(-3));
    world.bag.slots.fill(Stack::new(Item::STONE, 99));
    until(&mut world, gnaws);
    win(&mut world);
    let lying = world.drops.list.iter().map(|drop| drop.stack);
    let lying = lying.filter(|stack| stack.item == Item::SCRAP);
    assert_eq!(lying.map(|stack| stack.count).sum::<u32>(), 2);
}

/// Налёт зовёт помятое по имени, пока оно стоит помятым: починил или унёс — о налёте больше ни слова.
#[test]
fn a_raid_names_the_ruin_until_it_is_mended() {
    let ruined = || {
        let mut world = yard();
        world.build(Machine::SporeBed, at(6)).unwrap();
        until(&mut world, gnaws);
        let words = over(&mut world);
        assert!(words.ends_with(". Почини: споровая грядка"), "{words}");
        let bed = world.building_at(at(6)).unwrap();
        (world, bed)
    };
    let (mut world, bed) = ruined();
    live(&mut world, 8.1);
    let advice = "Почини: споровая грядка. Возьми в лапу камень или хлам";
    assert_eq!(world.raid_words().as_deref(), Some(advice));
    let paw = world.bag.selected;
    world.bag.slots[paw] = Stack::new(Item::STONE, 1);
    assert!(world.repair_held(bed));
    assert_eq!(world.raid_words(), None, "починил");

    let (mut world, bed) = ruined();
    world.hero.teleport(place(5));
    world.pick_up(bed).unwrap();
    assert_eq!(world.raid_words(), None, "унёс");
    live(&mut world, 8.1);
    assert_eq!(
        (world.raid.stage, world.raid_words()),
        (RaidStage::Quiet, None)
    );
}

/// В «Записи прогона» видно и сам налёт, и дошли ли потом лапы до помятого.
#[test]
fn the_record_tells_a_raid_and_what_became_of_the_ruin() {
    let told = |world: &mut GameWorld, record: &mut Record, seconds: f64| {
        for _ in 0..(seconds / STEP).round() as usize {
            live(world, STEP);
            record.step(world, &Sight::default());
        }
        let lines = record.take_lines().into_iter();
        let words = lines.map(|line| line.split(" | ").nth(1).unwrap().replace(" |", ""));
        words.collect::<Vec<_>>()
    };
    let raided = || {
        let mut world = yard();
        let mut record = Record::new(&mut world);
        let words = told(&mut world, &mut record, 75.0);
        let raid = [
            "налёт 1: предупреждение",
            "налёт 1: идёт",
            "налёт 1 — помято: сундук",
        ];
        assert_eq!(words, raid);
        let ruin = world.building_at(at(0)).unwrap();
        (world, record, ruin)
    };

    let (mut world, mut record, ruin) = raided();
    let paw = world.bag.selected;
    world.bag.slots[paw] = Stack::new(Item::STONE, 1);
    assert!(world.repair_held(ruin));
    let words = told(&mut world, &mut record, 2.0);
    assert_eq!(words, ["— починено после налёта: сундук"]);

    let (mut world, mut record, ruin) = raided();
    world.hero.teleport(place(1));
    world.pick_up(ruin).unwrap();
    let words = told(&mut world, &mut record, 2.0);
    let removed = [
        "впервые в лапах: Сундук",
        "— помятое налётом убрано: сундук",
    ];
    assert_eq!(words, removed);
}

/// Правая кнопка и палец чинят помятую и по ней самой, и по облачку с камнем и молотком над ней.
#[test]
fn a_ruin_is_mended_by_a_tap_on_it_or_on_its_cloud() {
    let mut world = yard();
    let (ruin, spot) = (at(0), place(0));
    let cloud = spot.offset(0.0, -21.0);
    let i = world.building_at(ruin).unwrap();
    world.halt(i);
    world.hero.teleport(place(1));
    let paw = world.bag.selected;
    let hold = |world: &mut GameWorld, item| world.bag.slots[paw] = Stack::new(item, 9);
    // Сначала — правая кнопка, потом палец с киркой: по самой постройке и по облачку.
    let taps = |world: &GameWorld| {
        [true, false].map(|placing| [spot, cloud].map(|point| world.tap(point, placing)))
    };
    // Пустой лапой сундук открывают, а у облачка сначала берут камень.
    let arm = Some(Tap::Arm(ruin));
    assert_eq!(taps(&world), [[Some(Tap::Use), arm]; 2]);
    // Блок встаёт и туда, где облачко.
    hold(&mut world, Item::LAMP);
    let [[_, placed], [_, tapped]] = taps(&world);
    assert_eq!((placed, tapped), (None, arm));

    hold(&mut world, Item::STONE);
    let mend = Some(Tap::Mend(ruin));
    assert_eq!(taps(&world), [[mend; 2]; 2]);
    // Блок под облачком кирка копает.
    world.set_tile(ruin.x, ruin.y - 1, Tile::STEEL.0);
    assert_eq!(taps(&world), [[mend; 2], [mend, None]]);
    world.set_tile(ruin.x, ruin.y - 1, Tile::AIR.0);
    world.hero.teleport(place(4));
    assert_eq!(taps(&world), [[Some(Tap::Far); 2]; 2]);

    world.hero.teleport(place(1));
    assert_eq!(world.touch(ruin, true), Some(Reply::Repaired(ruin)));
    assert!(!is_broken(&world, 0));
    assert_eq!(taps(&world), [[mend, None]; 2], "облачка больше нет");
}

/// Надкушенную горелку камнем чинят, а не крутят, но только рядом: издали её крутят, как целую.
#[test]
fn a_worn_burner_is_mended_beside_and_turned_from_afar() {
    let mut world = yard();
    world.build(Machine::Burner, at(4)).unwrap();
    let burner = world.building_at(at(4)).unwrap();
    world.damage(burner, 30.0, 1.0);
    world.hero.teleport(place(5));
    let taps = |world: &GameWorld| [true, false].map(|placing| world.tap(place(4), placing));
    assert_eq!(taps(&world), [None, Some(Tap::Use)], "пустой лапой крутят");
    let paw = world.bag.selected;
    world.bag.slots[paw] = Stack::new(Item::SCRAP, 1);
    assert_eq!(taps(&world), [Some(Tap::Mend(at(4))); 2]);
    world.hero.teleport(place(9));
    assert_eq!(taps(&world), [None; 2]);
}

#[test]
fn a_ruin_calls_no_more_shades_until_it_is_mended() {
    let mut world = yard();
    let chest = world.building_at(at(0)).unwrap();
    world.halt(chest);
    live(&mut world, 1.0);
    assert_eq!(world.raid.stage, RaidStage::Quiet);
    // Починил ночью — тени придут только следующей.
    world.buildings[chest].broken = false;
    live(&mut world, 1.0);
    assert_eq!(world.raid.stage, RaidStage::Quiet);
    world.clock.day += 1;
    live(&mut world, STEP);
    assert_eq!(world.raid.stage, RaidStage::Warned);
}

#[test]
fn the_shade_turns_when_its_prey_is_carried_away() {
    let mut world = yard();
    chest(&mut world, 12);
    until(&mut world, gnaws);
    assert_eq!(world.raid.target, Some(at(0)));
    let first = world.building_at(at(0)).unwrap();
    world.hero.teleport(place(1));
    world.pick_up(first).unwrap();
    live(&mut world, 2.0 * STEP);
    assert_eq!(world.raid.target, Some(at(12)));
    assert!(!gnaws(&world));
    until(&mut world, gnaws);

    // Унесли и последнее: налёт кончился ничем.
    let second = world.building_at(at(12)).unwrap();
    world.pick_up(second).unwrap();
    live(&mut world, STEP);
    assert!(world.raid_words().unwrap().ends_with(" не дошёл"));
    assert!(world.phantoms.is_empty() && world.purse.fish == Some(0));
}

#[test]
fn moving_the_mark_does_not_move_the_raid() {
    let mut world = yard();
    chest(&mut world, 40);
    until(&mut world, |world| world.raid.stage == RaidStage::On);
    assert_eq!(mark(&mut world, 40), Some(Notice::Marked));
    assert_eq!(world.base_mark(), at(40));
    // Прежней цели нет, а рядом с прежней меткой ломать больше нечего.
    let first = world.building_at(at(0)).unwrap();
    world.pick_up(first).unwrap();
    live(&mut world, STEP);
    assert_eq!(world.raid.stage, RaidStage::Over);
    live(&mut world, 9.0);
    world.clock.day += 1;
    live(&mut world, STEP);
    assert_eq!(world.raid.target, Some(at(40)));
}

#[test]
fn only_an_own_chest_becomes_the_mark() {
    let mut world = yard();
    assert_eq!(mark(&mut world, 0), Some(Notice::Unmarked(Marking::Here)));
    let marking = |world: &mut GameWorld, cell| {
        world.open_bag(Some(cell));
        world.marking()
    };
    let camp = world.camp_chest().unwrap();
    assert_eq!(marking(&mut world, camp), Some(Marking::Camp));
    chest(&mut world, 5);
    assert_eq!(marking(&mut world, at(5)), Some(Marking::Ready));
    let i = world.building_at(at(5)).unwrap();
    world.buildings[i].chest.as_mut().unwrap().owner = Some(7);
    assert_eq!(marking(&mut world, at(5)), Some(Marking::Foreign));
    world.build(Machine::Burner, at(8)).unwrap();
    assert_eq!(marking(&mut world, at(8)), None);

    // Сундук убрали — метка снова в лагере.
    world.close_bag();
    let first = world.building_at(at(0)).unwrap();
    world.pick_up(first).unwrap();
    assert_eq!(world.base_mark(), world.land.camp);
    assert_eq!(reopen(&world).marked_chest(), None);
}

#[test]
fn a_raid_goes_on_after_loading() {
    let mut world = yard();
    let unit = |world: &GameWorld| {
        let file = world.save();
        file.get("threat")
            .unwrap()
            .get("raid_unit")
            .unwrap()
            .clone()
    };
    until(&mut world, |world| world.raid.stage == RaidStage::On);
    let mut waiting = reopen(&world);
    assert!(waiting.ear.hums().len() == 1 && unit(&waiting) == unit(&world));
    live(&mut waiting, 2.1);
    assert!(waiting.phantoms.len() == 1 && waiting.ear.hums().is_empty());

    until(&mut world, gnaws);
    live(&mut world, 3.0);
    let mut world = reopen(&world);
    let left = 8.0 - unit(&world).float("gnaw", 0.0);
    assert!(world.phantoms[0].is_raider() && left < 5.1);
    live(&mut world, left - 0.1);
    assert!(!is_broken(&world, 0));
    live(&mut world, 0.2);
    assert!(is_broken(&world, 0));

    // Совет в файле уже готов, и заново его не составляют: прежние версии писали его иначе.
    let note = |file: &Variant| file.get("game").unwrap().text("raid_note", "").to_owned();
    let mut file = world.save();
    assert_eq!(note(&file), MEND);
    let old = "Налёт с востока: чини камнем или хламом. Дальше: чини камнем.";
    file.get_mut("game").unwrap().set("raid_note", old);
    let mut world = GameWorld::open(LegacySave { data: file }, PLAYER).unwrap();
    assert!(world.raid_words().unwrap().ends_with(". Почини: сундук"));
    live(&mut world, 9.0);
    assert_eq!(
        (world.raid.stage, note(&world.save())),
        (RaidStage::Quiet, old.to_owned())
    );

    // В прежних файлах тень налёта стояла в общем составе ночи.
    let mut world = yard();
    until(&mut world, |world| world.raid.stage == RaidStage::On);
    let mut file = world.save();
    let night = file.get_mut("threat").unwrap();
    night.set_or_drop("raid_unit", None::<Variant>);
    night.set("roster", Variant::from_iter(["shade", "echo", "echo"]));
    let world = GameWorld::open(LegacySave { data: file }, PLAYER).unwrap();
    assert_eq!(
        (world.night.roster.len(), world.night.pending.len()),
        (2, 1)
    );
}

/// Сундук меткой не сделан, и котик живёт далеко от лагеря: совет смотрит туда, где он строит.
#[test]
fn advice_looks_at_the_home_of_the_cat() {
    let advice = |bed: Option<i32>| {
        let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
        for x in HOME - 60..=HOME + 60 {
            for y in 0..FLOOR {
                world.set_tile(x, y, Tile::AIR.0);
            }
            world.set_tile(x, FLOOR, Tile::STEEL.0);
        }
        world.hero.teleport(place(-55));
        (world.clock.day, world.clock.time) = (3, 0.7);
        chest(&mut world, 0);
        house(&mut world, Tile::ROOM_PANEL, Tile::DOOR_OPEN);
        if let Some(right) = bed {
            world.build(Machine::SporeBed, at(right)).unwrap();
        }
        until(&mut world, |world| !world.phantoms.is_empty());
        world.phantoms.clear();
        assert!(over(&mut world).ends_with(" не дошёл"));
        live(&mut world, 9.0);
        world.raid_words().unwrap()
    };
    let room = "Дальше: закрой комнату дверью. Или поставь сундук у выхода.";
    assert!(advice(Some(2)).ends_with(room));
    assert!(advice(Some(55)).ends_with("Дальше: поставь грядку. Или закрой комнату."));
    assert!(advice(None).ends_with("Дальше: поставь грядку. Или закрой комнату."));
}
