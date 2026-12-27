//! Набросок — одиночный отпечаток. При щипке на карте не остаётся даже первого касания.
use super::{Canvas, Panel, Scene, Vec2};
use mur_glitch_core::{
    editor::{
        palette::{Brush, Tool},
        sketches::{mirror, Album},
    },
    godot::Variant,
    worldgen::Cell,
};
use std::cell::OnceCell;

mod preview;

#[derive(Default)]
pub(super) struct Sketch {
    pub(super) flipped: bool,
    reflected: OnceCell<Variant>,
}

impl Sketch {
    pub(super) fn invalidate(&mut self) {
        self.reflected.take();
    }

    fn current<'a>(&'a self, album: &'a Album, id: i64) -> Option<&'a Variant> {
        let saved = album.find(id)?;
        Some(if self.flipped {
            self.reflected.get_or_init(|| mirror(saved))
        } else {
            saved
        })
    }
}

impl Panel {
    pub(super) fn sketch_id(&self) -> Option<i64> {
        match (self.tools.tool(), self.tools.brush()) {
            (Tool::Brush, Some(Brush::Sketch(id))) => Some(id),
            _ => None,
        }
    }
}

impl Scene {
    pub(crate) fn pick_last_sketch(&mut self) {
        let Some(e) = self.editor.as_mut() else {
            return;
        };
        let Some(last) = self.sketches.entries().last() else {
            self.say(
                "В набросках пусто: выдели кусок карты рамкой (G) и нажми «В наброски» (Ctrl+C).",
            );
            return;
        };
        e.release_all(&self.world);
        e.area = Default::default();
        e.panel.pick(Brush::Sketch(last.int("id", 0)));
    }

    pub(super) fn flip_sketch(&mut self) {
        let Some(e) = self.editor.as_mut() else {
            return;
        };
        let Some(Brush::Sketch(id)) = e.panel.tools.brush() else {
            return;
        };
        e.panel.sketch.flipped = !e.panel.sketch.flipped;
        if !e.panel.sketch.flipped {
            self.say("Набросок встанет как нарисован.");
            return;
        }
        self.say("Набросок встанет зеркально.");
        if self.sketches.find(id).is_some_and(|s| {
            s.list("machines")
                .iter()
                .any(|m| m.text("kind", "") == "Prism")
        }) {
            self.say("Призма в зеркале: зелёный и синий лучи поменяются сторонами.");
        }
    }

    pub(super) fn paste_sketch(&mut self, at: Vec2) {
        let e = self.editor.as_mut().unwrap();
        e.stroke = None;
        let (x, y) = e.camera.cell_at(at);
        let Some(id) = e.panel.sketch_id() else {
            return;
        };
        let Some(sketch) = e.panel.sketch.current(&self.sketches, id) else {
            return;
        };
        let before = e.history.strokes;
        if let Err(why) = e
            .history
            .place_sketch(&mut self.world, sketch, Cell { x, y })
        {
            self.say(why);
            return;
        }
        e.dirty |= e.history.strokes != before;
        e.fragments(&self.world, &mut self.sparks);
        for note in e.history.sketch_notes().to_vec() {
            self.say(note);
        }
    }

    pub(super) fn preview_sketch(&self, canvas: &mut Canvas, foot: Cell) {
        let panel = &self.editor.as_ref().unwrap().panel;
        let Some(id) = panel.sketch_id() else { return };
        if let Some(sketch) = panel.sketch.current(&self.sketches, id) {
            self.draw_sketch(canvas, sketch, foot, panel.sketch.flipped);
        }
    }
}
