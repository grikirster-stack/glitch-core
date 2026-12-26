//! Декор без Godot: отпечаток сверенных картинок и что меняется, когда игрок копает.
//! Все клетки 16 миров сверяет examples/verify_decor.rs.
use mur_glitch_core::{
    art,
    catalog::Catalog,
    cells::Cells,
    decor::{Decor, Kind, TEXTURES},
    terrain::{tile::*, Biome, HEIGHT, WIDTH},
    view::View,
    worldgen::World,
};

struct Map {
    land: World,
    tiles: Vec<u8>,
    view: View,
}

impl Map {
    fn new(biome: Biome) -> Self {
        let land = World::generate(31337, biome);
        let cells = Cells::new(&Catalog::new(biome), land.tiles.clone());
        let mut view = View::new(biome, &land.surface, &cells);
        if let Some(city) = &land.city {
            view.pave(city.span);
        }
        let tiles = land.tiles.to_vec();
        Self { land, tiles, view }
    }

    fn at(&self, x: usize, y: usize) -> Option<Kind> {
        let picture = Decor::new(&self.land, &self.tiles, &self.view).at(x, y)?;
        Some(Kind::ALL[picture / TEXTURES])
    }

    fn find(&self, kind: Kind) -> (usize, usize) {
        (0..WIDTH * HEIGHT)
            .map(|i| (i % WIDTH, i / WIDTH))
            .find(|&(x, y)| self.at(x, y) == Some(kind))
            .unwrap_or_else(|| panic!("{kind:?} нигде не растёт"))
    }

    fn set(&mut self, x: usize, y: usize, tile: u8) -> u8 {
        std::mem::replace(&mut self.tiles[y * WIDTH + x], tile)
    }
}

#[test]
fn pictures_keep_the_bytes_checked_against_godot() {
    // Отпечаток снят, когда verify_decor совпал с игрой. Изменили рисунок намеренно —
    // сначала снова сверьте его с Godot, потом обновите число.
    let bytes = art::decor().into_iter().flat_map(|picture| picture.0);
    let hash = bytes
        .flatten()
        .fold(0xcbf2_9ce4_8422_2325_u64, |hash, byte| {
            (hash ^ u64::from(byte)).wrapping_mul(0x0100_0000_01b3)
        });
    assert_eq!(hash, 0x5fb1_6253_2264_4925);
}

#[test]
fn a_plant_goes_with_its_floor_and_comes_back_the_same() {
    let mut map = Map::new(Biome::Meadow);
    for kind in [
        Kind::BubbleLow,
        Kind::Shelf,
        Kind::Puff,
        Kind::Polypore,
        Kind::Sacs,
        Kind::Tubes,
    ] {
        let (x, y) = map.find(kind);
        let floor = map.set(x, y + 1, PLANKS);
        assert_ne!(map.at(x, y), Some(kind), "{kind:?} на досках");
        map.set(x, y + 1, floor);
        assert_eq!(map.at(x, y), Some(kind));
    }
}

#[test]
fn a_curtain_shrinks_when_the_cell_below_is_taken() {
    let mut map = Map::new(Biome::Meadow);
    let (x, y) = map.find(Kind::HyphaeTop);
    assert_eq!(map.at(x, y + 1), Some(Kind::HyphaeLow));
    map.set(x, y + 1, GLASS);
    assert_eq!(map.at(x, y), Some(Kind::HyphaeShort));
    map.set(x, y - 1, GLASS);
    assert_eq!(map.at(x, y), None, "на стекле мицелий не держится");
}

#[test]
fn streets_of_the_cat_city_stay_clean() {
    let map = Map::new(Biome::City);
    let (from, to) = map.land.city.as_ref().unwrap().span;
    let on_grass = |x: &i32| {
        let top = usize::from(map.land.surface[*x as usize]);
        map.at(*x as usize, top - 1).is_some()
    };
    assert_eq!((from..=to).filter(on_grass).count(), 0);
    let outside = (0..from).chain(to + 1..WIDTH as i32);
    assert!(outside.filter(on_grass).count() > 5);
}

#[test]
fn the_stem_shows_between_caps_only_above_the_trunk() {
    let mut map = Map::new(Biome::Meadow);
    let (x, y) = (100, usize::from(map.land.surface[100]) - 8);
    for row in y..y + 5 {
        map.set(x, row, LEAVES);
        map.set(x + 1, row, LEAVES);
    }
    map.set(x, y + 5, TREE);
    let stems = |map: &Map, x: usize| (y..y + 5).filter(|&row| map.at(x, row).is_some()).count();
    assert_eq!((stems(&map, x), stems(&map, x + 1)), (5, 0));
    // Дальше пяти шляпок вниз не смотрим, как и игра.
    map.set(x, y + 5, LEAVES);
    map.set(x, y + 6, TREE);
    assert_eq!(map.at(x, y), None);
    assert_eq!(map.at(x, y + 1), Some(Kind::Stem));
}
