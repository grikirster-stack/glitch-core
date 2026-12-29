//! Палитра MapEditor. Ряд внизу, вкладки слева. Одни прямоугольники
//! для рисунка и нажатий, включая поля экрана под вырезы.
use super::{album::AlbumAction, toolbar::Command};
use super::{
    icons, inside, legend, screen, text, Area, Canvas, Device, Scene, Vec2, MIDDLE, MINT, SECOND,
};
use crate::{title, Button};
use mur_glitch_core::{
    editor::palette::{Brush, Palette, Tool, Tools},
    world::GameWorld,
    worldgen::Cell,
};
use std::time::{Duration, Instant};

const COLS: usize = 4;
const TABS: usize = 6;
use title::GOLD;

pub(super) struct Panel {
    palette: Palette,
    pub(super) sketch: super::paste::Sketch,
    pub(super) tools: Tools,
    pub(super) icons: icons::Icons,
    pub(super) open: bool,
    pub(super) sampling: bool,
    tab: usize,
    row: usize,
    focus: usize,
    swipe: Option<Swipe>,
    pub(super) map_finger: Option<i32>,
    pub(super) delete: Option<(i64, Instant)>,
}

struct Swipe {
    finger: i32,
    start: (i32, i32),
    first_row: usize,
    tap: Option<usize>,
}

impl Panel {
    pub(super) fn new(scene: &Scene) -> Self {
        let palette = Palette::new(&scene.world.catalog, scene.sketches.sketches());
        let tools = scene.world.open_editor_tools(&palette);
        let icons = icons::Icons::new(scene, &scene.sketches);
        Self {
            palette,
            sketch: Default::default(),
            tools,
            icons,
            open: scene.device == Device::Keys,
            sampling: false,
            tab: 0,
            row: 0,
            focus: 0,
            swipe: None,
            map_finger: None,
            delete: None,
        }
    }

    pub(super) fn update_album(&mut self, palette: Palette, icons: icons::Icons) {
        // При вытеснении сорок первого наброска старую ячейку освобождаем.
        let mut saved = mur_glitch_core::godot::Variant::Nil;
        self.tools.write(&mut saved);
        self.tools = Tools::open(&palette, &saved);
        let editing = self.open && self.palette.tabs()[self.tab].id == "sketches";
        self.sketch.invalidate();
        self.palette = palette;
        self.icons = icons;
        let tab = self
            .palette
            .tabs()
            .iter()
            .position(|tab| tab.id == "sketches")
            .unwrap();
        if editing {
            self.cancel();
            self.focus = self.focus.min(self.brushes().len().saturating_sub(1));
            self.row = self.row.min(self.focus / COLS);
        } else {
            self.set_tab(tab);
        }
        self.open = true;
    }

    pub(super) fn album_selection(&self) -> Option<i64> {
        if self.open && self.palette.tabs()[self.tab].id == "sketches" {
            if let Some(Brush::Sketch(id)) = self.tools.brush() {
                return Some(id);
            }
        }
        None
    }

    pub(super) fn armed(&self, id: i64) -> bool {
        self.delete
            .is_some_and(|(key, when)| key == id && when.elapsed() <= Duration::from_secs(3))
    }

    pub(super) fn save(&self, world: &mut GameWorld) {
        world.save_editor_tools(&self.tools, &self.palette);
    }

    pub(super) fn cancel(&mut self) {
        self.swipe = None;
        self.map_finger = None;
        self.sampling = false;
        self.delete = None;
    }

    fn set_tab(&mut self, tab: usize) {
        self.cancel();
        self.tab = tab;
        self.focus = 0;
        self.row = 0;
    }

    fn brushes(&self) -> &[Brush] {
        &self.palette.tabs()[self.tab].brushes
    }

    fn take(&mut self, index: usize, collapse: bool) {
        if let Some(&brush) = self.brushes().get(index) {
            self.pick(brush);
            self.focus = index;
            self.cancel();
            self.open = !collapse;
        }
    }

    pub(super) fn pick(&mut self, brush: Brush) {
        if matches!(brush, Brush::Sketch(_)) && Some(brush) != self.tools.brush() {
            self.sketch = Default::default();
        }
        self.tools.pick(&self.palette, brush);
    }

    fn select(&mut self, index: i64) {
        self.cancel();
        self.sketch.invalidate();
        self.tools.select(&self.palette, index);
    }

    fn shift(&mut self, delta: i64) {
        self.select((self.tools.selected() as i64 + delta).rem_euclid(9));
    }
}

pub(super) struct Layout {
    quick: Area,
    pub(super) show: Area,
    pub(super) pipette: Area,
    pub(super) plate: Area,
    side: i32,
    tab_side: i32,
    grid: i32,
    rows: usize,
    first: usize,
    max_row: usize,
    pub(super) actions: Option<[Area; 2]>,
}

impl Layout {
    pub(super) fn new(scene: &Scene) -> Self {
        let panel = &scene.editor.as_ref().unwrap().panel;
        let [left, _, right, bottom] = scene.shape.insets;
        let (w, h) = scene.shape.size;
        let width = w - left - right - 16;
        let thumb = if scene.by_touch() {
            (44. * scene.shape.thumb).round() as i32
        } else {
            34
        };
        let q = thumb.min((width - 128) / 9).max(16);
        let x = left + 8 + (width - 9 * q) / 2;
        let y = h - bottom - 8 - q;
        let quick = [x, y, 9 * q, q];
        let show = [x - 64, y, 60, q];
        let pipette = [x + 9 * q + 4, y, 60, q];
        let ([_, ty, _, th], _) = scene.editor_bar()[0];
        let top = ty + th + 7;
        let available = (y - 27 - top).max(72);
        // Оставляем хотя бы две строки кистей на низком экране.
        let action_height = if panel.album_selection().is_some() {
            if scene.by_touch() {
                40
            } else {
                30
            }
        } else {
            0
        };
        let side = thumb
            .min((available - action_height - 34) * 3 / 10)
            .clamp(20, 48);
        let tab_side = (side * COLS as i32) / TABS as i32;
        let head = 6 + tab_side * panel.palette.tabs().len().div_ceil(TABS) as i32 + 5;
        let total = panel.brushes().len().div_ceil(COLS);
        let action_height = action_height.min((available - head - 22 - side).max(0));
        let rows = ((available - head - 22 - action_height) / side).max(1) as usize;
        let rows = rows.min(if total == 0 { 2 } else { total });
        let max_row = total.saturating_sub(rows);
        let first = panel.row.min(max_row);
        let plate = [
            left + 8,
            top,
            side * COLS as i32 + 12,
            head + side * rows as i32 + 22 + action_height,
        ];
        let actions = (action_height >= 14).then(|| {
            let width = plate[2] - 16;
            let name = (width / 2).min(width - 48);
            let y = top + head + side * rows as i32 + 2;
            [
                [plate[0] + 6, y, name, action_height - 3],
                [plate[0] + 10 + name, y, width - name, action_height - 3],
            ]
        });
        Self {
            quick,
            show,
            pipette,
            plate,
            side,
            tab_side,
            grid: top + head,
            rows,
            first,
            max_row,
            actions,
        }
    }

    fn slot(&self, i: usize) -> Area {
        let [x, y, _, s] = self.quick;
        [x + i as i32 * s, y, s, s]
    }

    fn tab(&self, i: usize) -> Area {
        let [x, y, _, _] = self.plate;
        let s = self.tab_side;
        [
            x + 6 + (i % TABS) as i32 * s,
            y + 6 + (i / TABS) as i32 * s,
            s,
            s,
        ]
    }

    fn visible(&self, panel: &Panel) -> std::ops::Range<usize> {
        self.first * COLS..((self.first + self.rows) * COLS).min(panel.brushes().len())
    }

    fn cell(&self, i: usize) -> Area {
        let s = self.side;
        [
            self.plate[0] + 6 + (i % COLS) as i32 * s,
            self.grid + (i / COLS - self.first) as i32 * s,
            s,
            s,
        ]
    }

    fn on_row(&self, pt: (i32, i32)) -> bool {
        inside(self.show, pt) || inside(self.pipette, pt) || inside(self.quick, pt)
    }
}

impl Scene {
    pub(crate) fn album_button(&self, at: (i32, i32)) -> Option<AlbumAction> {
        let p = &self.editor.as_ref()?.panel;
        if p.swipe.is_some() || p.album_selection().is_none() {
            return None;
        }
        let [name, remove] = Layout::new(self).actions?;
        if inside(name, at) {
            Some(AlbumAction::Rename)
        } else {
            inside(remove, at).then_some(AlbumAction::Delete)
        }
    }

    pub(in crate::scene) fn select_brush(&mut self, slot: usize) {
        if slot < 9 {
            self.editor.as_mut().unwrap().panel.select(slot as i64);
        }
    }

    pub(crate) fn panel_key(&mut self, key: u8, at: (i32, i32)) {
        if matches!(key, b'Q' | b'R' | b'E')
            && (self.covered(at) || self.editor.as_ref().unwrap().panel.map_finger.is_some())
        {
            return;
        }
        let panel = &mut self.editor.as_mut().unwrap().panel;
        match key {
            b'F' => self.flip_sketch(),
            b'B' => self.editor_command(Command::Brush),
            b'X' => self.editor_command(Command::Eraser),
            b'H' => self.editor_command(Command::Hand),
            b'G' => self.editor_command(Command::Frame),
            b'V' => self.editor_command(Command::Seed),
            b'P' => {
                panel.cancel();
                panel.open = !panel.open;
            }
            b'Q' => self.sample_brush(screen(at)),
            b'R' => {
                self.turn_furniture(screen(at));
            }
            b'E' => {
                self.use_furniture(screen(at), true);
            }
            0xdb => panel.tools.step_size(-1),
            0xdd => panel.tools.step_size(1),
            _ => (),
        }
    }

    pub(super) fn quick_top(&self) -> i32 {
        Layout::new(self).quick[1]
    }

    pub(super) fn covered(&self, pt: (i32, i32)) -> bool {
        let layout = Layout::new(self);
        layout.on_row(pt)
            || self.toolbar_hit(pt).is_some()
            || self.area_button(pt).is_some()
            || self.editor.as_ref().unwrap().panel.open && inside(layout.plate, pt)
            || inside(self.map_area(), pt)
            || self.editor_bar().iter().any(|&(r, _)| inside(r, pt))
    }

    pub(super) fn sample_brush(&mut self, point: Vec2) {
        let editor = self.editor.as_mut().unwrap();
        let (x, y) = editor.camera.cell_at(point);
        let panel = &mut editor.panel;
        panel.cancel();
        match self.world.pipette(Cell { x, y }, &panel.palette) {
            Ok(Some(brush)) => panel.tools.pick(&panel.palette, brush),
            Ok(None) => self.say("Здесь пусто"),
            Err(note) => self.say(note),
        }
    }

    pub(crate) fn editor_wheel(&mut self, turns: f64, at: (i32, i32), ctrl: bool) {
        if !turns.is_finite() || turns == 0. {
            return;
        }
        let layout = Layout::new(self);
        let panel = &mut self.editor.as_mut().unwrap().panel;
        let delta = if turns > 0. { -1 } else { 1 };
        if panel.open && inside(layout.plate, at) {
            panel.row = layout
                .first
                .saturating_add_signed(delta)
                .min(layout.max_row);
        } else if inside(layout.quick, at) {
            panel.shift(delta as i64);
        } else if !self.covered(at) {
            if ctrl {
                self.editor
                    .as_mut()
                    .unwrap()
                    .panel
                    .tools
                    .step_size(-(delta as i64));
            } else {
                self.zoom_at(turns, Some(at));
            }
        }
    }

    pub(super) fn press_panel(&mut self, id: i32, pt: (i32, i32)) -> bool {
        if id == MIDDLE || id == SECOND {
            return self.covered(pt);
        }
        let layout = Layout::new(self);
        let editor = self.editor.as_mut().unwrap();
        let panel = &mut editor.panel;
        if panel.swipe.is_some() {
            return true;
        }
        if inside(layout.show, pt) {
            panel.cancel();
            panel.open = !panel.open;
        } else if inside(layout.pipette, pt) {
            panel.sampling = !panel.sampling;
            if self.device == Device::Touch {
                panel.open = false;
            }
        } else if inside(layout.quick, pt) {
            panel.select(i64::from((pt.0 - layout.quick[0]) / layout.quick[3]));
        } else if panel.open && inside(layout.plate, pt) {
            if let Some(i) = (0..panel.palette.tabs().len()).find(|&i| inside(layout.tab(i), pt)) {
                panel.set_tab(i);
            } else if pt.1 >= layout.grid {
                let tap = layout.visible(panel).find(|&i| inside(layout.cell(i), pt));
                if self.device == Device::Touch {
                    panel.swipe = Some(Swipe {
                        finger: id,
                        start: pt,
                        first_row: layout.first,
                        tap,
                    });
                } else if let Some(i) = tap {
                    panel.take(i, false);
                }
            }
        } else {
            return false;
        }
        true
    }

    pub(super) fn drag_panel(&mut self, id: i32, pt: (i32, i32)) -> bool {
        if self.editor.as_ref().and_then(|e| e.panel.map_finger) == Some(id) {
            self.move_on_map(pt);
            return true;
        }
        let Some(swipe) = self.editor.as_ref().and_then(|e| e.panel.swipe.as_ref()) else {
            return false;
        };
        if swipe.finger != id {
            return false;
        }
        let layout = Layout::new(self);
        let panel = &mut self.editor.as_mut().unwrap().panel;
        let swipe = panel.swipe.as_mut().unwrap();
        let delta = swipe.start.1.saturating_sub(pt.1);
        if swipe.start.0.abs_diff(pt.0) > 6 || delta.unsigned_abs() > 6 {
            swipe.tap = None;
        }
        let rows = (delta as f64 / f64::from(layout.side)).round() as isize;
        panel.row = swipe
            .first_row
            .saturating_add_signed(rows)
            .min(layout.max_row);
        true
    }

    pub(super) fn lift_panel(&mut self, id: i32) {
        let Some(editor) = &mut self.editor else {
            return;
        };
        let panel = &mut editor.panel;
        if panel.map_finger == Some(id) {
            panel.map_finger = None;
        }
        if panel.swipe.as_ref().is_some_and(|s| s.finger == id) {
            if let Some(i) = panel.swipe.take().and_then(|s| s.tap) {
                panel.take(i, true);
            }
        }
    }

    /// На геймпаде крестовина ведёт выбор. Стик снова ведёт камеру сразу после выбора.
    pub(crate) fn editor_pad(&mut self, button: Button) -> bool {
        let layout = Layout::new(self);
        let editor = self.editor.as_mut().unwrap();
        let panel = &mut editor.panel;
        if !panel.open {
            let frame = panel.tools.tool() == Tool::Area;
            let seeding = panel.tools.tool() == Tool::Seed;
            match button {
                Button::Y if panel.sketch_id().is_some() => {
                    self.flip_sketch();
                    return true;
                }
                Button::RightStick => {
                    self.editor_command(if frame || seeding {
                        Command::Brush
                    } else {
                        Command::Frame
                    });
                    return true;
                }
                Button::X if frame && editor.area.ready() => return self.area_key(0x0d),
                Button::B if frame => return self.area_key(0x1b),
                Button::B => {
                    self.editor_command(Command::Seed);
                    return true;
                }
                _ => (),
            }
        }
        // До геймпада палитру могли прокрутить пальцем или мышью.
        let visible = layout.visible(panel);
        if !visible.contains(&panel.focus) {
            panel.focus = visible.start;
        }
        if !panel.open {
            match button {
                Button::A => panel.open = true,
                Button::X => {
                    let center = editor.camera.size() * 0.5;
                    self.sample_brush(center);
                }
                Button::Left => panel.shift(-1),
                Button::Right => panel.shift(1),
                Button::Up => self.undo_editor(false),
                Button::Down => self.undo_editor(true),
                _ => return false,
            }
            return true;
        }
        let tabs = panel.palette.tabs().len();
        match button {
            Button::A => panel.take(panel.focus, true),
            Button::B => {
                panel.cancel();
                panel.open = false;
            }
            Button::LeftShoulder => panel.set_tab((panel.tab + tabs - 1) % tabs),
            Button::RightShoulder => panel.set_tab((panel.tab + 1) % tabs),
            _ => {
                let Some((x, y)) = button.way() else {
                    return false;
                };
                panel.cancel();
                panel.focus = panel
                    .focus
                    .saturating_add_signed(x as isize + y as isize * COLS as isize)
                    .min(panel.brushes().len().saturating_sub(1));
            }
        }
        let row = panel.focus / COLS;
        panel.row = layout
            .first
            .min(row)
            .max((row + 1).saturating_sub(layout.rows));
        true
    }
}

impl Scene {
    pub(in crate::scene) fn panel_summary(&self) -> String {
        let p = &self.editor.as_ref().unwrap().panel;
        let l = Layout::new(self);
        let center = |[x, y, w, h]: Area| (x + w / 2, y + h / 2);
        let (px, py) = center(l.show);
        let (tx, ty) = center(l.tab(1));
        let (cx, cy) = center(l.cell(l.first * COLS));
        let (qx, qy) = center(l.slot(1));
        let tile = match p.tools.brush() {
            Some(Brush::Tile(t)) => t.0,
            _ => 0,
        };
        let e = self.editor.as_ref().unwrap();
        let actions = if let Some([name, remove]) = l.actions {
            let (x, y) = center(name);
            let (u, v) = center(remove);
            format!(" rename_x={x} rename_y={y} delete_x={u} delete_y={v}")
        } else {
            String::new()
        };
        format!("palette={} tab={} quick={} tile={tile} palette_x={px} palette_y={py} ore_x={tx} ore_y={ty} brush_x={cx} brush_y={cy} slot_x={qx} slot_y={qy} tool={} undo={} redo={} {}{actions}",
            u8::from(p.open),p.tab,p.tools.selected(),p.tools.tool() as i64,e.history.undo_len(),e.history.redo_len(),self.toolbar_summary())
    }

    pub(super) fn cell_label(&self) -> Option<String> {
        use mur_glitch_core::{
            catalog::Tile,
            terrain::{HEIGHT, WIDTH},
        };
        let at = self.editor_hover()?;
        let (x, y) = self.editor.as_ref()?.camera.cell_at(at);
        if x < 0 || y < 0 || x >= WIDTH as i32 || y >= HEIGHT as i32 {
            return None;
        }
        let world = &self.world;
        let name = if let Some(i) = world.building_at(Cell { x, y }) {
            let kind = world.buildings[i].kind;
            kind.item()
                .map(|item| world.catalog.item_name(item))
                .unwrap_or_else(|| kind.key())
        } else {
            let tile = Tile(world.cells.tile(x, y));
            if tile == Tile::AIR {
                ""
            } else {
                world.catalog.tile_name(tile)
            }
        };
        let mut line = self.lang.shown(&format!("клетка {x}, {y}")).into_owned();
        if !name.is_empty() {
            line.push_str(": ");
            line.push_str(&self.lang.shown(name));
        }
        Some(line)
    }

    fn caption(&self, brush: Brush) -> String {
        if let Brush::Sketch(id) = brush {
            if let Some(entry) = self.sketches.find(id) {
                return format!(
                    "{}  {}x{}",
                    entry.text("title", ""),
                    entry.int("w", 0),
                    entry.int("h", 0)
                );
            }
        }
        let p = &self.editor.as_ref().unwrap().panel;
        let name = p.palette.name(&self.world.catalog, brush);
        self.lang.shown(&name).into_owned()
    }

    pub(super) fn brush_label(
        &self,
        canvas: &mut Canvas,
        [x, y, _, h]: Area,
        word: &str,
        color: u32,
        worker: bool,
    ) {
        let [left, top, right, bottom] = self.shape.insets;
        let word = &self.lang.shown(word);
        let width = text::width(word, 1);
        let max_x = self.shape.size.0 - right - width - 4;
        let tx = x.clamp(left + 3, max_x.max(left + 3));
        // Над корзиной уже есть работник и его имя. Сначала пробуем
        // показать действие под клеткой, у быстрого ряда переносим наверх.
        let below = y + h + 3;
        let ceiling = top + 1;
        let floor = (self.quick_top() - 23).min(self.shape.size.1 - bottom - 12);
        let above = y - 15;
        let ty = if !worker && above >= ceiling {
            above
        } else if below <= floor {
            below
        } else {
            above - 2 * h
        };
        let ty = ty.clamp(ceiling, floor.max(ceiling));
        title::panel(
            canvas,
            (tx - 3, ty, width + 6, 12),
            title::BORDER,
            title::BACKGROUND,
        );
        canvas.label(tx, ty + 2, 1, word, color);
    }

    pub(super) fn draw_start_flag(&self, canvas: &mut Canvas, area @ [x, y, w, h]: Area) {
        const START: u32 = 0xffd14d;
        if x + w < 0 || y + h < 0 || x >= self.shape.size.0 || y >= self.shape.size.1 + 14 {
            return;
        }
        let panel = &self.editor.as_ref().unwrap().panel;
        icons::draw(canvas, self, &panel.icons, Brush::Start, area);
        canvas.border(x - 1, y - 1, w + 2, h + 2, START);
        let label = self.lang.text("Старт");
        let width = text::width(label, 1);
        let left = (x + w / 2 - width / 2).clamp(3, self.shape.size.0 - width - 4);
        title::panel(
            canvas,
            (left - 3, y - 15, width + 6, 12),
            title::BORDER,
            title::BACKGROUND,
        );
        canvas.label(left, y - 13, 1, label, START);
    }

    pub(super) fn draw_palette(&self, canvas: &mut Canvas) {
        let editor = self.editor.as_ref().unwrap();
        let p = &editor.panel;
        let l = Layout::new(self);
        let [x, y, w, _] = l.quick;
        let middle = x + w / 2;
        let shift = if p.open { l.plate[2] / 2 } else { 0 };
        self.draw_notes_at(canvas, middle + shift, y - 24);

        let on_pad = self.device == Device::Gamepad;
        let keys = self.device == Device::Keys;
        let on = if keys {
            "P Палитра"
        } else if on_pad {
            "A Блоки"
        } else {
            "Палитра"
        };
        let take = if on_pad && p.album_selection().is_some() {
            "X Удалить"
        } else if keys {
            "Q Пипетка"
        } else if on_pad && p.tools.tool() == Tool::Area && editor.area.ready() {
            "X Залить"
        } else if on_pad {
            "X Пипетка"
        } else {
            "Пипетка"
        };
        for (area, label, active) in [(l.show, on, p.open), (l.pipette, take, p.sampling)] {
            self.editor_key(canvas, area, label, active);
        }
        let mut hover = None;
        for (i, &brush) in p.tools.quick().iter().enumerate() {
            let r @ [x, y, _, _] = l.slot(i);
            let hot = keys && inside(r, self.pointer);
            if hot {
                hover = brush;
            }
            self.paint_slot(canvas, r, brush, p.tools.selected() == i, hot);
            if keys {
                canvas.rect(x + 1, y + 1, 8, 9, title::BACKGROUND);
                canvas.label(x + 2, y + 2, 1, &(i + 1).to_string(), title::TEXT);
            }
        }
        if p.open {
            let [x, y, w, h] = l.plate;
            title::panel(canvas, (x, y, w, h), title::BORDER, title::BACKGROUND);
            let mut title = p.palette.tabs()[p.tab].name;
            for (i, tab) in p.palette.tabs().iter().enumerate() {
                let r = l.tab(i);
                let hot = keys && inside(r, self.pointer);
                if hot {
                    title = tab.name;
                }
                self.paint_slot(canvas, r, Some(tab.icon), p.tab == i, hot);
            }
            let mut hot_brush = None;
            for i in l.visible(p) {
                let r = l.cell(i);
                let brush = p.brushes()[i];
                let hot = keys && inside(r, self.pointer) || on_pad && p.focus == i;
                if hot {
                    hot_brush = Some(brush);
                }
                self.paint_slot(canvas, r, Some(brush), p.tools.brush() == Some(brush), hot);
            }
            if l.max_row > 0 {
                let track = l.rows as i32 * l.side;
                let bar = track * l.rows as i32 / (l.rows + l.max_row) as i32;
                let dy = (track - bar) * l.first as i32 / l.max_row as i32;
                canvas.rect(x + w - 4, l.grid, 2, track, title::BORDER);
                canvas.rect(x + w - 4, l.grid + dy, 2, bar, MINT);
            }
            if p.brushes().is_empty() {
                let at = (x + 9, l.grid + 10);
                canvas.say(at, 1, w - 18, "Альбом пуст", title::TEXT);
            }
            if let (Some([name, delete]), Some(id)) = (l.actions, p.album_selection()) {
                let armed = p.armed(id);
                self.editor_key(canvas, name, if on_pad { "Y Имя" } else { "Имя" }, false);
                let word = match (on_pad, armed) {
                    (true, true) => "X Ещё раз",
                    (true, false) => "X Удалить",
                    (_, true) => "Ещё раз",
                    _ => "Удалить",
                };
                if armed {
                    let [x, y, w, h] = delete;
                    let word = legend(self.lang, word);
                    title::wide_button(canvas, (x, y, w, h), &word, false, title::CONFIRM);
                } else {
                    self.editor_key(canvas, delete, word, false);
                }
            }
            let line = p
                .album_selection()
                .map(Brush::Sketch)
                .or(hot_brush)
                .map(|brush| self.caption(brush))
                .unwrap_or_else(|| self.lang.text(title).into());
            canvas.label(x + 6, y + h - 14, 1, &short(&line, w - 10), MINT);
        }

        let tool = p.tools.tool();
        let chosen = hover
            .or(p.tools.brush())
            .map(|b| self.caption(b))
            .unwrap_or_else(|| self.lang.shown("Пусто").into());
        let chosen = if matches!(tool, Tool::Hand | Tool::Eraser) {
            ""
        } else {
            &chosen
        };
        let hint = if p.sampling {
            "Коснись блока на карте"
        } else if on_pad && p.album_selection().is_some() {
            "A  Взять   Y  Имя   X  Удалить   B  Назад"
        } else if on_pad && p.open {
            "Крестовина  Выбор   LB/RB  Раздел   B  Назад"
        } else if p.tools.tool() == Tool::Area {
            match self.device {
                Device::Gamepad if editor.area.ready() => "X  Залить   Y  В наброски   B  Снять",
                Device::Gamepad => "RT  Выделить   LT  Очистить   RS  Кисть",
                Device::Keys if editor.area.ready() => {
                    "Enter  Залить   Del  Очистить   Ctrl C  В наброски   Esc  Снять"
                }
                Device::Keys => "ЛКМ  Выделить   ПКМ  Очистить",
                Device::Touch => "Протяни рамку по карте",
            }
        } else if p.tools.tool() == Tool::Seed {
            match self.device {
                Device::Gamepad => "RT  Сеять   LT  Убрать   B  Густота   RS  Кисть",
                Device::Keys => "ЛКМ  Сеять   ПКМ  Убрать   V  Густота",
                Device::Touch => "Ещё раз на сеятель — сменить густоту",
            }
        } else if p.sketch_id().is_some() {
            match self.device {
                Device::Gamepad => "RT  Вставить   Y  Отразить   LT  Ластик",
                Device::Keys => "ЛКМ  Вставить   F  Отразить   Ctrl V  Последний",
                Device::Touch => "Перетащи и отпусти, чтобы вставить",
            }
        } else if on_pad {
            "RT  Кисть   LT  Ластик   RS  Рамка   B  Сеятель"
        } else if keys {
            "WASD  Вид   Ctrl Z  Отмена   F5  Запись"
        } else {
            "Два пальца  Масштаб"
        };
        let hint = legend(self.lang, hint);
        let size = p.tools.size();
        let details = if tool == Tool::Hand {
            self.lang.text("Рука").to_string()
        } else if tool == Tool::Area {
            format!("{}  ", self.lang.text("Рамка"))
        } else if p.tools.tool() == Tool::Seed {
            let density = self.lang.text(p.tools.density_name());
            format!("{} {size} · {density}  ", self.lang.text("Сеятель"))
        } else if p.sketch_id().is_some() {
            String::new()
        } else {
            let name = self.lang.text(p.tools.tool().name());
            format!("{name} {size}x{size}  ")
        };
        let wide = self.shape.size.0 - self.shape.insets[0] - self.shape.insets[2] - 32;
        let cell = self.cell_label();
        let mut end = if let Some(cell) = &cell {
            format!("   {cell}")
        } else {
            String::new()
        };
        let controls = format!("   {:.2}x   {hint}", editor.camera.zoom());
        if cell.is_none() || text::width(&format!("{details}{chosen}{end}{controls}"), 1) <= wide {
            end.push_str(&controls);
        }
        let room = wide - text::width(&details, 1) - text::width(&end, 1);
        let line = format!("{details}{}{end}", short(chosen, room));
        let line = short(&line, wide);
        let half = text::width(&line, 1) / 2;
        title::panel(
            canvas,
            (middle - half - 6, y - 20, 2 * half + 12, 15),
            title::BORDER,
            title::BACKGROUND,
        );
        canvas.label(middle - half, y - 16, 1, &line, title::TEXT);
        if on_pad && !p.open {
            let (w, h) = self.shape.size;
            canvas.border(w / 2 - 4, h / 2 - 4, 9, 9, GOLD);
        }
    }

    fn paint_slot(
        &self,
        canvas: &mut Canvas,
        [x, y, w, h]: Area,
        brush: Option<Brush>,
        selected: bool,
        hot: bool,
    ) {
        let panel = &self.editor.as_ref().unwrap().panel;
        title::toggle(canvas, (x, y, w - 1, h - 1), selected, hot);
        if let Some(b) = brush {
            let pad = if w <= 24 { 2 } else { 4 };
            icons::draw(
                canvas,
                self,
                &panel.icons,
                b,
                [x + pad, y + pad, w - 2 * pad, h - 2 * pad],
            );
        }
    }
}

fn short(line: &str, width: i32) -> String {
    if text::width(line, 1) <= width {
        line.to_owned()
    } else {
        let n = text::fit(width).saturating_sub(2);
        let mut text: String = line.chars().take(n).collect();
        text.push_str("..");
        text
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{scene::tests::terrace, Screen};
    use mur_glitch_core::world::Pace;

    #[test]
    fn palette_avoids_the_buttons_and_cutouts_in_both_orientations() {
        let mut scene = terrace();
        scene.world.clock.pace = Pace::Workshop;
        scene.world.hero.safe = true;
        scene.toggle_editor();
        for (device, size, dpi, insets) in [
            (Device::Keys, (1366, 768), 0, [0; 4]),
            (Device::Touch, (2400, 1080), 420, [96, 0, 45, 20]),
            (Device::Touch, (1080, 2400), 420, [0, 96, 0, 64]),
            (Device::Touch, (1280, 720), 640, [48, 0, 48, 36]),
            (Device::Gamepad, (1600, 900), 0, [20; 4]),
        ] {
            scene.fit(Screen { size, dpi, insets }.frame(), device);
            let [left, top, right, bottom] = scene.shape.insets;
            let (w, h) = scene.shape.size;
            for i in 0..11 {
                scene.editor.as_mut().unwrap().panel.set_tab(i);
                let layout = Layout::new(&scene);
                for [x, y, a, b] in [layout.plate, layout.show, layout.pipette, layout.quick] {
                    assert!(x >= left && y >= top && x + a <= w - right && y + b <= h - bottom);
                }
                let [_, y, _, b] = layout.plate;
                let [_, by, _, bh] = scene.editor_bar()[0].0;
                assert!(y > by + bh && y + b < layout.quick[1] - 20);
                assert!(layout.show[0] + layout.show[2] <= layout.quick[0]);
                assert!(layout.quick[0] + layout.quick[2] <= layout.pipette[0]);
                let p = &scene.editor.as_ref().unwrap().panel;
                for j in layout.visible(p) {
                    let [x, cy, a, d] = layout.cell(j);
                    assert!(inside(layout.plate, (x + a - 1, cy + d - 1)));
                    assert!(cy >= layout.grid && cy + d <= y + b - 20);
                }
            }
        }
    }

    /// Обзор мастерской на языке игрока: вкладки с кистями, инструменты, рамка на карте, подсказки и строка под миром.
    #[test]
    fn the_overview_speaks_every_language() {
        use crate::scene::tests::proof::{hush, proofread, Proof};
        use Command::*;
        fn panel(scene: &mut Scene) -> &mut Panel {
            &mut scene.editor.as_mut().unwrap().panel
        }
        let begin = || {
            let mut scene = terrace();
            scene.world.clock.pace = Pace::Workshop;
            scene.world.hero.safe = true;
            assert!(scene.toggle_editor());
            scene
        };
        proofread(Proof::new("editor"), begin, |scene, look| {
            panel(scene).open = false;
            look(scene, "closed");
            panel(scene).sampling = true;
            look(scene, "pipette");
            panel(scene).open = true;
            let on_desk = scene.device == Device::Keys;
            for tab in 0..panel(scene).palette.tabs().len() {
                panel(scene).set_tab(tab);
                look(scene, &format!("tab{tab:02}"));
                // Имена кистей везде одни и те же: читаем их все только за монитором.
                let count = panel(scene).brushes().len();
                for i in 0..if on_desk { count } else { count.min(1) } {
                    panel(scene).take(i, false);
                    look(scene, &format!("tab{tab:02}-{i:03}"));
                }
            }
            for (step, command) in [
                Brush, Eraser, Hand, Seed, Seed, Seed, Smaller, Larger, Undo, Redo, Frame,
            ]
            .into_iter()
            .enumerate()
            {
                scene.editor_command(command);
                look(scene, &format!("tool{step:02}"));
            }
            hush(scene);
            let (wide, tall) = scene.shape.size;
            let (from, to) = ((wide / 2, tall / 2), (wide / 2 + 60, tall / 2 + 30));
            scene.press_editor(0, from);
            scene.drag_editor(0, to);
            look(scene, "stretch");
            scene.lift_editor(0, to);
            look(scene, "frame");
            if on_desk {
                let layout = Layout::new(scene);
                let mut keys: Vec<Area> = scene.editor_bar().map(|(area, _)| area).into();
                keys.extend(scene.toolbar().into_iter().flatten().map(|(_, area)| area));
                keys.extend([layout.show, layout.pipette]);
                keys.extend(scene.area_buttons().into_iter().flatten());
                for (i, [x, y, w, h]) in keys.into_iter().enumerate() {
                    scene.pointer = (x + w / 2, y + h / 2);
                    look(scene, &format!("tip{i:02}"));
                }
            }
        });
    }
}
