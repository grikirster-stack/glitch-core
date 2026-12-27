//! Набросок под курсором (MapEditor._draw_sketch). Рамка и подпись остаются
//! одного экранного кегля, содержимое меняет масштаб вместе с миром.
use crate::{
    render::Canvas,
    scene::{paint::bytes, Scene},
    text,
};
use mur_glitch_core::{
    beams::STEPS,
    body::TILE,
    canvas::{Draw, Rect},
    catalog::{Machine, Rgba, Tile},
    editor::stroke::sketch_rect,
    godot::Variant,
    math::Vec2,
    pixels::Image,
    worldgen::Cell,
};

const ICONS_MAX: i32 = 900;
const SKETCH: u32 = 0x99d9ff;
const DARK: Rgba = Rgba::rgb(0.05, 0.05, 0.08).alpha(0.85);
const LOOK: Rgba = Rgba::rgb(1., 0.86, 0.45);

impl Scene {
    /// Клетки и постройки уже отражены. Миниатюра в палитре всегда исходная.
    pub(in crate::scene::editor) fn draw_sketch(
        &self,
        canvas: &mut Canvas,
        sketch: &Variant,
        foot: Cell,
        flipped: bool,
    ) {
        let Some([x, y, w, h]) = sketch_rect(sketch, foot) else {
            return;
        };
        let Some(editor) = &self.editor else {
            return;
        };
        let camera = &editor.camera;
        let corner = camera.world_to_screen(Vec2::new(x.into(), y.into()) * TILE) * 0.5;
        let t = (TILE * camera.zoom() * 0.5) as f32;
        let rect = Rect::new(corner.x, corner.y, w as f32 * t, h as f32 * t);
        canvas.fill(rect, bytes(Rgba::rgb(0.6, 0.85, 1.).alpha(0.1)), (0, 0));
        if w * h <= ICONS_MAX {
            self.sketch_cells(canvas, sketch, corner, w, t);
        } else {
            let id = sketch.int("id", 0);
            let thumbs = &editor.panel.icons.sketches;
            if let Some((_, image)) = thumbs.iter().find(|(key, _)| *key == id) {
                picture(canvas, image, rect, 179, flipped);
            }
        }
        outline(canvas, rect);

        let [left, top, right, _] = self.shape.insets;
        let title = sketch.text("title", "");
        let mark = if flipped { " · " } else { "" };
        let line = format!("{title} · {w} × {h}{mark}");
        let width = text::width(&line, 1);
        let room = canvas.size.0 - right - width - if flipped { 12 } else { 3 };
        let mut x = (rect.x.round() as i32).clamp(left + 3, room.max(left + 3));
        let mut y = (rect.y.round() as i32 - 11).max(top + self.editor_bar()[0].0[3] + 10);
        // В портретном режиме панель инструментов может закрыть подпись
        // даже у наброска в самом центре. Сначала пробуем место под рамкой.
        if let Some(keys) = self.toolbar() {
            let [u, v, _, _] = keys[0].1;
            let [_, b, _, h] = keys[7].1;
            if x + width + 12 > u && y + 9 > v && y < b + h {
                let below = rect.bottom().round() as i32 + 4;
                if below >= b + h && below + 12 < self.quick_top() - 24 {
                    y = below;
                } else {
                    x = (u - width - 14).max(left + 3);
                }
            }
        }
        for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
            canvas.fading_label(x + dx, y + dy, &line, 0x0d0d14, 217);
        }
        canvas.label(x, y, 1, &line, SKETCH);
        if flipped {
            flip_mark(canvas, (x + width + 5, y + 4), 1, 0x0d0d14);
            flip_mark(canvas, (x + width + 4, y + 3), 1, SKETCH);
        }
    }

    fn sketch_cells(&self, canvas: &mut Canvas, s: &Variant, corner: Vec2, w: i32, t: f32) {
        let icons = &self.editor.as_ref().unwrap().panel.icons;
        let cell =
            |x: i32, y: i32| Rect::new(corner.x + x as f32 * t, corner.y + y as f32 * t, t, t);
        let view = Rect::new(0., 0., canvas.size.0 as f32, canvas.size.1 as f32);
        let layer = |key| s.get(key).and_then(Variant::as_bytes).unwrap_or_default();
        let (fluid, sheath) = (layer("fluid"), layer("sheath"));
        for (i, &id) in layer("tiles").iter().enumerate() {
            let to = cell(i as i32 % w, i as i32 / w);
            if !view.intersects(to) {
                continue;
            }
            if !matches!(Tile(id), Tile::AIR | Tile::WATER) {
                if let Some(tile) = icons.tiles.get(usize::from(id) - 1) {
                    picture(canvas, tile, to, 179, false);
                }
            } else if Tile(id) == Tile::WATER || fluid[i] != 0 {
                canvas.fill(to, [89, 153, 255, 115], (0, 0));
            } else if sheath[i] != 0 {
                canvas.fill(to, [115, 92, 77, 115], (0, 0));
            }
        }
        for machine in s.list("machines") {
            let Some(&Variant::Vector2i([x, y])) = machine.get("cell") else {
                continue;
            };
            let to = cell(x, y);
            if !view.intersects(to.grow(t)) {
                continue;
            }
            let kind = Machine::from_key(machine.text("kind", ""));
            if let Some(item) = kind.and_then(Machine::item) {
                picture(canvas, self.gallery.album.icon(item), to, 204, false);
            } else {
                canvas.fill(to, [255, 217, 89, 153], (0, 0));
            }
            let at = Vec2 {
                x: to.x + t * 0.5,
                y: to.y + t * 0.5,
            };
            look(canvas, kind, machine.int("dir", 0) as usize & 7, at, t);
        }
        // Трос крепится в 44 пикселях мира над полом станции.
        let attach = |x: &Variant, y: &Variant| {
            let x = x.as_int().unwrap_or(0) as f64 + 0.5;
            let y = y.as_int().unwrap_or(0) as f64 + 1. - 44. / TILE;
            corner + Vec2::new(x, y) * f64::from(t)
        };
        for row in s.list("ropes") {
            if let Some([x, y, u, v]) = row.as_array() {
                canvas.over(&Draw::Line {
                    from: attach(x, y),
                    to: attach(u, v),
                    width: 1.,
                    color: Rgba::hex(0x8c97aacc),
                });
            }
        }
        for row in s.list("plants") {
            if let Some([Variant::Int(x), Variant::Int(y), ..]) = row.as_array() {
                let mut tree = cell(*x as i32, *y as i32);
                tree.y -= 2. * t;
                tree.h = 2. * t;
                canvas.fill(tree, [102, 217, 89, 115], (0, 0));
            }
        }
    }
}

fn picture(canvas: &mut Canvas, image: &Image, to: Rect, alpha: u8, flip: bool) {
    let mut from = Rect::new(0., 0., image.width as f32, image.height as f32);
    if flip {
        from.x = from.w;
        from.w = -from.w;
    }
    canvas.picture(image, to, from, [255, 255, 255, alpha], (0, 0));
}

/// У зеркала видна плоскость стекла, у пресса стрелка смотрит на выход.
fn look(canvas: &mut Canvas, kind: Option<Machine>, d: usize, at: Vec2, t: f32) {
    use Machine::*;
    let direction = match kind {
        Some(Mirror) => {
            let rise = if d >= 4 { 0.17 } else { 0.4 };
            let half = Vec2::new(0.4, if d & 1 == 1 { rise } else { -rise }) * f64::from(t);
            for (width, color) in [(0.24, DARK), (0.12, LOOK)] {
                canvas.over(&Draw::Line {
                    from: at - half,
                    to: at + half,
                    width: (t * width).max(1.),
                    color,
                });
            }
            return;
        }
        Some(
            Ember | Burner | Collector | Accumulator | Mixer | Neuron | Prism | Dispenser | Cart,
        ) => d,
        Some(Press) => (d + 2) & 3,
        Some(Goal | Hoop | Clockwork) => (d & 1) * 2,
        _ => return,
    };
    let (x, y) = STEPS[direction];
    let way = Vec2::new(x.into(), y.into()).normalized() * f64::from(t);
    let wing = Vec2::new(way.y(), -way.x()) * 0.22;
    let tip = at + way * 0.62;
    let back = tip - way * 0.3;
    let edge = back - way * 0.05;
    canvas.over(&Draw::Triangle(
        [tip + way * 0.1, edge + wing * 1.45, edge - wing * 1.45],
        DARK,
    ));
    canvas.over(&Draw::Triangle([tip, back + wing, back - wing], LOOK));
}

/// В кадре клиента штрих занимает три точки, промежуток две. Считаем
/// от углов по часовой стрелке, даже когда они за краями экрана.
fn outline(canvas: &mut Canvas, rect: Rect) {
    let edge = |v: f32| (v - 0.5).ceil() as i32;
    let (x, y) = (edge(rect.x), edge(rect.y));
    let (r, b) = (edge(rect.right()), edge(rect.bottom()));
    let (wide, tall) = canvas.size;
    canvas.border(x, y, r - x, b - y, 0x0d0d14);
    for u in x.max(0)..r.min(wide) {
        if (u - x) % 5 < 3 {
            canvas.rect(u, y, 1, 1, SKETCH);
        }
        if (r - 1 - u) % 5 < 3 {
            canvas.rect(u, b - 1, 1, 1, SKETCH);
        }
    }
    for v in y.max(0)..b.min(tall) {
        if (v - y) % 5 < 3 {
            canvas.rect(r - 1, v, 1, 1, SKETCH);
        }
        if (b - 1 - v) % 5 < 3 {
            canvas.rect(x, v, 1, 1, SKETCH);
        }
    }
}

/// Знак ⇆ на кнопке и рядом с размером отражённого наброска, 9 × 7 точек.
pub(in crate::scene::editor) fn flip_mark(
    canvas: &mut Canvas,
    center: (i32, i32),
    scale: i32,
    color: u32,
) {
    let (x, y) = (center.0 - 9 * scale / 2, center.1 - 7 * scale / 2);
    for (col, row) in [(1, 1), (7, 5)] {
        canvas.rect(x, y + row * scale, 9 * scale, scale, color);
        for dy in [-1, 1] {
            canvas.rect(x + col * scale, y + (row + dy) * scale, scale, scale, color);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_clipped_thumbnail_keeps_its_anchor_in_both_directions() {
        let mut image = Image::new(3, 1);
        image
            .pixels
            .copy_from_slice(&[[255, 0, 0, 255], [0, 255, 0, 255], [0, 0, 255, 255]]);
        let mut pixels = [0; 4];
        let mut canvas = Canvas::new(&mut pixels, (4, 1));
        let to = Rect::new(-1., 0., 6., 1.);
        picture(&mut canvas, &image, to, 255, false);
        assert_eq!(
            canvas.row(0),
            [0xffff0000, 0xff00ff00, 0xff00ff00, 0xff0000ff]
        );
        picture(&mut canvas, &image, to, 255, true);
        assert_eq!(
            canvas.row(0),
            [0xff0000ff, 0xff00ff00, 0xff00ff00, 0xffff0000]
        );
    }

    #[test]
    fn facing_arrows_do_not_turn_machine_settings_into_directions() {
        let mut pixels = [0; 32 * 32];
        let mut canvas = Canvas::new(&mut pixels, (32, 32));
        let center = Vec2::new(16., 16.);
        look(&mut canvas, Some(Machine::Sensor), 0, center, 16.);
        assert!(canvas.whole().iter().all(|&p| p == 0));
        for (kind, dir, x) in [
            (Machine::Ember, 0, 23),
            (Machine::Press, 0, 8),
            (Machine::Goal, 1, 8),
        ] {
            look(&mut canvas, Some(kind), dir, center, 16.);
            assert_ne!(canvas.row(16)[x], 0);
            assert_eq!(canvas.row(16)[31 - x], 0);
            canvas.whole().fill(0);
        }
    }
}
