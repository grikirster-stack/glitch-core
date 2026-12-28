//! Заводной котик: столбик пульта с ключиком, лента над ним, образец груза, краска на полу и сам котик
//! (`_draw` из scripts/machines/clockwork_console.gd). О том, почему он встал, говорит клиент: буквы у него.

use super::{plates::PLATE, Album, Pen, LAMP_OFF};
use crate::{
    art::{
        pal::{BIO, FRAME, HAZARD, METAL, METAL_D, METAL_HI, SCREEN},
        SIZE,
    },
    canvas::Rect,
    catalog::{Item, Rgba},
    clockwork::{
        art::{self, INK, STUCK},
        Cmd,
    },
    world::{Console, GameWorld, Phase},
};

/// Чем он занят.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Clockwork {
    Idle,
    Running,
    /// Лента дошла до конца.
    Done,
    /// Упёрся и ждёт помощи.
    Stuck,
}

/// Клетка ленты — значок 5 × 5 и поле в точку, клеток в ряду — столько, а низ ленты — чуть выше столбика.
const CELL: f32 = 7.;
pub const ROW: usize = 8;
const LOW: f32 = -12.;
/// Табличка образца, груз над спиной и толщина краски.
const SAMPLE: f32 = 10.;
const CARGO: f32 = 8.;
const COAT: f32 = 3.;
const PAPER: Rgba = Rgba::opaque(0xF0E4C8);
/// Краска у каждого пульта своя, по клетке: два рядом красят разным.
const PAINTS: [Rgba; 6] = [
    Rgba::opaque(0xF06A8C),
    Rgba::opaque(0x5AC8E8),
    Rgba::opaque(0xF2C84B),
    Rgba::opaque(0x8ADB6A),
    Rgba::opaque(0xB58AF0),
    Rgba::opaque(0xF29A4B),
];

/// Место ленты над пультом, `big` — во сколько раз крупнее значки. `None` — лента пуста.
fn strip(console: &Console, big: f32) -> Option<Rect> {
    let count = console.tape.len();
    let side = CELL * big;
    let wide = count.min(ROW) as f32 * side;
    let tall = count.div_ceil(ROW) as f32 * side;
    (count > 0).then(|| Rect::new(-wide * 0.5, LOW - tall, wide, tall))
}

/// Место таблички с образцом: слева от ленты, вровень с её верхним рядом, а без ленты — над пультом. `None` —
/// котик берёт что угодно.
fn sample(console: &Console, big: f32) -> Option<Rect> {
    let side = SAMPLE * big;
    (console.want != Item::NONE).then(|| match strip(console, big) {
        Some(strip) => Rect::new(strip.x - side - 1., strip.y, side, side),
        None => Rect::new(-side * 0.5, LOW - side, side, side),
    })
}

pub(super) fn signs(console: &Console, big: f32) -> [Option<Rect>; 3] {
    [strip(console, big), sample(console, big), None]
}

/// Сколько точек от лап котика до его макушки или до верха груза на спине.
pub(super) fn height(console: &Console) -> f64 {
    let cat = CAT.len() as f64;
    if console.cargo.is_empty() {
        cat
    } else {
        cat + f64::from(CARGO) + 1.
    }
}

impl Pen<'_> {
    /// Пульт в мире: краска, столбик, лента, образец, котик и его груз.
    pub(super) fn console(
        &mut self,
        world: &GameWorld,
        album: &Album,
        i: usize,
        console: &Console,
    ) {
        let runs = console.phase == Phase::Runs;
        self.coat(world, i, console);
        let state = match console.phase {
            Phase::Idle => Clockwork::Idle,
            Phase::Runs => Clockwork::Running,
            Phase::Done => Clockwork::Done,
            Phase::Stuck(_) => Clockwork::Stuck,
        };
        self.clockwork(world.beams.placed()[i].dir == 1, state);
        self.tape(console);
        if let Some(area) = sample(console, self.big) {
            // Светлая бумажка в тёмной рамке: на ней видны и уголь, и стекло.
            self.canvas.rect(area, PLATE);
            self.canvas.rect(area.grow(-self.big * 0.5), PAPER);
            self.thing(album, console.want, area.grow(-self.big));
        }
        let Some((feet, facing)) = world.clockwork_cat(i) else {
            return;
        };
        let (x, y) = (feet.x(), feet.y());
        self.clockwork_cat((x, y), facing < 0, runs);
        if !console.cargo.is_empty() {
            let (x, y) = (x as f32 - CARGO * 0.5, (y - height(console)) as f32);
            self.thing(album, console.cargo.item, Rect::new(x, y, CARGO, CARGO));
        }
    }

    fn thing(&mut self, album: &Album, item: Item, area: Rect) {
        let icon = album.icon(item);
        let whole = Rect::new(0., 0., icon.width as f32, icon.height as f32);
        self.canvas.region(icon, area, whole, Rgba::WHITE);
    }

    /// Краска на полу: полоска по верху блока, на котором котик стоял, когда красил. Пол из-под неё убрали —
    /// её не видно.
    fn coat(&mut self, world: &GameWorld, i: usize, console: &Console) {
        let cell = world.buildings[i].cell;
        let number = cell.x.wrapping_mul(7).wrapping_add(cell.y.wrapping_mul(13));
        let color = PAINTS[number.rem_euclid(PAINTS.len() as i32) as usize];
        for &(x, y) in &console.paint {
            let floor = world.cells.tile(cell.x + x, cell.y + y + 1);
            if !world.cells.solid(floor) {
                continue;
            }
            let (left, top) = ((x * SIZE - SIZE / 2) as f32, (y * SIZE + SIZE / 2) as f32);
            let side = SIZE as f32;
            self.canvas.rect(Rect::new(left, top, side, COAT), color);
            self.canvas
                .rect(Rect::new(left, top, side, 1.), color.lightened(0.4));
        }
    }

    /// Лента над пультом: значки в ряд, а длинная — в два ряда. Выполняемая клетка в рамке, клетка отказа
    /// красная. Блок виден цветом, на «повтори» — число кругов.
    fn tape(&mut self, console: &Console) {
        let (big, tape) = (self.big, &console.tape);
        let (side, blocks) = (CELL * big, tape.blocks());
        let (count, stuck) = (tape.len(), console.why().is_some());
        for (i, &cmd) in tape.cmds().iter().enumerate() {
            let row = i / ROW;
            let wide = (count - row * ROW).min(ROW) as f32 * side;
            let x = -wide * 0.5 + (i % ROW) as f32 * side;
            let y = LOW - (count.div_ceil(ROW) - row) as f32 * side;
            let area = Rect::new(x, y, side, side);
            let is_now = console.now == Some(i);
            let failed = stuck && is_now;
            let fill = art::fill(tape, &blocks, i).unwrap_or(SCREEN);
            self.canvas.rect(area, if failed { STUCK } else { fill });
            let [outer, inner] = art::bands(tape, &blocks, i);
            if let Some(band) = outer {
                self.canvas
                    .rect(Rect::new(x, y + side - big, side, big), band);
            }
            if let Some(band) = inner {
                self.canvas.rect(Rect::new(x, y, side, big), band);
            }
            let ink = if failed { Rgba::WHITE } else { INK };
            let mut dot = |(right, down): (i32, i32), aside: f32| {
                let (x, y) = (x + aside + right as f32 * big, y + big + down as f32 * big);
                self.canvas.rect(Rect::new(x, y, big, big), ink);
            };
            match cmd {
                Cmd::Repeat(times) => {
                    let rounds = console.rounds_shown(i).unwrap_or(times);
                    art::times(rounds).for_each(|at| dot(at, 0.));
                }
                _ => art::glyph(cmd).for_each(|at| dot(at, big)),
            }
            if is_now && console.phase == Phase::Runs {
                self.canvas.frame(area, big, HAZARD);
            }
        }
    }

    /// Пульт заводного котика. `left` — котик живёт слева от него.
    pub fn clockwork(&mut self, left: bool, state: Clockwork) {
        let light = match state {
            Clockwork::Idle => FRAME,
            Clockwork::Running => BIO,
            Clockwork::Done => HAZARD,
            Clockwork::Stuck => LAMP_OFF,
        };
        self.body([-5, -8, 10, 16], true, false);
        self.parts(&[
            (SCREEN, [-3, -6, 6, 5]),
            (light, [-1, -5, 2, 3]),
            (FRAME, [-3, 1, 6, 2]),
            (INK, [-2, 2, 4, 1]),
            (METAL_D, [-3, 5, 6, 1]),
        ]);
        // Ключик — с той стороны, где котика нет.
        let x = if left { 5 } else { -7 };
        if state == Clockwork::Running && self.time % 0.4 < 0.2 {
            self.part([x, -1, 2, 2], HAZARD);
        } else {
            self.part([x, -2, 2, 4], HAZARD);
        }
    }

    /// Левый верхний угол котика, который стоит в `(x, y)`. Заведённый покачивается.
    pub(super) fn clockwork_corner(&self, (x, y): (f64, f64), wound: bool) -> (f64, f64) {
        let bob = if wound && self.time % 0.25 < 0.125 {
            1.
        } else {
            0.
        };
        (x - 6., y - 12. - bob)
    }

    /// Заводной котик, `(x, y)` — где он стоит. `wound` — заведён: ключик крутится. Глаза поверх рисует
    /// [`Pen::robot_eyes`].
    pub fn clockwork_cat(&mut self, at: (f64, f64), left: bool, wound: bool) {
        let (x, y) = self.clockwork_corner(at, wound);
        let turned = wound && self.time % 0.4 < 0.2;
        for (row, line) in CAT.iter().enumerate() {
            let line = match row {
                4..=6 if turned => KEY_TURNED[row - 4],
                _ => line,
            };
            for (column, letter) in line.bytes().enumerate() {
                let color = match letter {
                    b'o' => FRAME,
                    b'b' => METAL,
                    b'h' => METAL_HI,
                    b'd' => METAL_D,
                    b'e' | b'w' => SCREEN,
                    b'n' => Rgba::opaque(0xF2B8A0),
                    b'k' => HAZARD,
                    _ => continue,
                };
                let column = if left { 11 - column } else { column };
                self.rect(x + column as f64, y + row as f64, 1., 1., color);
            }
        }
    }

    pub(super) fn clockwork_icon(&mut self) {
        self.body([-8, -8, 6, 16], true, false);
        self.parts(&[
            (SCREEN, [-7, -6, 4, 4]),
            (BIO, [-6, -5, 2, 2]),
            (INK, [-7, 1, 4, 1]),
        ]);
        self.clockwork_cat((3., 8.), false, false);
    }
}

/// Заводной котик 12 × 12, смотрит вправо: рама, эмаль, блик, тень, глаз, нос, ключик, колёса.
const CAT: [&str; 12] = [
    "....o.....o.",
    "...obo...obo",
    "...obboooobo",
    "...obhhhhbbo",
    "k..obebbbebo",
    "kk.obbbnbbbo",
    "koooobbbbbo.",
    ".obhhbooooo.",
    ".obbbbbbbdo.",
    ".obbbbbbbdo.",
    "..owwoowwo..",
    "...ww..ww...",
];
/// Ряды 4–6, когда ключик повернулся.
const KEY_TURNED: [&str; 3] = ["...obebbbebo", "kkkobbbnbbbo", ".oooobbbbbo."];
