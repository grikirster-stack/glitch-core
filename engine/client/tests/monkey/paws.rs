//! Лапы обезьянки у экрана: мышь, пальцы, клавиши, буквы, геймпад и выходки системы. Одни и те же лапы играют
//! и в одиночку, и вдвоём по сети (`src/scene/party/monkey.rs`).
use super::{
    game::{Action, App, Button, Device, Gamepad, Screen, MIDDLE, SECOND},
    yard::{Dice, Tale},
};
use std::collections::BTreeMap;

const ACTIONS: [Action; 35] = [
    Action::Left,
    Action::Right,
    Action::Jump,
    Action::Dig,
    Action::Place,
    Action::Save,
    Action::Reset,
    Action::Atlas,
    Action::Up,
    Action::Down,
    Action::Sprint,
    Action::Shift,
    Action::Use,
    Action::Take,
    Action::Bag,
    Action::Close,
    Action::Pulse,
    Action::Rocket,
    Action::Journal,
    Action::Schemes,
    Action::Skills,
    Action::Gift,
    Action::RollCall,
    Action::Chat,
    Action::WorkshopClock,
    Action::Editor,
    Action::ZoomIn,
    Action::ZoomOut,
    Action::Control,
    Action::File,
    Action::Enter,
    // Эти нажимают чаще.
    Action::Use,
    Action::Enter,
    Action::Left,
    Action::Right,
];
const BUTTONS: [Button; 14] = [
    Button::A,
    Button::B,
    Button::X,
    Button::Y,
    Button::LeftShoulder,
    Button::RightShoulder,
    Button::Back,
    Button::Start,
    Button::LeftStick,
    Button::RightStick,
    Button::Up,
    Button::Down,
    Button::Left,
    Button::Right,
];
const SIZES: [(i32, i32); 8] = [
    (1280, 720),
    (1920, 1080),
    (2400, 1080),
    (1080, 2400),
    (1024, 768),
    (320, 200),
    (0, 0),
    (1, 1),
];

pub struct Paws {
    device: Device,
    /// Рисовать кадр раз в столько дел: без оптимизации это дольше, чем прожить шаг.
    paints: u32,
    /// Размер кадра и холст: издалека он подробнее.
    size: (usize, usize),
    pixels: Vec<u32>,
    /// Зажатые клавиши, пальцы и кнопки мыши, и что держит геймпад.
    keys: Vec<Action>,
    fingers: BTreeMap<i32, (i32, i32)>,
    pad: Gamepad,
    /// Куда нажали в прошлый раз: рядом часто есть что нажать ещё.
    last: (i32, i32),
}

impl Paws {
    pub fn new(device: Device, paints: u32) -> Self {
        Self {
            device,
            paints,
            size: (640, 360),
            pixels: Vec::new(),
            keys: Vec::new(),
            fingers: BTreeMap::new(),
            pad: Gamepad::default(),
            last: (320, 180),
        }
    }

    /// Сделать что-нибудь одно, а чаще ничего. `doors` — куда нажимать почаще: например, кнопки меню.
    pub fn act(&mut self, app: &mut App, dice: &mut Dice, tale: &mut Tale, doors: &[(i32, i32)]) {
        match dice.roll(100) {
            0..=34 => self.point(app, dice, tale, doors),
            35..=49 => self.hold_key(app, dice, tale),
            50..=61 => {
                let action = dice.pick(&ACTIONS);
                tale.note(format!("клавиша {action:?}"));
                app.key(action, true);
                app.key(action, false);
            }
            62..=66 => write(app, dice, tale),
            67 | 68 => {
                let turns = f64::from(dice.between(-30, 30)) / 10.0;
                tale.note(format!("колесо {turns}"));
                app.wheel(turns);
            }
            69 | 70 => {
                let slot = dice.roll(11) as usize;
                tale.note(format!("ячейка {slot}"));
                app.select(slot);
            }
            71..=75 => self.lean(app, dice, tale),
            _ => {}
        }
        if dice.once_in(self.paints) {
            let (wide, tall) = app.canvas();
            self.pixels.resize(wide * tall, 0);
            app.render(&mut self.pixels);
        }
    }

    /// Чего от игрока не ждут: система сворачивает игру и меняет экран.
    pub fn disturb(&mut self, app: &mut App, dice: &mut Dice, tale: &mut Tale) {
        match dice.roll(6) {
            0 => {
                tale.note("назад".into());
                app.back();
            }
            1 => {
                tale.note("F5".into());
                app.quick_save();
            }
            2 => {
                tale.note("окно ушло на второй план".into());
                app.lost_focus().unwrap();
            }
            3 => {
                tale.note("игру свернули".into());
                app.pause().unwrap();
            }
            _ => {
                let screen = Screen {
                    size: dice.pick(&SIZES),
                    dpi: dice.pick(&[0, 96, 280, 480]),
                    insets: dice.pick(&[[0; 4], [90, 0, 0, 40], [0, 30, 120, 0]]),
                };
                tale.note(format!("{screen:?}"));
                self.size = app.fit(screen);
            }
        }
    }

    /// О чём игра просит систему. Файл отдаёт тот, у кого он есть.
    pub fn answer(&mut self, app: &mut App, dice: &mut Dice, tale: &mut Tale) {
        if app.asks_paste() {
            let texts = [
                "",
                "КОТ",
                "192.168.1.5:24662",
                "мой код: ABCD-1234 🐈",
                "\u{0}\n\t",
            ];
            let text = dice.pick(&texts);
            tale.note(format!("вставлено {text:?}"));
            app.paste(text);
        }
        if let Some(letter) = app.asks_share() {
            assert!(!letter.trim().is_empty(), "другу отправили пустоту");
            app.shared(dice.once_in(2));
        }
        if let Some(report) = app.asks_report() {
            assert!(!report.trim().is_empty(), "пустой отчёт о проблеме");
            app.reported(dice.once_in(2));
        }
        // Вышла ли новая версия: ответ приходит верный, битый, никакой или не приходит вовсе.
        if app.asks_web().is_some() {
            let releases = "https://github.com/grikirster-stack/glitch-core/releases";
            let version = dice.pick(&["0.0.2", "9.9.9", "0.0.1", "не версия"]);
            let news = format!(
                r#"{{"format":"glitch-channel/1","channel":"rust","build":"{version}","page":"{releases}",
                "files":{{"{}":{{"url":"{releases}/download/game.zip"}}}}}}"#,
                std::env::consts::OS
            );
            tale.note(format!("о новой версии спросили, ответ {version}"));
            match dice.roll(5) {
                0 => app.web_answered(None),
                1 => app.web_answered(Some(b"\xff{\"format\": [")),
                2 => {}
                _ => app.web_answered(Some(news.as_bytes())),
            }
        }
        if let Some(link) = app.asks_link() {
            // «Папка записей» — тоже ссылка, но на свою папку.
            let is_own = std::path::Path::new(&link).starts_with(std::env::temp_dir());
            assert!(
                is_own || link.starts_with("https://github.com/"),
                "чужая ссылка {link}"
            );
            app.link_opened(dice.once_in(2));
        }
        app.asks_quit();
    }

    /// Точка кадра: где угодно, рядом с прошлой или на одной из дверей.
    fn place(&self, dice: &mut Dice, doors: &[(i32, i32)]) -> (i32, i32) {
        let (wide, tall) = (self.size.0 as i32, self.size.1 as i32);
        if !doors.is_empty() && dice.once_in(6) {
            // Меню стоит посередине кадра.
            let (x, y) = dice.pick(doors);
            return (x + (wide - 640) / 2, y + (tall - 360) / 2);
        }
        let (x, y) = self.last;
        let mut within = |far: i32| {
            (
                dice.between(-far, wide - 1 + far),
                dice.between(-far, tall - 1 + far),
            )
        };
        let (inside, outside) = (within(0), within(40));
        match dice.roll(12) {
            0 => outside,
            1..=4 => (x + dice.between(-30, 30), y + dice.between(-30, 30)),
            5 => (x, y),
            _ => inside,
        }
    }

    /// Мышь или пальцы.
    fn point(&mut self, app: &mut App, dice: &mut Dice, tale: &mut Tale, doors: &[(i32, i32)]) {
        let at = self.place(dice, doors);
        let ids: &[i32] = match self.device {
            Device::Touch => &[0, 0, 0, 1, 2],
            _ => &[0, 0, 0, SECOND, SECOND, MIDDLE],
        };
        let id = dice.pick(ids);
        let is_held = self.fingers.contains_key(&id);
        match dice.roll(8) {
            0 | 1 if is_held => {
                self.fingers.insert(id, at);
                tale.note(format!("палец {id} едет в {at:?}"));
                app.pointer(id, at.0, at.1, true);
            }
            2 if self.device != Device::Touch => app.hover(at.0, at.1),
            3 if is_held && dice.once_in(4) => {
                self.fingers.remove(&id);
                tale.note(format!("палец {id} отменён"));
                app.cancel_pointer(id);
            }
            _ if is_held => {
                let at = self.fingers.remove(&id).unwrap_or(at);
                tale.note(format!("палец {id} поднят в {at:?}"));
                app.pointer(id, at.0, at.1, false);
            }
            _ => {
                self.last = at;
                tale.note(format!("палец {id} нажал {at:?}"));
                app.pointer(id, at.0, at.1, true);
                if dice.once_in(3) {
                    self.fingers.insert(id, at);
                } else {
                    app.pointer(id, at.0, at.1, false);
                }
            }
        }
    }

    /// Зажать клавишу или отпустить ту, что держали.
    fn hold_key(&mut self, app: &mut App, dice: &mut Dice, tale: &mut Tale) {
        let lets_go = self.keys.len() > 2 || !self.keys.is_empty() && dice.once_in(2);
        let action = if lets_go {
            let i = dice.roll(self.keys.len() as u32) as usize;
            self.keys.swap_remove(i)
        } else {
            let action = dice.pick(&ACTIONS);
            self.keys.push(action);
            action
        };
        let how = if lets_go {
            "отпущена"
        } else {
            "зажата"
        };
        tale.note(format!("клавиша {action:?} {how}"));
        app.key(action, !lets_go);
    }

    /// Наклонить стики, нажать курки и кнопки геймпада или отпустить всё.
    fn lean(&mut self, app: &mut App, dice: &mut Dice, tale: &mut Tale) {
        self.pad = Gamepad::default();
        if dice.once_in(2) {
            let mut tilt = || [(); 2].map(|()| dice.between(-10, 10) as f32 / 10.0);
            (self.pad.left, self.pad.right) = (tilt(), tilt());
            self.pad.triggers = tilt().map(f32::abs);
            for _ in 0..dice.roll(3) {
                self.pad.buttons |= dice.pick(&BUTTONS).bit();
            }
        }
        tale.note(format!("геймпад {:?}", self.pad));
        app.gamepad(self.pad);
    }
}

/// Буквы — тому окну, которое их ждёт, а коды клавиш — редактору и экрану «Клавиши».
fn write(app: &mut App, dice: &mut Dice, tale: &mut Tale) {
    let letters: Vec<char> = "аЯёz9 .:-_\u{8}\r\u{1b}\u{16}🐈\u{0}«".chars().collect();
    let letter = dice.pick(&letters);
    let (vk, down) = (dice.roll(256) as u8, dice.once_in(2));
    tale.note(format!("буква {letter:?}, код {vk:#x}"));
    if app.naming() {
        app.type_name(letter);
    } else if app.writing_sign() {
        app.type_sign(letter);
        app.sign_arrow(dice.between(-1, 1), dice.between(-1, 1));
    } else if !(down && app.take_key(vk)) {
        app.editor_key(vk, down);
        app.logical(vk);
    }
}
