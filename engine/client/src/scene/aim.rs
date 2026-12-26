//! Крест отказа и указатель мыши из HUD._draw_cross_layer.
use super::{hud, Scene};
use crate::render::Canvas;
use mur_glitch_core::{art::SIZE, catalog::Rgba};

impl Scene {
    pub(super) fn draw_cross(&self, canvas: &mut Canvas) {
        if let Some(((cx, cy), _)) = self.world.paws.denied() {
            let (left, top) = self.corner();
            let (x, y) = (cx * SIZE - left, cy * SIZE - top);
            let end = SIZE - 3;
            let red = Rgba::opaque(hud::DANGER);
            canvas.hud_line((x + 3, y + 3), (x + end, y + end), 3., red);
            canvas.hud_line((x + end, y + 3), (x + 3, y + end), 3., red);
        }
        let (x, y) = self.pointer;
        let ink = Rgba {
            a: 0.75,
            ..Rgba::opaque(hud::LINE)
        };
        for dir in [-1, 1] {
            canvas.hud_line((x + 3 * dir, y), (x + 7 * dir, y), 1.5, ink);
            canvas.hud_line((x, y + 3 * dir), (x, y + 7 * dir), 1.5, ink);
        }
    }
}
