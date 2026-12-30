//! Окно обучения нейрона. Схема показывает реальные грани постройки и последние лучи,
//! даже если следующий такт логики ещё не наступил (scripts/ui/neuron_panel.gd).
use super::{
    draw::{CELL, DIM, GOOD, PAPER, TEXT},
    press,
    steer::nearest,
    Area, Scene,
};
use crate::{
    render::Canvas,
    screen::{Device, Frame},
    text::{self, wrap},
    title,
};
use mur_glitch_core::{
    beams::STEPS,
    body::center,
    world::{Command, Neuron, NeuronOp, STEP},
    worldgen::Cell,
};
use NeuronOp::{Reset, Teach, Threshold, Weight};

#[cfg(test)]
mod tests;

const LIT: u32 = 0xffda6e;
const FIRE: u32 = 0x80e6d1;
const OFF: u32 = 0x545566;
/// Расстояние от центра схемы до веса по каждой оси. Между кнопками соседних
/// граней остаётся зазор, в том числе у углов.
const WEIGHT: (i32, i32) = (82, 63);
const MINUS: u32 = 0xff7760;
/// Стороны, как в `Neuron::SIDE_NAME`, но одним словом и на других языках: у схемы мало места.
const SIDES: [&str; 4] = ["Справа", "Снизу", "Слева", "Сверху"];
const HELP: &str =
    "Ошибся нейрон? Нажми, как было надо. Веса горящих входов и порог сдвинутся на 1.";

pub(in crate::scene) struct NeuronPanel {
    cell: Cell,
    note: String,
    left: f64,
}

/// Места кнопок в точках кадра. На высоком экране счёт идёт под схемой.
struct Layout {
    frame: Area,
    center: (i32, i32),
    column: (i32, i32),
}

impl Layout {
    fn new(shape: Frame) -> Self {
        let (w, h) = shape.size;
        let [l, t, r, b] = shape.insets;
        let tall = h - t - b >= 566;
        let (width, height) = if tall { (520, 566) } else { (616, 336) };
        let x = ((w + l - r - width) / 2).clamp(0, w - width);
        let y = ((h + t - b - height) / 2).clamp(0, h - height);
        Self {
            frame: Area(x, y, width, height),
            center: (x + if tall { width / 2 } else { 161 }, y + 161),
            column: if tall {
                (x + 124, y + 284)
            } else {
                (x + 328, y + 42)
            },
        }
    }

    /// Крестик, ручные настройки, уроки и сброс. Вокруг выходной стрелки кнопок нет.
    fn buttons(&self, n: &Neuron) -> Vec<(Option<NeuronOp>, Area)> {
        let Area(x, y, w, _) = self.frame;
        let (a, b) = self.column;
        let mut keys = vec![
            (Some(Teach(true)), Area(a, b + 116, 272, 39)),
            (Some(Teach(false)), Area(a, b + 160, 272, 39)),
            (Some(Reset), Area(a + 132, b + 205, 140, 34)),
            (Some(Threshold(-1)), Area(a + 100, b + 45, 44, 36)),
            (Some(Threshold(1)), Area(a + 228, b + 45, 44, 36)),
            (None, Area(x + w - 56, y + 5, 48, 32)),
        ];
        let (cx, cy) = self.center;
        for side in n.input_sides() {
            let (dx, dy) = STEPS[side];
            for sign in [-1, 1] {
                let x = cx + WEIGHT.0 * dx + 44 * sign * dy.abs();
                let y = cy + WEIGHT.1 * dy + 36 * sign * dx.abs();
                keys.push((Some(Weight(side, sign)), Area(x - 17, y - 17, 34, 34)));
            }
        }
        keys
    }
}

impl Scene {
    pub(in crate::scene) fn open_neuron(&mut self, cell: Cell) {
        self.end_touch();
        if self.editor.is_some() {
            self.chirp_at(-12., 1.2);
        }
        self.neuron = Some(NeuronPanel {
            cell,
            note: String::new(),
            left: 0.,
        });
    }

    pub(in crate::scene) fn step_neuron(&mut self) {
        let Some(panel) = &mut self.neuron else {
            return;
        };
        let Cell { x, y } = panel.cell;
        if self.world.neuron(panel.cell).is_none()
            || self.editor.is_none() && center((x, y)).distance_to(self.world.hero.position) > 90.
        {
            self.neuron = None;
        } else if panel.left > 0. {
            panel.left -= STEP;
            if panel.left <= 0. {
                panel.note.clear();
            }
        }
    }

    fn neuron_layout(&self) -> Option<(Cell, Neuron, Layout)> {
        let cell = self.neuron.as_ref()?.cell;
        Some((cell, self.world.neuron(cell)?, Layout::new(self.shape)))
    }

    pub(super) fn neuron_under(&self) -> Option<press::Button> {
        let (_, neuron, layout) = self.neuron_layout()?;
        press::button_at(self.pointer, layout.buttons(&neuron))
    }

    pub(super) fn press_neuron(&mut self) {
        let Some((cell, n, layout)) = self.neuron_layout() else {
            self.neuron = None;
            return;
        };
        let mut keys = layout.buttons(&n).into_iter();
        let Some((op, _)) = keys.find(|(_, area)| area.holds(self.pointer)) else {
            return;
        };
        let Some(op) = op else {
            self.neuron = None;
            return;
        };
        self.ask(Command::Neuron { cell, op });
        let (db, pitch) = match op {
            Teach(true) => (-10., 1.35),
            Teach(false) => (-10., 0.85),
            Reset => (-12., 0.7),
            Threshold(_) => (-14., 1.1),
            Weight(..) => (-14., 1.2),
        };
        self.chirp_at(db, pitch);
    }

    pub(in crate::scene) fn tell_neuron(&mut self, cell: Cell, said: String) {
        self.touched = true;
        if said.is_empty() {
            return;
        }
        if let Some(panel) = self.neuron.as_mut().filter(|p| p.cell == cell) {
            panel.note = said;
            panel.left = 6.;
        }
    }

    pub(super) fn steer_neuron(&mut self, way: (i32, i32)) {
        let Some((_, n, layout)) = self.neuron_layout() else {
            return;
        };
        let keys = layout.buttons(&n);
        let now = keys.iter().find(|(_, area)| area.holds(self.pointer));
        let target = match now.filter(|_| self.window.steered) {
            Some(&(_, from)) => nearest(from, way, keys.iter().copied()).map(|(_, area)| area),
            None => Some(keys[0].1),
        };
        if let Some(area) = target {
            self.pointer = area.middle();
            self.window.steered = true;
        }
    }

    pub(super) fn draw_neuron(&self, canvas: &mut Canvas, panel: &NeuronPanel) {
        let Some(n) = self.world.neuron(panel.cell) else {
            return;
        };
        let layout = Layout::new(self.shape);
        let Area(x, y, w, h) = layout.frame;
        title::panel(canvas, (x, y, w, h), title::BORDER, title::BACKGROUND);
        canvas.say(
            (x + 13, y + 13),
            2,
            w - 80,
            "Нейрон — перцептрон Розенблатта",
            title::MINT,
        );
        canvas.rect(x + 10, y + 39, w - 20, 1, title::BORDER);
        diagram(canvas, layout.center, &n);
        report(canvas, layout.column, &n);

        for (op, area) in layout.buttons(&n) {
            let hot = self.is_hot() && area.holds(self.pointer);
            let (words, fill) = match op {
                Some(Teach(true)) => ("✓ Надо: гореть", Some(0x276d3b)),
                Some(Teach(false)) => ("× Надо: не гореть", Some(0x94332d)),
                Some(Reset) => ("Забыть всё", None),
                Some(Weight(_, d) | Threshold(d)) => (if d > 0 { "+" } else { "−" }, None),
                None => ("×", None),
            };
            let Area(a, b, width, height) = area;
            let rect = (a, b, width, height);
            if let Some(fill) = fill {
                let edge = if hot { title::MINT } else { title::BORDER };
                title::panel(canvas, rect, edge, fill);
            } else {
                title::control(canvas, rect, hot);
            }
            if hot {
                canvas.border(a + 1, b + 1, width - 2, height - 2, title::MINT);
            }
            label(canvas, area, 2, words, TEXT);
        }
        let (hint, ink) = if panel.note.is_empty() {
            (HELP, DIM)
        } else {
            (panel.note.as_str(), LIT)
        };
        let lines = wrap(&self.tell(hint), text::fit(w - 24));
        for (i, line) in lines.iter().enumerate() {
            canvas.label(
                x + 12,
                y + h - 26 - 11 * (lines.len() - 1 - i) as i32,
                1,
                line,
                ink,
            );
        }
        let way = self.tell(match self.device {
            Device::Keys => "ЛКМ по кнопкам    E / Esc — закрыть",
            Device::Gamepad => "Крестовина — выбрать    A — нажать    B — закрыть",
            Device::Touch => "Тап по кнопкам    × — закрыть",
        });
        canvas.say((x + 12, y + h - 13), 1, w - 24, &way, DIM);
    }
}

fn label(c: &mut Canvas, area: Area, big: i32, words: &str, ink: u32) {
    let (x, y) = area.middle();
    let words = c.lang.shown(words);
    let (size, words) = text::squeeze(&words, big, area.2 - 4);
    c.label(
        x - text::width(&words, size) / 2,
        y - 7 * size / 2,
        size,
        &words,
        ink,
    );
}

/// Слово у провода схемы, посередине этой точки и не левее `left`.
fn tag(c: &mut Canvas, (x, y): (i32, i32), left: i32, words: &str, ink: u32) {
    let words = c.lang.shown(words);
    let start = (x - text::width(&words, 1) / 2).max(left);
    c.label(start, y - 3, 1, &words, ink);
}

fn signed(v: i32) -> String {
    if v > 0 {
        format!("+{v}")
    } else if v < 0 {
        format!("−{}", -v)
    } else {
        "0".into()
    }
}

fn diagram(c: &mut Canvas, (x, y): (i32, i32), n: &Neuron) {
    let fire = if n.firing { FIRE } else { OFF };
    for (side, &(dx, dy)) in STEPS[..4].iter().enumerate() {
        let out = side == n.dir;
        let light = if n.input_lit(side) { LIT } else { OFF };
        let (a, b) = (x + dx * 113, y + dy * 96);
        c.rect(
            x.min(a) - 2,
            y.min(b) - 2,
            (a - x).abs() + 4,
            (b - y).abs() + 4,
            if out { fire } else { light },
        );
        if out {
            for i in 0..10 {
                let (u, v) = (a + dx * i, b + dy * i);
                let r = 9 - i;
                c.rect(
                    u - r * dy.abs(),
                    v - r * dx.abs(),
                    1 + 2 * r * dy.abs(),
                    1 + 2 * r * dx.abs(),
                    fire,
                );
            }
            let (u, v) = (x + dx * 68 + dy.abs() * 27, y + dy * 63 + dx.abs() * 13);
            let ink = if n.firing { FIRE } else { DIM };
            tag(c, (u, v), x - 157, "выход", ink);
            continue;
        }
        for k in [9, 7, 5] {
            c.rect(a - k, b - (14 - k), k * 2 + 1, (14 - k) * 2 + 1, light);
        }
        let (u, v) = (a + dx * 21, b + if dy < 0 { -15 } else { 15 });
        let ink = if n.input_lit(side) { LIT } else { DIM };
        tag(c, (u, v), x - 157, SIDES[side], ink);
        let weight = n.weights[side];
        let ink = if weight > 0 {
            GOOD
        } else if weight < 0 {
            MINUS
        } else {
            TEXT
        };
        let (u, v) = (x + dx * WEIGHT.0 - 20, y + dy * WEIGHT.1 - 14);
        c.rect(u, v, 40, 28, CELL);
        c.border(u, v, 40, 28, ink);
        label(c, Area(u, v, 40, 28), 2, &signed(weight), ink);
    }
    c.rect(x - 28, y - 28, 56, 56, 0xdbd1b8);
    c.rect(x - 23, y - 23, 46, 46, CELL);
    c.rect(
        x - 18,
        y - 18,
        36,
        36,
        if n.firing { FIRE } else { 0x3b2e4a },
    );
    label(
        c,
        Area(x - 18, y - 18, 36, 36),
        3,
        "Σ",
        if n.firing { PAPER } else { TEXT },
    );
}

fn report(c: &mut Canvas, (x, y): (i32, i32), n: &Neuron) {
    let parts: Vec<_> = n
        .input_sides()
        .into_iter()
        .filter(|&side| n.input_lit(side))
        .map(|side| {
            let name = c.lang.shown(SIDES[side]);
            format!("{name} {}", signed(n.weights[side]))
        })
        .collect();
    c.say((x, y + 3), 1, 176, "Сумма весов горящих входов", DIM);
    if parts.is_empty() {
        c.say((x, y + 20), 1, 272, "Все входы тёмные", DIM);
    } else {
        c.label(x, y + 20, 1, &parts.join("  "), LIT);
    }
    let sum = signed(n.total);
    c.label(x + 182, y + 1, 2, &format!("Σ = {sum}"), TEXT);
    c.say((x, y + 56), 2, 96, "Порог", TEXT);
    let threshold = signed(n.threshold);
    c.border(x + 150, y + 45, 72, 36, title::BORDER);
    label(c, Area(x + 150, y + 45, 72, 36), 2, &threshold, TEXT);
    let cmp = if n.total >= n.threshold { "≥" } else { "<" };
    let (answer, ink) = if n.firing {
        ("Горит", FIRE)
    } else {
        ("Не горит", MINUS)
    };
    let verdict = format!("{sum} {cmp} {threshold} → {}", c.lang.text(answer));
    label(c, Area(x, y + 83, 272, 30), 2, &verdict, ink);
    for (dy, title, value, ink) in [
        (210, "Уроков", n.lessons, DIM),
        (
            226,
            "Ошибок",
            n.mistakes,
            if n.mistakes > 0 { MINUS } else { DIM },
        ),
    ] {
        let line = format!("{}: {value}", c.lang.text(title));
        c.label(x, y + dy, 1, &text::cut(&line, 21), ink);
    }
}
