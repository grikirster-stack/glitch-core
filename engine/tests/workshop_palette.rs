//! Палитра и быстрый ряд редактора карты (EditorPalette, MapEditor).
use mur_glitch_core::{
    art::Style,
    catalog::{Catalog, Item, PackBlock, Tile},
    editor::{
        palette::{Brush, Palette, Sketch, Tool, Tools},
        Camera,
    },
    godot::Variant,
    math::Vec2,
    terrain::Biome,
    world::Clock,
};

fn sketch(id: i64, title: &str) -> Sketch {
    Sketch {
        id,
        title: title.into(),
    }
}

fn palette() -> Palette {
    Palette::new(&Catalog::new(Biome::Meadow), vec![])
}

#[test]
fn album_shows_the_last_copy_first_and_keeps_its_icon_when_empty() {
    let catalog = Catalog::new(Biome::Meadow);
    let old = 1_i64 << 34;
    let pal = Palette::new(&catalog, vec![sketch(old, "Лес"), sketch(7, "Мост")]);
    let album = pal.tabs().last().unwrap();
    assert_eq!(album.id, "sketches");
    assert_eq!(album.brushes, [Brush::Sketch(7), Brush::Sketch(old)]);
    assert_eq!(pal.name(&catalog, Brush::Sketch(old)), "Набросок «Лес»");
    assert_eq!(
        pal.from_pair(&Brush::Sketch(old).pair()),
        Some(Brush::Sketch(old))
    );

    let empty = Palette::new(&catalog, vec![]);
    let tab = empty.tabs().last().unwrap();
    assert_eq!(tab.id, album.id);
    assert!(tab.brushes.is_empty());
    assert_eq!(tab.icon, Brush::Sketch(0));
    assert_eq!(empty.name(&catalog, tab.icon), "Наброски");
    assert!(!empty.valid(tab.icon));
}

#[test]
fn removing_a_sketch_empties_only_its_slot_on_selection_or_reload() {
    let catalog = Catalog::new(Biome::Meadow);
    let before = Palette::new(&catalog, vec![sketch(3, "Дом"), sketch(4, "Лес")]);
    let mut tools = Tools::open(&before, &Variant::Nil);
    tools.set_tool(Tool::Area as i64);
    tools.pick(&before, Brush::Sketch(3));
    assert_eq!(tools.tool(), Tool::Brush);
    tools.select(&before, 1);
    tools.pick(&before, Brush::Sketch(4));
    let mut saved = Variant::Nil;
    tools.write(&mut saved);

    let after = Palette::new(&catalog, vec![sketch(4, "Роща")]);
    let reopened = Tools::open(&after, &saved);
    assert_eq!(reopened.quick()[0], None);
    assert_eq!(reopened.brush(), Some(Brush::Sketch(4)));
    assert_eq!(after.name(&catalog, Brush::Sketch(4)), "Набросок «Роща»");
    tools.set_tool(Tool::Hand as i64);
    tools.select(&after, 0);
    assert_eq!(tools.tool(), Tool::Hand);
    assert_eq!(tools.quick(), reopened.quick());
    tools.set_tool(Tool::Seed as i64);
    tools.select(&after, 1);
    assert_eq!(tools.tool(), Tool::Brush);
}

#[test]
fn saved_hidden_tiles_still_work_but_invalid_pairs_cannot_replace_the_brush() {
    let pal = palette();
    let mut tools = Tools::open(&pal, &Variant::Nil);
    for tile in [Tile::DOOR_OPEN, Tile::TERMINAL, Tile::CUSTOM_0] {
        let brush = Brush::Tile(tile);
        assert!(pal.tab_of(brush).is_none());
        assert_eq!(pal.from_pair(&brush.pair()), Some(brush));
        tools.pick(&pal, brush);
        assert_eq!(tools.brush(), Some(brush));
    }
    tools.set_tool(Tool::Eraser as i64);
    for brush in [
        Brush::Tile(Tile::AIR),
        Brush::Item(Item::STONE),
        Brush::Item(Item::LOOT_BAG),
        Brush::SeedDna(Item::WHEAT),
        Brush::Sketch(1),
    ] {
        assert!(!pal.valid(brush));
        assert_eq!(pal.from_pair(&brush.pair()), None);
        tools.pick(&pal, brush);
        assert_eq!(tools.brush(), Some(Brush::Tile(Tile::CUSTOM_0)));
        assert_eq!(tools.tool(), Tool::Eraser);
    }
    // Номер за пределами u8 или u16 не должен стать камнем или сундуком.
    for (kind, id) in [("tile", 257), ("item", 65_557), ("mark", 3)] {
        assert_eq!(
            pal.from_pair(&Variant::Array(vec![kind.into(), id.into()])),
            None
        );
    }
}

#[test]
fn custom_tile_goes_before_the_three_backings_in_its_own_world() {
    let block = PackBlock {
        key: "amber".into(),
        name: "Янтарь".into(),
        solid: true,
        hard: 2.,
        light: 0.3,
        bouncy: false,
        slippery: false,
        style: Style::default(),
        spread: None,
    };
    let catalog = Catalog::with_pack(Biome::Meadow, &[block], &[]);
    let pal = Palette::new(&catalog, vec![]);
    let blocks = &pal
        .tabs()
        .iter()
        .find(|t| t.id == "blocks")
        .unwrap()
        .brushes;
    let tile = Brush::Tile(Tile::CUSTOM_0);
    assert_eq!(pal.name(&catalog, tile), "Янтарь");
    assert!(!blocks.contains(&Brush::Tile(Tile::CUSTOM_1)));
    let back = [Item::SHEATH, Item::PLANK_WALL, Item::BARK_HOLLOW].map(Brush::Item);
    assert!(blocks.ends_with(&[tile, back[0], back[1], back[2]]));
    assert_eq!(back.map(|b| b.sheath(&catalog)), [1, 2, 3]);
}

#[test]
fn only_an_empty_list_restores_the_starter_row() {
    let pal = palette();
    let mut saved = Variant::Nil;
    saved.set("quick", Variant::Array(vec![]));
    let starter = Tools::open(&pal, &saved);
    assert_eq!(starter.brush(), Some(Brush::Tile(Tile::STONE)));
    assert_eq!(starter.quick()[8], Some(Brush::Item(Item::CHEST)));
    saved.set(
        "quick",
        vec![Brush::Worker.pair(), Variant::Array(vec![]), Variant::Nil],
    );
    saved.set("sel", 99);
    let mut tools = Tools::open(&pal, &saved);
    assert_eq!(tools.selected(), 8);
    assert_eq!(tools.quick()[0], Some(Brush::Worker));
    assert_eq!(&tools.quick()[1..], &[None; 8]);
    tools.select(&pal, -1);
    tools.select(&pal, 9);
    assert_eq!(tools.selected(), 8);
    tools.write(&mut saved);
    assert_eq!(saved.list("quick").len(), 9);
    assert!(saved.list("quick")[1..]
        .iter()
        .all(|v| matches!(v, Variant::Array(a) if a.is_empty())));
    assert_eq!(Tools::open(&pal, &saved).quick(), tools.quick());
}

#[test]
fn ordinary_and_dna_seeds_have_separate_slots_and_reuse_the_first_match() {
    let pal = palette();
    let plain = Brush::Item(Item::SEED_APPLE);
    let dna = Brush::SeedDna(Item::SEED_APPLE);
    let mut saved = Variant::Nil;
    saved.set("quick", vec![plain.pair(), plain.pair()]);
    let mut tools = Tools::open(&pal, &saved);
    tools.select(&pal, 2);
    tools.set_tool(Tool::Seed as i64);
    tools.pick(&pal, dna);
    assert_eq!(tools.tool(), Tool::Seed);
    assert_eq!(tools.quick()[2], Some(dna));
    tools.set_tool(Tool::Area as i64);
    tools.pick(&pal, plain);
    assert_eq!(tools.selected(), 0);
    assert_eq!(tools.tool(), Tool::Area);
    tools.set_tool(Tool::Eraser as i64);
    tools.pick(&pal, dna);
    assert_eq!(tools.selected(), 2);
    assert_eq!(tools.tool(), Tool::Brush);
}

#[test]
fn sizes_round_ties_down_and_each_tool_keeps_its_own_size() {
    let pal = palette();
    let mut saved = Variant::Nil;
    saved.set("sizes", vec![Variant::Int(9)]);
    saved.set("tool", -5);
    saved.set("density", 8);
    let mut tools = Tools::open(&pal, &saved);
    assert_eq!(tools.tool(), Tool::Brush);
    assert_eq!(tools.size(), 1);
    tools.set_tool(Tool::Seed as i64);
    assert_eq!((tools.size(), tools.density()), (7, 2));
    tools.set_tool(Tool::Seed as i64);
    assert_eq!(tools.density(), 0);
    tools.step_density();
    assert_eq!(tools.density(), 1);

    saved.set(
        "sizes",
        Variant::Array([2, 4, 6, 8, 30].map(Variant::Int).to_vec()),
    );
    let mut tools = Tools::open(&pal, &saved);
    for tool in 0..5 {
        tools.set_tool(tool);
        assert_eq!(tools.size(), 2 * tool + 1);
    }
    tools.set_tool(-1);
    tools.step_size(30);
    assert_eq!(tools.size(), 9);
    tools.set_tool(20);
    tools.step_size(-30);
    assert_eq!(tools.size(), 1);
    tools.set_tool(Tool::Brush as i64);
    assert_eq!(tools.size(), 9);
}

#[test]
fn tools_and_camera_share_one_editor_dictionary_without_losing_other_fields() {
    let pal = palette();
    let mut saved = Variant::Nil;
    saved.set("extra", Variant::PackedByteArray(vec![7, 8, 9]));
    let size = Vec2::new(1280., 720.);
    let center = Vec2::new(4895.125, 753.75);
    let mut camera = Camera::open(size, center, &saved, &mut Clock::default());
    camera.zoom_by(2., None);
    camera.write(&mut saved);
    let mut tools = Tools::open(&pal, &saved);
    tools.select(&pal, 5);
    tools.pick(&pal, Brush::Start);
    tools.step_size(2);
    tools.write(&mut saved);
    let mut decoded = Variant::decode(&saved.encode()).unwrap();
    let reopened = Camera::open(size, Vec2::default(), &decoded, &mut Clock::default());
    assert_eq!(reopened.center(), center);
    assert_eq!(reopened.zoom(), camera.target());
    reopened.write(&mut decoded);
    let tools = Tools::open(&pal, &decoded);
    assert_eq!(
        (tools.selected(), tools.brush(), tools.size()),
        (5, Some(Brush::Start), 5)
    );
    assert_eq!(
        decoded.get("extra"),
        Some(&Variant::PackedByteArray(vec![7, 8, 9]))
    );
}
