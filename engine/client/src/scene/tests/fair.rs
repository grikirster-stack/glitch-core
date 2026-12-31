//! Ярмарка соседей в клиенте: вывеска, чужой сундук, подсмотренная схема и выбор для нового мира.
use super::*;
use crate::atlas::Page;
use mur_glitch_core::{
    body::center,
    canvas::Canvas,
    godot::Variant,
    scheme::PAGES,
    world::{
        save::{decode, encode},
        work::Deal,
        Bot, FairAct, FairRule, Work,
    },
};

/// Котик враждует с Ириской: рассвет прошёл, и на её копилке уже замок. Флажков у него двенадцать.
fn feud(device: Device) -> Scene {
    let player = worlds::player(&Profile::read(&ConfigFile::default()), device);
    let mut world = GameWorld::new(4242, Biome::Meadow, player);
    (world.clock.day, world.clock.time) = (2, 0.2);
    world.set_fair_rule(FairRule::Fair);
    world.make_deal(Deal::Fair(FairAct::Join)).unwrap().unwrap();
    let mut file = decode(&encode(&world.save())).unwrap();
    let fair = file.data.get_mut("game").unwrap().get_mut("neighbor_fair");
    let Some(Variant::Array(yards)) = fair.unwrap().get_mut("yards") else {
        panic!("дворов нет")
    };
    for (key, value) in [("phase", 4), ("target", 2), ("flags", 12)] {
        yards[2].set(key, value);
    }
    let mut world = GameWorld::open(file, player).unwrap();
    world.clock.time = 0.0399;
    while world.clock.day == 2 {
        world.play(Input::default());
    }
    let mut scene = Scene::new(Rc::new(Gallery::new()), world, Look(0), None);
    scene.fit(STAGE, device);
    scene
}

/// Встать у этой клетки и навести на неё курсор.
fn stand_at(scene: &mut Scene, cell: Cell) {
    let middle = center((cell.x, cell.y));
    scene.world.hero.teleport(middle);
    scene.settle();
    let (left, top) = scene.corner();
    scene.pointer = (middle.x as i32 - left, middle.y as i32 - top);
}

#[test]
fn e_opens_the_book_on_the_scheme_of_the_neighbor() {
    let mut scene = feud(Device::Keys);
    let world = &scene.world;
    let mut parts = world.buildings.iter().map(|building| building.cell);
    let part = parts.find(|&cell| world.neighbor_scheme(cell).is_some());
    stand_at(&mut scene, part.expect("замок у копилки"));
    let page = scene.world.neighbor_scheme(part.unwrap()).unwrap();
    let title = PAGES[page].title;
    let (words, _) = scene.plate_words().unwrap();
    assert!(
        words
            .concat()
            .contains(&format!("E - подсмотреть схему «{title}»")),
        "{words:?}"
    );
    scene.step(|action| action == Action::Use, Press::default());
    assert!(scene.has_window());
    assert_eq!(scene.scheme_page, SchemePage::Ready(page));
}

#[test]
fn the_neighbors_chest_opens_but_gives_nothing() {
    for device in [Device::Keys, Device::Touch] {
        let mut scene = feud(device);
        let hers = |world: &GameWorld, cell: Cell| world.yard_at(cell) == Some(Bot::Merchant);
        let chest = (0..scene.world.buildings.len()).find(|&i| {
            let building = &scene.world.buildings[i];
            building.kind == Machine::Chest && hers(&scene.world, building.cell)
        });
        let chest = chest.expect("у Ириски есть сундук");
        let slots = &mut scene.world.buildings[chest].chest.as_mut().unwrap().slots;
        slots[0] = Stack::new(Item::APPLE, 3);
        let cell = scene.world.buildings[chest].cell;
        stand_at(&mut scene, cell);
        let bag = scene.world.bag.clone();
        scene.open_window(Some(cell));
        assert!(scene.world.opens_foreign());
        scene.shot();
        scene.ask(Command::EmptyChest);
        assert!(scene.world.bag == bag);
        assert_eq!(scene.world.buildings[chest].count_of(Item::APPLE), 3);
    }
}

#[test]
fn signs_name_the_yards_and_count_the_wins_the_pennants_cannot_show() {
    let mut scene = feud(Device::Keys);
    let world = &mut scene.world;
    let words = |world: &GameWorld, i: usize| {
        let mut sketch = Canvas::default();
        super::super::fair::draw_words(&mut sketch, crate::tr::Lang::default(), world, i);
        sketch.list.len()
    };
    for bot in Bot::ALL {
        let bank = world.yard_cell(bot).unwrap();
        assert!(
            words(world, world.building_at(bank).unwrap()) > 0,
            "{bot:?}"
        );
    }
    let (x, y) = cell_of(world.hero.position);
    let cell = (1..30)
        .map(|right| Cell { x: x + right, y })
        .find(|&cell| world.build(Machine::Pail, cell).is_ok());
    let bank = world.building_at(cell.unwrap()).unwrap();
    assert_eq!(world.fair.flags_of(0), 12);
    assert!(words(world, bank) > 0, "двенадцать флажков не помещаются");
}

/// Сосед подослал тень: её шарф и имя над ней видно и в темноте.
#[test]
fn the_scarf_and_the_name_of_a_spy_glow_at_night() {
    let mut scene = feud(Device::Keys);
    let world = &mut scene.world;
    world.explored.fill(1);
    (world.clock.day, world.clock.time) = (9, 0.66);
    let camp = world.land.camp;
    let spot = (4..40).find_map(|right| {
        let x = camp.x + right;
        let y = i32::from(world.land.surface[x as usize]) - 1;
        world.build(Machine::Pail, Cell { x, y }).ok()?;
        world.building_at(Cell { x, y })
    });
    let Work::Pail(pail) = &mut world.buildings[spot.unwrap()].work else {
        panic!("это копилка")
    };
    pail.fish = 10;
    let spy = (0..90 * 60).find_map(|_| {
        world.hero.hp = world.traits.max_hp;
        world.play(Input::default());
        let shade = world.phantoms.iter().find(|shade| shade.is_spy())?;
        Some(shade.position)
    });
    world
        .hero
        .teleport(spy.expect("сосед подослал тень").offset(150., -40.));
    live(&mut scene, 0.3); // Туман расходится, когда мир ожил.
    let scarf = 0xff00_0000 | crate::atlas::ink(Bot::Merchant.scarf());
    let lit = scene.shot().into_iter().filter(|&dot| dot == scarf);
    assert!(lit.count() > 60);
}

#[test]
fn a_new_world_has_the_fair_only_if_the_player_wants_it() {
    let dir = std::env::temp_dir().join(format!("mur-fair-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    app.gallery = Some(Rc::new(Gallery::new()));
    for wanted in [true, false] {
        app.page = Some(Page::new(4242, Biome::Meadow));
        assert!(app.offers_rules());
        if app.fair != wanted {
            app.key(Action::Journal, true);
            app.key(Action::Journal, false);
        }
        app.key(Action::Enter, true);
        let scene = app.scene.take().expect("мир открылся");
        assert_eq!((app.fair, scene.world.has_fair()), (wanted, wanted));
        app.key(Action::Enter, false);
    }

    // Чем закрылась смена, помнит профиль, и новый мир её не забудет.
    app.scene = Some(Box::new(feud(Device::Keys)));
    let scene = app.scene.as_mut().unwrap();
    scene.world.clock.time = 0.0399;
    let day = scene.world.clock.day;
    while scene.world.clock.day == day {
        scene.world.play(Input::default());
    }
    let shifts = scene.world.fair.first.clone();
    assert!(shifts.is_new);
    app.keep_shifts();
    app.settle();
    let saved = worlds::profile(&app.worlds, None);
    assert_eq!(saved.shifts.save(), shifts.save());
    std::fs::remove_dir_all(dir).unwrap();
}
