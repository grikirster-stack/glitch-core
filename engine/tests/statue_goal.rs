//! Напоминание о памятнике поверх сбора груза (FarmGoal.early, сценарий cat_statue).
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{Card, GameWorld, Input, Notice, Player, Purse, Reply, StatueReply, Work},
    worldgen::Cell,
};

const AT: Cell = Cell { x: 82, y: 39 };
const BUILD: &str = "Рыбок хватает на памятник";
const CAST: &str = "Памятник тебе";

fn yard(fish: i64) -> GameWorld {
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let mut w = GameWorld::new(4242, Biome::Meadow, player);
    w.give_kit();
    w.bag.slots.fill(Stack::EMPTY);
    for x in 75..105 {
        for y in 35..40 {
            w.set_tile(x, y, Tile::AIR.0);
        }
        w.set_tile(x, 40, Tile::DIRT.0);
    }
    w.build(Machine::Storage, Cell { x: 100, y: 39 }).unwrap();
    w.build(Machine::Chest, Cell { x: 101, y: 39 }).unwrap();
    w.hero.position = center((80, 39)).offset(0., -3.);
    let purse = Purse {
        fish: Some(fish),
        ..Purse::default()
    };
    w.take_purse(purse, 7);
    (w.clock.day, w.clock.time) = (2, 0.3);
    for _ in 0..30 {
        w.play(Input::default());
    }
    w.clock.seconds = 1.;
    w
}

fn after(w: &mut GameWorld, seconds: f64) -> Card {
    w.clock.seconds += seconds;
    w.now(false).unwrap()
}

fn quiet(card: Card) {
    assert!(card.title != BUILD && card.title != CAST, "{card:?}");
}

#[test]
fn the_minute_starts_only_with_an_unlocked_recipe_and_twice_the_price() {
    let mut w = yard(79);
    assert_eq!(after(&mut w, 0.).title, "Котолёт → «Снег»");
    quiet(after(&mut w, 60.));
    w.bag.seen = Default::default();
    w.purse.fish = Some(80);
    quiet(after(&mut w, 60.));
    w.bag.seen.insert(Item::COPPER_INGOT);
    quiet(after(&mut w, 0.));
    quiet(after(&mut w, 59.));
    w.clock.time = 0.9;
    quiet(after(&mut w, 1.));
    w.clock.time = 0.3;
    let grass = i32::from(w.land.surface[80]);
    w.hero.position = center((80, grass + 7));
    quiet(after(&mut w, 0.));
    w.hero.position = center((80, grass + 6));
    let card = w.now(true).unwrap();
    assert_eq!(card.title, BUILD);
    assert_eq!((card.aim, card.need), (Some(Item::STATUE), 8));
    assert_eq!(card.text, "Накопай камня");
    w.purse.fish = Some(40);
    assert_eq!(after(&mut w, 1.).title, BUILD);
    w.purse.fish = Some(39);
    quiet(after(&mut w, 1.));
}

#[test]
fn each_step_from_stone_to_rainbow_restarts_the_minute() {
    let mut w = yard(580);
    quiet(after(&mut w, 0.));
    assert_eq!(after(&mut w, 60.).text, "Накопай камня");
    let give = |w: &mut GameWorld, item, count| {
        assert!(w.bag.add(&w.catalog, Stack::new(item, count)).is_empty());
    };
    give(&mut w, Item::STONE, 8);
    let ore = after(&mut w, 55.);
    assert_eq!(ore.text, "Добудь медную руду");
    assert_eq!(ore.need, 4);
    give(&mut w, Item::COPPER_INGOT, 2);
    let make = after(&mut w, 55.);
    assert_eq!(make.text, "Сделай памятник");
    assert_eq!(make.make, Some(Item::STATUE));
    let lines = w.book().listed(&w.catalog, None);
    let recipe = lines
        .into_iter()
        .find(|line| line.output(&w.catalog).0 == Item::STATUE);
    w.craft(recipe.unwrap()).unwrap();
    assert_eq!(after(&mut w, 55.).text, "Поставь памятник у базы");
    // Метку передвинули через рюкзак. Карточка меняет цель до записи мира.
    let chest = Cell { x: 79, y: 39 };
    w.build(Machine::Chest, chest).unwrap();
    w.open_bag(Some(chest));
    assert_eq!(w.mark_base(), Some(Notice::Marked));
    w.close_bag();
    let put = w.now(true).unwrap();
    assert_eq!(put.text, "Поставь памятник у базы");
    assert_eq!(put.at, Some(center((chest.x + 1, chest.y))));
    w.bag.hold(Item::STATUE);
    w.build_held(AT).unwrap();
    let i = w.building_at(AT).unwrap();
    for (level, price, text) in [
        (1, 40, "Отлей памятник"),
        (2, 80, "Перелей памятник в серебро"),
        (3, 150, "Перелей памятник в золото"),
        (4, 300, "Сделай памятник радужным"),
    ] {
        w.tick_statues(55.);
        let next = after(&mut w, 55.);
        assert_eq!(next.title, CAST);
        assert_eq!(next.text, text);
        assert_eq!(next.at, Some(center((AT.x, AT.y))));
        assert_eq!(next.icon, Item::STATUE);
        // Карточка ведёт к своему памятнику. В Godot «Сделай…» открывало рецепт второго.
        assert_eq!(next.make, None);
        w.bell_only = true;
        let rainbow = (level == 4).then_some(Item::STATUE);
        assert_eq!(w.now(true).unwrap().make, rainbow);
        w.bell_only = false;
        let fish = w.purse.fish.unwrap();
        let detail = format!("Стоит {price}, а в кошельке у тебя {fish}. Снимешь — рыбки вернутся");
        assert_eq!(next.detail, detail);
        assert_eq!(
            w.touch(AT, true),
            Some(Reply::Statue(i, StatueReply::Cast(level)))
        );
        assert_eq!(w.touch(AT, false), None);
    }
    assert_eq!(w.purse.fish, Some(10));
    w.purse.fish = Some(1000);
    quiet(after(&mut w, 0.));
    w.clock.day += 1;
    quiet(after(&mut w, 0.));
    quiet(after(&mut w, 60.));
}

#[test]
fn a_stalled_invitation_expires_and_returns_on_only_two_more_days() {
    let mut w = yard(354);
    for day in 2..=5 {
        w.clock.day = day;
        // Груз понемногу растёт, чтобы не включалась обычная очередь хозяйства.
        w.bag.slots[0] = Stack::new(Item::LOG, day as u32);
        quiet(after(&mut w, 0.));
        let card = after(&mut w, 60.);
        if day == 5 {
            quiet(card);
            break;
        }
        assert_eq!(card.title, BUILD);
        assert_eq!(after(&mut w, 59.).title, BUILD);
        quiet(after(&mut w, 1.));
        quiet(after(&mut w, 0.));
        quiet(after(&mut w, 60.));
    }
}

#[test]
fn the_first_unfinished_statue_of_our_own_sets_the_price_and_destination() {
    let mut w = yard(159);
    for (x, owner, level) in [(77, 12, 0), (78, 0, 4), (86, 0, 1), (81, 0, 0)] {
        let cell = Cell { x, y: AT.y };
        w.build(Machine::Statue, cell).unwrap();
        let i = w.building_at(cell).unwrap();
        let Work::Statue(s) = &mut w.buildings[i].work else {
            panic!("памятник не встал")
        };
        (s.owner_uid, s.level) = (owner, level);
    }
    quiet(after(&mut w, 0.));
    quiet(after(&mut w, 60.));
    w.purse.fish = Some(160);
    quiet(after(&mut w, 0.));
    let card = after(&mut w, 60.);
    assert_eq!(card.text, "Перелей памятник в серебро");
    assert_eq!(card.at, Some(center((86, AT.y))));
    // Позвали с запасом. Пока хватает хотя бы на одну ступень, зов остаётся.
    w.purse.fish = Some(80);
    assert_eq!(after(&mut w, 1.).title, CAST);
    w.purse.fish = Some(79);
    quiet(after(&mut w, 1.));
    w.purse.fish = Some(160);
    quiet(after(&mut w, 0.));
    quiet(after(&mut w, 60.));
}
