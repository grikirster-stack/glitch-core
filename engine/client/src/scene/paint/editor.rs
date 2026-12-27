//! Вид мастерской. Проецируем команды и клетки прямо на экран: при самом
//! дальнем отъезде промежуточный кадр в точках мира был бы в 13 раз больше.
use super::{
    lay, terrain, Canvas, Decor, Draw, Light, Material, Rect, Scene, Vec2, LONGEST, SIZE, ZOOM,
};
use mur_glitch_core::editor::Camera;

/// Команды уже собраны по слоям. Меняем только геометрию, сохраняя исходные
/// области картинок и порядок, в котором команды накладываются друг на друга.
pub(super) fn project(camera: &Camera, list: &mut [Draw]) {
    let point = |p| camera.world_to_screen(p) / ZOOM;
    let scale = (camera.zoom() / ZOOM) as f32;
    for draw in list {
        match draw {
            Draw::Rect(r, _) | Draw::Glow(r, _) | Draw::Picture { to: r, .. } => {
                let a = point(Vec2 { x: r.x, y: r.y });
                let b = point(Vec2 {
                    x: r.right(),
                    y: r.bottom(),
                });
                *r = Rect::new(a.x, a.y, b.x - a.x, b.y - a.y);
            }
            Draw::Line {
                from, to, width, ..
            } => {
                *from = point(*from);
                *to = point(*to);
                *width *= scale;
            }
            Draw::Circle { center, radius, .. } => {
                *center = point(*center);
                *radius *= scale;
            }
            Draw::Triangle(points, _) | Draw::Cone(points, _) => *points = points.map(point),
            Draw::Turned { corners, .. } => *corners = corners.map(point),
            Draw::Blob(points, _) => points.iter_mut().for_each(|p| *p = point(*p)),
        }
    }
}

/// Пиксель мира под серединой каждой точки кадра, как Camera::screen_to_world.
/// Одну таблицу используют все ряды, другую — все столбцы.
fn samples(axis: &mut [i32], center: f32, zoom: f32) {
    let half = axis.len() as f32 * 0.5;
    for (i, sample) in axis.iter_mut().enumerate() {
        *sample = (center + (i as f32 + 0.5 - half) / zoom).floor() as i32;
    }
}

/// Непрерывный участок экрана, попавший в одну клетку.
#[derive(Clone, Copy)]
struct Span<'a> {
    start: usize,
    pixels: &'a [i32],
}

fn spans(axis: &[i32]) -> impl Iterator<Item = (i32, Span<'_>)> {
    let mut start = 0;
    axis.chunk_by(|a, b| a.div_euclid(SIZE) == b.div_euclid(SIZE))
        .map(move |pixels| {
            let span = Span { start, pixels };
            start += pixels.len();
            (pixels[0].div_euclid(SIZE), span)
        })
}

fn block(canvas: &mut Canvas, xs: Span, ys: Span, dots: &[u32; 256], solid: bool) {
    for (i, &y) in ys.pixels.iter().enumerate() {
        let row = &dots[(y.rem_euclid(SIZE) * SIZE) as usize..];
        let line = &mut canvas.row((ys.start + i) as i32)[xs.start..];
        for (below, &x) in line.iter_mut().zip(xs.pixels) {
            let dot = row[x.rem_euclid(SIZE) as usize];
            if solid {
                *below = dot;
            } else {
                lay(below, dot);
            }
        }
    }
}

impl Scene {
    pub(super) fn draw_editor_ground(
        &self,
        canvas: &mut Canvas,
        light: &mut Light,
        camera: &Camera,
    ) {
        let (wide, tall) = canvas.size;
        let center = camera.center();
        let zoom = (camera.zoom() / ZOOM) as f32;
        // Верхние пределы размера кадра из screen::Screen::frame.
        let mut columns = [0; LONGEST.0 as usize];
        let mut rows = [0; LONGEST.1 as usize];
        let xs = &mut columns[..wide as usize];
        let ys = &mut rows[..tall as usize];
        samples(xs, center.x, zoom);
        samples(ys, center.y, zoom);

        // Ореолы уже в точках экрана, тумана в мастерской нет.
        light.seen.clear();
        light
            .seen
            .resize(((tall + SIZE - 1) / SIZE) as usize, 0..wide as usize);
        let world = &self.world;
        let sky = (
            center.x.round() as i32 - wide / 2,
            center.y.round() as i32 - tall / 2,
        );
        let ground = (i32::from(world.walls.iter().copied().max().unwrap_or(0)) + 1) * SIZE;
        let above = ys.partition_point(|&y| y < ground) as i32;
        self.sky
            .draw(canvas.whole(), above, sky, world.clock.seconds);
        let decor = Decor::new(&world.land, world.cells.tiles(), &self.view);
        let cells = |canvas: &mut Canvas, light: &mut Light, layers: (bool, bool)| {
            for (y, down) in spans(ys) {
                for (x, across) in spans(xs) {
                    let mut paint =
                        |dots: &[u32; 256], solid| block(canvas, across, down, dots, solid);
                    if (x as usize) < terrain::WIDTH && (y as usize) < terrain::HEIGHT {
                        self.draw_tile_layers(light, &decor, (x, y), layers, paint);
                    } else if layers.0 {
                        // Край мира может быть посередине кадра. За ним, как в
                        // шейдере SkyBackdrop, продолжается рельеф крайнего столбца.
                        let col = x.clamp(0, terrain::WIDTH as i32 - 1) as usize;
                        if y > i32::from(world.walls[col]) {
                            let depth = self.view.depth_at(col, y as usize);
                            paint(&self.sky.wall((x, y), depth), true);
                        }
                    }
                }
            }
        };
        let behind = &self.behind.list;
        cells(canvas, light, (true, behind.is_empty()));
        if !behind.is_empty() {
            canvas.play(behind, (0, 0), light, Material::Plain);
            cells(canvas, light, (false, true));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use mur_glitch_core::{catalog::Rgba, godot::Variant, world::Clock};

    #[test]
    fn adjacent_cells_cover_every_pixel_once_at_fractional_zoom_and_world_edges() {
        let dots = std::array::from_fn(|i| 0xff000000 | i as u32);
        for (wide, tall, x, y, zoom) in [
            (127, 65, 0., 0., 0.55),
            (153, 71, 100.625, 112.25, 1.6),
            (132, 83, 10240., 2880., 4.4),
        ] {
            let mut view = Variant::Nil;
            view.set("zoom", zoom);
            let size = Vec2::new(wide as f64, tall as f64) * ZOOM;
            let camera = Camera::open(size, Vec2::new(x, y), &view, &mut Clock::default());
            let scale = (camera.zoom() / ZOOM) as f32;
            let (mut xs, mut ys) = (vec![0; wide], vec![0; tall]);
            samples(&mut xs, camera.center().x, scale);
            samples(&mut ys, camera.center().y, scale);
            let mut pixels = vec![0; wide * tall];
            let mut target = Canvas::new(&mut pixels, (wide as i32, tall as i32));
            for (row, down) in spans(&ys) {
                for (col, across) in spans(&xs) {
                    let sample = |s: Span| (s.start as f64 + 0.5) * ZOOM;
                    let at = Vec2::new(sample(across), sample(down));
                    assert_eq!(camera.cell_at(at), (col, row));
                    block(&mut target, across, down, &dots, true);
                }
            }
            for (i, &dot) in pixels.iter().enumerate() {
                let at = Vec2::new((i % wide) as f64 + 0.5, (i / wide) as f64 + 0.5) * ZOOM;
                let p = camera.screen_to_world(at);
                let local = |v: f32| (v.floor() as i32).rem_euclid(SIZE) as usize;
                assert_eq!(dot, dots[local(p.y) * SIZE as usize + local(p.x)]);
            }
            let mut marker = [Draw::Circle {
                center: camera.center(),
                radius: 5.,
                color: Rgba::WHITE,
            }];
            project(&camera, &mut marker);
            let Draw::Circle { center, radius, .. } = marker[0] else {
                unreachable!()
            };
            assert_eq!(center, size / ZOOM * 0.5);
            assert_eq!(radius, 5. * scale);
        }
    }
}
