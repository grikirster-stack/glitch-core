//! Миникарта в правом верхнем углу. На телефоне уменьшаем только подложку, чтобы метки
//! оставались разборчивыми.
use super::hud;
use crate::{
    render::{blend, Canvas},
    screen::Frame,
};
use mur_glitch_core::{
    math::Vec2,
    minimap::{self, Minimap, HEIGHT as ROWS, WIDTH as COLS},
    terrain,
    world::GameWorld,
    worldgen::Cell,
};

pub(super) const BIO: u32 = 0x7fe6d2;
const VILLAGE: u32 = 0xf2b8a0;
const GRATE: u32 = 0x5e6b78;

/// Её место в кадре. На телефоне она меньше: под ней ещё стоят кнопки.
pub(super) fn area(shape: Frame, phone: bool) -> [i32; 4] {
    let (wide, tall) = if phone {
        (150, 42)
    } else {
        (COLS as i32, ROWS as i32)
    };
    let [_, top, right, _] = shape.insets;
    [shape.size.0 - right - wide - 8, top + 6, wide, tall]
}

pub(super) fn draw(
    canvas: &mut Canvas,
    world: &GameWorld,
    map: &Minimap,
    friends: &[(Vec2, u32)],
    area: [i32; 4],
) {
    landscape(canvas, world, map, area);
    let [left, top, w, h] = area;
    for &(at, color) in friends {
        let (dx, dy) = minimap::marker(at, (w, h));
        canvas.rect(left + dx - 2, top + dy - 2, 5, 5, hud::PLATE);
        canvas.rect(left + dx - 1, top + dy - 1, 3, 3, color);
    }
    let (dx, dy) = minimap::marker(world.hero.position, (w, h));
    let (x, y) = (left + dx, top + dy);
    canvas.rect(x - 3, y - 3, 6, 6, hud::LINE);
    canvas.rect(x - 2, y - 2, 4, 4, hud::HEALTH);
    let lang = canvas.lang;
    let name = if lang == Default::default() {
        "КАРТА"
    } else {
        lang.text("Карта")
    };
    canvas.label(
        left + 4,
        top + 4,
        1,
        name,
        blend(hud::PLATE, hud::LINE, 154),
    );
}

pub(super) fn landscape(canvas: &mut Canvas, world: &GameWorld, map: &Minimap, area: [i32; 4]) {
    let [left, top, w, h] = area;
    let fog = !world.clock.pace.is_workshop();
    let pixels = &map.image().pixels;
    for y in 0..h {
        let py = (2 * y + 1) as usize * ROWS / (2 * h as usize);
        let line = &mut canvas.row(top + y)[left as usize..(left + w) as usize];
        for (x, dot) in line.iter_mut().enumerate() {
            let px = (2 * x + 1) * COLS / (2 * w as usize);
            *dot = if fog && !minimap::open(world, px, py) {
                0xff000000 | hud::PLATE
            } else {
                let [r, g, b, a] = pixels[py * COLS + px];
                u32::from_be_bytes([a, r, g, b])
            };
        }
    }
    canvas.border(left, top, w, h, blend(hud::PLATE, hud::LINE, 64));
    let (cols, rows) = (terrain::WIDTH as i32, terrain::HEIGHT as i32);
    let center = |c: Cell| {
        (
            left + (2 * c.x + 1) * w / (2 * cols),
            top + (2 * c.y + 1) * h / (2 * rows),
        )
    };
    for terminal in minimap::ruins(world) {
        let (x, y) = center(terminal);
        canvas.rect(x - 1, y - 1, 3, 3, BIO);
    }
    if let Some(cell) = minimap::village(world) {
        let x = center(cell).0;
        let y = top + (cell.y - 1) * h / rows;
        canvas.rect(x - 2, y - 1, 5, 3, VILLAGE);
        canvas.rect(x - 1, y - 2, 3, 1, VILLAGE);
    }
    for (vent, sealed) in minimap::vents(world) {
        let (x, y) = center(vent);
        canvas.rect(x - 2, y - 2, 5, 5, if sealed { GRATE } else { hud::DANGER });
        if sealed {
            canvas.rect(x - 2, y, 5, 1, hud::PLATE_HI);
        }
    }
    if let Some(target) = world.raid.target {
        // Сюда идёт налёт.
        let (x, y) = center(target);
        canvas.rect(x - 2, y - 2, 5, 5, hud::DANGER);
    }
    if let Some(marker) = minimap::core_marker(world, (w, h)) {
        let [_, r, g, b] = BIO.to_be_bytes();
        canvas.fill(marker, [r, g, b, 255], (-left, -top));
    }
}

#[test]
fn both_sizes_show_the_hero_in_fog_and_the_land_in_workshop() {
    use crate::screen::STAGE;
    use mur_glitch_core::{
        body::center,
        skills::Skills,
        terrain::Biome,
        world::{Pace, Player},
    };
    let player = Player {
        hotbar: 6,
        skills: Skills::default(),
        auto_step: false,
    };
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    world.explored.fill(0);
    world.hero.position = center((320, 90));
    let map = Minimap::new(&world);
    let mut pixels = vec![0; crate::WIDTH * crate::HEIGHT];
    let friend = [(center((160, 90)), 0x61f5d2)];
    for phone in [false, true] {
        let area @ [left, top, w, h] = area(STAGE, phone);
        let at = |x: i32, y: i32| (top + y) as usize * crate::WIDTH + (left + x) as usize;
        let show = |pixels: &mut [u32], world: &GameWorld| {
            draw(
                &mut Canvas::new(pixels, STAGE.size),
                world,
                &map,
                &friend,
                area,
            );
        };
        pixels.fill(0);
        world.clock.pace = Pace::Game;
        show(&mut pixels, &world);
        assert_eq!(pixels[at(w / 2, h / 2)], 0xff000000 | hud::HEALTH);
        assert_eq!(pixels[at(w / 4, h / 2)], 0xff000000 | friend[0].1);
        assert_eq!(pixels[at(20, h - 4)], 0xff000000 | hud::PLATE);
        assert_eq!(pixels.iter().filter(|&&p| p != 0).count() as i32, w * h);
        for pace in [Pace::Workshop, Pace::from_file(true, 3)] {
            world.clock.pace = pace;
            show(&mut pixels, &world);
            assert_ne!(pixels[at(20, h - 4)], 0xff000000 | hud::PLATE);
        }
    }
}

#[test]
fn both_sizes_show_the_core_above_fog_and_below_the_hero() {
    use crate::{screen::STAGE, WIDTH};
    use mur_glitch_core::{
        body::center,
        catalog::{Machine, Tile},
        skills::Skills,
        terrain::Biome,
        world::{Pace, Player},
    };
    let player = Player {
        hotbar: 6,
        skills: Skills::default(),
        auto_step: false,
    };
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    let cell = Cell { x: 480, y: 33 };
    world.set_tile(cell.x, cell.y, Tile::AIR.0);
    world.clock.pace = Pace::Game;
    world.explored.fill(0);
    let map = Minimap::new(&world);
    // Угол клетки попадает в (139.5, 9.53…) и (112.5, 7.7).
    // Растр берёт ceil(p - 0.5), так что по X округляем вниз, по Y вверх.
    for (phone, x, y) in [(false, 139, 10), (true, 112, 8)] {
        let area @ [left, top, ..] = area(STAGE, phone);
        let at = |x: usize, y: usize| (top as usize + y) * WIDTH + left as usize + x;
        let mut pixels = vec![0; WIDTH * crate::HEIGHT];
        let render = |world: &GameWorld, pixels: &mut [u32]| {
            draw(&mut Canvas::new(pixels, STAGE.size), world, &map, &[], area);
            pixels.iter().filter(|&&p| p == (0xff000000 | BIO)).count()
        };
        world.hero.position = center((320, 90));
        assert_eq!(render(&world, &mut pixels), 0);
        assert_eq!(pixels[at(x, y)], 0xff000000 | hud::PLATE);
        world.build(Machine::RainbowCore, cell).unwrap();
        assert_eq!(render(&world, &mut pixels), 36);
        for row in y - 3..y + 3 {
            assert_eq!(
                pixels[at(x - 3, row)..at(x + 3, row)],
                [0xff000000 | BIO; 6]
            );
        }

        // Точка игрока на пиксель выше, от ядра остаётся нижняя строка.
        world.hero.position = center((cell.x, cell.y));
        assert_eq!(render(&world, &mut pixels), 6);
        assert_eq!(pixels[at(x, y - 1)], 0xff000000 | hud::HEALTH);
        assert_eq!(pixels[at(x, y + 1)], 0xff000000 | hud::LINE);
        assert_eq!(pixels[at(x, y + 2)], 0xff000000 | BIO);

        world.pick_up(world.building_at(cell).unwrap()).unwrap();
        world.hero.position = center((320, 90));
        assert_eq!(render(&world, &mut pixels), 0);
        assert_eq!(pixels[at(x, y)], 0xff000000 | hud::PLATE);
    }
}
