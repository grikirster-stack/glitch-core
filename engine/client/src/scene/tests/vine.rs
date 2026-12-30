//! Лианы, по которым лезут в Мурград: у каждой наверху есть за что держаться.
use super::*;
use mur_glitch_core::worldgen::{Liana, Place};

/// Мир этого края, где Мурград стоит на траве, на острове и в пещере.
fn lands(biome: Biome) -> impl Iterator<Item = (Place, GameWorld)> {
    let places = [Place::Surface, Place::Sky, Place::Deep];
    places.into_iter().filter_map(move |place| {
        let world = |seed| {
            let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
            GameWorld::new(seed, biome, player)
        };
        let seeds = std::iter::once(31337).chain(1..40);
        let fits = |world: &GameWorld| {
            let village = world.land.village.as_ref();
            let ways = &world.land.way.lianas;
            village.is_some_and(|village| village.place == place)
                && (place == Place::Surface || !ways.is_empty())
        };
        Some((place, seeds.map(world).find(fits)?))
    })
}

/// Лианы, которые держит дерево.
fn held(world: &GameWorld) -> Vec<(usize, Liana)> {
    let lianas = world.land.lianas.iter().copied().enumerate();
    lianas.filter(|(_, liana)| liana.anchor.is_some()).collect()
}

/// Котик под лианой, в трёх клетках от её верха.
fn under(gallery: &Rc<Gallery>, seed: i64, biome: Biome, liana: Liana) -> (Scene, Vec2) {
    let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
    let mut world = GameWorld::new(seed, biome, player);
    world.is_idle = true;
    world.explored.fill(1);
    world.clock.time = 0.4;
    let (x, y) = (liana.top.x * SIZE + SIZE / 2, liana.top.y * SIZE);
    let hook = Vec2::new(x.into(), y.into());
    world.hero.teleport(hook.offset(0., f64::from(3 * SIZE)));
    let mut scene = Scene::new(Rc::clone(gallery), world, Look(0), None);
    scene.settle();
    (scene, hook)
}

/// В Костяном краю вместо сакуры пальма, и лиана в нору висела перед ней в воздухе.
#[test]
fn the_vine_to_the_burrow_hangs_from_the_palm() {
    let gallery = Rc::new(Gallery::new());
    let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
    let world = GameWorld::new(31337, Biome::Bones, player);
    let (_, liana) = held(&world).pop().unwrap();
    let (scene, hook) = under(&gallery, 31337, Biome::Bones, liana);
    let vine = scene.sketch.list.iter().find_map(|draw| match draw {
        Draw::Picture { to, from, .. } if from.w == 12. && (to.x + 6. - hook.x).abs() < 3. => {
            Some(to.y)
        }
        _ => None,
    });
    assert_eq!(vine, Some(hook.y - 16.));
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test vine_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn vine_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    let gallery = Rc::new(Gallery::new());
    for biome in Biome::ALL {
        for (place, world) in lands(biome) {
            for (number, liana) in held(&world) {
                let (scene, _) = under(&gallery, world.land.seed, biome, liana);
                let (wide, tall) = scene.shape.size;
                let mut pixels = vec![0u32; (wide * tall) as usize];
                scene.draw_land(&mut Paper::new(&mut pixels, (wide, tall)));
                let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("{biome:?}-{place:?}-{number}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            }
        }
    }
}
