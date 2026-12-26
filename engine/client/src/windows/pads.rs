//! Геймпад Windows. XInput есть в каждой Windows 10 и новее, но ищем его при запуске: не нашёлся —
//! играют клавиатурой и мышью.
use super::Handle;
use mur_episode::{Button, Gamepad};
use std::ffi::c_void;

/// `XINPUT_STATE`. Стики: левый вбок и вверх, потом правый.
#[repr(C)]
#[derive(Clone, Copy, Default)]
struct State {
    packet: u32,
    buttons: u16,
    triggers: [u8; 2],
    sticks: [i16; 4],
}

type GetState = unsafe extern "system" fn(u32, *mut State) -> u32;

#[link(name = "kernel32")]
extern "system" {
    fn LoadLibraryW(name: *const u16) -> Handle;
    fn GetProcAddress(library: Handle, name: *const u8) -> *const c_void;
}

/// Биты XInput и наши кнопки.
const BUTTONS: [(u16, Button); 14] = [
    (0x0001, Button::Up),
    (0x0002, Button::Down),
    (0x0004, Button::Left),
    (0x0008, Button::Right),
    (0x0010, Button::Start),
    (0x0020, Button::Back),
    (0x0040, Button::LeftStick),
    (0x0080, Button::RightStick),
    (0x0100, Button::LeftShoulder),
    (0x0200, Button::RightShoulder),
    (0x1000, Button::A),
    (0x2000, Button::B),
    (0x4000, Button::X),
    (0x8000, Button::Y),
];

/// Столько кадров не ищем новые геймпады: пустое место XInput проверяет долго.
const REST: u32 = 120;

pub struct Pads {
    read: Option<GetState>,
    /// Подключён ли геймпад на каждом из четырёх мест.
    found: [bool; 4],
    wait: u32,
}

impl Pads {
    pub fn new() -> Self {
        let name = super::wide("xinput1_4.dll");
        // Библиотека остаётся в памяти до конца игры, указатель на функцию живёт столько же.
        let read = unsafe {
            let library = LoadLibraryW(name.as_ptr());
            let found = !library.is_null();
            let read = found.then(|| GetProcAddress(library, c"XInputGetState".as_ptr().cast()));
            let read = read.filter(|read| !read.is_null());
            read.map(|read| std::mem::transmute::<*const c_void, GetState>(read))
        };
        Self {
            read,
            found: [false; 4],
            wait: 0,
        }
    }

    /// Что нажато сейчас. Кнопки нескольких геймпадов складываются, как в игре.
    pub fn read(&mut self) -> Gamepad {
        let mut all = Gamepad::default();
        let Some(read) = self.read else { return all };
        let search = self.wait == 0;
        self.wait = if search { REST } else { self.wait - 1 };
        for (place, found) in (0..).zip(&mut self.found) {
            if !*found && !search {
                continue;
            }
            let mut state = State::default();
            *found = unsafe { read(place, &mut state) } == 0;
            if *found {
                join(&mut all, &state);
            }
        }
        all
    }
}

fn join(all: &mut Gamepad, state: &State) {
    for (bit, button) in BUTTONS {
        if state.buttons & bit != 0 {
            all.buttons |= button.bit();
        }
    }
    let tilt = |axis: i16| (f32::from(axis) / 32767.).max(-1.);
    let [x, y, u, v] = state.sticks.map(tilt);
    let long = |[x, y]: [f32; 2]| x * x + y * y;
    // У XInput вверх — больше нуля, у нас — меньше.
    for (stick, now) in [(&mut all.left, [x, -y]), (&mut all.right, [u, -v])] {
        if long(now) > long(*stick) {
            *stick = now;
        }
    }
    for (trigger, now) in all.triggers.iter_mut().zip(state.triggers) {
        *trigger = trigger.max(f32::from(now) / 255.);
    }
}

#[test]
fn two_gamepads_play_as_one() {
    let first = State {
        buttons: 0x1000,
        triggers: [0, 255],
        sticks: [-32768, 0, 100, 0],
        ..State::default()
    };
    let second = State {
        buttons: 0x0008,
        triggers: [51, 0],
        sticks: [100, 0, 0, 32767],
        ..State::default()
    };
    let mut all = Gamepad::default();
    join(&mut all, &first);
    join(&mut all, &second);
    assert_eq!(all.buttons, Button::A.bit() | Button::Right.bit());
    assert_eq!((all.left, all.right), ([-1., 0.], [0., -1.]));
    assert_eq!(all.triggers, [0.2, 1.]);
}
