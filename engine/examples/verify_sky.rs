//! Сверка неба со свежей выгрузкой tools/sky_reference.gd: силуэты, стена, цвета по часам.
use mur_glitch_core::{
    catalog::Rgba,
    godot::Variant,
    sky::{glow_colors, Sky},
    terrain::Biome,
    world::Clock,
    worldgen::World,
};

fn main() {
    let path = std::env::args().nth(1).expect("Укажите файл эталона");
    let file = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&file).expect("Эталон не читается");
    let glow: Vec<_> = glow_colors().iter().flat_map(rgb).collect();
    assert_eq!(floats(data.get("glow").unwrap()), glow, "цвета свечения");
    let lands = list(data.get("lands").unwrap());
    // После всех краёв — мир со своим небом.
    assert_eq!(lands.len(), Biome::ALL.len() + 1);
    let mut hours = 0;
    for land in lands {
        let name = land.text("biome", "");
        let biome = Biome::ALL.into_iter().find(|biome| biome.id() == name);
        let biome = biome.expect("край знаком");
        let dome = match land.text("pack", "") {
            "" => None,
            pack => {
                let world = World::of_pack(pack, 1, biome).expect("мир открывается");
                Some(world.dome.expect("небо у него своё"))
            }
        };
        let mut clock = Clock::default();
        let sky = Sky::new(biome, dome, (640, 360), &clock);
        for (key, mask) in [("far", &sky.far), ("middle", &sky.middle)] {
            let godot = land.get(key).and_then(Variant::as_bytes).expect(key);
            let first = (0..godot.len()).find(|&i| godot[i] != mask.dots[i]);
            let place = first.map(|i| (i as i32 % mask.width, i as i32 / mask.width));
            assert_eq!(place, None, "{name}: силуэты «{key}» разошлись в точке");
            assert_eq!(godot.len(), mask.dots.len(), "{name}: размер «{key}»");
        }
        let walls = sky.walls.iter().flatten().flat_map(rgb);
        assert_eq!(
            floats(land.get("walls").unwrap()),
            walls.collect::<Vec<_>>()
        );
        for hour in list(land.get("hours").unwrap()) {
            let [Variant::Float(time), Variant::Vector2i(size), sent] = list(hour) else {
                panic!("час {hour:?}")
            };
            clock.time = *time;
            let sky = Sky::new(biome, dome, (*size).into(), &clock);
            let hour = sky.hour();
            let mut ours = hour.phase.to_vec();
            ours.extend([hour.ambient].iter().chain(&hour.colors).flat_map(rgb));
            ours.extend([hour.sun.0 as f32, hour.sun.1 as f32]);
            ours.extend([1. - hour.phase[2], hour.night]);
            assert_eq!(floats(sent), ours, "{name}, час {time}, кадр {size:?}");
            hours += 1;
        }
    }
    println!(
        "Небо Godot и Rust совпало: видов {}, часов {hours}",
        lands.len()
    );
}

fn rgb(color: &Rgba) -> [f32; 3] {
    [color.r, color.g, color.b]
}

fn list(value: &Variant) -> &[Variant] {
    match value {
        Variant::Array(items) => items,
        other => panic!("ожидался список, а не {other:?}"),
    }
}

fn floats(value: &Variant) -> &[f32] {
    match value {
        Variant::PackedFloat32Array(items) => items,
        other => panic!("ожидались числа, а не {other:?}"),
    }
}
