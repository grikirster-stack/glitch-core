//! Ввод мастерской. Пока палец рисует, второй может отменить начало
//! мазка и превратить жест в щипок.
use super::{screen, toolbar::Command, Canvas, Device, Editor, Scene, MIDDLE, SECOND};
use mur_glitch_core::{
    body::TILE,
    editor::palette::{Brush, Tool},
    math::{round, Vec2},
    sparks::Sparks,
    world::GameWorld,
    worldgen::Cell,
};

const TOUCH_WAIT: u8 = 3;
const PINCH_UNDO: u8 = 18;

#[derive(Clone, Copy, PartialEq)]
enum Source {
    Pointer(i32),
    Trigger(usize),
}

#[derive(Clone, Copy)]
pub(super) struct Stroke {
    source: Source,
    erase: bool,
    age: u8,
    fresh: bool,
}

impl Editor {
    pub(super) fn end_stroke(&mut self, world: &GameWorld) {
        self.stroke = None;
        self.dirty |= self.history.finish(world);
    }

    fn fragments(&mut self, world: &GameWorld, sparks: &mut Sparks) {
        for (cell, kind) in self.history.take_fragments() {
            sparks.wreck(world, cell, kind);
        }
    }

    fn ink_at(
        &mut self,
        world: &mut GameWorld,
        at: Vec2,
        sparks: &mut Sparks,
    ) -> Option<&'static str> {
        let stroke = self.stroke.as_mut()?;
        // У пальца первый мазок приходит с задержкой, иногда при отпускании.
        let fresh = std::mem::take(&mut stroke.fresh);
        let (x, y) = self.camera.cell_at(at);
        let start = world.start_cell();
        let denied =
            self.history
                .stroke_to(world, &self.panel.tools, Cell { x, y }, stroke.erase, fresh);
        self.fragments(world, sparks);
        if self.history.take_dna_hint() {
            return Some("Вышей нашивку в ателье — тогда дерево возьмёт твою ДНК.");
        }
        match world.start_cell() {
            Some(cell) if Some(cell) != start => {
                Some("Старт здесь: на этой карте котик начнёт игру отсюда.")
            }
            None if start.is_some() => Some("Старт убран: котик начнёт игру у лагеря."),
            _ => denied,
        }
    }
}

impl Scene {
    pub(super) fn editor_command(&mut self, cmd: Command) {
        let e = self.editor.as_mut().unwrap();
        e.end_stroke(&self.world);
        e.panel.cancel();
        let tools = &mut e.panel.tools;
        match cmd {
            Command::Brush => tools.set_tool(Tool::Brush as i64),
            Command::Eraser => tools.set_tool(Tool::Eraser as i64),
            Command::Hand => tools.set_tool(Tool::Hand as i64),
            Command::Smaller => tools.step_size(-1),
            Command::Larger => tools.step_size(1),
            Command::Undo => {
                if e.history.undo(&mut self.world) {
                    e.dirty = true;
                } else {
                    self.say("Отменять нечего.");
                }
            }
            Command::Redo => {
                if e.history.redo(&mut self.world) {
                    e.dirty = true;
                    e.fragments(&self.world, &mut self.sparks);
                } else {
                    self.say("Повторять нечего.");
                }
            }
        }
    }

    pub(crate) fn undo_editor(&mut self, redo: bool) {
        self.editor_command(if redo { Command::Redo } else { Command::Undo });
    }

    pub(crate) fn cancel_editor_stroke(&mut self) {
        if let Some(editor) = &mut self.editor {
            editor.stroke = None;
            editor.history.cancel(&mut self.world);
        }
    }

    pub(super) fn press_canvas(&mut self, id: i32, point: (i32, i32)) {
        let at = screen(point);
        let e = self.editor.as_mut().unwrap();
        if !e.fingers.is_empty() {
            if self.device == Device::Touch && e.fingers.len() == 1 {
                if e.stroke.is_some_and(|s| s.age <= PINCH_UNDO) {
                    e.history.cancel(&mut self.world);
                }
                e.end_stroke(&self.world);
                e.press(id, at);
            }
            return;
        }
        let tool = e.panel.tools.tool();
        if id == MIDDLE || e.panel.sampling || tool == Tool::Hand {
            if id != SECOND {
                e.press(id, at);
            }
            return;
        }
        if !matches!(tool, Tool::Brush | Tool::Eraser) {
            self.say("Выбери кисть, ластик или руку.");
            return;
        }
        e.fingers.push((id, at));
        e.stroke = Some(Stroke {
            source: Source::Pointer(id),
            erase: id == SECOND || tool == Tool::Eraser,
            age: 0,
            fresh: true,
        });
        // Пока палец только лёг, ждём второй. Иначе при щипке вода
        // успеет растечься из случайно нарисованной клетки.
        if self.device == Device::Touch {
            return;
        }
        if let Some(message) = e.ink_at(&mut self.world, at, &mut self.sparks) {
            self.say(message);
        }
    }

    /// На геймпаде курсор — середина камеры. Правый курок рисует, левый стирает.
    pub(crate) fn editor_trigger(&mut self, side: usize, down: bool) {
        let e = self.editor.as_mut().unwrap();
        if !down {
            if e.stroke.is_some_and(|s| s.source == Source::Trigger(side)) {
                e.end_stroke(&self.world);
            }
            return;
        }
        if e.panel.open || e.stroke.is_some() || !e.fingers.is_empty() {
            return;
        }
        if side != 0 || e.panel.tools.tool() != Tool::Eraser {
            e.panel.tools.set_tool(Tool::Brush as i64);
        }
        e.stroke = Some(Stroke {
            source: Source::Trigger(side),
            erase: side == 0,
            age: 0,
            fresh: true,
        });
        let at = e.camera.size() * 0.5;
        if let Some(message) = e.ink_at(&mut self.world, at, &mut self.sparks) {
            self.say(message);
        }
    }

    /// Камера движется и без движения курсора. Передаём промежуточные
    /// точки сразу из ввода и продолжаем линию на каждом шаге камеры.
    pub(super) fn continue_stroke(&mut self, tick: bool, released: bool) {
        let Some(e) = &mut self.editor else {
            return;
        };
        let Some(stroke) = &mut e.stroke else {
            return;
        };
        if tick {
            stroke.age = stroke.age.saturating_add(1);
        }
        // Короткое касание даёт одну точку в месте отпускания.
        if self.device == Device::Touch && stroke.age < TOUCH_WAIT && !released {
            return;
        }
        let at = match stroke.source {
            Source::Trigger(_) => e.camera.size() * 0.5,
            Source::Pointer(id) => {
                let Some(&(_, point)) = e.fingers.iter().find(|f| f.0 == id) else {
                    return;
                };
                if self.covered((round(point.x() * 0.5), round(point.y() * 0.5))) {
                    self.editor.as_mut().unwrap().end_stroke(&self.world);
                    return;
                }
                point
            }
        };
        let e = self.editor.as_mut().unwrap();
        if let Some(message) = e.ink_at(&mut self.world, at, &mut self.sparks) {
            self.say(message);
        }
    }

    pub(super) fn draw_brush_outline(&self, canvas: &mut Canvas) {
        let e = self.editor.as_ref().unwrap();
        let to = |cx: i32, cy: i32| {
            let p = e
                .camera
                .world_to_screen(Vec2::new(f64::from(cx) * TILE, f64::from(cy) * TILE))
                * 0.5;
            (round(p.x()), round(p.y()))
        };
        if let Some(Cell { x, y }) = self.world.start_cell() {
            let (left, top) = to(x, y);
            let (right, bottom) = to(x + 1, y + 1);
            self.draw_start_flag(canvas, [left, top, right - left, bottom - top]);
        }
        if e.panel.sampling || e.fingers.len() > 1 {
            return;
        }
        let at = match self.device {
            Device::Keys if !self.covered(self.pointer) => screen(self.pointer),
            Device::Touch if e.stroke.is_some() => match e.fingers.first() {
                Some(f) => f.1,
                None => return,
            },
            Device::Gamepad if !e.panel.open => e.camera.size() * 0.5,
            _ => return,
        };
        let tools = &e.panel.tools;
        if !matches!(tools.tool(), Tool::Brush | Tool::Eraser) {
            return;
        }
        let (x, y) = e.camera.cell_at(at);
        let erase = e.stroke.map_or(tools.tool() == Tool::Eraser, |s| s.erase);
        let flag = !erase && tools.brush() == Some(Brush::Start);
        let seed = tools.brush().and_then(Brush::seed_kind);
        let half = if flag || !erase && seed.is_some() {
            0
        } else {
            (tools.size() / 2) as i32
        };
        let (left, top) = to(x - half, y - half);
        let (right, bottom) = to(x + half + 1, y + half + 1);
        let cell = Cell { x, y };
        let edge = if erase
            || flag && !self.world.start_fits(cell)
            || seed.is_some_and(|kind| {
                self.world.building_at(cell).is_some() || self.world.can_sow(kind, cell).is_err()
            }) {
            0xff775c
        } else {
            0xffdb72
        };
        canvas.border(
            left - 1,
            top - 1,
            right - left + 2,
            bottom - top + 2,
            0x2a181e,
        );
        canvas.border(left, top, right - left, bottom - top, edge);
    }
}
