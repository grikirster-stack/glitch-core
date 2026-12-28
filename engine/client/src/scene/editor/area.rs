//! Рамка живёт в координатах карты. До отпускания кнопки или пальца
//! меняется только её контур, поэтому щипок не требует отката мира.
use super::{
    ink::Source, inside, screen, text, Area, Canvas, Device, Editor, Scene, Vec2, MINT, TILE,
};
use crate::{render::blend, title};
use mur_glitch_core::{
    editor::{palette::Tool, stroke::area::area_rect},
    math::round,
    worldgen::Cell,
};

mod strip;

// Зазор в три пикселя и плашка размера рамки.
const LABEL_HEIGHT: i32 = 3 + 13;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Choice {
    Fill,
    Clear,
    Copy,
    Drop,
    Gap,
}

#[derive(Clone, Copy)]
struct Drag {
    from: Cell,
    wait: u8,
    source: Source,
    clear: bool,
}

#[derive(Default)]
pub(super) struct Selection {
    cells: Option<[i32; 4]>,
    drag: Option<Drag>,
}

impl Selection {
    pub(super) fn rect(&self) -> Option<[i32; 4]> {
        self.cells.filter(|_| self.drag.is_none())
    }

    pub(super) fn ready(&self) -> bool {
        self.rect().is_some()
    }

    pub(super) fn dragging(&self) -> bool {
        self.drag.is_some()
    }

    pub(super) fn cancel_drag(&mut self) {
        self.drag = None;
    }
}

impl Editor {
    fn area_cell(&self, at: Vec2) -> Cell {
        let (x, y) = self.camera.cell_at(at);
        Cell { x, y }
    }

    pub(super) fn begin_area(&mut self, source: Source, at: Vec2, clear: bool, touch: bool) {
        self.area.drag = Some(Drag {
            from: self.area_cell(at),
            wait: if touch { super::ink::TOUCH_WAIT } else { 0 },
            source,
            clear,
        });
    }

    // До третьего такта это ещё может оказаться щипок или короткий тап.
    pub(super) fn tick_area(&mut self) {
        let Some(drag) = self.area.drag.as_mut().filter(|d| d.wait > 0) else {
            return;
        };
        drag.wait -= 1;
        if drag.wait == 0 {
            if let [(_, at)] = self.fingers.as_slice() {
                let (x, y) = self.camera.cell_at(*at);
                drag.from = Cell { x, y };
            }
        }
    }

    fn pixels(&self, [x, y, w, h]: [i32; 4]) -> Area {
        let point = |x, y| {
            let at = Vec2::new(f64::from(x) * TILE, f64::from(y) * TILE);
            let p = self.camera.world_to_screen(at) * 0.5;
            (round(p.x()), round(p.y()))
        };
        let (u, v) = point(x, y);
        let (r, b) = point(x + w, y + h);
        [u, v, r - u, b - v]
    }
}

impl Scene {
    pub(super) fn finish_area(&mut self, source: Source, at: Vec2) {
        let Some(e) = self.editor.as_mut() else {
            return;
        };
        let Some(drag) = e.area.drag.filter(|d| d.source == source) else {
            return;
        };
        e.area.cancel_drag();
        if e.panel.tools.tool() != Tool::Area {
            return;
        }
        let end = e.area_cell(at);
        let from = if drag.wait == 0 { drag.from } else { end };
        e.area.cells = Some(area_rect(from, end));
        if drag.clear {
            self.area_action(Choice::Clear);
        }
    }

    pub(crate) fn area_key(&mut self, key: u8) -> bool {
        let choice = match key {
            0x0d => Choice::Fill,
            0x2e | 0x08 => Choice::Clear,
            0x1b => Choice::Drop,
            _ => return false,
        };
        let Some(e) = self.editor.as_ref() else {
            return false;
        };
        if e.panel.tools.tool() != Tool::Area
            || !(e.area.ready() || choice == Choice::Drop && e.area.dragging())
        {
            return false;
        }
        self.area_action(choice);
        true
    }

    pub(super) fn area_action(&mut self, choice: Choice) {
        if matches!(choice, Choice::Gap | Choice::Copy) {
            return;
        }
        let touch = self.by_touch();
        let e = self.editor.as_mut().unwrap();
        if choice == Choice::Drop {
            e.area = Selection::default();
            return;
        }
        let Some([x, y, w, h]) = e.area.cells else {
            return;
        };
        let before = e.history.strokes;
        let result = e.history.area(
            &mut self.world,
            &e.panel.tools,
            Cell { x, y },
            Cell {
                x: x + w - 1,
                y: y + h - 1,
            },
            choice == Choice::Clear,
            touch,
        );
        e.dirty |= e.history.strokes != before;
        e.fragments(&self.world, &mut self.sparks);
        if let Some(lift) = e.history.take_lift() {
            self.say(&super::words::cable::lift(lift, false));
        } else if let Some(note) = result.note {
            self.say(&note);
        }
    }

    fn selection_rect(&self) -> Option<Area> {
        let e = self.editor.as_ref()?;
        if e.panel.tools.tool() != Tool::Area || e.area.dragging() {
            return None;
        }
        Some(e.pixels(e.area.cells?))
    }

    pub(super) fn draw_selection(&self, canvas: &mut Canvas) {
        let e = self.editor.as_ref().unwrap();
        if e.panel.tools.tool() != Tool::Area {
            return;
        }
        if let Some(rect) = self.selection_rect() {
            let [_, _, w, h] = e.area.cells.unwrap();
            outline(canvas, rect, 0xffdb72, true);
            dimensions(canvas, rect, w, h, 0xffdb72, true);
        }
        if e.panel.sampling || e.fingers.len() > 1 {
            return;
        }
        if let Some(drag) = e.area.drag {
            if drag.wait > 0 {
                return;
            }
            let at = match drag.source {
                Source::Trigger(_) => e.camera.size() * 0.5,
                Source::Pointer(id) => {
                    let Some(&(_, point)) = e.fingers.iter().find(|f| f.0 == id) else {
                        return;
                    };
                    point
                }
            };
            let cells @ [_, _, w, h] = area_rect(drag.from, e.area_cell(at));
            let ink = if drag.clear { 0xff8075 } else { MINT };
            let rect = e.pixels(cells);
            outline(canvas, rect, ink, false);
            dimensions(canvas, rect, w, h, ink, false);
        } else {
            let at = match self.device {
                Device::Keys if !self.covered(self.pointer) => screen(self.pointer),
                Device::Gamepad if !e.panel.open => e.camera.size() * 0.5,
                _ => return,
            };
            let Cell { x, y } = e.area_cell(at);
            outline(canvas, e.pixels([x, y, 1, 1]), MINT, false);
        }
    }
}

fn dimensions(
    canvas: &mut Canvas,
    [x, y, width, h]: Area,
    cols: i32,
    rows: i32,
    ink: u32,
    below: bool,
) {
    if x >= canvas.size.0 || x + width <= 0 || y >= canvas.size.1 || y + h <= 0 {
        return;
    }
    let line = format!("{cols} × {rows}");
    let w = text::width(&line, 1) + 10;
    let x = x.clamp(0, (canvas.size.0 - w).max(0));
    let y = if below { y + h + 3 } else { y - LABEL_HEIGHT };
    title::panel(canvas, (x, y, w, 13), title::BORDER, title::BACKGROUND);
    canvas.label(x + 5, y + 3, 1, &line, ink);
}

pub(super) fn shade(canvas: &mut Canvas, [x, y, w, h]: Area, ink: u32, shade: i32) -> Option<Area> {
    let (wide, tall) = canvas.size;
    let left = x.max(0);
    let right = (x + w).min(wide);
    let top = y.max(0);
    let bottom = (y + h).min(tall);
    if right <= left || bottom <= top {
        return None;
    }
    for v in top..bottom {
        let row = canvas.row(v);
        for dot in &mut row[left as usize..right as usize] {
            *dot = blend(*dot, ink, shade) | 0xff000000;
        }
    }
    Some([left, top, right - left, bottom - top])
}

fn outline(canvas: &mut Canvas, [x, y, w, h]: Area, ink: u32, ready: bool) {
    let Some([left, top, width, height]) =
        shade(canvas, [x, y, w, h], ink, if ready { 31 } else { 36 })
    else {
        return;
    };
    if !ready {
        canvas.border(x, y, w, h, ink);
        return;
    }
    // На снегу и у фонарей золотой пунктир сам по себе сливается с картой.
    canvas.border(x, y, w, h, title::BACKGROUND);
    // Отсчёт от угла рамки, чтобы пунктир двигался вместе с ней.
    for u in ((left - x) / 8 * 8..left + width - x).step_by(8) {
        for v in [y, y + h - 1] {
            canvas.rect(x + u, v, (w - u).min(5), 1, ink);
        }
    }
    for v in ((top - y) / 8 * 8..top + height - y).step_by(8) {
        for u in [x, x + w - 1] {
            canvas.rect(u, y + v, 1, (h - v).min(5), ink);
        }
    }
}
