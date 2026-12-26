//! Миникарта в правом верхнем углу. На телефоне уменьшаем только подложку, чтобы метки
//! оставались разборчивыми.
use super::hud;
use crate::{
    render::{blend, Canvas},
    screen::Frame,
};
use mur_glitch_core::{
    body::cell_of,
    minimap::{self, Minimap, HEIGHT as ROWS, WIDTH as COLS},
    terrain,
    world::{GameWorld, Pace},
    worldgen::Cell,
};

const BIO: u32 = 0x7fe6d2;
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

pub(super) fn draw(canvas: &mut Canvas, world: &GameWorld, map: &Minimap, area: [i32; 4]) {
    let [left, top, w, h] = area;
    let fog = world.clock.pace == Pace::Game;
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
    // Точка игрока берётся от угла клетки, как _map_dot в HUD.
    let (cx, cy) = cell_of(world.hero.position);
    let (x, y) = (left + cx * w / cols, top + cy * h / rows);
    canvas.rect(x - 3, y - 3, 6, 6, hud::LINE);
    canvas.rect(x - 2, y - 2, 4, 4, hud::HEALTH);
    canvas.label(
        left + 4,
        top + 4,
        1,
        "КАРТА",
        blend(hud::PLATE, hud::LINE, 154),
    );
}

#[test]
fn both_sizes_show_the_hero_in_fog_and_the_land_in_workshop() {
    use crate::screen::STAGE;
    use mur_glitch_core::{body::center, skills::Skills, terrain::Biome, world::Player};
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
    for phone in [false, true] {
        let area @ [left, top, w, h] = area(STAGE, phone);
        let at = |x: i32, y: i32| (top + y) as usize * crate::WIDTH + (left + x) as usize;
        let show = |pixels: &mut [u32], world: &GameWorld| {
            draw(&mut Canvas::new(pixels, STAGE.size), world, &map, area);
        };
        pixels.fill(0);
        world.clock.pace = Pace::Game;
        show(&mut pixels, &world);
        assert_eq!(pixels[at(w / 2, h / 2)], 0xff000000 | hud::HEALTH);
        assert_eq!(pixels[at(20, h - 4)], 0xff000000 | hud::PLATE);
        assert_eq!(pixels.iter().filter(|&&p| p != 0).count() as i32, w * h);
        for pace in [Pace::Workshop, Pace::Stopped] {
            world.clock.pace = pace;
            show(&mut pixels, &world);
            assert_ne!(pixels[at(20, h - 4)], 0xff000000 | hud::PLATE);
        }
    }
}
