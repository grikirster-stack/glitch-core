//! Ввод мастерской. Пока палец рисует, второй может отменить начало
//! мазка и превратить жест в щипок.
use super::{
    screen,
    toolbar::Command,
    words::{blast, cable},
    Canvas, Device, Editor, Scene, MIDDLE, SECOND,
};
use mur_glitch_core::{
    body::TILE,
    catalog::{Item, Machine},
    editor::palette::{Brush, Tool},
    math::{round, Vec2},
    sparks::Sparks,
    world::{GameWorld, Lift, Omen, Reply},
    worldgen::Cell,
};

pub(super) const TOUCH_WAIT: u8 = 3;
const PINCH_UNDO: u8 = 18;
const SEED_GAP: f64 = 0.12;
const START_REMOVED: &str = "Старт убран: котик начнёт игру у лагеря.";

#[derive(Clone, Copy, PartialEq)]
pub(super) enum Source {
    Pointer(i32),
    Trigger(usize),
}

fn cable_brush(brush: Option<Brush>) -> bool {
    matches!(brush, Some(Brush::Item(Item::PYLON | Item::GONDOLA)))
}

#[derive(Clone, Copy)]
enum Axis {
    Waiting,
    Horizontal,
    Vertical,
}

#[derive(Clone, Copy)]
struct Row {
    from: Vec2,
    end: Cell,
    axis: Axis,
}

impl Row {
    /// Пока рука дрожит, ставим только в клетку нажатия. Первое уверенное
    /// движение задаёт направление ряда до отпускания (MapEditor._row_to).
    fn extend(&mut self, way: Vec2, cell: Cell, zoom: f64) -> Cell {
        if matches!(self.axis, Axis::Waiting) {
            if way.length() < (TILE * zoom * 0.75).max(16.) {
                return self.end;
            }
            self.axis = if way.x.abs() >= way.y.abs() {
                Axis::Horizontal
            } else {
                Axis::Vertical
            };
        }
        match self.axis {
            Axis::Horizontal => self.end.x = cell.x,
            Axis::Vertical => self.end.y = cell.y,
            Axis::Waiting => (),
        }
        self.end
    }
}

#[derive(Clone, Copy)]
pub(super) struct Stroke {
    source: Source,
    erase: bool,
    age: u8,
    seed_wait: f64,
    fresh: bool,
    row: Option<Row>,
}

impl Editor {
    pub(super) fn end_stroke(&mut self, world: &GameWorld) {
        self.stroke = None;
        self.area.cancel_drag();
        self.dirty |= self.history.finish(world);
    }

    pub(super) fn fragments(&mut self, world: &GameWorld, sparks: &mut Sparks) {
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
        let mut cell = Cell { x, y };
        let brush = self.panel.tools.brush();
        if !stroke.erase && cable_brush(brush) {
            // Опору и гондолу ставят по одной за нажатие, даже если повели мышь.
            if !fresh {
                return None;
            }
        } else if !stroke.erase && brush.is_some_and(|b| b.is_machine(&world.catalog)) {
            // У геймпада сам указатель неподвижен, движется центр камеры.
            let (point, scale) = match stroke.source {
                Source::Pointer(_) => (at, 1.),
                Source::Trigger(_) => (self.camera.center(), self.camera.zoom()),
            };
            let row = stroke.row.get_or_insert(Row {
                from: point,
                end: cell,
                axis: Axis::Waiting,
            });
            cell = row.extend((point - row.from) * scale, cell, self.camera.zoom());
        }
        let start = world.start_cell();
        let denied = self
            .history
            .stroke_to(world, &self.panel.tools, cell, stroke.erase, fresh);
        self.fragments(world, sparks);
        if self.history.take_dna_hint() {
            return Some("Вышей нашивку в ателье — тогда дерево возьмёт твою ДНК.");
        }
        match world.start_cell() {
            Some(cell) if Some(cell) != start => {
                Some("Старт здесь: на этой карте котик начнёт игру отсюда.")
            }
            None if start.is_some() => Some(START_REMOVED),
            _ => denied,
        }
    }
}

impl Scene {
    pub(super) fn turn_furniture(&mut self, at: Vec2) -> bool {
        let e = self.editor.as_mut().unwrap();
        let (x, y) = e.camera.cell_at(at);
        if !e.history.turn(&mut self.world, Cell { x, y }) {
            return false;
        }
        e.stroke = None;
        e.dirty = true;
        if let Some(message) = e.history.take_turn_note() {
            self.say(message);
        }
        true
    }

    /// У кисти клик по постройке имеет приоритет над началом ряда.
    /// Рука тоже открывает сундук, но только если её не вели по карте.
    pub(super) fn use_furniture(&mut self, at: Vec2, hand: bool) -> bool {
        if !hand && self.turn_furniture(at) {
            return true;
        }
        let e = self.editor.as_mut().unwrap();
        let (x, y) = e.camera.cell_at(at);
        let cell = Cell { x, y };
        let Some(i) = self.world.building_at(cell) else {
            return false;
        };
        let chest = self.world.buildings[i].chest.is_some();
        match self.world.buildings[i].kind {
            _ if chest => (),
            Machine::Pylon => {
                // Кисть с гондолой вешает её на опору. Рука и E всегда зовут.
                if !hand && e.panel.tools.brush() == Some(Brush::Item(Item::GONDOLA)) {
                    return false;
                }
                let cues = self.world.ear.cues.len();
                let reply = self.world.editor_call_pylon(cell);
                self.cues.extend(self.world.ear.cues.drain(cues..));
                e.end_stroke(&self.world);
                e.dirty |= reply == Some(Lift::Called);
                if let Some(lift) = reply {
                    self.say(&cable::lift(lift, false));
                }
                return true;
            }
            Machine::Lever => self.world.flip(i),
            Machine::Button => self.world.press(i),
            Machine::Dynamite | Machine::AtomBomb => self.tend_charge(i),
            _ => return false,
        }
        let e = self.editor.as_mut().unwrap();
        e.end_stroke(&self.world);
        e.dirty = true;
        if chest {
            e.release_all(&self.world);
            self.open_window(Some(cell));
        }
        true
    }

    /// Щелчок зажигает фитиль, второй его тушит.
    fn tend_charge(&mut self, i: usize) {
        match self.world.tend_fuse(i) {
            Some(Reply::Fused(_)) => {
                let words = self.world.charge_at(i).map(blast::burning);
                self.say(&words.unwrap_or_default());
            }
            Some(Reply::Snuffed(_)) => self.say(blast::SNUFFED),
            _ => (),
        }
    }

    fn apply_brush(&mut self, at: Vec2, released: bool) {
        let e = self.editor.as_ref().unwrap();
        if e.panel.tools.tool() == Tool::Seed {
            let e = self.editor.as_mut().unwrap();
            let Some(stroke) = &mut e.stroke else { return };
            if !stroke.fresh && stroke.seed_wait > 0. {
                return;
            }
            stroke.fresh = false;
            stroke.seed_wait = SEED_GAP;
            let start = self.world.start_cell();
            let (x, y) = e.camera.cell_at(at);
            let (_, denied) =
                e.history
                    .sow(&mut self.world, &e.panel.tools, Cell { x, y }, stroke.erase);
            e.fragments(&self.world, &mut self.sparks);
            if start.is_some() && self.world.start_cell().is_none() {
                self.say(START_REMOVED);
            }
            if let Some(why) = denied {
                self.say(why);
            }
            return;
        }
        let click = e.stroke.is_some_and(|s| s.fresh && !s.erase);
        if e.panel.sketch_id().is_some() && e.stroke.is_some_and(|s| !s.erase) {
            let put = if self.device == Device::Touch {
                released
            } else {
                click
            };
            if put {
                self.paste_sketch(at);
            }
            return;
        }
        let special = e.panel.tools.brush() == Some(Brush::Worker);
        if click && !special && self.use_furniture(at, false) {
            return;
        }
        let e = self.editor.as_mut().unwrap();
        let worker = click && e.panel.tools.brush() == Some(Brush::Worker);
        let painted = e.history.painted;
        let (omens, cues) = (self.world.omens.len(), self.world.ear.cues.len());
        let message = e.ink_at(&mut self.world, at, &mut self.sparks);
        if worker && e.history.painted != painted {
            // Следующий шаг мира очистит события. Показываем только новые,
            // а сохранить место надо и без шага истории.
            e.dirty = true;
            for omen in &self.world.omens[omens..] {
                if let Omen::Puff { at } = *omen {
                    self.sparks.cloud(at);
                }
            }
            self.cues.extend(self.world.ear.cues.drain(cues..));
        }
        if let Some(lift) = e.history.take_lift() {
            self.cues.extend(self.world.ear.cues.drain(cues..));
            self.say(&cable::lift(lift, false));
        } else if let Some(message) = message {
            self.say(message);
        }
    }

    pub(super) fn editor_command(&mut self, cmd: Command) {
        let e = self.editor.as_mut().unwrap();
        // Повторное нажатие меняет густоту прямо в текущем мазке.
        if cmd == Command::Seed && e.panel.tools.tool() == Tool::Seed {
            e.panel.tools.step_density();
            let density = e.panel.tools.density_name();
            self.say(&format!("Сеятель сеет {density}."));
            return;
        }
        e.end_stroke(&self.world);
        e.panel.cancel();
        let tools = &mut e.panel.tools;
        if tools.tool() != Tool::Area
            || matches!(
                cmd,
                Command::Brush | Command::Eraser | Command::Hand | Command::Seed
            )
        {
            e.area = Default::default();
        }
        match cmd {
            Command::Flip => self.flip_sketch(),
            Command::Latest => self.pick_last_sketch(),
            Command::Seed => {
                tools.set_tool(Tool::Seed as i64);
                let density = tools.density_name();
                self.say(&format!(
                    "Сеятель сеет {density}. Ещё раз — сменить густоту."
                ));
            }
            Command::Frame => tools.set_tool(Tool::Area as i64),
            Command::Brush => tools.set_tool(Tool::Brush as i64),
            Command::Eraser => tools.set_tool(Tool::Eraser as i64),
            Command::Hand => tools.set_tool(Tool::Hand as i64),
            Command::Smaller => tools.step_size(-1),
            Command::Larger => tools.step_size(1),
            Command::Undo => {
                if e.history.undo(&mut self.world) {
                    e.dirty = true;
                    e.fragments(&self.world, &mut self.sparks);
                } else if e.history.undo_len() > 0 {
                    self.say("Не отменить: место постройки занято или изменилось.");
                } else {
                    self.say("Отменять нечего.");
                }
            }
            Command::Redo => {
                if e.history.redo(&mut self.world) {
                    e.dirty = true;
                    e.fragments(&self.world, &mut self.sparks);
                } else if e.history.redo_len() > 0 {
                    self.say("Не повторить: место постройки занято или изменилось.");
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
            editor.area.cancel_drag();
            editor.dirty |= editor.history.cancel(&mut self.world);
        }
    }

    pub(super) fn press_canvas(&mut self, id: i32, point: (i32, i32)) {
        let at = screen(point);
        let e = self.editor.as_mut().unwrap();
        if !e.fingers.is_empty() {
            if self.device == Device::Touch && e.fingers.len() == 1 {
                if e.stroke.is_some_and(|s| s.age <= PINCH_UNDO) {
                    e.dirty |= e.history.cancel(&mut self.world);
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
            } else if tool == Tool::Hand && !e.panel.sampling {
                self.turn_furniture(at);
            }
            return;
        }
        if tool == Tool::Area {
            if e.area.dragging() {
                return;
            }
            e.fingers.push((id, at));
            e.begin_area(
                Source::Pointer(id),
                at,
                id == SECOND,
                self.device == Device::Touch,
            );
            return;
        }
        if !matches!(tool, Tool::Brush | Tool::Eraser | Tool::Seed) {
            self.say("Выбери кисть, ластик или руку.");
            return;
        }
        e.fingers.push((id, at));
        e.stroke = Some(Stroke {
            source: Source::Pointer(id),
            erase: id == SECOND || tool == Tool::Eraser,
            age: 0,
            seed_wait: 0.,
            fresh: true,
            row: None,
        });
        // Пока палец только лёг, ждём второй. Иначе при щипке вода
        // успеет растечься из случайно нарисованной клетки.
        if self.device == Device::Touch {
            return;
        }
        self.apply_brush(at, false);
    }

    /// На геймпаде курсор — середина камеры. Правый курок рисует, левый стирает.
    pub(crate) fn editor_trigger(&mut self, side: usize, down: bool) {
        let e = self.editor.as_mut().unwrap();
        if !down {
            let at = e.camera.size() * 0.5;
            if e.area.dragging() {
                self.finish_area(Source::Trigger(side), at);
                return;
            }
            if e.stroke.is_some_and(|s| s.source == Source::Trigger(side)) {
                e.end_stroke(&self.world);
            }
            return;
        }
        if e.panel.open || e.stroke.is_some() || !e.fingers.is_empty() {
            return;
        }
        if e.panel.tools.tool() == Tool::Area {
            if !e.area.dragging() {
                e.begin_area(
                    Source::Trigger(side),
                    e.camera.size() * 0.5,
                    side == 0,
                    false,
                );
            }
            return;
        }
        if e.panel.tools.tool() != Tool::Seed && (side != 0 || e.panel.tools.tool() != Tool::Eraser)
        {
            e.panel.tools.set_tool(Tool::Brush as i64);
        }
        e.stroke = Some(Stroke {
            source: Source::Trigger(side),
            erase: side == 0,
            age: 0,
            seed_wait: 0.,
            fresh: true,
            row: None,
        });
        let at = e.camera.size() * 0.5;
        self.apply_brush(at, false);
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
            // Удержание сеет по шагам мира. Движение мыши не расходует новые броски.
            stroke.seed_wait -= super::STEP;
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
        self.apply_brush(at, released);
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
        if tools.tool() == Tool::Seed {
            let (x, y) = e.camera.cell_at(at);
            let half = (tools.size() / 2) as i32;
            for c in mur_glitch_core::editor::stroke::sow_cells(Cell { x, y }, tools.size()) {
                let (left, top) = to(c.x, c.y);
                let (right, bottom) = to(c.x + 1, c.y + 1);
                let _ = super::area::shade(
                    canvas,
                    [left, top, right - left, bottom - top],
                    0xffdb66,
                    41,
                );
            }
            let (a, b) = to(x - half, y - half);
            let (c, d) = to(x + half + 1, y + half + 1);
            canvas.ring(((a + c) / 2, (b + d) / 2), (c - a) / 2, 0xffdb66, 0.9);
            return;
        }
        if !matches!(tools.tool(), Tool::Brush | Tool::Eraser) {
            return;
        }
        let erase = e.stroke.map_or(tools.tool() == Tool::Eraser, |s| s.erase);
        let worker = !erase && tools.brush() == Some(Brush::Worker);
        let flag = !erase && tools.brush() == Some(Brush::Start);
        let seed = tools.brush().and_then(Brush::seed_kind);
        let building = !erase
            && tools
                .brush()
                .is_some_and(|b| b.is_machine(&self.world.catalog));
        let cable = !erase && cable_brush(tools.brush());
        let row = e.stroke.and_then(|s| s.row).filter(|_| building && !cable);
        let (x, y) = e.camera.cell_at(at);
        let cell @ Cell { x, y } = row.map_or(Cell { x, y }, |row| row.end);
        if !erase && e.panel.sketch_id().is_some() {
            self.preview_sketch(canvas, cell);
            return;
        }
        let half = if worker || flag || building || cable || !erase && seed.is_some() {
            0
        } else {
            (tools.size() / 2) as i32
        };
        let (left, top) = to(x - half, y - half);
        let (right, bottom) = to(x + half + 1, y + half + 1);
        // Пока ставят постройку, золотая рамка показывает последнюю клетку.
        // Её занятость относится только к следующему нажатию.
        let word = worker.then(|| self.world.worker_click_word(cell));
        let edge = if erase
            || word == Some("")
            || flag && !self.world.start_fits(cell)
            || building && e.stroke.is_none_or(|s| s.fresh) && !self.world.editor_machine_fits(cell)
            || seed.is_some_and(|kind| {
                self.world.building_at(cell).is_some() || self.world.can_sow(kind, cell).is_err()
            }) {
            0xff775c
        } else {
            0xffdb72
        };
        if let Some(word) = word {
            self.draw_worker_brush(canvas, [left, top, right - left, bottom - top], word, edge);
        }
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
