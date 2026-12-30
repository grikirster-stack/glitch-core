//! Каталог глазами игрока. Полную сверку с Godot делает examples/verify_catalog.rs.
use mur_glitch_core::{
    art::{Pattern, Style},
    catalog::{
        balance, pick_speed, Catalog, Item, Known, Machine, PackBlock, Place, Recipe, Reveal, Rgba,
        Slope, Tile,
    },
    terrain::Biome,
};

fn names(world: &Catalog, known: &Known) -> Vec<String> {
    let open = world.recipes().iter().filter(|r| world.unlocked(r, known));
    open.map(|r| world.item_name(r.out).to_string()).collect()
}

fn finds(items: &[Item]) -> Known {
    Known {
        seen: items.iter().copied().collect(),
        ..Known::default()
    }
}

#[test]
fn first_finds_open_recipes_step_by_step() {
    // recipe_reveal.gd: песок открывает стекло, руда — слиток, слиток — удочку и кирку.
    let world = Catalog::new(Biome::Meadow);
    assert_eq!(names(&world, &Known::default()), ["Доска склада"]);

    let sand = finds(&[Item::SAND]);
    assert_eq!(names(&world, &sand), ["Стекло", "Доска склада"]);
    let told: Vec<_> = world.opened_by(Item::SAND, &sand).collect();
    assert_eq!(told.len(), 1);
    assert_eq!(world.recipes()[told[0]].out, Item::GLASS);

    let ingot = names(&world, &finds(&[Item::COPPER_INGOT]));
    for name in ["Удочка", "Ведро", "Медная кирка", "Котёл", "Памятник"]
    {
        assert!(ingot.iter().any(|open| open == name), "{name}");
    }
    assert!(!ingot.iter().any(|open| open == "Железная кирка"));
}

#[test]
fn blueprint_items_wait_for_the_terminal() {
    let world = Catalog::new(Biome::Meadow);
    let mixer = world.recipe_for(Item::MIXER).unwrap();
    let mut known = finds(&[Item::COPPER_INGOT, Item::GLASS, Item::MIXER]);
    assert!(!world.unlocked(mixer, &known));
    known.blueprints.insert(Item::MIXER);
    assert!(world.unlocked(mixer, &known));

    // Урожай грядки открывает пресс без чертежа, но только в свободной игре.
    let press = world.recipe_for(Item::PRESS).unwrap();
    let mut harvest = finds(&[Item::SPORE_FIBER]);
    assert!(world.unlocked(press, &harvest));
    harvest.in_mission = true;
    assert!(!world.unlocked(press, &harvest));
}

#[test]
fn snow_land_changes_names_drops_and_recipes() {
    let meadow = Catalog::new(Biome::Meadow);
    let snow = Catalog::new(Biome::Snow);
    assert_eq!(meadow.tile_name(Tile::GRASS), "Лишайник");
    assert_eq!(snow.tile_name(Tile::GRASS), "Снег");
    assert_eq!(meadow.drop(Tile::GRASS), Item::CLAY);
    assert_eq!(snow.drop(Tile::GRASS), Item::SNOW);
    assert_eq!(snow.drop(Tile::DIRT), Item::CLAY);
    let sled = |world: &Catalog| {
        let recipe = world.recipe_for(Item::SLED).unwrap();
        world.unlocked(recipe, &Known::default())
    };
    assert!(sled(&snow) && !sled(&meadow));
}

#[test]
fn shaper_turns_snow_through_every_form_and_back() {
    let world = Catalog::new(Biome::Meadow);
    let mut tile = Tile::SNOW;
    let mut slopes = Vec::new();
    for _ in 0..4 {
        slopes.push(world.tile(tile).slope);
        assert_eq!(world.drop(tile), Item::SNOW);
        tile = world.shape_next(tile).unwrap();
    }
    assert_eq!(tile, Tile::SNOW);
    assert_eq!(
        slopes,
        [Slope::Full, Slope::Right, Slope::Left, Slope::Half]
    );
    assert_eq!(world.shape_next(Tile::STONE), None);
    // На стыке двух горок ◢◣ нет ступеньки.
    assert_eq!(Slope::Right.height(16.), Slope::Left.height(0.));
}

#[test]
fn every_block_and_machine_returns_what_it_was_built_from() {
    let world = Catalog::new(Biome::Meadow);
    for id in 0..Item::COUNT as u16 {
        let item = Item(id);
        match world.item(item).place {
            Place::Tile(tile) => assert_eq!(world.drop(tile), item, "{}", world.item_name(item)),
            Place::Machine(machine) => {
                assert_eq!(machine.item(), Some(item));
                assert_eq!(Machine::from_key(machine.key()), Some(machine));
            }
            _ => (),
        }
    }
    assert_eq!(Machine::KeeperPost.item(), None);
    assert_eq!(Machine::from_key("Drill"), None);
}

#[test]
fn recipes_use_only_living_items() {
    let world = Catalog::new(Biome::Meadow);
    for recipe in world.recipes() {
        let inputs = recipe.inputs().iter().map(|&(item, _)| item);
        for item in inputs.chain([recipe.out]) {
            assert!(!world.item(item).legacy, "{}", world.item_name(item));
        }
        assert!(recipe.amount > 0 && recipe.inputs().iter().all(|&(_, n)| n > 0));
    }
}

#[test]
fn picks_and_rented_gear() {
    assert_eq!(pick_speed(0), 1.);
    let tiers = [
        Item::CLAW_PICK,
        Item::CLAW_PICK_IRON,
        Item::CLAW_PICK_CRYSTAL,
    ]
    .map(Item::pick_tier);
    assert_eq!(tiers, [1, 2, 3]);
    assert!((1..4).all(|tier| pick_speed(tier) > pick_speed(tier - 1)));
    assert_eq!(Item::RENT_SLED.ski_gear(), Some(Item::SLED));
    assert!(Item::RENT_SLED.is_rented() && !Item::SLED.is_rented() && !Item::LOG.is_rented());
}

#[test]
fn server_pack_adds_blocks_and_recipes_to_its_own_world() {
    let style = Style {
        pattern: Pattern::Dots,
        colors: [0xC8_80_40, 0x80_50_20, 0xFF_F0_D0].map(Rgba::opaque),
    };
    let gingerbread = PackBlock {
        key: "gingerbread".to_string(),
        name: "Пряник".to_string(),
        solid: true,
        hard: 2.5,
        light: 0.3,
        bouncy: true,
        slippery: false,
        style,
        spread: None,
    };
    let bake = Recipe::new(Item::CUSTOM_0, 2, &[(Item::WHEAT, 1)], Reveal::Always);
    let world = Catalog::with_pack(Biome::Snow, &[gingerbread], &[bake]);
    let plain = Catalog::new(Biome::Snow);

    let block = world.tile(Tile::CUSTOM_0);
    assert!(block.bouncy && block.hard == 2.5 && block.light == 0.3);
    assert_eq!(world.drop(Tile::CUSTOM_0), Item::CUSTOM_0);
    assert_eq!(world.tile_name(Tile::CUSTOM_0), "Пряник");
    assert_eq!(world.item_name(Item::CUSTOM_0), "Пряник");
    assert_eq!(world.tile_name(Tile::GRASS), "Снег");
    assert_eq!(world.item_name(Item::COAL), "Уголь");
    assert_eq!(world.item(Item::CUSTOM_0).color, style.colors[0]);
    assert_eq!(world.styles()[..2], [style, Style::default()]);
    assert_eq!(plain.styles(), [Style::default(); 8]);
    // Незанятый слот и обычный мир своих блоков не показывают.
    assert!(!world.item(Item::CUSTOM_0).legacy && world.item(Item::CUSTOM_1).legacy);
    assert!(plain.item(Item::CUSTOM_0).legacy);
    // Свой рецепт стоит последним: номера обычных рецептов уходят в сеть.
    assert_eq!(world.recipes().len(), plain.recipes().len() + 1);
    assert_eq!(world.recipes()[..plain.recipes().len()], *plain.recipes());
    assert!(world.unlocked(world.recipe_for(Item::CUSTOM_0).unwrap(), &Known::default()));
}

#[test]
fn unknown_numbers_from_a_newer_save_are_harmless() {
    let world = Catalog::new(Biome::Meadow);
    assert!(!world.tile(Tile(255)).solid);
    assert_eq!(world.drop(Tile(255)), Item::NONE);
    assert_eq!(world.item(Item(9999)).stack, 1);
    let mut known = Known::default();
    assert!(!known.seen.insert(Item(9999)) && !known.seen.contains(Item(9999)));
}

#[test]
fn numbers_keep_every_bit() {
    // Баланс считает в f64: доля, которую Godot печатает с округлением, приходит целиком.
    assert_eq!(
        balance::PLAY_FATIGUE_K,
        balance::DAY_LENGTH / balance::PLAY_CYCLE
    );
    assert_eq!(balance::SKY_LOOT[0].0, Item::IRON_INGOT);
}
