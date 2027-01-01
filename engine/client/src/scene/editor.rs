//! Свободный обзор мастерской. Экран Godot вдвое больше кадра клиента.
use super::{hud, words, Action, Device, Frame, Scene, Vec2, STEP};
use crate::{pad::Key, render::Canvas, text, title, tr::Lang, MIDDLE, SECOND};
use mur_glitch_core::{
    body::TILE,
    editor::{stroke::History, Camera, Drag},
    terrain,
};

mod album;
mod area;
mod icons;
mod ink;
mod map;
mod panel;
mod paste;
mod tips;
mod toolbar;
use panel::Panel;

#[cfg(test)]
mod tests;

const AUTOSAVE_SEC: f64 = 120.;

pub(super) struct Editor {
    camera: Camera,
    map: mur_glitch_core::editor::map::Map,
    panel: Panel,
    history: Box<History>,
    elapsed: f64,
    dirty: bool,
    stroke: Option<ink::Stroke>,
    area: area::Selection,
    name: Option<album::Naming>,
    fingers: Vec<(i32, Vec2)>,
    drag: Option<Drag>,
}

fn screen((x, y): (i32, i32)) -> Vec2 {
    Vec2::new(2. * f64::from(x), 2. * f64::from(y))
}

impl Editor {
    pub(super) fn resize(&mut self, shape: Frame) {
        self.camera.resize(screen(shape.size));
    }

    pub(super) fn release_all(&mut self, world: &mur_glitch_core::world::GameWorld) {
        self.end_stroke(world);
        self.panel.cancel();
        self.fingers.clear();
        self.drag = None;
        self.camera.end_pinch();
    }

    fn press(&mut self, id: i32, at: Vec2) {
        match self.fingers.as_slice() {
            [] => self.drag = Some(Drag::start(at)),
            [(_, first)] => {
                self.drag = None;
                self.camera.begin_pinch(*first, at);
            }
            _ => return,
        }
        self.fingers.push((id, at));
    }

    fn move_to(&mut self, id: i32, at: Vec2) {
        let Some((_, point)) = self.fingers.iter_mut().find(|p| p.0 == id) else {
            return;
        };
        *point = at;
        if let [(_, a), (_, b)] = self.fingers.as_slice() {
            self.camera.pinch(*a, *b);
        } else if let Some(drag) = &mut self.drag {
            drag.update(&mut self.camera, at);
        }
    }
}

impl Scene {
    pub fn editing(&self) -> bool {
        self.editor.is_some()
    }

    pub(super) fn editor_camera(&self) -> Option<&Camera> {
        self.editor.as_ref().map(|e| &e.camera)
    }

    pub fn store_view(&mut self) {
        if let Some(editor) = &self.editor {
            self.world.save_editor_camera(&editor.camera);
            editor.panel.save(&mut self.world);
        }
    }

    /// Карта на диске совпадает с открытой. Ручная запись не
    /// сдвигает отсчёт двух минут от входа в обзор.
    pub(crate) fn editor_saved(&mut self) {
        if let Some(editor) = &mut self.editor {
            // Если после F5 система отменит незаконченный жест, на
            // диске останется его середина. Запишем итог при проверке.
            editor.dirty = editor.history.pending_changes();
        }
    }

    /// Как MapEditor._physics_process, ждём конца мазка и закрытия
    /// окна. В паузе время стоит. Даже пустая проверка и ошибка записи
    /// начинают новый интервал, чтобы не писать на каждом кадре.
    pub(crate) fn tick_editor_save(&mut self) -> bool {
        if self.editor.is_none() || self.is_paused() {
            return false;
        }
        let busy = self.has_window();
        let editor = self.editor.as_mut().unwrap();
        editor.elapsed += STEP;
        if editor.elapsed < AUTOSAVE_SEC || busy || editor.stroke.is_some() {
            return false;
        }
        editor.elapsed = 0.;
        editor.dirty && !self.world.hero.is_dead()
    }

    fn editor_available(&self) -> bool {
        self.world.is_workshop()
            && !self.has_window()
            && !self.world.hero.is_dead()
            && self.world.voyage.flight.is_none()
    }

    pub fn toggle_editor(&mut self) -> bool {
        if !self.editor_available() {
            return false;
        }
        self.drop_fingers();
        self.taking = None;
        self.tapped = Default::default();
        self.using = false;
        self.pulse = false;
        self.shake = 0.;
        if let Some(editor) = self.editor.take() {
            self.world.save_editor_camera(&editor.camera);
            editor.panel.save(&mut self.world);
            self.walking_history = Some(editor.history);
            self.world.walk_from_editor(editor.camera.center());
            self.camera = self.aim();
        } else {
            self.world.begin_editing();
            self.step_room();
            self.doze = Default::default();
            let Some(camera) = self.world.open_editor_camera(screen(self.shape.size)) else {
                return false;
            };
            self.editor = Some(Editor {
                camera,
                panel: Panel::new(self),
                map: Default::default(),
                history: self.walking_history.take().unwrap_or_default(),
                elapsed: 0.,
                // После прогулки сохраняем мир даже без нового мазка.
                // При загрузке из файла start_world сбрасывает признак.
                dirty: true,
                stroke: None,
                area: area::Selection::default(),
                name: None,
                fingers: Vec::with_capacity(2),
                drag: None,
            });
        }
        // При первом открытии файла Godot часы и вид уйдут в копию, даже если
        // игрок из обзора вернётся сразу в атлас.
        self.touched = true;
        self.settle();
        true
    }

    pub(super) fn step_editor(&mut self, held: impl Fn(Action) -> bool) {
        let busy = self.has_window();
        let editor = self.editor.as_mut().unwrap();
        let right = i32::from(held(Action::Right)) - i32::from(held(Action::Left));
        let down =
            i32::from(held(Action::Down) || held(Action::Save)) - i32::from(held(Action::Up));
        let fast = held(Action::Shift) || self.device == Device::Gamepad && held(Action::Sprint);
        editor.camera.tick(
            STEP,
            Vec2::new(right.into(), down.into()),
            fast,
            busy || held(Action::Control) || self.device == Device::Gamepad && editor.panel.open,
        );
        let center = editor.camera.center();
        if !busy {
            editor.tick_area();
            self.continue_stroke(true, false);
        }
        let sweep = self.foresee_blast();
        let editor = self.editor.as_mut().unwrap();
        editor.dirty |= editor.history.live(&mut self.world, center);
        editor.map.tick(&self.world);
        self.sights.step_yard(&self.world, center, STEP);
        self.notice_glitch();
        self.cues.append(&mut self.world.ear.cues);
        self.sparks.step(&self.world, self.frame(), &[]);
        self.step_blasts(sweep);
        self.minimap.step(&self.world);
        if !busy && self.notes.age(STEP, true, self.lines.shown) {
            self.arrange_notes();
        }
        self.step_window();
        self.step_neuron();
        self.step_clockwork();
        self.step_display();
        self.step_board();
    }

    pub(super) fn choose_editor(&mut self, action: Action) {
        match action {
            Action::ZoomIn => self.zoom_at(1., None),
            Action::ZoomOut => self.zoom_at(-1., None),
            Action::WorkshopClock => self.cycle_clock(),
            Action::Close => self.open_pause(),
            Action::Bag => self.open_window(None),
            _ => (),
        }
    }

    pub fn zoom_at(&mut self, turns: f64, at: Option<(i32, i32)>) {
        if let Some(editor) = &mut self.editor {
            if turns.is_finite() {
                editor.camera.zoom_by(turns, at.map(screen));
            }
        }
    }

    pub fn drag_editor(&mut self, id: i32, at: (i32, i32)) {
        if self.drag_panel(id, at) {
            return;
        }
        if let Some(editor) = &mut self.editor {
            editor.move_to(id, screen(at));
            self.continue_stroke(false, false);
        }
    }

    pub fn lift_editor(&mut self, id: i32, at: (i32, i32)) {
        // EditorPanel.release снимает захват. Последнее смещение приходит в drag_at.
        if self.editor.as_ref().and_then(|e| e.panel.map_finger) == Some(id) {
            self.lift_panel(id);
            return;
        }
        self.drag_panel(id, at);
        self.lift_panel(id);
        self.finish_area(ink::Source::Pointer(id), screen(at));
        if self
            .editor
            .as_ref()
            .is_some_and(|e| e.stroke.is_some() && e.fingers.iter().any(|f| f.0 == id))
        {
            self.editor.as_mut().unwrap().move_to(id, screen(at));
            self.continue_stroke(false, true);
        }
        let mut sample = None;
        let mut use_at = None;
        if let Some(editor) = &mut self.editor {
            if editor.fingers.iter().any(|f| f.0 == id) {
                if id == MIDDLE || editor.panel.sampling {
                    sample = editor.drag.and_then(|drag| drag.released_at(screen(at)));
                } else if editor.panel.tools.tool() == mur_glitch_core::editor::palette::Tool::Hand
                {
                    use_at = editor.drag.and_then(|drag| drag.released_at(screen(at)));
                }
                // Оставшийся после щипка палец ждёт нового касания.
                editor.release_all(&self.world);
            }
        }
        if let Some(point) = sample {
            self.sample_brush(point);
        } else if let Some(point) = use_at {
            self.use_furniture(point, true);
        }
    }

    /// Панель и миникарта забирают нажатие до отпускания. Середина карты
    /// в экранных координатах соответствует середине мира.
    pub fn press_editor(&mut self, id: i32, point: (i32, i32)) -> Option<Action> {
        if id == MIDDLE || id == SECOND {
            return self.push_editor(id, point);
        }
        self.pointer = point;
        self.light(|scene| scene.push_editor(id, point))
    }

    fn push_editor(&mut self, id: i32, point: (i32, i32)) -> Option<Action> {
        if self.editor.as_ref()?.panel.map_finger.is_some() {
            return None;
        }
        if let Some(choice) = self.area_button(point) {
            if id != MIDDLE && id != SECOND {
                self.area_action(choice);
            }
            return None;
        }
        if self.press_panel(id, point) {
            return None;
        }
        if id != MIDDLE && id != SECOND {
            if let Some(cmd) = self.toolbar_hit(point) {
                self.editor_command(cmd);
                return None;
            }
            for (area, action) in self.editor_bar() {
                if inside(area, point) {
                    return Some(action);
                }
            }
            if inside(self.map_area(), point) {
                let e = self.editor.as_mut().unwrap();
                e.release_all(&self.world);
                e.panel.map_finger = Some(id);
                self.move_on_map(point);
                return None;
            }
        }
        self.press_canvas(id, point);
        None
    }

    fn editor_button(&self) -> Area {
        let [left, top, ..] = self.shape.insets;
        if self.by_touch() {
            let b = self.pad.key(Key::Pulse);
            [b.x - b.r, b.y - b.r, 2 * b.r, 2 * b.r]
        } else {
            [left + 8, top + 49, 90, 23]
        }
    }

    pub fn on_editor_button(&self, point: (i32, i32)) -> bool {
        if !self.editor_available() {
            return false;
        }
        if self.by_touch() {
            let b = self.pad.key(Key::Pulse);
            (point.0 - b.x).pow(2) + (point.1 - b.y).pow(2) <= b.r * b.r
        } else {
            inside(self.editor_button(), point)
        }
    }

    pub(super) fn draw_editor_button(&self, canvas: &mut Canvas) {
        if !self.editor_available() {
            return;
        }
        if self.by_touch() {
            let b = self.pad.key(Key::Pulse);
            canvas.circle(b, (hud::PLATE, 0.9), (MINT, 0.9));
            for i in -6..=6 {
                canvas.rect(b.x + i - 1, b.y - i - 6, 4, 4, MINT);
            }
            canvas.rect(b.x - 9, b.y + 5, 3, 3, hud::LINE);
            let word = self.lang.text("обзор");
            let left = b.x - text::width(word, 1) / 2;
            canvas.label(left, b.y + 10, 1, word, hud::LINE);
        } else {
            self.editor_key(
                canvas,
                self.editor_button(),
                if self.device == Device::Gamepad {
                    "Back  Обзор"
                } else {
                    "C  Обзор"
                },
                false,
            );
        }
    }

    pub(super) fn editor_bar(&self) -> [(Area, Action); 5] {
        let [left, top, ..] = self.shape.insets;
        let mut x = left + 8;
        let size = if self.by_touch() {
            (48. * self.shape.thumb).round() as i32
        } else {
            30
        };
        let available = (self.map_area()[0] - x - 24).max(0);
        let side = size.min((available - 64) / 5).max(26);
        let mut next = |action, plus| {
            let width = side + plus;
            let area = [x, top + 6, width, side];
            x += width + 4;
            (area, action)
        };
        [
            next(Action::Editor, 34),
            next(Action::ZoomOut, 0),
            next(Action::ZoomIn, 0),
            next(Action::WorkshopClock, 16),
            next(Action::Close, 14),
        ]
    }

    pub(super) fn draw_editor(&self, canvas: &mut Canvas) {
        let Some(camera) = self.editor_camera() else {
            return;
        };
        if self.has_window() {
            return;
        }
        self.draw_brush_outline(canvas);
        self.draw_selection(canvas);
        let hour = words::hour(&self.world.clock);
        let walk = match self.device {
            Device::Keys => "C  Котик",
            Device::Touch => "Котик",
            Device::Gamepad => "Back Котик",
        };
        for ((area, _), label) in self
            .editor_bar()
            .into_iter()
            .zip([walk, "-", "+", hour, "Меню"])
        {
            self.editor_key(canvas, area, label, false);
        }
        let area @ [x, y, w, h] = self.map_area();
        self.draw_editor_map(canvas, area);
        let (origin, size) = camera.view_rect();
        let bounds = |at: f64, len: f64, cells: usize, side: i32| {
            let map = |p: f64| (p * f64::from(side) / (cells as f64 * TILE)).round() as i32;
            let a = map(at).clamp(0, side - 2);
            (a, map(at + len).clamp(a + 2, side) - a)
        };
        let (dx, width) = bounds(origin.x(), size.x(), terrain::WIDTH, w);
        let (dy, height) = bounds(origin.y(), size.y(), terrain::HEIGHT, h);
        canvas.border(x + dx, y + dy, width, height, title::TEXT);
        self.draw_palette(canvas);
        self.draw_toolbar(canvas);
        self.draw_area_buttons(canvas);
        self.draw_editor_tip(canvas);
        if !self.is_naming() {
            self.draw_pressed(canvas);
        }
    }

    /// Кнопка панели под мышью или пальцем: где она в кадре и какая. Недоступные не отзываются.
    pub(super) fn editor_under(&self) -> Option<(Area, String)> {
        self.editor.as_ref()?;
        let tools = self.toolbar().into_iter().flatten();
        let tools = tools.filter(|&(tool, _)| !self.is_off(tool));
        let tools = tools.map(|(tool, area)| (area, format!("{tool:?}")));
        let keys = self.editor_bar().into_iter();
        let keys = keys.map(|(area, action)| (area, format!("{action:?}")));
        tools
            .chain(keys)
            .find(|&(area, _)| inside(area, self.pointer))
    }
}

pub(super) type Area = [i32; 4];
use title::MINT;

pub(super) fn inside([x, y, w, h]: Area, (u, v): (i32, i32)) -> bool {
    (x..x + w).contains(&u) && (y..y + h).contains(&v)
}

/// Та же разметка, что в меню, с отдельным масштабом для кнопок зума.
impl Scene {
    fn editor_key(
        &self,
        canvas: &mut Canvas,
        area @ [x, y, w, h]: Area,
        label: &str,
        active: bool,
    ) {
        let hot = self.device == Device::Keys && inside(area, self.pointer);
        title::toggle(canvas, (x, y, w, h), active, hot);
        let shown = legend(self.lang, label);
        // Перевод не влез — пишем без клавиши: её назовёт подсказка.
        let label = match shown.split_once(' ') {
            Some((_, deed)) if has_key(label) && text::width(&shown, 1) > w => deed.trim_start(),
            _ => &shown,
        };
        let scale = if label == "+" || label == "-" {
            (h / 15).clamp(2, 4)
        } else if h >= 44 && text::width(label, 2) <= w - 6 {
            2
        } else {
            1
        };
        let label = text::cut(label, text::fit(w / scale + 1));
        canvas.label(
            x + (w - text::width(&label, scale)) / 2,
            y + (h - 7 * scale) / 2,
            scale,
            &label,
            title::TEXT,
        );
    }
}

/// Начинается ли надпись с клавиши: «P Палитра», «Back  Обзор».
fn has_key(words: &str) -> bool {
    words
        .split_once(' ')
        .is_some_and(|(key, _)| !key.is_empty() && key.is_ascii())
}

/// Клавиши и дела на языке игрока: «ЛКМ  Сеять   V  Густота». Между клавишей и её делом два пробела, между парами
/// три, а на самой кнопке — один: «P Палитра».
fn legend(lang: Lang, words: &str) -> String {
    let pair = |pair: &str| match (pair.split_once("  "), pair.split_once(' ')) {
        (Some((key, deed)), _) => format!("{}  {}", lang.shown(key), lang.shown(deed)),
        (_, Some((key, deed))) if has_key(pair) => format!("{key} {}", lang.shown(deed)),
        _ => lang.shown(pair).into_owned(),
    };
    words.split("   ").map(pair).collect::<Vec<_>>().join("   ")
}

/// Недоступные действия видны, но не реагируют на наведение.
fn tool_control(
    canvas: &mut Canvas,
    [x, y, w, h]: Area,
    active: bool,
    hot: bool,
    off: bool,
) -> u32 {
    let rect = (x, y, w, h);
    if off {
        title::panel(canvas, rect, title::BORDER, title::BACKGROUND);
        crate::render::blend(title::BORDER, title::LIGHT, 150)
    } else {
        title::toggle(canvas, rect, active, hot);
        title::TEXT
    }
}
