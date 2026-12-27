//! Какую картинку показать в клетке: соседи, глубина и высота воды.
//! World._cell_variant, _build_biome_rows, _flush_water_rows и _water_variant
//! из scripts/autoload/world.gd. Всё выводится из клеток, в сохранение не идёт.

use crate::{
    art::{pal::id, variant, Atlas, BOTTOM, LEFT, NONE, RIGHT, SIZE, TEXTURES, TOP},
    cells::{Cells, VISIBLE, WATER_FULL},
    terrain::{Biome, HEIGHT, WIDTH},
};
use alloc::{boxed::Box, vec};

/// Клеток воды над точкой, от которых ещё темнеет цвет (`DB.WATER_DEPTH`).
const DEPTH: usize = 4;
/// Мостовая среди видов поверхности (`DB.BIO_PAVED`).
const PAVED: u8 = 5;

/// Вид поверхности края и глубины, на которых он меняется.
#[derive(Clone, PartialEq)]
pub struct View {
    /// Поверхность по столбцам.
    ground: [u8; WIDTH],
    middle: [i32; WIDTH],
    deep: [i32; WIDTH],
    /// Высота воды в клетке, пикселей. У спокойной глади она общая на весь ряд.
    water: Box<[u8]>,
}

/// С какой строки столбца начинается глубина у лавы (`World.biome_at`).
pub(crate) fn deep_row(surface: &[u8; WIDTH], x: usize) -> i32 {
    row(surface, x, 0.55, 3)
}

/// Граница пещер неровная: сдвиг на одну-две клетки у каждой пары столбцов.
fn row(surface: &[u8; WIDTH], x: usize, share: f64, shift: u32) -> i32 {
    let top = i32::from(surface[x]);
    let span = f64::from(HEIGHT as i32 - top);
    let jitter = (((x >> 1) as i64 * 2_654_435_761) >> 13 >> shift) & 3;
    top + (span * share) as i32 + jitter as i32 - 1
}

/// С каких сторон блок, стоящий в этой клетке, виден.
pub(crate) fn open_sides(cells: &Cells, tile: u8, x: i32, y: i32) -> u8 {
    let open = |dx: i32, dy: i32| {
        let beside = cells.tile(x + dx, y + dy);
        match (tile, beside) {
            // Листва и гирлянда — одна крона. Фонарику вне кроны открыты все стороны.
            (id::GARLAND, _) => !matches!(beside, id::FOLIAGE | id::GARLAND),
            (id::FOLIAGE, id::GARLAND) => false,
            _ => beside != tile && !cells.solid(beside),
        }
    };
    [(0, -1, TOP), (1, 0, RIGHT), (0, 1, BOTTOM), (-1, 0, LEFT)]
        .into_iter()
        .filter(|&(dx, dy, _)| open(dx, dy))
        .fold(0, |mask, (_, _, side)| mask | side)
}

impl View {
    pub fn new(biome: Biome, surface: &[u8; WIDTH], cells: &Cells) -> Self {
        let ground = match biome {
            Biome::Snow => 3,
            Biome::Mushroom => 4,
            Biome::Forest => 6,
            Biome::Bones => 7,
            Biome::Hell => 2, // Порода глубин и на поверхности: выжженная земля.
            Biome::Meadow | Biome::City | Biome::Mountains => 0,
        };
        let mut view = Self {
            ground: [ground; WIDTH],
            middle: core::array::from_fn(|x| row(surface, x, 0.25, 0)),
            deep: core::array::from_fn(|x| deep_row(surface, x)),
            water: vec![0; WIDTH * HEIGHT].into_boxed_slice(),
        };
        for y in 0..HEIGHT {
            view.level(cells, y);
        }
        view
    }

    /// Мостит улицы Города котиков, оба края включены.
    pub fn pave(&mut self, (from, to): (i32, i32)) {
        self.ground[from as usize..=to as usize].fill(PAVED);
    }

    pub fn is_paved(&self, x: usize) -> bool {
        self.ground[x] == PAVED
    }

    /// Обновляет гладь там, где вода изменилась. Зовём раз на кадр, а не на каждый перелив.
    pub fn settle(&mut self, cells: &mut Cells) {
        for (y, stirred) in cells.take_stirred().into_iter().enumerate() {
            if stirred {
                self.level(cells, y);
            }
        }
    }

    /// Пересчитывает высоту воды в ряду. Порции в спокойном ряду делятся с остатком,
    /// поэтому округляем всю гладь разом. Одинокая плёнка на суше не видна.
    fn level(&mut self, cells: &Cells, y: usize) {
        let row = y * WIDTH..(y + 1) * WIDTH;
        let levels = &cells.water()[row.clone()];
        let heights = &mut self.water[row];
        let mut start = 0;
        while start < WIDTH {
            let end = levels[start..]
                .iter()
                .position(|&level| level == 0)
                .map_or(WIDTH, |length| start + length);
            if end == start {
                heights[start] = 0;
                start += 1;
                continue;
            }
            let pool = &levels[start..end];
            let (low, high) = pool
                .iter()
                .fold((WATER_FULL, 0), |(low, high), &n| (low.min(n), high.max(n)));
            let total: i32 = pool.iter().map(|&n| i32::from(n)).sum();
            let full = i32::from(WATER_FULL) * (end - start) as i32;
            // Половина пикселя уходит вверх, как у roundi.
            let flat = (2 * SIZE * total + full) / (2 * full);
            for (height, &level) in heights[start..end].iter_mut().zip(pool) {
                *height = if high - low <= 1 && high >= VISIBLE {
                    flat as u8
                } else if level >= VISIBLE {
                    (i32::from(level) * SIZE / i32::from(WATER_FULL)) as u8
                } else {
                    0
                };
            }
            start = end;
        }
    }

    /// Номер картинки атласа для клетки или `NONE`, если она пуста.
    pub fn slot(&self, atlas: &Atlas, cells: &Cells, x: usize, y: usize) -> u16 {
        let i = y * WIDTH + x;
        if self.water[i] > 0 {
            return atlas.slot(id::WATER, self.water_variant(cells, i));
        }
        let tile = cells.tiles()[i];
        if tile == 0 {
            return NONE;
        }
        let sides = open_sides(cells, tile, x as i32, y as i32);
        self.block(atlas, tile, sides, x, y)
    }

    /// Картинка блока, который лежал в этой клетке с такими открытыми сторонами.
    pub fn block(&self, atlas: &Atlas, tile: u8, sides: u8, x: usize, y: usize) -> u16 {
        let hash = (x as i64 * 374_761_393 + y as i64 * 668_265_263) >> 15;
        let texture = hash as usize & (TEXTURES - 1);
        atlas.slot(tile, variant(self.ground_at(x, y), texture, sides))
    }

    /// Какая порода на этой глубине: поверхности, средних пещер или у лавы.
    pub fn ground_at(&self, x: usize, y: usize) -> usize {
        match self.depth_at(x, y) {
            0 => usize::from(self.ground[x]),
            depth => depth,
        }
    }

    /// Слой мира: 0 — земля края, 1 — средние пещеры, 2 — глубина у лавы.
    pub fn depth_at(&self, x: usize, y: usize) -> usize {
        let line = y as i32;
        usize::from(line >= self.middle[x]) + usize::from(line >= self.deep[x])
    }

    /// Высота столба воды от низа клетки. Под потолком светлой кромки нет.
    fn water_variant(&self, cells: &Cells, i: usize) -> usize {
        let mut height = usize::from(self.water[i]);
        for step in 1..=DEPTH {
            let Some(above) = i.checked_sub(step * WIDTH) else {
                break;
            };
            if self.water[above] == 0 {
                let roof = cells.solid(cells.tiles()[above]);
                if step == 1 && height == SIZE as usize && roof {
                    height += 2;
                }
                break;
            }
            height += usize::from(self.water[above]);
        }
        height
    }
}
