//! Ателье в главном меню. Как в AtelierEditor, сохраняем весь мазок при отпускании.
mod draw;
#[cfg(test)]
mod tests;

use super::{Action, App, Pick};
use crate::worlds::atelier;
use mur_glitch_core::{
    atelier::{
        Atelier,
        Canvas::{self, Chest, Hat},
    },
    profile::Profile,
};
use std::io;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(crate) enum Spot {
    Cell(usize),
    Swatch(u8),
    Tab(Canvas),
    Wear(usize),
    Clear,
    Back,
}
use Spot::*;

pub(super) struct Editor {
    saved: Atelier,
    state: Atelier,
    canvas: Canvas,
    color: u8,
    stroke: Option<u8>,
    last: Option<usize>,
    confirm: bool,
    failed: bool,
    note: &'static str,
    pub(super) focus: Spot,
    pub(super) preview: Profile,
}

impl Editor {
    fn new(state: Atelier, profile: &Profile) -> Self {
        let mut editor = Self {
            saved: state.clone(),
            state,
            canvas: Chest,
            color: 4,
            stroke: None,
            last: None,
            confirm: false,
            failed: false,
            note: "",
            focus: Cell(0),
            preview: profile.clone(),
        };
        editor.refresh();
        editor
    }

    fn refresh(&mut self) {
        let chest = self.state.chest();
        let hat = self.state.hat();
        self.preview.chest = chest.iter().any(|&v| v != 0).then_some(*chest);
        self.preview.hat = hat.iter().any(|&v| v != 0).then_some(*hat);
    }

    fn spots(&self) -> impl Iterator<Item = Spot> {
        let n = self.state.outfits();
        [Tab(Chest), Tab(Hat), Clear, Back]
            .into_iter()
            .chain((0..self.state.cells(self.canvas).len()).map(Cell))
            .chain((0..16).map(Swatch))
            .chain((0..if n > 1 { n } else { 0 }).map(Wear))
    }

    /// Для стрелок и крестовины берём ближайшую кнопку в этом направлении.
    fn steer(&mut self, dx: i32, dy: i32) {
        let center = |s| {
            let (x, y, w, h) = draw::rect(s);
            (x + w / 2, y + h / 2)
        };
        let (x, y) = center(self.focus);
        let nearest = self
            .spots()
            .filter_map(|s| {
                let (a, b) = center(s);
                let d = (a - x) * dx + (b - y) * dy;
                let side = ((a - x) * dy - (b - y) * dx).abs();
                (d > 0).then_some((d + 2 * side, s))
            })
            .min_by_key(|v| v.0);
        if let Some((_, spot)) = nearest {
            self.focus = spot;
        }
    }

    fn stitch(&mut self, index: usize, color: u8) {
        self.confirm = false;
        self.focus = Cell(index);
        self.note = self
            .state
            .paint(self.canvas, index, color)
            .err()
            .unwrap_or("");
    }

    fn drag(&mut self, next: Option<usize>) {
        let Some(color) = self.stroke else { return };
        let last = core::mem::replace(&mut self.last, next);
        // Выйдя за край, не тянем линию поперёк рисунка при возвращении.
        let Some(to) = next else { return };
        if let Some(from) = last {
            line(from, to, |cell| self.stitch(cell, color));
        } else {
            self.stitch(to, color);
        }
        self.refresh();
    }
}

/// Линия Брезенхема из AtelierEditor.line_cells. Начальная клетка уже вышита.
fn line(from: usize, to: usize, mut sew: impl FnMut(usize)) {
    let point = |index: usize| ((index % 8) as i32, (index / 8) as i32);
    let (mut x, mut y) = point(from);
    let (a, b) = point(to);
    let (dx, dy) = ((a - x).abs(), -(b - y).abs());
    let (sx, sy) = ((a - x).signum(), (b - y).signum());
    let mut err = dx + dy;
    while (x, y) != (a, b) {
        let twice = 2 * err;
        if twice >= dy {
            err += dy;
            x += sx;
        }
        if twice <= dx {
            err += dx;
            y += sy;
        }
        sew((y * 8 + x) as usize);
    }
}

impl App {
    pub(super) fn open_atelier(&mut self) {
        let menu = self.menu.as_mut().unwrap();
        match atelier::load(&self.worlds, self.saves.as_deref()) {
            Ok(state) => {
                menu.atelier = Some(Box::new(Editor::new(state, &self.profile)));
                self.change_screen();
            }
            Err(_) => menu.warning = Some("Не прочитать вышивку"),
        }
    }

    pub(crate) fn start_stitch(&mut self, x: i32, y: i32, erase: bool) -> bool {
        let Some(ed) = self.menu.as_mut().and_then(|m| m.atelier.as_mut()) else {
            return false;
        };
        let Some(Cell(i)) = ed.hit(x, y) else {
            return false;
        };
        ed.stroke = Some(if erase { 0 } else { ed.color });
        ed.last = None;
        ed.drag(Some(i));
        true
    }

    pub(crate) fn drag_stitch(&mut self, x: i32, y: i32) {
        if let Some(ed) = self.menu.as_mut().and_then(|m| m.atelier.as_mut()) {
            let next = if let Some(Cell(i)) = ed.hit(x, y) {
                Some(i)
            } else {
                None
            };
            ed.drag(next);
        }
    }

    pub(crate) fn finish_stitch(&mut self) -> io::Result<()> {
        let Some(ed) = self.menu.as_mut().and_then(|m| m.atelier.as_mut()) else {
            return Ok(());
        };
        ed.stroke = None;
        ed.last = None;
        ed.failed = false;
        if ed.state != ed.saved {
            if let Err(e) = atelier::save(&self.worlds, self.saves.as_deref(), &ed.saved, &ed.state)
            {
                ed.failed = true;
                return Err(e);
            }
            ed.saved.clone_from(&ed.state);
        }
        self.profile.chest = ed.preview.chest;
        self.profile.hat = ed.preview.hat;
        Ok(())
    }

    pub(super) fn atelier_key(&mut self, key: Action) {
        let ed = self.menu.as_mut().unwrap().atelier.as_mut().unwrap();
        if key == Action::Close {
            return self.atelier_press(Back);
        }
        if ed.stroke.is_some() {
            return;
        }
        let spot = ed.focus;
        match key {
            Action::Up => ed.steer(0, -1),
            Action::Down | Action::Save => ed.steer(0, 1),
            Action::Right => ed.steer(1, 0),
            Action::Left => ed.steer(-1, 0),
            Action::Enter | Action::Jump | Action::Use => self.atelier_press(spot),
            Action::Place | Action::Take => {
                if let Cell(index) = spot {
                    ed.stitch(index, 0);
                    ed.refresh();
                    let _ = self.finish_stitch();
                }
            }
            _ => (),
        }
    }

    pub(super) fn atelier_press(&mut self, spot: Spot) {
        let ed = self.menu.as_mut().unwrap().atelier.as_mut().unwrap();
        ed.focus = spot;
        ed.note = "";
        let confirmed = core::mem::replace(&mut ed.confirm, false);
        let mut discard = false;
        match spot {
            Cell(i) => ed.stitch(i, ed.color),
            Swatch(color) => {
                ed.color = color;
                return;
            }
            Tab(canvas) => ed.canvas = canvas,
            Wear(k) => {
                ed.state.wear(k);
            }
            Clear if !confirmed => {
                ed.confirm = true;
                return;
            }
            Clear if ed.failed => discard = true,
            Clear => ed.state.clear(ed.canvas),
            Back => (),
        }
        ed.refresh();
        if !discard && self.finish_stitch().is_err() {
            return;
        }
        if discard || spot == Back {
            let menu = self.menu.as_mut().unwrap();
            menu.atelier = None;
            menu.focus = Pick::Sew;
            if discard {
                self.profile = crate::worlds::profile(&self.worlds, self.saves.as_deref());
            }
            self.change_screen();
        }
    }
}
