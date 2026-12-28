//! Лицо заводного котика: по нему издали видно, чем он занят. С лентой он моргает, на «жди» оглядывается,
//! дошёл до конца — радуется, упёрся — зажмурился, а без ленты спит. Робота с лицом придумали шортсы
//! «Робототехника с котиками». В игре на Godot вместо глаз две точки, поэтому лицо ложится поверх
//! рисунка постройки, который с ней сверен.

use super::{clockwork, Pen};
use crate::{
    art::pal::{METAL, SCREEN},
    catalog::Rgba,
    clockwork::Cmd,
    math::Vec2,
    reactions::{draw_sign, GOLD, STAR},
    world::{Console, GameWorld, Phase},
};

/// Дошёл до конца: столько секунд он рад и столько над ним звёздочка.
const GLAD: f64 = 3.;
const STAR_TIME: f64 = 1.2;
/// Моргает раз в столько секунд, и вот на сколько. Ждёт — смотрит в каждую сторону столько.
const BLINKS: f64 = 3.1;
const BLINK: f64 = 0.1;
const GLANCE: f64 = 0.6;
const ZED: [&str; 4] = ["####", "..#.", ".#..", "####"];
const SNORE: Rgba = Rgba::rgb(0.88, 0.92, 1.0);

/// Точка мордочки: столбец и ряд рисунка, лицом вправо.
type Dot = (u8, u8);
/// Глаза котика из игры: под новыми их не видно.
const PLAIN: [Dot; 2] = [(5, 4), (9, 4)];

#[derive(Clone, Copy)]
enum Eyes {
    Open,
    Shut,
    Left,
    Right,
    Glad,
    /// Зажмурился.
    Tight,
}

impl Eyes {
    /// `time` — секунды мира.
    fn of(console: &Console, time: f64) -> Self {
        let now = console.now.and_then(|i| console.tape.cmds().get(i));
        match console.phase {
            Phase::Stuck(_) => Self::Tight,
            Phase::Done if console.stood() < GLAD => Self::Glad,
            _ if console.tape.len() == 0 => Self::Shut,
            Phase::Runs if now == Some(&Cmd::Wait) => {
                if time % (GLANCE * 2.) < GLANCE {
                    Self::Left
                } else {
                    Self::Right
                }
            }
            _ if time % BLINKS < BLINK => Self::Shut,
            _ => Self::Open,
        }
    }

    fn dots(self) -> &'static [Dot] {
        match self {
            Self::Open => &[(5, 4), (9, 4), (5, 5), (9, 5)],
            Self::Shut => &[(4, 5), (5, 5), (9, 5), (10, 5)],
            Self::Left => &[(4, 4), (8, 4), (4, 5), (8, 5)],
            Self::Right => &[(6, 4), (10, 4), (6, 5), (10, 5)],
            Self::Glad => &[(5, 3), (9, 3), (4, 4), (6, 4), (8, 4), (10, 4)],
            Self::Tight => &[(4, 3), (10, 3), (5, 4), (9, 4), (4, 5), (10, 5)],
        }
    }
}

impl Pen<'_> {
    /// Глаза поверх рисунка постройки `i`, если это заводной котик.
    pub fn robot_eyes(&mut self, world: &GameWorld, i: usize) {
        let (Some(console), Some((feet, facing))) = (world.console(i), world.clockwork_cat(i))
        else {
            return;
        };
        let runs = console.phase == Phase::Runs;
        let (left, top) = self.clockwork_corner((feet.x(), feet.y()), runs);
        let eyes = Eyes::of(console, self.time).dots();
        for (dots, color) in [(&PLAIN[..], METAL), (eyes, SCREEN)] {
            for &(column, row) in dots {
                let column = if facing < 0 { 11 - column } else { column };
                let (x, y) = (left + f64::from(column), top + f64::from(row));
                self.rect(x, y, 1., 1., color);
            }
        }
    }

    /// Значок над его головой, а с грузом — над грузом: дошёл до конца — звёздочка, без ленты спит — «z».
    pub fn robot_sign(&mut self, world: &GameWorld, i: usize) {
        let (Some(console), Some((feet, facing))) = (world.console(i), world.clockwork_cat(i))
        else {
            return;
        };
        let (x, low) = (feet.x(), feet.y() - clockwork::height(console));
        if console.phase == Phase::Done && console.stood() < STAR_TIME {
            let share = console.stood() / STAR_TIME;
            let at = Vec2::new(x, low - 5. - 4. * share);
            draw_sign(self.canvas, &STAR, at, GOLD, (1. - share) * 4.);
        } else if console.phase == Phase::Idle && console.tape.len() == 0 {
            let share = self.time * 0.4 % 1.;
            let aside = f64::from(facing) * (4. + 3. * share);
            let at = Vec2::new(x + aside, low - 2. - 8. * share);
            let opacity = (share * 6.).min((1. - share) * 3.);
            draw_sign(self.canvas, &ZED, at, SNORE, opacity);
        }
    }
}
