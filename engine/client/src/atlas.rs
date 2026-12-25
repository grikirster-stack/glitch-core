//! Разрез мира до строительства. Одна клетка занимает один пиксель кадра.
mod shade;

use crate::render::{blend, Canvas};
use crate::{HEIGHT, WIDTH};
use mur_glitch_core::fog::{radius_at, Fog, Player, Sight};
use mur_glitch_core::terrain::{self, tile, Biome, Terrain};

const TOP: usize = (HEIGHT - terrain::HEIGHT) / 2;
const INK: u32 = 0x221b36;
const IVORY: u32 = 0xfff4d0;
const GOLD: u32 = 0xffc767;
const MINT: u32 = 0x76f1cf;

const SWITCH_X: i32 = 414;
const SWITCH_Y: i32 = 21;
const SWITCH_W: i32 = 84;
const SWITCH_H: i32 = 46;

pub(super) struct Atlas {
    pub terrain: Terrain,
    preview: Option<Preview>,
}

#[derive(Default)]
struct Preview {
    fog: Fog,
    sight: Sight,
    player: Player,
}

impl Atlas {
    pub fn new(seed: i64, biome: Biome) -> Self {
        Self {
            terrain: Terrain::generate(seed, biome),
            preview: None,
        }
    }

    pub fn toggle_fog(&mut self) {
        if self.preview.take().is_none() {
            let mut view = Preview::default();
            let x = WIDTH / 2;
            view.visit(
                &self.terrain,
                x as i32,
                i32::from(self.terrain.surface[x]) - 1,
            );
            self.preview = Some(view);
        }
    }

    pub fn switch_hit(x: i32, y: i32) -> bool {
        (SWITCH_X..SWITCH_X + SWITCH_W).contains(&x) && (SWITCH_Y..SWITCH_Y + SWITCH_H).contains(&y)
    }

    pub fn field_hit(&self, x: i32, y: i32) -> bool {
        self.preview.is_some()
            && (0..WIDTH as i32).contains(&x)
            && (TOP..TOP + terrain::HEIGHT).contains(&(y as usize))
    }

    pub fn visit(&mut self, x: i32, y: i32, drag: bool) {
        if !self.field_hit(x, y) {
            return;
        }
        let Some(view) = &mut self.preview else {
            return;
        };
        if !drag {
            view.visit(&self.terrain, x, y - TOP as i32);
            return;
        }
        // Между событиями мыши или касания могло пройти несколько клеток.
        let (x0, y0) = view.player.cell;
        let (dx, dy) = (x - x0, y - TOP as i32 - y0);
        let steps = dx.abs().max(dy.abs());
        for i in 1..=steps {
            view.visit(&self.terrain, x0 + i * dx / steps, y0 + i * dy / steps);
        }
    }

    pub fn draw(&self, pixels: &mut [u32]) {
        draw_map(pixels, &self.terrain);
        let mut c = Canvas(pixels);
        let active = self.preview.is_some();
        c.panel(
            SWITCH_X,
            SWITCH_Y,
            SWITCH_W,
            SWITCH_H,
            if active { MINT } else { 0x735985 },
        );
        c.panel(
            SWITCH_X + 2,
            SWITCH_Y + 2,
            SWITCH_W - 4,
            SWITCH_H - 4,
            if active { 0x22525b } else { INK },
        );
        c.label(
            SWITCH_X + 13,
            SWITCH_Y + 16,
            2,
            "ТУМАН",
            if active { MINT } else { IVORY },
        );
        if let Some(view) = &self.preview {
            view.draw(&mut c, &self.terrain);
        }
    }
}

impl Preview {
    fn visit(&mut self, map: &Terrain, x: i32, y: i32) {
        self.player.facing = match x - self.player.cell.0 {
            0 if self.player.cell == (x, y) => -self.player.facing,
            0 => self.player.facing,
            dx => dx.signum(),
        };
        self.player.cell = (x, y);
        self.player.flashlight = true;
        self.sight
            .tick(&mut self.fog, Some(&map.surface), self.player, |_| {});
    }

    fn draw(&self, c: &mut Canvas<'_>, map: &Terrain) {
        let (cx, cy) = self.player.cell;
        let radius = radius_at(Some(&map.surface), self.player.cell, self.player.perks);
        let beam = self.sight.beam_direction();
        let field = &mut c.0[TOP * WIDTH..(TOP + terrain::HEIGHT) * WIDTH];
        for (i, (pixel, &seen)) in field.iter_mut().zip(self.fog.mask()).enumerate() {
            *pixel = if seen == 0 {
                0xff000000
            } else {
                let dx = (i % WIDTH) as i32 - cx;
                let dy = (i / WIDTH) as i32 - cy;
                0xff000000 | blend(*pixel, 0, shade::darkness(dx, dy, radius, beam))
            };
        }
        c.rect(cx, TOP as i32 + cy, 1, 1, GOLD);
        c.label(238, 16, 2, "ОТКРЫТО", IVORY);
        for (i, digit) in self.fog.total().to_string().chars().enumerate() {
            c.symbol(334 + i as i32 * 12, 16, 2, &glyph(digit), 5, GOLD);
        }
        // В атласе клетка занимает один пиксель. Вместо легенды показываем
        // участок вокруг указателя крупно, с теми же цветами и затемнением.
        c.rect(127, 274, 382, 86, INK);
        c.rect(141, 280, 168, 72, 0x735985);
        c.rect(143, 282, 164, 68, 0);
        for dy in -8..=8 {
            for dx in -20..=20 {
                let (x, y) = ((cx + dx) as usize, (cy + dy) as usize);
                if x < WIDTH && y < terrain::HEIGHT {
                    let color = c.0[(y + TOP) * WIDTH + x];
                    c.rect(223 + dx * 4, 314 + dy * 4, 4, 4, color);
                }
            }
        }
        c.label(330, 284, 2, "ВЕДИ ПО КАРТЕ", MINT);
        c.label(330, 309, 2, "КОСНИСЬ СНОВА", IVORY);
        c.label(330, 330, 2, "ДЛЯ ПОВОРОТА", GOLD);
    }
}

fn draw_map(pixels: &mut [u32], map: &Terrain) {
    // Значки и цвета биомов с карты котолёта (Biomes.MARKS и Biomes.COLORS).
    #[rustfmt::skip]
    let (name, accent, mark) = match map.biome {
        Biome::Meadow    => ("МУРГРАД",       0x7ed957, "..###.. .#####. ####### .#####. ..###.. ...+... ..+++.."),
        Biome::Snow      => ("СНЕГ",          0xe8f4ff, "...#... .#.#.#. ..###.. ####### ..###.. .#.#.#. ...#..."),
        Biome::Mushroom  => ("ГРИБНОЙ ЛЕС",   0xc78cf0, "..###.. .#*###. #*##### ####### ..+++.. ..+++.. ..+++.."),
        Biome::City      => ("ГОРОД КОТИКОВ", 0xf2b866, "...#... ..###.. .#####. ####### .#+#+#. .#####. .##+##."),
        Biome::Mountains => ("ГОРЫ",          0x9aa4b4, "....... ..*.... .*#*... .###.*. #####*# ####### #######"),
        Biome::Hell      => ("АДСКИЙ КРАЙ",   0xf0603a, "...#... ..##... ..###.# .#####. ##*#### #**###. .#####."),
        Biome::Forest    => ("ЁЛОЧНЫЙ ЛЕС",    0x3e8a5a, "...#... ..###.. .#*###. ..###.. .#*###. ####### ...+..."),
        Biome::Bones     => ("КОСТЯНОЙ КРАЙ", 0xe2b878, "##..... #*#.... .###... ..###.. ...###. ....#*# .....##"),
    };
    let horizon = match map.biome {
        Biome::Snow | Biome::Mountains => 0xc3e6ff,
        Biome::Mushroom | Biome::City => 0xffa4c9,
        Biome::Hell => 0xfd7956,
        _ => 0xffbe87,
    };
    let mut c = Canvas(pixels);
    for y in 0..TOP {
        c.rect(
            0,
            y as i32,
            WIDTH as i32,
            1,
            blend(INK, 0x694e8d, (y * 256 / TOP) as i32),
        );
    }
    for i in 0..53 {
        let x = (i * 163 + 89) % 640;
        let y = (i * i * 11 + i * 47 + 13) % 85;
        c.rect(x, y, 1, 1, 0x966b9a);
    }
    for (x, y) in [(12, 24), (72, 70), (275, 20), (461, 51), (495, 14)] {
        c.spark(x, y, 0xeaabd1);
    }
    for (r, color) in [(15i32, accent), (13, INK)] {
        for dy in -r..=r {
            let w = (r * (r + 1) - dy * dy).isqrt() * 2;
            c.rect(46 - w, 44 + dy * 2, 2 * w + 2, 2, color);
        }
    }
    for (j, row) in mark.split(' ').enumerate() {
        for (i, ch) in row.bytes().enumerate() {
            let color = match ch {
                b'#' => accent,
                b'+' => blend(accent, INK, 96),
                b'*' => IVORY,
                _ => continue,
            };
            c.rect(29 + i as i32 * 5, 27 + j as i32 * 5, 5, 5, color);
        }
    }
    c.label(94, 16, 2, "АТЛАС МИРОВ", MINT);
    c.label(94, 39, 4, name, IVORY);
    c.label(590, 16, 2, "СИД", GOLD);
    let mut seed = map.seed.unsigned_abs();
    for i in 0..=seed.checked_ilog10().unwrap_or(0) {
        let digit = char::from(b'0' + (seed % 10) as u8);
        c.symbol(604 - i as i32 * 24, 39, 4, &glyph(digit), 5, IVORY);
        seed /= 10;
    }

    const { assert!(WIDTH == terrain::WIDTH) };
    let (rows, rest) = map.tiles.as_chunks::<WIDTH>();
    debug_assert!(rest.is_empty() && rows.len() == terrain::HEIGHT);
    for (y, row) in rows.iter().enumerate() {
        let start = (TOP + y) * WIDTH;
        let sky = blend(0x694e8d, horizon, y as i32 * 5);
        let stone = blend(0x73658a, 0x44385f, y as i32 * 3 / 2);
        for (x, &id) in row.iter().enumerate() {
            let color = match id {
                tile::AIR if y < map.surface[x] as usize => sky,
                tile::AIR => 0x1d152c,
                tile::STONE => stone,
                tile::GRASS => accent,
                _ => material(id),
            };
            c.0[start + x] = 0xff000000 | color;
        }
    }
    // Только метки будущих деревьев в свободном воздухе. Породу и воду не закрываем.
    for &col in &map.tree_spots {
        let x = col as usize;
        let y = map.surface[x] as usize;
        for (dx, dy) in [(0, 1), (0, 2), (-1, 3), (1, 3)] {
            let u = x as i32 + dx;
            if (0..WIDTH as i32).contains(&u)
                && y >= dy
                && map.tiles[(y - dy) * WIDTH + u as usize] == tile::AIR
            {
                c.rect(u, (TOP + y - dy) as i32, 1, 1, 0x28675f);
            }
        }
    }

    c.rect(0, 270, 640, 90, INK);
    c.rect(0, 270, 640, 2, 0x815b83);
    for (i, (id, label)) in [
        (tile::COPPER_ORE, "МЕДЬ"),
        (tile::IRON_ORE, "ЖЕЛЕЗО"),
        (tile::COAL_ORE, "УГОЛЬ"),
        (tile::WATER, "ВОДА"),
        (tile::SCRAP_ORE, "ЛОМ"),
        (tile::CRYSTAL_ORE, "КРИСТАЛЛ"),
        (tile::SULFUR_ORE, "СЕРА"),
        (tile::LAVA, "ЛАВА"),
    ]
    .into_iter()
    .enumerate()
    {
        let x = [141, 220, 344, 435][i % 4];
        let y = 291 + (i / 4) as i32 * 33;
        c.rect(x - 1, y - 1, 14, 16, 0x735985);
        c.rect(x, y, 12, 14, material(id));
        c.label(x + 18, y, 2, label, IVORY);
    }
    c.label(45, 279, 2, "БИОМ", MINT);
    c.label(525, 279, 2, "СИД", GOLD);
    c.label(579, 279, 2, "ИГРА", IVORY);
    for (x, color, symbol) in [
        (38, MINT, [8, 24, 48, 127, 48, 24, 8]),
        (98, MINT, [8, 12, 6, 127, 6, 12, 8]),
        (542, GOLD, [62, 127, 93, 119, 93, 127, 62]),
        (602, IVORY, [99, 119, 62, 28, 62, 119, 99]),
    ] {
        c.keycap(x, 325, color);
        c.symbol(x - 10, 315, 3, &symbol, 7, color);
    }
}

fn material(id: u8) -> u32 {
    match id {
        tile::DIRT => 0xb96c54,
        tile::SAND => 0xf2cd85,
        tile::SANDSTONE => 0xc58a72,
        tile::COPPER_ORE => 0xff9958,
        tile::IRON_ORE => 0xe3e5ff,
        tile::CRYSTAL_ORE => 0x75ffd9,
        tile::COAL_ORE => 0x080514,
        tile::SCRAP_ORE => 0xd693ec,
        tile::WATER => 0x44bafa,
        tile::LAVA => 0xff495d,
        tile::BEDROCK => 0x312944,
        tile::MOSS => 0x9edb77,
        tile::SULFUR_ORE => 0xffe157,
        tile::FOSSIL => 0xffe8be,
        tile::OBSIDIAN => 0x432157,
        _ => 0xff00ff,
    }
}

impl Canvas<'_> {
    fn keycap(&mut self, x: i32, y: i32, color: u32) {
        self.panel(x - 22, y - 22, 44, 44, 0x161328);
        self.panel(x - 21, y - 21, 42, 42, blend(color, INK, 90));
        self.panel(x - 19, y - 19, 38, 38, 0x443657);
    }

    fn symbol(&mut self, x: i32, y: i32, n: i32, rows: &[u8], w: i32, color: u32) {
        for (j, &mask) in rows.iter().enumerate() {
            for i in 0..w {
                if mask & (1 << (w - 1 - i)) != 0 {
                    self.rect(x + i * n, y + j as i32 * n, n, n, color);
                }
            }
        }
    }

    fn label(&mut self, x: i32, y: i32, n: i32, text: &str, color: u32) {
        for (i, ch) in text.chars().enumerate() {
            self.symbol(x + i as i32 * n * 6, y, n, &glyph(ch), 5, color);
        }
    }
}

// Семь строк по пять бит. Подписи фиксированные, системные шрифты не нужны.
fn glyph(ch: char) -> [u8; 7] {
    match ch {
        'А' => [14, 17, 17, 31, 17, 17, 17],
        'Б' => [31, 16, 16, 30, 17, 17, 30],
        'В' => [30, 17, 17, 30, 17, 17, 30],
        'Г' => [31, 16, 16, 16, 16, 16, 16],
        'Д' => [14, 10, 10, 10, 10, 31, 17],
        'Е' => [31, 16, 16, 30, 16, 16, 31],
        'Ё' => [10, 0, 31, 16, 30, 16, 31],
        'Ж' => [21, 21, 21, 14, 21, 21, 21],
        'И' => [17, 17, 19, 21, 25, 17, 17],
        'Й' => [10, 4, 17, 19, 21, 25, 17],
        'К' => [17, 18, 20, 24, 20, 18, 17],
        'Л' => [15, 9, 9, 9, 9, 9, 17],
        'М' => [17, 27, 21, 21, 17, 17, 17],
        'Н' => [17, 17, 17, 31, 17, 17, 17],
        'О' | '0' => [14, 17, 17, 17, 17, 17, 14],
        'П' => [31, 17, 17, 17, 17, 17, 17],
        'Р' => [30, 17, 17, 30, 16, 16, 16],
        'С' => [15, 16, 16, 16, 16, 16, 15],
        'Т' => [31, 4, 4, 4, 4, 4, 4],
        'У' => [17, 17, 17, 15, 1, 1, 14],
        'Ч' => [17, 17, 17, 15, 1, 1, 1],
        'Ы' => [17, 17, 17, 29, 21, 21, 29],
        'Ь' => [16, 16, 16, 30, 17, 17, 30],
        'Я' => [15, 17, 17, 15, 5, 9, 17],
        '1' => [4, 12, 20, 4, 4, 4, 31],
        '2' => [14, 17, 1, 2, 4, 8, 31],
        'З' | '3' => [30, 1, 1, 14, 1, 1, 30],
        '4' => [2, 6, 10, 18, 31, 2, 2],
        '5' => [31, 16, 16, 30, 1, 1, 30],
        '6' => [14, 16, 16, 30, 17, 17, 14],
        '7' => [31, 1, 2, 4, 8, 8, 8],
        '8' => [14, 17, 17, 14, 17, 17, 14],
        '9' => [14, 17, 17, 15, 1, 1, 14],
        _ => [0; 7],
    }
}
