//! Геймпад, какой он есть на любой системе. Раскладка — как у Майнкрафта на приставке, кнопки
//! названы по месту, как у Xbox: A — нижняя (docs/adr/0032-gamepad.md).
use crate::Action;
use mur_glitch_core::math::Vec2;

/// Мёртвая зона стиков и наклон вверх или вниз, который уже считается клавишей.
const DEAD: f64 = 0.28;
const STEEP: f64 = 0.6;
/// Курок нажат глубже — это кнопка мыши.
const TRIGGER: f32 = 0.5;
/// Котик стоит столько шагов — бег кончился.
const REST: u8 = 24;

/// Что сейчас нажато и наклонено.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Gamepad {
    /// Стики до единицы. Вправо и вниз — больше нуля.
    pub left: [f32; 2],
    pub right: [f32; 2],
    /// Левый и правый курок, от нуля до единицы.
    pub triggers: [f32; 2],
    /// По биту на каждую [`Button`].
    pub buttons: u16,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Button {
    A,
    B,
    X,
    Y,
    LeftShoulder,
    RightShoulder,
    Back,
    Start,
    LeftStick,
    RightStick,
    Up,
    Down,
    Left,
    Right,
}

impl Button {
    pub const ALL: [Self; 14] = [
        Self::A,
        Self::B,
        Self::X,
        Self::Y,
        Self::LeftShoulder,
        Self::RightShoulder,
        Self::Back,
        Self::Start,
        Self::LeftStick,
        Self::RightStick,
        Self::Up,
        Self::Down,
        Self::Left,
        Self::Right,
    ];

    pub fn bit(self) -> u16 {
        1 << self as u16
    }

    /// Куда ведёт крестовина.
    pub(crate) fn way(self) -> Option<(i32, i32)> {
        Some(match self {
            Self::Up => (0, -1),
            Self::Down => (0, 1),
            Self::Left => (-1, 0),
            Self::Right => (1, 0),
            _ => return None,
        })
    }
}

/// Геймпад от кадра к кадру.
#[derive(Default)]
pub(crate) struct Controller {
    now: Gamepad,
    /// Кнопки, которыми закрыли окно или ушли с экрана: до отпускания котик их не слышит.
    muted: u16,
    /// Нажали левый стик: котик бежит, пока идёт. Сколько шагов он уже стоит.
    runs: bool,
    rest: u8,
    /// Куда левый стик наклонён до упора.
    leaned: Option<Button>,
}

impl Controller {
    /// Настал новый кадр. Ответ — кнопки, которые нажали только что.
    pub fn turn(&mut self, now: Gamepad) -> Vec<Button> {
        let fresh = now.buttons & !self.now.buttons;
        self.muted &= now.buttons;
        self.now = now;
        if fresh & Button::LeftStick.bit() != 0 {
            (self.runs, self.rest) = (!self.runs, 0);
        }
        let pressed = Button::ALL.into_iter().filter(|b| fresh & b.bit() != 0);
        pressed.collect()
    }

    /// Прошёл шаг игры.
    pub fn step(&mut self) {
        let walks = self.means(Action::Left) || self.means(Action::Right);
        self.rest = if walks {
            0
        } else {
            self.rest.saturating_add(1)
        };
        self.runs &= self.rest <= REST;
    }

    /// Тронули ли геймпад: дрожь стика в мёртвой зоне не в счёт.
    pub fn is_used(&self) -> bool {
        let still = |stick: Vec2| stick == Vec2::default();
        let quiet = still(self.left()) && still(self.right());
        !quiet || self.now.buttons != 0 || self.now.triggers.iter().any(|&t| t > TRIGGER)
    }

    /// Эта кнопка молчит, пока её не отпустят.
    pub fn mute(&mut self, button: Button) {
        self.muted |= self.now.buttons & button.bit();
    }

    /// Всё, что держат сейчас, молчит до отпускания: сменился экран.
    pub fn mute_all(&mut self) {
        self.muted = self.now.buttons;
        // L3 в атласе открывает мастерские. Бег в новый мир не переносим.
        self.runs = false;
    }

    pub(crate) fn confirming(&self) -> bool {
        self.now.buttons & (Button::Start.bit() | Button::A.bit()) != 0
    }

    pub(crate) fn holds(&self, button: Button) -> bool {
        self.now.buttons & !self.muted & button.bit() != 0
    }

    /// Нажат ли курок: 0 — левый, 1 — правый.
    pub fn pulls(&self, side: usize) -> bool {
        self.now.triggers[side] > TRIGGER
    }

    fn stick([x, y]: [f32; 2]) -> Vec2 {
        let stick = Vec2 { x, y };
        if stick.length() > DEAD {
            stick
        } else {
            Vec2::default()
        }
    }

    pub fn left(&self) -> Vec2 {
        Self::stick(self.now.left)
    }

    /// Левый стик только что наклонили: какой кнопке крестовины это равно.
    pub fn leaned(&mut self) -> Option<Button> {
        let (x, y) = (self.left().x(), self.left().y());
        let now = if x.abs().max(y.abs()) < STEEP {
            None
        } else if x.abs() > y.abs() {
            Some(if x < 0. { Button::Left } else { Button::Right })
        } else {
            Some(if y < 0. { Button::Up } else { Button::Down })
        };
        let before = std::mem::replace(&mut self.leaned, now);
        now.filter(|_| now != before)
    }

    pub fn right(&self) -> Vec2 {
        Self::stick(self.now.right)
    }

    /// Какую клавишу держат, если считать по-клавиатурному (`GamePad._poll`).
    pub fn means(&self, action: Action) -> bool {
        let left = self.left();
        match action {
            Action::Left => left.x() < -DEAD || self.holds(Button::Left),
            Action::Right => left.x() > DEAD || self.holds(Button::Right),
            Action::Up => left.y() < -STEEP || self.holds(Button::Up),
            Action::Down => left.y() > STEEP || self.holds(Button::Down),
            Action::Jump => self.holds(Button::A),
            Action::Sprint => self.runs,
            Action::Use => self.holds(Button::X),
            Action::Pulse => self.holds(Button::B),
            Action::Take => self.holds(Button::RightStick),
            _ => false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pad(buttons: &[Button], left: [f32; 2]) -> Gamepad {
        Gamepad {
            buttons: buttons.iter().fold(0, |all, button| all | button.bit()),
            left,
            ..Gamepad::default()
        }
    }

    #[test]
    fn a_shaky_stick_is_silent_and_a_leaned_one_walks() {
        let mut pads = Controller::default();
        pads.turn(pad(&[], [0.2, -0.15]));
        assert!(!pads.is_used() && pads.left() == Vec2::default());
        pads.turn(pad(&[], [0.5, -0.5]));
        assert!(pads.is_used() && pads.means(Action::Right) && !pads.means(Action::Up));
        pads.turn(pad(&[], [0.1, -0.9]));
        assert!(!pads.means(Action::Right) && pads.means(Action::Up));
        pads.turn(pad(&[Button::Down], [0., 0.]));
        assert!(pads.means(Action::Down));
        // Курок в половину — ещё не нажат.
        for (depth, pulled) in [(0.4, false), (0.9, true)] {
            pads.turn(Gamepad {
                triggers: [0., depth],
                ..Gamepad::default()
            });
            assert_eq!([pads.pulls(0), pads.pulls(1)], [false, pulled]);
        }
    }

    #[test]
    fn a_muted_button_waits_to_be_let_go() {
        let mut pads = Controller::default();
        let held = pad(&[Button::B], [0., 0.]);
        assert_eq!(pads.turn(held), [Button::B]);
        pads.mute(Button::B);
        assert_eq!(pads.turn(held), []);
        assert!(!pads.means(Action::Pulse));
        pads.turn(Gamepad::default());
        assert_eq!(pads.turn(held), [Button::B]);
        assert!(pads.means(Action::Pulse));
    }

    #[test]
    fn a_pressed_stick_runs_until_the_cat_stops() {
        let mut pads = Controller::default();
        pads.turn(pad(&[Button::LeftStick], [1., 0.]));
        pads.turn(pad(&[], [1., 0.]));
        (0..100).for_each(|_| pads.step());
        assert!(pads.means(Action::Sprint));
        pads.turn(Gamepad::default());
        (0..REST).for_each(|_| pads.step());
        assert!(pads.means(Action::Sprint), "только притормозил");
        pads.step();
        assert!(!pads.means(Action::Sprint));
    }
}
