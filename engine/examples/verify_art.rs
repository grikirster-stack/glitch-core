//! Сверка картинок тайлов и значков с Godot по свежей выгрузке tools/art_reference.gd.
use mur_glitch_core::{
    art::{hollow, icon, plank_wall, Atlas, Pattern, Picture, Style, SIZE, TILES, VARIANTS},
    catalog::{Catalog, Item, Rgba, Tile},
    cells::Cells,
    terrain::{Biome, HEIGHT, WIDTH},
    view::View,
};
use std::time::Instant;

struct Input<'a>(&'a [u8]);

impl Input<'_> {
    fn bytes(&mut self, count: usize) -> &[u8] {
        let (head, tail) = self.0.split_at(count);
        self.0 = tail;
        head
    }

    fn u16(&mut self) -> u16 {
        u16::from_le_bytes(self.bytes(2).try_into().unwrap())
    }

    fn u32(&mut self) -> u32 {
        u32::from_le_bytes(self.bytes(4).try_into().unwrap())
    }
}

/// Сравнивает картинку и показывает первую разошедшуюся точку.
fn same(input: &mut Input, tile: &Picture, name: &str) -> bool {
    let (expected, _) = input.bytes(1024).as_chunks::<4>();
    let Some(i) = (0..256).find(|&i| tile.0[i] != expected[i]) else {
        return true;
    };
    let count = (0..256).filter(|&i| tile.0[i] != expected[i]).count();
    let (x, y) = (i as i32 % SIZE, i as i32 / SIZE);
    eprintln!(
        "{name}: точек {count}, первая ({x}, {y}) — Godot {:?}, Rust {:?}",
        expected[i], tile.0[i]
    );
    false
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл art.bin");
    let data = std::fs::read(path).expect("Не удалось прочитать эталон");
    let mut input = Input(&data);
    let start = Instant::now();
    let atlas = Atlas::new(&[Style::default(); 8]);
    let spent = start.elapsed();

    assert_eq!(usize::from(input.u16()), TILES, "тайлов");
    assert_eq!(usize::from(input.u16()), VARIANTS, "вариантов");
    assert_eq!(usize::from(input.u16()), atlas.tiles.len(), "картинок");
    // Кто первый показал картинку: по нему и называем расхождение.
    let mut names = vec![None; atlas.tiles.len()];
    for id in 0..TILES as u8 {
        for variant in 0..VARIANTS {
            let (expected, actual) = (input.u16(), atlas.slot(id, variant));
            assert_eq!(
                actual, expected,
                "место картинки: тайл {id}, вариант {variant}"
            );
            if let Some(name) = names.get_mut(usize::from(actual)) {
                name.get_or_insert((id, variant));
            }
        }
    }
    let mut broken = 0;
    for (tile, name) in atlas.tiles.iter().zip(names) {
        let (id, variant) = name.expect("картинка без тайла");
        let name = format!(
            "тайл {id}, поверхность {}, фактура {}, маска {}",
            variant >> 6,
            variant >> 4 & 3,
            variant & 15
        );
        broken += usize::from(!same(&mut input, tile, &name));
        if broken == 12 {
            break;
        }
    }
    assert_eq!(broken, 0, "картинок с расхождением (показаны первые)");
    assert!(same(&mut input, &plank_wall(), "дощатая стенка"));
    assert!(same(&mut input, &hollow(), "дупло"));

    let catalog = Catalog::new(Biome::Meadow);
    let icons = input.u16();
    let wrong = (0..icons).filter(|_| {
        let item = Item(input.u16());
        let def = catalog.item(item);
        let icon = icon(&atlas, item, def).unwrap_or_else(|| panic!("нет значка: {}", def.name));
        !same(&mut input, &icon, def.name)
    });
    assert_eq!(wrong.count(), 0, "значков с расхождением");

    let mut shown = 0;
    for biome in Biome::ALL {
        let surface: [u8; WIDTH] = input.bytes(WIDTH).try_into().unwrap();
        let tiles = input.bytes(WIDTH * HEIGHT).into();
        let water = input.bytes(WIDTH * HEIGHT).into();
        let cells = Cells::restore(&Catalog::new(biome), tiles, water, &[], 0.0);
        let mut view = View::new(biome, &surface, &cells);
        if biome == Biome::City {
            view.pave((200, 330));
        }
        for y in 0..HEIGHT {
            for x in 0..WIDTH {
                let (expected, actual) = (input.u16(), view.slot(&atlas, &cells, x, y));
                assert_eq!(
                    actual,
                    expected,
                    "{}, клетка ({x}, {y}), тайл {}",
                    biome.id(),
                    cells.tiles()[y * WIDTH + x]
                );
                shown += 1;
            }
        }
    }

    const PATTERNS: [Pattern; 10] = [
        Pattern::Plain,
        Pattern::Bricks,
        Pattern::Stone,
        Pattern::Planks,
        Pattern::Crystal,
        Pattern::Metal,
        Pattern::Glow,
        Pattern::Dots,
        Pattern::Stripes,
        Pattern::Tiles,
    ];
    for _ in 0..2 {
        let styles = core::array::from_fn(|_| Style {
            colors: core::array::from_fn(|_| Rgba::opaque(input.u32())),
            pattern: PATTERNS[usize::from(input.bytes(1)[0])],
        });
        let atlas = Atlas::new(&styles);
        for (k, style) in (0..).zip(&styles) {
            let tile = &atlas.tiles[usize::from(atlas.slot(Tile::CUSTOM_0.0 + k, 0))];
            assert!(same(&mut input, tile, &format!("свой блок {style:?}")));
            let item = Item(Item::CUSTOM_0.0 + u16::from(k));
            let icon = icon(&atlas, item, catalog.item(item)).unwrap();
            assert!(same(&mut input, &icon, &format!("его значок {style:?}")));
        }
    }
    assert!(input.0.is_empty(), "в конце эталона остались данные");
    println!(
        "Godot и Rust совпали. Картинок {} до байта, мест в таблице {}, клеток на карте {shown}",
        atlas.tiles.len(),
        TILES * VARIANTS
    );
    println!("Значков предметов — {icons}");
    println!(
        "Атлас на Rust рисуется за {:.0} мс",
        spent.as_secs_f64() * 1e3
    );
}
