//! Инструменты под миникартой. Между кнопками остаётся видимый зазор,
//! но касание в нём тоже забирает панель, чтобы не оставить мазок в мире.
use super::{hud, inside, text, Area, Canvas, Device, Scene, MINT};
use mur_glitch_core::editor::palette::Tool;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Command {
    Brush,
    Eraser,
    Hand,
    Frame,
    Seed,
    Flip,
    Latest,
    Smaller,
    Larger,
    Undo,
    Redo,
}

impl Scene {
    pub(super) fn toolbar(&self) -> Option<[(Command, Area); 9]> {
        use Command::*;
        if self.device == Device::Gamepad || self.editor.is_none() || self.has_window() {
            return None;
        }
        let [x, y, w, h] = self.map_area();
        let [_, by, _, bh] = self.editor_bar()[0].0;
        let top = (y + h).max(by + bh) + 5;
        let right = x + w;
        // На телефоне ширина растёт под палец, но середина карты остаётся свободной.
        let thumb = (48. * self.shape.thumb).round() as i32;
        let side = if self.by_touch() {
            thumb
        } else {
            (w / 4).max(38)
        };
        let side = side.min((right - self.shape.size.0 / 2 - 24) / 5);
        // Пятая кнопка добавляется только сверху. Под ней можно начать щипок.
        let height = if self.by_touch() { side } else { 32 };
        let height = height.min((self.quick_top() - 68 - top) / 2);
        if side < 26 || height < 22 {
            return None;
        }
        let cell = |row, col| [right - (4 - col) * side, top + row * height, side, height];
        let sketch = self.editor.as_ref()?.panel.sketch_id().is_some();
        Some([
            (Brush, cell(0, 0)),
            (Eraser, cell(0, 1)),
            (Hand, cell(0, 2)),
            (Frame, cell(0, 3)),
            (Seed, cell(0, -1)),
            (if sketch { Flip } else { Smaller }, cell(1, 0)),
            (if sketch { Latest } else { Larger }, cell(1, 1)),
            (Undo, cell(1, 2)),
            (Redo, cell(1, 3)),
        ])
    }

    pub(super) fn toolbar_hit(&self, point: (i32, i32)) -> Option<Command> {
        self.toolbar()?
            .into_iter()
            .find_map(|(cmd, area)| inside(area, point).then_some(cmd))
    }

    pub(super) fn draw_toolbar(&self, canvas: &mut Canvas) {
        use Command::*;
        let Some(buttons) = self.toolbar() else {
            return;
        };
        let editor = self.editor.as_ref().unwrap();
        let tools = &editor.panel.tools;
        let keys = self.device == Device::Keys;
        for (command, area) in buttons {
            let active = matches!(
                (command, tools.tool()),
                (Brush, Tool::Brush)
                    | (Eraser, Tool::Eraser)
                    | (Hand, Tool::Hand)
                    | (Frame, Tool::Area)
                    | (Seed, Tool::Seed)
            ) || command == Flip && editor.panel.sketch.flipped;
            let off = match command {
                Smaller => tools.size() == 1,
                Larger => tools.size() == 9,
                Undo => editor.history.undo_len() == 0,
                Redo => editor.history.redo_len() == 0,
                _ => false,
            };
            let hot = keys && !off && inside(area, self.pointer);
            let (fill, edge, ink) = if active {
                (0x27524e, 0xffdb72, hud::LINE)
            } else if off {
                (hud::PLATE, 0x604c51, 0x998e91)
            } else if hot {
                (0x654e50, hud::LINE, hud::LINE)
            } else {
                (hud::PLATE, MINT, hud::LINE)
            };
            let [x, y, w, h] = area;
            canvas.panel(x + 1, y + 1, w - 2, h - 2, fill);
            canvas.border(x + 1, y + 1, w - 2, h - 2, edge);
            if active {
                canvas.border(x + 2, y + 2, w - 4, h - 4, edge);
            }
            command.glyph(canvas, area, keys, ink, tools.density());
        }
    }

    pub(super) fn toolbar_summary(&self) -> String {
        let Some(
            [(_, paint), _, (_, hand), (_, area), (_, seed), (cmd, mirror), _, (_, undo), (_, redo)],
        ) = self.toolbar()
        else {
            return String::new();
        };
        let center = |[x, y, w, h]: Area| (x + w / 2, y + h / 2);
        let (hx, hy) = center(hand);
        let (ax, ay) = center(area);
        let (sx, sy) = center(seed);
        let (px, py) = center(paint);
        let (ux, uy) = center(undo);
        let (rx, ry) = center(redo);
        let flip = if cmd == Command::Flip {
            let (fx, fy) = center(mirror);
            format!(" flip_x={fx} flip_y={fy}")
        } else {
            String::new()
        };
        format!("hand_x={hx} hand_y={hy} paint_x={px} paint_y={py} undo_x={ux} undo_y={uy} redo_x={rx} redo_y={ry} area_x={ax} area_y={ay} seed_x={sx} seed_y={sy}{flip}{}", self.area_summary())
    }
}

impl Command {
    fn glyph(self, canvas: &mut Canvas, [x, y, w, h]: Area, keys: bool, ink: u32, density: usize) {
        use Command::*;
        let arrow: [u8; 8] = [0, 0x20, 0x60, 0xfe, 0x63, 0x23, 0x06, 0x1c];
        let (name, rows) = match self {
            Brush => (
                if keys { "B Кисть" } else { "Кисть" },
                [0x06, 0x0b, 0x1d, 0x3e, 0x7c, 0x78, 0xb0, 0xc0],
            ),
            Eraser => (
                if keys {
                    "X Ластик"
                } else {
                    "Ластик"
                },
                [0x08, 0x1c, 0x3e, 0x5f, 0x8e, 0x44, 0x28, 0x1f],
            ),
            Hand => (
                if keys { "H Рука" } else { "Рука" },
                [0x14, 0x55, 0x55, 0x55, 0x7f, 0xff, 0x7f, 0x3e],
            ),
            Frame => (
                if keys { "G Рамка" } else { "Рамка" },
                [0xdb, 0x81, 0x00, 0x81, 0x81, 0x00, 0x81, 0xdb],
            ),
            Seed => (
                if keys {
                    "V Сеятель"
                } else {
                    "Сеятель"
                },
                match density {
                    0 => [0xc0, 0xc0, 0, 0x03, 0x03, 0, 0x18, 0x18],
                    1 => [0xc3, 0xc3, 0, 0xd8, 0xd8, 0, 0x1b, 0x1b],
                    _ => [0xdb, 0xdb, 0, 0xdb, 0xdb, 0, 0xdb, 0xdb],
                },
            ),
            Flip => (
                if keys {
                    "F Отразить"
                } else {
                    "Отразить"
                },
                [0x00, 0x04, 0xfe, 0x04, 0x20, 0x7f, 0x20, 0x00],
            ),
            Latest => (
                if keys { "Ctrl V" } else { "Свежий" },
                [0x78, 0x48, 0x7f, 0x51, 0x71, 0x11, 0x11, 0x1f],
            ),
            Smaller => ("Меньше", [0, 0, 0, 0x7e, 0x7e, 0, 0, 0]),
            Larger => ("Больше", [0, 0x18, 0x18, 0x7e, 0x7e, 0x18, 0x18, 0]),
            Undo => ("Отмена", arrow),
            Redo => ("Повтор", arrow.map(u8::reverse_bits)),
        };
        let name = if keys && text::width(name, 1) > w - 6 {
            name.split_once(' ').map_or(name, |(key, _)| key)
        } else {
            name
        };
        let label = text::width(name, 1);
        let caption = h >= 30 && label <= w - 6;
        let extra = if caption { 9 } else { 0 };
        let scale = ((h - extra - 6).min(w - 6) / 8).clamp(1, 4);
        let top = y + (h - extra - 8 * scale) / 2;
        canvas.symbol(x + (w - 8 * scale) / 2, top, scale, &rows, 8, ink);
        if caption {
            canvas.label(x + (w - label) / 2, top + 8 * scale + 2, 1, name, ink);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{scene::tests::terrace, Screen};
    use mur_glitch_core::world::Pace;

    #[test]
    fn toolbar_fits_under_the_map_and_leaves_the_center_free() {
        let mut scene = terrace();
        scene.world.clock.pace = Pace::Workshop;
        scene.world.hero.safe = true;
        assert!(scene.toggle_editor());
        for (device, size, dpi, insets) in [
            (Device::Keys, (1366, 768), 0, [0; 4]),
            (Device::Touch, (2400, 1080), 420, [96, 0, 45, 20]),
            (Device::Touch, (1080, 2400), 420, [0, 96, 0, 64]),
            (Device::Touch, (1280, 720), 640, [48, 0, 48, 36]),
        ] {
            scene.fit(Screen { size, dpi, insets }.frame(), device);
            let [_, top, _, tall] = scene.map_area();
            let (wide, high) = scene.shape.size;
            assert_eq!(scene.toolbar_hit((wide / 2, high / 2)), None);
            for (cmd, [x, y, w, h]) in scene.toolbar().unwrap() {
                assert!(x > wide / 2 && x + w <= wide - scene.shape.insets[2]);
                assert!(y > top + tall && y + h < scene.quick_top() - 24);
                if device == Device::Touch {
                    assert!(w >= 48 && h >= 48);
                }
                for point in [(x, y), (x + w / 2, y + h / 2), (x + w - 1, y + h - 1)] {
                    assert_eq!(scene.toolbar_hit(point), Some(cmd));
                }
            }
        }
        scene.play_with(Device::Gamepad);
        assert!(scene.toolbar().is_none());
    }
}
