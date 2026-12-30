//! Кнопки у рамки. Рисунок и нажатие используют одни и те же клетки экрана.
use super::super::{icons, panel::Layout, tool_control};
use super::{inside, Area, Canvas, Choice, Device, Scene};
use crate::text;
use mur_glitch_core::editor::stroke::area::fill_denial;

const GAP: i32 = 4;
const PAD: i32 = 6;
const ACTIONS: [Choice; 4] = [Choice::Fill, Choice::Clear, Choice::Copy, Choice::Drop];
const LABELS: [&str; 4] = ["Залить", "Очистить", "В наброски", "×"];

struct Strip {
    buttons: [Area; 4],
    scale: i32,
    /// Подписи на языке игрока: по ним и ширина кнопок.
    labels: [&'static str; 4],
}

/// В узком проходе между палитрой и инструментами переносим целые кнопки.
/// Каждый ряд центрируем у видимой части рамки, сначала пробуем над ней.
fn fit(
    room: Area,
    selection: Area,
    side: i32,
    scale: i32,
    labels: [&'static str; 4],
) -> Option<Strip> {
    let [left, top, width, height] = room;
    let [x, y, w, h] = selection;
    let middle = x + w / 2;
    let button_width = |label| text::width(label, scale) + side + PAD;
    let widths = [
        button_width(labels[0]),
        button_width(labels[1]),
        text::width(labels[2], scale) + 2 * PAD,
        side,
    ];
    let mut buttons = [[0; 4]; 4];
    let mut first = 0;
    let mut dy = 0;
    while first < widths.len() {
        let mut last = first + 1;
        let mut row = widths[first];
        if row > width || dy + side > height {
            return None;
        }
        while last < widths.len() && row + GAP + widths[last] <= width {
            row += GAP + widths[last];
            last += 1;
        }
        let mut u = (middle - row / 2).clamp(left, left + width - row);
        for i in first..last {
            buttons[i] = [u, dy, widths[i], side];
            u += widths[i] + GAP;
        }
        first = last;
        dy += side + GAP;
    }
    let tall = dy - GAP;
    let above = y - PAD - tall;
    let v = if above >= top {
        above
    } else {
        y + h + super::LABEL_HEIGHT + PAD
    };
    for b in &mut buttons {
        b[1] += v.clamp(top, top + height - tall);
    }
    Some(Strip {
        buttons,
        scale,
        labels,
    })
}

impl Scene {
    fn area_strip(&self) -> Option<Strip> {
        let editor = self.editor.as_ref()?;
        if self.device == Device::Gamepad
            || self.has_window()
            || !editor.fingers.is_empty()
            || editor.panel.sampling
        {
            return None;
        }
        let [x, y, w, h] = self.selection_rect()?;
        let (wide, tall) = self.shape.size;
        let [l, t, r, b] = self.shape.insets;
        let (x1, y1) = ((x + w).min(wide - r), (y + h).min(tall - b));
        let (x, y) = (x.max(l), y.max(t));
        if x1 <= x || y1 <= y {
            return None;
        }
        let selection = [x, y, x1 - x, y1 - y];
        let left = if editor.panel.open {
            let [px, _, pw, _] = Layout::new(self).plate;
            px + pw + PAD
        } else {
            l + 8
        };
        let [_, by, _, bh] = self.editor_bar()[0].0;
        let top = by + bh + PAD;
        let quick = self.quick_top();
        let [mx, my, _, mh] = self.map_area();
        let (mut right, mut below) = (mx, my + mh);
        for (_, [u, v, _, height]) in self.toolbar().into_iter().flatten() {
            right = right.min(u);
            below = below.max(v + height);
        }
        // Справа от рамки могут оказаться и карта, и более широкая панель.
        // Под ними полоса снова может занять всю ширину до выреза.
        let rooms = [(right - PAD, top), (wide - r - 8, below + PAD)];
        let side = if self.by_touch() {
            bh.clamp(44, 56)
        } else {
            30
        };
        let labels = LABELS.map(|label| self.lang.text(label));
        // Обычно оставляем место трём уведомлениям. На низком экране
        // обязательны только быстрый ряд и строка состояния.
        for bottom in [quick - 68, quick - 24] {
            for scale in (1..=if side >= 44 { 2 } else { 1 }).rev() {
                let choices = rooms.into_iter().filter_map(|(end, start)| {
                    let room = [left, start, end - left, bottom - start];
                    fit(room, selection, side, scale, labels)
                });
                let best = choices.min_by_key(|s| {
                    let [u, v, _, _] = s.buttons[0];
                    let [a, z, width, _] = s.buttons[3];
                    let overlaps = v < y1 && z + side > y;
                    let dx = ((u + a + width) - (x + x1)).abs();
                    (overlaps, z - v, v >= y, dx)
                });
                if best.is_some() {
                    return best;
                }
            }
        }
        None
    }

    pub(in crate::scene::editor) fn area_buttons(&self) -> Option<[Area; 4]> {
        Some(self.area_strip()?.buttons)
    }

    pub(in crate::scene::editor) fn area_summary(&self) -> String {
        let Some(strip) = self.area_strip() else {
            return String::new();
        };
        let [[fx, fy], [cx, cy], [sx, sy], [dx, dy]] =
            strip.buttons.map(|[x, y, w, h]| [x + w / 2, y + h / 2]);
        format!(" fill_x={fx} fill_y={fy} clear_x={cx} clear_y={cy} copy_x={sx} copy_y={sy} drop_x={dx} drop_y={dy}")
    }

    pub(in crate::scene::editor) fn area_button(&self, point: (i32, i32)) -> Option<Choice> {
        let buttons = self.area_strip()?.buttons;
        let mut hit = None;
        for (choice, area @ [x, y, w, h]) in ACTIONS.into_iter().zip(buttons) {
            if inside(area, point) {
                return Some(choice);
            }
            // Как у подложки в EditorPanel, щель между соседними кнопками
            // тоже принадлежит панели, даже если на неё нажали правой.
            if inside([x - 3, y - 3, w + 6, h + 6], point) {
                hit = Some(Choice::Gap);
            }
        }
        hit
    }

    pub(in crate::scene::editor) fn draw_area_buttons(&self, canvas: &mut Canvas) {
        let Some(strip) = self.area_strip() else {
            return;
        };
        let Strip {
            buttons,
            scale,
            labels,
        } = strip;
        let panel = &self.editor.as_ref().unwrap().panel;
        let brush = panel.tools.brush();
        let denied = !self.world.is_workshop() || fill_denial(brush, self.by_touch()).is_some();
        for (i, area @ [x, y, _, h]) in buttons.into_iter().enumerate() {
            if matches!(ACTIONS[i], Choice::Copy | Choice::Drop) {
                self.editor_key(canvas, area, labels[i], false);
                continue;
            }
            let fill = matches!(ACTIONS[i], Choice::Fill);
            let off = fill && denied;
            let hot = !off && self.device == Device::Keys && inside(area, self.pointer);
            let ink = tool_control(canvas, area, false, hot, off);
            if fill {
                if let Some(brush) = brush {
                    let square = [x + PAD, y + PAD, h - 2 * PAD, h - 2 * PAD];
                    icons::draw(canvas, self, &panel.icons, brush, square);
                }
            } else {
                let eraser = [0x08, 0x1c, 0x3e, 0x5f, 0x8e, 0x44, 0x28, 0x1f];
                let n = ((h - 10) / 8).min(4);
                let pad = (h - n * 8) / 2;
                canvas.symbol(x + pad, y + pad, n, &eraser, 8, ink);
            }
            canvas.label(x + h, y + (h - 7 * scale) / 2, scale, labels[i], ink);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_strip_prefers_the_top_and_skips_below_a_high_selection() {
        let room = [80, 46, 400, 208];
        let above = fit(room, [259, 126, 42, 16], 30, 1, LABELS);
        let above = above.unwrap().buttons;
        let below = fit(room, [259, 46, 42, 16], 30, 1, LABELS);
        let below = below.unwrap().buttons;
        assert_eq!(above[0][1] + 30 + PAD, 126);
        assert_eq!(below[0][1], 46 + 16 + 3 + 13 + PAD);
        assert_eq!(above[0][0] + above[3][0] + above[3][2], 2 * 280);
    }

    #[test]
    fn narrow_rooms_wrap_whole_buttons_or_hide_the_strip() {
        let room = [210, 64, 160, 224];
        let selection = [0, 0, 640, 360];
        let buttons = fit(room, selection, 48, 1, LABELS).unwrap().buttons;
        assert!(buttons[0][1] < buttons[1][1]);
        for (i, [x, y, w, h]) in buttons.into_iter().enumerate() {
            assert!(inside(room, (x, y)) && inside(room, (x + w - 1, y + h - 1)));
            for &[u, v, a, b] in &buttons[..i] {
                assert!(x + w <= u || u + a <= x || y + h <= v || v + b <= y);
            }
        }
        assert!(fit([210, 64, 160, 90], selection, 48, 1, LABELS).is_none());
    }
}
