//! Проба тумана на рельефе нового края. Карту игрока и её сохранение не меняет.
use super::{blend, Canvas, Page, Terrain, GOLD, INK, IVORY, MINT, TOP};
use mur_glitch_core::{
    fog::Fog,
    terrain::{HEIGHT, WIDTH},
    world::explore::{radius_at, Survey},
};

const X: i32 = 414;
const Y: i32 = 21;
const W: i32 = 84;
const H: i32 = 46;

#[derive(Default)]
pub(crate) struct Preview {
    survey: Survey,
    cell: (i32, i32),
    facing: i32,
}

impl Page {
    pub fn fog_button(&self, x: i32, y: i32) -> bool {
        matches!(self, Self::New(..)) && (X..X + W).contains(&x) && (Y..Y + H).contains(&y)
    }

    pub fn toggle_fog(&mut self) {
        if let Self::New(map, view) = self {
            if view.take().is_none() {
                let mut start = Preview::default();
                let x = WIDTH / 2;
                start.visit(map, (x as i32, i32::from(map.surface[x]) - 1));
                *view = Some(start);
            }
        }
    }
}

pub(super) fn header(c: &mut Canvas<'_>, view: Option<&Preview>) {
    let active = view.is_some();
    c.panel(X, Y, W, H, if active { MINT } else { 0x735985 });
    c.panel(
        X + 2,
        Y + 2,
        W - 4,
        H - 4,
        if active { 0x22525b } else { INK },
    );
    c.label(
        X + 13,
        Y + 16,
        2,
        "ТУМАН",
        if active { MINT } else { IVORY },
    );
    if let Some(view) = view {
        c.label(238, 16, 2, "ОТКРЫТО", IVORY);
        c.label(334, 16, 2, &view.survey.total().to_string(), GOLD);
    } else {
        c.label(242, 16, 2, "КОСНИСЬ КАРТЫ", GOLD);
    }
}

impl Preview {
    pub fn visit(&mut self, map: &Terrain, cell: (i32, i32)) {
        self.facing = match cell.0 - self.cell.0 {
            0 if self.cell == cell => -self.facing,
            0 => self.facing,
            dx => dx.signum(),
        };
        self.cell = cell;
        self.survey.visit(&map.surface, cell, self.facing);
    }

    pub fn drag(&mut self, map: &Terrain, x: i32, y: i32) {
        // Между двумя событиями мыши или касания могло пройти несколько клеток.
        let (x0, y0) = self.cell;
        let (dx, dy) = (x - x0, y - y0);
        let steps = dx.abs().max(dy.abs());
        for i in 1..=steps {
            self.visit(map, (x0 + i * dx / steps, y0 + i * dy / steps));
        }
    }

    pub(super) fn draw(&self, c: &mut Canvas<'_>, map: &Terrain) {
        let (cx, cy) = self.cell;
        let radius = radius_at(&map.surface, self.cell, 0);
        let beam = self.survey.beam_direction();
        let field = &mut c.0[TOP * WIDTH..(TOP + HEIGHT) * WIDTH];
        for (i, (pixel, &seen)) in field.iter_mut().zip(self.survey.mask()).enumerate() {
            *pixel = if seen == 0 {
                0xff000000
            } else {
                let dx = (i % WIDTH) as i32 - cx;
                let dy = (i / WIDTH) as i32 - cy;
                let dim = Fog::atlas_shade(dx, dy, radius, beam);
                0xff000000 | blend(*pixel, 0, (dim * 256.).round() as i32)
            };
        }
        c.rect(cx, TOP as i32 + cy, 1, 1, GOLD);
        // Вместо легенды показываем участок вокруг указателя с увеличением в четыре раза.
        c.rect(141, 280, 168, 72, 0x735985);
        c.rect(143, 282, 164, 68, 0);
        for dy in -8..=8 {
            for dx in -20..=20 {
                let (x, y) = ((cx + dx) as usize, (cy + dy) as usize);
                if x < WIDTH && y < HEIGHT {
                    let color = c.0[(y + TOP) * WIDTH + x];
                    c.rect(223 + dx * 4, 314 + dy * 4, 4, 4, color);
                }
            }
        }
        c.label(330, 284, 2, "ВЕДИ ПО КАРТЕ", MINT);
        c.label(330, 309, 2, "КОСНИСЬ СНОВА", IVORY);
        c.label(330, 330, 2, "ДЛЯ ПОВОРОТА", GOLD);
    }
}
