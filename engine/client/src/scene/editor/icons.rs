//! Значки кистей из EditorPalette и миниатюры Sketches.image.
use crate::{
    render::Canvas,
    scene::{paint::bytes, Scene},
};
use mur_glitch_core::{
    art::{block_icon, SIZE},
    canvas::Rect,
    catalog::{Catalog, Rgba, Tile},
    dna,
    editor::{palette::Brush, sketches::Album},
    godot::Variant,
    pixels::Image,
};

/// Готовим один раз при открытии редактора с атласом этого мира.
pub(super) struct Icons {
    pub(super) tiles: Vec<Image>,
    start: Image,
    pub(super) worker: Image,
    book: Image,
    pub(super) sketches: Vec<(i64, Image)>,
}

impl Icons {
    pub(super) fn new(scene: &Scene, album: &Album) -> Self {
        Self {
            // У воздуха нет картинки в атласе.
            tiles: (1..Tile::COUNT as u8)
                .map(|id| Image::from(&block_icon(&scene.gallery.tiles, id)))
                .collect(),
            start: start(),
            worker: worker(),
            book: book(),
            sketches: album
                .entries()
                .iter()
                .map(|s| (s.int("id", 0), thumbnail(&scene.world.catalog, s)))
                .collect(),
        }
    }
}

/// Одна и та же картинка в палитре и за курсором. Набросок над картой
/// рисуется отдельно, с его настоящими размерами и расположением построек.
pub(super) fn brush_image<'a>(
    scene: &'a Scene,
    icons: &'a Icons,
    brush: Brush,
) -> Option<&'a Image> {
    Some(match brush {
        Brush::Item(item) | Brush::SeedDna(item) => scene.gallery.album.icon(item),
        Brush::Tile(Tile(id)) => icons.tiles.get(usize::from(id).checked_sub(1)?)?,
        Brush::Start => &icons.start,
        Brush::Worker => &icons.worker,
        Brush::Sketch(_) => return None,
    })
}

pub(super) fn draw(
    canvas: &mut Canvas,
    scene: &Scene,
    icons: &Icons,
    brush: Brush,
    [x, y, w, h]: [i32; 4],
) {
    let side = w.min(h);
    if side <= 0 {
        return;
    }
    let (x, y) = (x + (w - side) / 2, y + (h - side) / 2);
    let size = side as f32;
    let mut to = Rect::new(x as f32, y as f32, size, size);
    let image: &Image = match brush {
        Brush::Sketch(id) if id <= 0 => &icons.book,
        Brush::Sketch(id) => {
            let Some((_, image)) = icons.sketches.iter().find(|(key, _)| *key == id) else {
                return;
            };
            canvas.fill(to, bytes(Rgba::rgb(0.06, 0.07, 0.1).alpha(0.9)), (0, 0));
            let scale = size / image.width.max(image.height) as f32;
            // Даже у наброска в один ряд оставляем хотя бы одну точку на экране.
            let fit = |n: i32| (n as f32 * scale).clamp(1., size);
            to.w = fit(image.width);
            to.h = fit(image.height);
            to.x += (size - to.w) * 0.5;
            to.y += (size - to.h) * 0.5;
            image
        }
        _ => {
            let Some(image) = brush_image(scene, icons, brush) else {
                return;
            };
            image
        }
    };
    let from = Rect::new(0., 0., image.width as f32, image.height as f32);
    canvas.picture(image, to, from, [255; 4], (0, 0));
    if matches!(brush, Brush::SeedDna(_)) {
        dna_badge(canvas, scene.world.sower.dna, x, y, side);
    }
}

fn dna_badge(canvas: &mut Canvas, dna: i64, x: i32, y: i32, side: i32) {
    if side < 3 {
        return;
    }
    // В исходной ячейке 42 × 42 на значок приходится 34 точки, на нашивку 13.
    let n = ((side * 13 + 17) / 34).min(side - 2);
    let (x, y) = (x + side - n - 1, y + side - n - 1);
    let border = Rect::new(x as f32, y as f32, n as f32, n as f32).grow(1.);
    canvas.fill(
        border,
        bytes(Rgba::rgb(0.08, 0.08, 0.1).alpha(0.95)),
        (0, 0),
    );
    // Те же нити, что на цветках куста. Без нашивки в углу белый квадрат.
    let thread = |k| u32::from_be_bytes(bytes(dna::color(dna, k))) >> 8;
    let main = if dna == 0 { 0xffffff } else { thread(0) };
    // Нулевая нить прозрачная, сквозь неё видна подложка.
    if main != 0 {
        canvas.rect(x, y, n, n, main);
    }
    let accent = thread(1);
    if accent != 0 {
        canvas.rect(x + n / 2, y, n - n / 2, n / 2, accent);
    }
}

fn thumbnail(catalog: &Catalog, sketch: &Variant) -> Image {
    let w = sketch.int("w", 0) as i32;
    let h = sketch.int("h", 0) as i32;
    let mut image = Image::new(w, h);
    // Album проверяет размер всех трёх слоёв при загрузке.
    let layer = |key| {
        sketch
            .get(key)
            .and_then(Variant::as_bytes)
            .unwrap_or_default()
    };
    let (fluid, sheath) = (layer("fluid"), layer("sheath"));
    for (i, &id) in layer("tiles").iter().enumerate() {
        let tile = Tile(id);
        let color = if tile != Tile::AIR && tile != Tile::WATER {
            catalog.tile(tile).color.alpha(1.)
        } else if tile == Tile::WATER || fluid[i] != 0 {
            Rgba::rgb(0.35, 0.6, 1.).alpha(0.85)
        } else if sheath[i] != 0 {
            Rgba::rgb(0.45, 0.36, 0.3).alpha(0.9)
        } else {
            continue;
        };
        image.set(i as i32 % w, i as i32 / w, color);
    }
    for machine in sketch.list("machines") {
        if let Some(&Variant::Vector2i([x, y])) = machine.get("cell") {
            image.set(x, y, Rgba::rgb(1., 0.85, 0.35));
        }
    }
    for row in sketch.list("plants") {
        let Some([Variant::Int(x), Variant::Int(y), ..]) = row.as_array() else {
            continue;
        };
        if (0..i64::from(w)).contains(x) && (1..=i64::from(h) + 1).contains(y) {
            for dy in [1, 2] {
                image.set(*x as i32, *y as i32 - dy, Rgba::rgb(0.4, 0.85, 0.35));
            }
        }
    }
    image
}

fn rect(image: &mut Image, [x, y, w, h]: [i32; 4], color: Rgba) {
    for row in y..y + h {
        for col in x..x + w {
            image.set(col, row, color);
        }
    }
}

fn start() -> Image {
    let mut image = Image::new(SIZE, SIZE);
    let pole = Rgba::opaque(0xe8e2d0);
    let flag = Rgba::opaque(0xff5a52);
    rect(&mut image, [4, 1, 1, 14], pole);
    rect(&mut image, [5, 1, 1, 14], pole.darkened(0.3));
    for y in 2_i32..=8 {
        let color = if y < 6 { flag } else { flag.darkened(0.2) };
        rect(&mut image, [6, y, 7 - (y - 5).abs(), 1], color);
    }
    rect(&mut image, [2, 15, 7, 1], Rgba::opaque(0x6a4a36));
    image
}

fn worker() -> Image {
    let mut image = Image::new(SIZE, SIZE);
    let dark = Rgba::opaque(0x2a1e24);
    let fur = Rgba::opaque(0xf0d9b0);
    let apron = Rgba::opaque(0x4fb07a);
    for area in [[3, 1, 3, 3], [10, 1, 3, 3], [2, 3, 12, 8], [3, 11, 10, 5]] {
        rect(&mut image, area, dark);
    }
    for area in [[4, 2, 1, 2], [11, 2, 1, 2], [3, 4, 10, 6]] {
        rect(&mut image, area, fur);
    }
    rect(&mut image, [5, 6, 2, 2], dark);
    rect(&mut image, [9, 6, 2, 2], dark);
    rect(&mut image, [7, 8, 2, 1], Rgba::opaque(0xf2a6b4));
    rect(&mut image, [4, 12, 8, 4], apron);
    rect(&mut image, [6, 13, 4, 2], apron.darkened(0.25));
    image
}

fn book() -> Image {
    let mut image = Image::new(SIZE, SIZE);
    let ink = Rgba::opaque(0x3a2a22);
    rect(&mut image, [2, 1, 13, 14], ink);
    rect(&mut image, [3, 2, 11, 12], Rgba::opaque(0xc98a4b));
    rect(&mut image, [5, 3, 8, 10], Rgba::opaque(0xf4ebd6));
    for y in [3, 6, 9, 12] {
        rect(&mut image, [1, y, 3, 1], ink);
    }
    rect(&mut image, [7, 8, 5, 4], Rgba::opaque(0x7fa0d8));
    for k in 0..4 {
        rect(
            &mut image,
            [6 + k, 7 - k, 7 - 2 * k, 1],
            Rgba::opaque(0xd8504a),
        );
    }
    rect(&mut image, [9, 10, 1, 2], ink);
    image
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scene::tests::terrace;
    use mur_glitch_core::{catalog::Item, terrain::Biome};

    #[test]
    fn badge_uses_the_two_low_nibbles_or_white_without_dna() {
        for (dna, base, accent) in [
            (0, 0xffffff, 0xffffff),
            (0x8b4, 0xe0483e, 0x3e6fd8),
            (4, 0xe0483e, 0xe0483e),
        ] {
            let mut dots = [0; 17 * 17];
            dna_badge(&mut Canvas::new(&mut dots, (17, 17)), dna, 0, 0, 17);
            assert_eq!(dots[15 * 17 + 10] & 0xffffff, base);
            assert_eq!(dots[10 * 17 + 15] & 0xffffff, accent);
        }
    }

    #[test]
    fn thumbnail_keeps_layer_order_and_clips_plants() {
        let mut sketch = Variant::Nil;
        sketch.set("w", 5);
        sketch.set("h", 1);
        sketch.set("tiles", vec![Tile::WATER.0, 0, 0, 0, 0]);
        sketch.set("fluid", vec![0_u8, 4, 0, 0, 0]);
        sketch.set("sheath", vec![1_u8; 5]);
        let mut machine = Variant::Nil;
        machine.set("cell", [3, 0]);
        let mut covered = Variant::Nil;
        covered.set("cell", [4, 0]);
        sketch.set("machines", vec![machine, covered]);
        sketch.set("plants", vec![Variant::Array(vec![4.into(), 1.into()])]);
        let image = thumbnail(&Catalog::new(Biome::Meadow), &sketch);
        assert_eq!(
            image.pixels,
            [
                [89, 153, 255, 216],
                [89, 153, 255, 216],
                [114, 91, 76, 229],
                [255, 216, 89, 255],
                [102, 216, 89, 255],
            ]
        );
    }

    #[test]
    fn icons_stay_inside_the_cell_and_sketches_keep_their_shape() {
        let scene = terrace();
        let mut icons = Icons::new(&scene, &Album::default());
        let mut sample = Image::new(4, 2);
        sample.pixels.fill([255, 0, 0, 255]);
        icons.sketches.push((42, sample));
        let mut dots = vec![0; 50 * 50];
        for side in [17, 43] {
            for brush in [
                Brush::Tile(Tile::WATER),
                Brush::Item(Item::CHEST),
                Brush::SeedDna(Item::SEED_APPLE),
                Brush::Start,
                Brush::Worker,
                Brush::Sketch(0),
                Brush::Sketch(42),
            ] {
                dots.fill(0);
                let mut canvas = Canvas::new(&mut dots, (50, 50));
                draw(&mut canvas, &scene, &icons, brush, [3, 3, side, side]);
                assert!(dots.iter().any(|&p| p != 0), "{brush:?}");
                let inside = 3..3 + side as usize;
                for (i, &p) in dots.iter().enumerate() {
                    if !inside.contains(&(i % 50)) || !inside.contains(&(i / 50)) {
                        assert_eq!(p, 0, "{brush:?}");
                    }
                }
            }
        }
        dots.fill(0);
        let mut canvas = Canvas::new(&mut dots, (50, 50));
        draw(
            &mut canvas,
            &scene,
            &icons,
            Brush::Sketch(42),
            [4, 5, 20, 20],
        );
        for (i, &p) in dots.iter().enumerate() {
            let red = (4..24).contains(&(i % 50)) && (10..20).contains(&(i / 50));
            assert_eq!(p & 0xffffff == 0xff0000, red);
        }
    }
}
