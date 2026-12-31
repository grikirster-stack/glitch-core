//! Крест отказа и указатель мыши или стика геймпада из HUD._draw_cross_layer.
use super::{hud, Scene};
use crate::{render::Canvas, screen::Device};
use mur_glitch_core::{art::SIZE, catalog::Rgba};

impl Scene {
    /// Красный крест на клетке: сюда лапа не достала или вещь не встала.
    pub(super) fn draw_no(&self, canvas: &mut Canvas, cell: (i32, i32)) {
        let (x, y) = self.place_of(cell);
        let end = self.grown(SIZE) - 3;
        let red = Rgba::opaque(hud::DANGER);
        canvas.hud_line((x + 3, y + 3), (x + end, y + end), 3., red);
        canvas.hud_line((x + end, y + 3), (x + 3, y + end), 3., red);
    }

    pub(super) fn draw_cross(&self, canvas: &mut Canvas) {
        if let Some((cell, _)) = self.world.paws.denied() {
            self.draw_no(canvas, cell);
        }
        let (x, y) = match self.device {
            // Курсора у геймпада нет: крестик стоит там, куда смотрит правый стик.
            Device::Gamepad => {
                let at = self.aimed().rounded();
                self.onto((at.x as i32, at.y as i32))
            }
            _ => self.pointer,
        };
        let ink = Rgba {
            a: 0.75,
            ..Rgba::opaque(hud::LINE)
        };
        // У мыши рядом ещё и курсор, а крестик геймпада один: тёмная кайма видна и на песке.
        let shade = Rgba {
            a: 0.6,
            ..Rgba::opaque(hud::PLATE)
        };
        let rim = (self.device == Device::Gamepad).then_some((2, 8, 3.5, shade));
        for (from, to, width, color) in rim.into_iter().chain([(3, 7, 1.5, ink)]) {
            for dir in [-1, 1] {
                canvas.hud_line((x + from * dir, y), (x + to * dir, y), width, color);
                canvas.hud_line((x, y + from * dir), (x, y + to * dir), width, color);
            }
        }
    }
}
