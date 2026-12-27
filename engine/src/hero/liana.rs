//! Лианы: «вверх» и «вниз» — лезть, ничего — висеть, прыжок — спрыгнуть
//! (`_liana_grab` из scripts/entities/player.gd).

use super::{Ground, Hero, Keys, CLIMB_SPEED, JUMP, SIZE};
use crate::{
    body::{cell_of, center, Space, TILE},
    catalog::{balance::FALL_SAFE_TILES, Tile},
    math::Vec2,
};

/// Пока герой лезет, его тянет к середине лианы не быстрее чем с такой скоростью.
const PULL: f64 = 60.;
/// Опора за щелью в клетку ниже лап на столько — шаг с лианы её перелетит.
const GAP_CLEAR: f64 = 12.;

/// За сколько клеток под этой земля или вода. Дальше безопасного падения не считается.
fn support(space: &Space, at: Vec2) -> Option<i32> {
    let (x, y) = cell_of(at);
    (0..=FALL_SAFE_TILES as i32)
        .find(|k| space.def(x, y + k).solid || space.tile(x, y + k) == Tile::WATER)
}

impl Hero {
    /// Стоит под лианой, которая висит до самой земли: «вверх» — и полез.
    pub fn is_under_liana(&self, ground: &impl Ground) -> bool {
        self.on_ground && self.liana_at(ground, SIZE.y() * 0.45)
    }

    /// Тело задевает лиану, за неё можно взяться (`liana_here`).
    pub fn is_by_liana(&self, ground: &impl Ground) -> bool {
        let parts = [0., -0.4, 0.45].iter();
        let mut parts = parts.map(|part| part * SIZE.y());
        parts.any(|dy| self.liana_at(ground, dy))
    }

    pub(super) fn liana_at(&self, ground: &impl Ground, dy: f64) -> bool {
        let (x, y) = cell_of(self.position.offset(0., dy));
        ground.has_liana(x, y)
    }

    /// Держится ли герой за лиану после этих клавиш. `leap` — прыжок только что нажали.
    pub(super) fn grab_liana(
        &mut self,
        space: &Space,
        ground: &impl Ground,
        keys: Keys,
        leap: bool,
    ) -> bool {
        if self.stun > 0. || !self.is_by_liana(ground) {
            self.on_liana = false;
            return false;
        }
        if leap && self.on_liana {
            self.on_liana = false;
            self.velocity.y = (-JUMP * 0.75) as f32;
            return false;
        }
        let Keys { up, down, .. } = keys;
        let aside = keys.left != keys.right;
        // Бежит и прыгает мимо лианы у самой земли — это прыжок, а не «лезть».
        let feet = self.position.offset(0., SIZE.y() * 0.5);
        let is_passing = up && !down && !self.on_liana && aside && support(space, feet).is_some();
        self.on_liana |= (up || down) && !is_passing;
        if self.on_ground && down && !self.hangs_over_liana(ground) {
            self.on_liana = false;
        }
        // У самой земли «вбок» — сойти с лианы и пойти.
        let below = self.position.offset(0., SIZE.y() * 0.5 + TILE * 0.5);
        if !up && !down && aside && space.def_at(below).solid {
            self.on_liana = false;
        }
        self.on_liana
    }

    /// Зацепился боком за край обрыва, а под серединой лиана: «вниз» тянет с края на неё.
    pub fn hangs_over_liana(&self, ground: &impl Ground) -> bool {
        self.on_ground && self.ledge.is_none() && self.liana_at(ground, SIZE.y() * 0.5 + 2.)
    }

    /// Скорость на лиане.
    pub(super) fn climb_liana(&mut self, space: &Space, ground: &impl Ground, keys: Keys, dt: f64) {
        let Keys { up, down, .. } = keys;
        // Выше верхушки не залезть. Нижний конец — не верхушка: голова за него уже держится.
        let is_top = up
            && ![0.2, 0.4]
                .iter()
                .any(|k| self.liana_at(ground, -SIZE.y() * k));
        self.velocity.y = match (up, down) {
            _ if is_top => 0.,
            (true, _) => -CLIMB_SPEED as f32,
            (_, true) => CLIMB_SPEED as f32,
            _ => 0.,
        };
        let vx = (self.velocity.x() * 0.7) as f32;
        let climbs = (up || down) && !is_top;
        let is_free = !self.on_ground || down && self.hangs_over_liana(ground);
        self.velocity.x = if climbs && is_free {
            self.pull(dt)
        } else if vx != 0. && !self.on_ground && !self.can_leave(space, vx) {
            // Над пропастью герой лиану сам не отпускает: с неё только спрыгивают.
            0.
        } else {
            vx
        };
    }

    /// К середине столбца лианы: у края клетки герой упёрся бы плечом в узкий проём.
    fn pull(&self, dt: f64) -> f32 {
        let off = center(cell_of(self.position)).x() - self.position.x();
        if off.abs() < 0.05 {
            return 0.;
        }
        (off / dt).clamp(-PULL, PULL) as f32
    }

    /// Есть ли рядом земля или вода, на которую не больно сойти.
    fn can_leave(&self, space: &Space, vx: f32) -> bool {
        let side = if vx > 0. { TILE } else { -TILE };
        let feet = self.position.offset(side, SIZE.y() * 0.5);
        if support(space, feet).is_some() {
            return true;
        }
        let far = self.position.offset(2. * side, SIZE.y() * 0.5);
        support(space, far).is_some_and(|k| {
            let top = f64::from(cell_of(far).1 + k) * TILE;
            top - (self.position.y() + SIZE.y() * 0.5) >= GAP_CLEAR
        })
    }
}
