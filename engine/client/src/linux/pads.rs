//! Геймпады Linux: ядро отдаёт их файлами `/dev/input/event*`. Открыть геймпад рабочий стол разрешает тому, кто за
//! компьютером, а клавиатуры и мыши остаются закрытыми.
use mur_episode::{Button, Gamepad};
use std::{
    ffi::{c_int, c_long, c_ulong, c_void},
    fs::{self, File, OpenOptions},
    io::Read,
    os::{fd::AsRawFd, unix::fs::OpenOptionsExt},
    path::{Path, PathBuf},
};

extern "C" {
    fn ioctl(file: c_int, request: c_ulong, ...) -> c_int;
}

const NONBLOCK: c_int = 0o4000;
/// Столько кадров не ищем новые геймпады.
const REST: u32 = 120;

/// Кнопки по номерам ядра. X и Y у Xbox стоят наоборот, см. [`Pad::is_by_place`].
const SOUTH: u16 = 0x130;
const KEYS: [(u16, Button); 14] = [
    (SOUTH, Button::A),
    (0x131, Button::B),
    (0x133, Button::X),
    (0x134, Button::Y),
    (0x136, Button::LeftShoulder),
    (0x137, Button::RightShoulder),
    (0x13a, Button::Back),
    (0x13b, Button::Start),
    (0x13d, Button::LeftStick),
    (0x13e, Button::RightStick),
    (0x220, Button::Up),
    (0x221, Button::Down),
    (0x222, Button::Left),
    (0x223, Button::Right),
];
/// Курки кнопками: у некоторых геймпадов они только такие.
const PULLS: [u16; 2] = [0x138, 0x139];

/// Оси: стики, курки и крестовина.
const X: u16 = 0;
const Y: u16 = 1;
const Z: u16 = 2;
const RX: u16 = 3;
const RY: u16 = 4;
const RZ: u16 = 5;
const GAS: u16 = 9;
const BRAKE: u16 = 10;
const HAT_X: u16 = 16;
const HAT_Y: u16 = 17;

const EV_KEY: u16 = 1;
const EV_ABS: u16 = 3;

/// Номер запроса «прочитать столько байт» у файлов ввода.
fn asking(number: u8, size: usize) -> c_ulong {
    (2 << 30 | size << 16 | usize::from(b'E') << 8 | usize::from(number)) as c_ulong
}

/// Спросить ядро об устройстве.
fn ask<const N: usize>(file: &File, number: u8) -> Option<[u8; N]> {
    let mut answer = [0u8; N];
    // Ядро пишет не больше байтов, чем названо в номере запроса.
    let got = unsafe {
        ioctl(
            file.as_raw_fd(),
            asking(number, N),
            answer.as_mut_ptr().cast::<c_void>(),
        )
    };
    (got >= 0).then_some(answer)
}

/// Крайние значения оси.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Range {
    low: i32,
    high: i32,
}

impl Range {
    /// От нуля до единицы.
    fn part(self, value: i32) -> f32 {
        let width = (i64::from(self.high) - i64::from(self.low)).max(1);
        ((i64::from(value) - i64::from(self.low)) as f32 / width as f32).clamp(0., 1.)
    }

    /// От минус единицы до единицы.
    fn tilt(self, value: i32) -> f32 {
        self.part(value) * 2. - 1.
    }
}

/// Устройство геймпада: чем он отличается от соседей.
#[derive(Clone, Copy, Debug, Default)]
struct Pad {
    /// Кнопки названы по местам: третья — верхняя. У Xbox третья — X, а она слева.
    is_by_place: bool,
    /// Правый стик на осях Z и RZ, а курки отдельно: так у Xbox по Bluetooth.
    has_gas: bool,
    ranges: [Option<Range>; 18],
    now: Gamepad,
}

impl Pad {
    /// Изменилось одно: кнопка или ось.
    fn turn(&mut self, kind: u16, code: u16, value: i32) {
        if kind == EV_KEY {
            if let Some(side) = PULLS.iter().position(|pull| *pull == code) {
                self.now.triggers[side] = if value != 0 { 1. } else { 0. };
            }
            let button = KEYS.iter().find(|key| key.0 == code).map(|key| key.1);
            let button = match button {
                Some(Button::X) if self.is_by_place => Some(Button::Y),
                Some(Button::Y) if self.is_by_place => Some(Button::X),
                button => button,
            };
            if let Some(button) = button {
                self.press(button, value != 0);
            }
            return;
        }
        if kind != EV_ABS {
            return;
        }
        let Some(range) = self.ranges.get(usize::from(code)).copied().flatten() else {
            return;
        };
        let (right, pulls) = if self.has_gas {
            ([Z, RZ], [BRAKE, GAS])
        } else {
            ([RX, RY], [Z, RZ])
        };
        match code {
            X => self.now.left[0] = range.tilt(value),
            Y => self.now.left[1] = range.tilt(value),
            HAT_X => {
                self.press(Button::Left, value < 0);
                self.press(Button::Right, value > 0);
            }
            HAT_Y => {
                self.press(Button::Up, value < 0);
                self.press(Button::Down, value > 0);
            }
            _ => {
                if let Some(side) = right.iter().position(|axis| *axis == code) {
                    self.now.right[side] = range.tilt(value);
                } else if let Some(side) = pulls.iter().position(|axis| *axis == code) {
                    self.now.triggers[side] = range.part(value);
                }
            }
        }
    }

    fn press(&mut self, button: Button, down: bool) {
        if down {
            self.now.buttons |= button.bit();
        } else {
            self.now.buttons &= !button.bit();
        }
    }
}

struct Device {
    path: PathBuf,
    file: File,
    pad: Pad,
}

impl Device {
    /// Открыть, если это геймпад.
    fn open(path: &Path) -> Option<Self> {
        let file = OpenOptions::new()
            .read(true)
            .custom_flags(NONBLOCK)
            .open(path)
            .ok()?;
        // Какие у устройства кнопки: по биту на каждую.
        let keys: [u8; 96] = ask(&file, 0x20 + EV_KEY as u8)?;
        let has_key = |code: u16| keys[usize::from(code / 8)] & 1 << (code % 8) != 0;
        if !has_key(SOUTH) {
            return None;
        }
        let mut pad = Pad::default();
        for (axis, range) in (0..).zip(&mut pad.ranges) {
            // Значение, меньшее, большее и ещё три числа про дрожание.
            let info: Option<[u8; 24]> = ask(&file, 0x40 + axis);
            let number = |at: usize| {
                let four = info?.get(at..)?.first_chunk().copied()?;
                Some(i32::from_ne_bytes(four))
            };
            let ends = number(4).zip(number(8)).filter(|(low, high)| low < high);
            *range = ends.map(|(low, high)| Range { low, high });
        }
        // Шина, изготовитель, модель и версия. Sony и Nintendo называют кнопки по местам.
        let names: [u8; 8] = ask(&file, 2)?;
        let maker = u16::from_ne_bytes([names[2], names[3]]);
        pad.is_by_place = matches!(maker, 0x054c | 0x057e);
        pad.has_gas = pad.ranges[usize::from(GAS)].is_some();
        Some(Self {
            path: path.into(),
            file,
            pad,
        })
    }

    /// Прочитать всё, что случилось с прошлого раза. `false` — геймпад отключили.
    fn update(&mut self) -> bool {
        const TIME: usize = 2 * size_of::<c_long>();
        const SIZE: usize = TIME + 8;
        let mut events = [0; SIZE * 64];
        loop {
            match self.file.read(&mut events) {
                Ok(0) => return false,
                Ok(read) => {
                    for event in events[..read].chunks_exact(SIZE) {
                        let half =
                            |at| u16::from_ne_bytes([event[TIME + at], event[TIME + at + 1]]);
                        let value = event[TIME + 4..].first_chunk().copied().unwrap_or_default();
                        self.pad.turn(half(0), half(2), i32::from_ne_bytes(value));
                    }
                }
                Err(error) => return error.kind() == std::io::ErrorKind::WouldBlock,
            }
        }
    }
}

#[derive(Default)]
pub struct Pads {
    found: Vec<Device>,
    wait: u32,
}

impl Pads {
    /// Что нажато сейчас. Кнопки нескольких геймпадов складываются, как в игре.
    pub fn read(&mut self) -> Gamepad {
        if self.wait == 0 {
            self.search();
            self.wait = REST;
        }
        self.wait -= 1;
        self.found.retain_mut(Device::update);
        let mut all = Gamepad::default();
        for device in &self.found {
            join(&mut all, &device.pad.now);
        }
        all
    }

    fn search(&mut self) {
        let Ok(files) = fs::read_dir("/dev/input") else {
            return;
        };
        for file in files.flatten() {
            let path = file.path();
            let is_event = file.file_name().to_string_lossy().starts_with("event");
            if is_event && self.found.iter().all(|device| device.path != path) {
                self.found.extend(Device::open(&path));
            }
        }
    }
}

fn join(all: &mut Gamepad, pad: &Gamepad) {
    all.buttons |= pad.buttons;
    let long = |[x, y]: [f32; 2]| x * x + y * y;
    for (stick, now) in [(&mut all.left, pad.left), (&mut all.right, pad.right)] {
        if long(now) > long(*stick) {
            *stick = now;
        }
    }
    for (trigger, now) in all.triggers.iter_mut().zip(pad.triggers) {
        *trigger = trigger.max(now);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pad(is_by_place: bool, has_gas: bool) -> Pad {
        let stick = Range {
            low: -32768,
            high: 32767,
        };
        let mut pad = Pad {
            is_by_place,
            has_gas,
            ..Pad::default()
        };
        for axis in [X, Y, RX, RY, HAT_X, HAT_Y] {
            pad.ranges[usize::from(axis)] = Some(stick);
        }
        for axis in [Z, RZ, GAS, BRAKE] {
            pad.ranges[usize::from(axis)] = Some(Range { low: 0, high: 255 });
        }
        pad
    }

    #[test]
    fn requests_are_numbered_as_in_the_kernel_headers() {
        // EVIOCGID, EVIOCGABS(0) и EVIOCGBIT(EV_KEY, 96).
        assert_eq!(asking(2, 8), 0x8008_4502);
        assert_eq!(asking(0x40, 24), 0x8018_4540);
        assert_eq!(asking(0x21, 96), 0x8060_4521);
    }

    #[test]
    fn the_same_place_gives_the_same_button_on_any_pad() {
        let (mut xbox, mut sony) = (pad(false, false), pad(true, false));
        // Левая кнопка: X у Xbox и квадрат у PlayStation.
        xbox.turn(EV_KEY, 0x133, 1);
        sony.turn(EV_KEY, 0x134, 1);
        assert_eq!(xbox.now.buttons, Button::X.bit());
        assert_eq!(sony.now.buttons, Button::X.bit());
        xbox.turn(EV_KEY, 0x133, 0);
        xbox.turn(EV_ABS, HAT_Y, -1);
        xbox.turn(EV_KEY, SOUTH, 1);
        assert_eq!(xbox.now.buttons, Button::A.bit() | Button::Up.bit());
        xbox.turn(EV_ABS, HAT_Y, 0);
        assert_eq!(xbox.now.buttons, Button::A.bit());
    }

    #[test]
    fn sticks_and_triggers_are_found_on_both_kinds_of_axes() {
        let mut wired = pad(false, false);
        wired.turn(EV_ABS, X, 32767);
        wired.turn(EV_ABS, Y, -32768);
        wired.turn(EV_ABS, RX, -32768);
        wired.turn(EV_ABS, Z, 255);
        assert_eq!((wired.now.left, wired.now.right[0]), ([1., -1.], -1.));
        assert_eq!(wired.now.triggers, [1., 0.]);
        let mut wireless = pad(false, true);
        wireless.turn(EV_ABS, Z, 255);
        wireless.turn(EV_ABS, GAS, 51);
        assert_eq!(
            (wireless.now.right[0], wireless.now.triggers),
            (1., [0., 0.2])
        );
        let mut all = Gamepad::default();
        join(&mut all, &wired.now);
        join(&mut all, &wireless.now);
        assert_eq!((all.left, all.triggers), ([1., -1.], [1., 0.2]));
    }
}
