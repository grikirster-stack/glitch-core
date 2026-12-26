//! Миникарта под кнопками атласа и рюкзака. На телефоне уменьшаем только
//! подложку, чтобы метки оставались разборчивыми.
use super::{hud, FRAME};
use crate::{
    render::{blend, Canvas},
    WIDTH,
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

pub(super) fn draw(canvas: &mut Canvas, world: &GameWorld, map: &Minimap, phone: bool) {
    let (w, h) = if phone {
        (150, 42)
    } else {
        (COLS as i32, ROWS as i32)
    };
    let (left, top) = (FRAME.0 - w - 8, 60);
    let fog = world.clock.pace == Pace::Game;
    let pixels = &map.image().pixels;
    for y in 0..h {
        let py = (2 * y + 1) as usize * ROWS / (2 * h as usize);
        let start = (top + y) as usize * WIDTH + left as usize;
        for (x, dot) in canvas.0[start..start + w as usize].iter_mut().enumerate() {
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
    let mut pixels = vec![0; WIDTH * crate::HEIGHT];
    for (phone, w, h) in [(false, 186, 52), (true, 150, 42)] {
        let at = |x: usize, y: usize| (60 + y) * WIDTH + WIDTH - 8 - w + x;
        pixels.fill(0);
        world.clock.pace = Pace::Game;
        draw(&mut Canvas(&mut pixels), &world, &map, phone);
        assert_eq!(pixels[at(w / 2, h / 2)], 0xff000000 | hud::HEALTH);
        assert_eq!(pixels[at(20, h - 4)], 0xff000000 | hud::PLATE);
        assert_eq!(pixels.iter().filter(|&&p| p != 0).count(), w * h);
        for pace in [Pace::Workshop, Pace::Stopped] {
            world.clock.pace = pace;
            draw(&mut Canvas(&mut pixels), &world, &map, phone);
            assert_ne!(pixels[at(20, h - 4)], 0xff000000 | hud::PLATE);
        }
    }
}
