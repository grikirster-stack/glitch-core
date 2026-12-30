//! Табло из соседних световых экранов. Выбираем место, пишем по букве или
//! проводим по точкам. Команды всегда адресованы клетке мира.
mod draw;
mod layout;
#[cfg(test)]
mod tests;

use super::{press, steer::nearest, Area, Scene};
pub(super) use draw::matrix;
use layout::{Button, Layout};
use mur_glitch_core::{
    body::center,
    world::{Command, Display, ScreenOp},
    worldgen::Cell,
};

pub(in crate::scene) struct ScreenPanel {
    /// Где открыли окно. На прогулке котик должен оставаться у этого экрана.
    origin: Cell,
    place: usize,
    pen: u8,
    note: f64,
    /// Как первая точка изменила рисунок и где палец побывал последним.
    stroke: Option<(bool, Cell, usize)>,
}

impl Scene {
    pub(in crate::scene) fn open_display(&mut self, cell: Cell) {
        let group = self.world.displays(cell);
        let Some(place) = group.iter().position(|s| s.cell == cell) else {
            return;
        };
        self.end_touch();
        if self.editor.is_some() {
            self.chirp_at(-12., 1.2);
        }
        self.display = Some(ScreenPanel {
            origin: cell,
            place,
            pen: group[place].color,
            note: 0.,
            stroke: None,
        });
        self.edit_display(cell, ScreenOp::Cursor);
    }

    pub(in crate::scene) fn step_display(&mut self) {
        let Some(panel) = &mut self.display else {
            return;
        };
        panel.note = (panel.note - mur_glitch_core::world::STEP).max(0.);
        let Cell { x, y } = panel.origin;
        if self.editor.is_none() && center((x, y)).distance_to(self.world.hero.position) > 90.
            || self.world.display(panel.origin).is_none()
        {
            self.display = None;
        }
    }

    pub(crate) fn writing_sign(&self) -> bool {
        self.display.is_some()
    }

    pub(crate) fn sign_arrow(&mut self, dx: i32, dy: i32) {
        let Some(layout) = self.display_layout() else {
            return;
        };
        if dx != 0 {
            self.select_display(
                &layout,
                layout.place.saturating_add_signed(dx.signum() as isize),
            );
            return;
        }
        let cell = layout.group[layout.place].cell;
        if let Some(i) = layout
            .group
            .iter()
            .position(|s| s.cell.x == cell.x && s.cell.y == cell.y + dy.signum())
        {
            self.select_display(&layout, i);
        }
    }

    pub(crate) fn type_sign(&mut self, ch: char) {
        let Some(layout) = self.display_layout() else {
            return;
        };
        match ch {
            '\u{8}' | '\u{7f}' => self.display_button(&layout, Button::Erase),
            '\t' => self.display_button(&layout, Button::Draw(!layout.drawing)),
            '\r' | '\n' => {
                let y = layout.group[layout.place].cell.y;
                if let Some(i) = layout.group.iter().position(|d| d.cell.y > y) {
                    self.select_display(&layout, i);
                }
            }
            _ if ch.is_control() => (),
            _ => {
                if let Some(i) = Display::index_of(ch) {
                    self.display_button(&layout, Button::Letter(i));
                } else if let Some(panel) = &mut self.display {
                    panel.note = 6.;
                }
            }
        }
    }

    fn edit_display(&mut self, cell: Cell, op: ScreenOp) {
        self.ask(Command::Screen { cell, op });
    }

    fn display_layout(&self) -> Option<Layout> {
        let panel = self.display.as_ref()?;
        Layout::new(
            self.shape,
            self.world.displays(panel.origin),
            panel.place,
            self.display_dots,
            self.world.display(panel.origin)?.abc,
        )
    }

    pub(super) fn display_under(&self) -> Option<press::Button> {
        press::button_at(self.pointer, self.display_layout()?.buttons())
    }

    pub(super) fn press_display(&mut self) {
        let Some(layout) = self.display_layout() else {
            self.display = None;
            return;
        };
        self.release_display();
        if let Some((button, _)) = layout
            .buttons()
            .into_iter()
            .find(|(_, r)| r.holds(self.pointer))
        {
            self.display_button(&layout, button);
        } else if let Some((place, dot)) = layout.dot_at(self.pointer) {
            if !layout.drawing || place != layout.place {
                self.select_display(&layout, place);
            }
            if layout.drawing {
                let display = layout.group[place];
                self.put_dot(display, dot, !display.has_dot(dot));
            }
        }
    }

    pub(super) fn slide_display(&mut self) {
        let Some(stroke) = self.display.as_ref().and_then(|p| p.stroke) else {
            return;
        };
        let Some(layout) = self.display_layout() else {
            return;
        };
        if let Some((place, dot)) = layout.dot_at(self.pointer) {
            let display = layout.group[place];
            if (display.cell, dot) != (stroke.1, stroke.2) {
                self.put_dot(display, dot, stroke.0);
            }
        }
    }

    pub(in crate::scene) fn release_display(&mut self) {
        if let Some(panel) = &mut self.display {
            panel.stroke = None;
        }
    }

    fn put_dot(&mut self, display: Display, dot: usize, on: bool) {
        let Some(panel) = &mut self.display else {
            return;
        };
        panel.stroke = Some((on, display.cell, dot));
        if display.has_dot(dot) != on {
            let pen = panel.pen;
            self.paint_display(display, pen);
            self.edit_display(display.cell, ScreenOp::Dot { dot, on });
        }
    }

    fn paint_display(&mut self, display: Display, color: u8) {
        if color != display.color {
            self.edit_display(display.cell, ScreenOp::Color { color, all: false });
        }
    }

    fn select_display(&mut self, layout: &Layout, place: usize) {
        let Some(panel) = &mut self.display else {
            return;
        };
        panel.place = place.min(layout.group.len() - 1);
        let cell = layout.group[panel.place].cell;
        self.edit_display(cell, ScreenOp::Cursor);
    }

    fn display_button(&mut self, layout: &Layout, button: Button) {
        let Some(panel) = &mut self.display else {
            return;
        };
        let now = layout.group[layout.place];
        let (origin, pen) = (panel.origin, panel.pen);
        match button {
            Button::Close => {
                self.display = None;
                return;
            }
            Button::Draw(on) => self.display_dots = on,
            Button::Color(color) => {
                panel.pen = color;
                self.paint_display(now, color);
            }
            Button::Paint => self.edit_display(
                now.cell,
                ScreenOp::Color {
                    color: pen,
                    all: true,
                },
            ),
            Button::Clear => {
                panel.place = 0;
                self.edit_display(origin, ScreenOp::Clear(true));
            }
            Button::Alphabet => {
                let Some(s) = self.world.display(origin) else {
                    return;
                };
                self.edit_display(origin, ScreenOp::Alphabet(1 - s.abc));
            }
            Button::Erase => {
                let blank = now.letter().is_none_or(|ch| ch == ' ');
                let back = usize::from(!layout.drawing && blank);
                let place = layout.place.saturating_sub(back);
                self.edit_display(layout.group[place].cell, ScreenOp::Clear(false));
                self.select_display(layout, place);
            }
            Button::Letter(i) => {
                panel.place = (layout.place + 1).min(layout.group.len() - 1);
                self.paint_display(now, pen);
                self.edit_display(now.cell, ScreenOp::Character(i));
                self.chirp_at(-16., 1.2);
                return;
            }
        }
        self.chirp_at(-14., 1.1);
    }

    pub(super) fn steer_display(&mut self, way: (i32, i32)) {
        let Some(layout) = self.display_layout() else {
            return;
        };
        let mut places: Vec<_> = layout.buttons().into_iter().map(|(_, r)| r).collect();
        if layout.drawing {
            places.extend((0..64).map(|i| layout.key(i)));
        }
        for i in 0..layout.group.len() {
            if let Some(r) = layout.visible(i) {
                places.push(r);
            }
        }
        let now = places.iter().copied().find(|r| r.holds(self.pointer));
        let next = if let Some(from) = now.filter(|_| self.window.steered) {
            nearest(from, way, places.into_iter().map(|area| ((), area))).map(|(_, area)| area)
        } else {
            Some(layout.key(if layout.drawing { 0 } else { 9 }))
        };
        if let Some(area) = next {
            self.window.steered = true;
            self.pointer = area.middle();
        }
    }
}
