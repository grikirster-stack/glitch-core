//! Приборы на станциях: что на них нажимают и когда дело сделано (scripts/campaign/flight_instrument.gd). Прибор
//! один на всех: друзья нажимают его по очереди.

use super::{chart, crossing, scope};
use crate::{state::State, worldgen::Cell};
use alloc::{format, string::String, vec, vec::Vec};

/// Прибор станции. У одной станции он бывает и другим: переход через трещину — мост или фонари.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Device {
    Cat,
    Shutter,
    Observe,
    Bearing,
    Read,
    Deck,
    Card,
    Scope,
    Probe,
    Beam,
    BeamShort,
    BeamReturn,
    Glass,
    Forge,
    Signal,
    Crew,
    Fault,
    Order,
    Sled,
    Load,
    Kit,
    Hull,
    Defend,
    Trial,
    Arcs,
    Fuel,
    Land,
    Cross,
    Escort,
    /// Карта со следами в лесу, щит котолёта, погрузка ящиков.
    Trail,
    Guard,
    Stow,
    /// Дальний берег моста, тёмный ход и вторая его половина.
    DeckFar,
    Tunnel,
    TunnelFar,
    /// Прибора нет: дело делают в самом мире.
    Bare,
    /// Окна у прибора нет: E делает дело сразу. Такие — в письмах Первой семёрки.
    Act,
}

/// Что стоит на приборе.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub enum Hands {
    #[default]
    Plain,
    /// Уголки лучей, лампы пульта, выбранный набор, сторона открытки.
    Marks(u8),
    /// Запись вспышек: длинные — `true`.
    Tape(Vec<bool>),
    Walk(chart::Walk),
    Scope(scope::Sight),
    Bridge(crossing::Bridge),
    Tunnel(crossing::Tunnel),
}

/// Прибор, который уже трогали.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Dial {
    pub hands: Hands,
    /// Что он ответил на последнее нажатие.
    pub note: String,
}

/// Клетки схемы луча: 8 на 7.
const FIELD: (i32, i32) = (7, 6);
/// Сигнал Уголька: точка, точка, тире.
pub const CALL: [bool; 3] = [false, false, true];

const GLASS: &str = "Тут что-то мягко шуршит. Стекло хрупкое — что из нарисованного бьётся?";
const CREW: &str = "Посчитай хвосты на ленте ещё раз.";
const FAULT: &str = "Печка цела — ей нечем топиться. А стекло маяка треснуло.";
const ORDER: &str = "Не тот. Печке нужно топливо, а маяку — новое стекло.";

impl Device {
    pub fn is_ray(self) -> bool {
        matches!(self, Self::Beam | Self::BeamShort | Self::BeamReturn)
    }

    /// Уголки на схеме луча по порядку их номеров.
    pub fn mirrors(self) -> [Cell; 4] {
        let cells = match self {
            Self::BeamShort => [(2, 3), (2, 1), (5, 1), (5, 2)],
            Self::BeamReturn => [(1, 3), (1, 1), (4, 1), (4, 4)],
            _ => [(2, 3), (2, 5), (5, 5), (5, 1)],
        };
        cells.map(|(x, y)| Cell { x, y })
    }

    /// Кольцо, до которого луч должен дойти.
    pub fn outlet(self) -> Cell {
        Cell {
            x: FIELD.0,
            y: self.mirrors()[3].y,
        }
    }

    /// Путь луча слева направо, когда повёрнуты уголки `turned`.
    pub fn trace(self, turned: u8) -> Vec<Cell> {
        const WAYS: [(i32, i32); 4] = [(1, 0), (0, 1), (-1, 0), (0, -1)];
        let mirrors = self.mirrors();
        let mut path = vec![Cell { x: 0, y: 3 }];
        let mut way = 0;
        for _ in 0..50 {
            let Cell { x, y } = path[path.len() - 1];
            let next = Cell {
                x: x + WAYS[way].0,
                y: y + WAYS[way].1,
            };
            if !(0..=FIELD.0).contains(&next.x) || !(0..=FIELD.1).contains(&next.y) {
                break;
            }
            path.push(next);
            if let Some(i) = mirrors.iter().position(|&mirror| mirror == next) {
                way = if turned >> i & 1 == 1 {
                    [1, 0, 3, 2][way]
                } else {
                    [3, 2, 1, 0][way]
                };
            }
        }
        path
    }

    /// Надписи на кнопках.
    pub fn options(self) -> &'static [&'static str] {
        match self {
            Self::Bearing | Self::Trail => &chart::SURVEY,
            Self::Stow => &chart::YARD,
            Self::Deck | Self::DeckFar => &crossing::BRIDGE,
            Self::Tunnel | Self::TunnelFar => &crossing::TUNNEL,
            Self::Scope => &scope::OPTIONS,
            _ if self.is_ray() => &[
                "Уголок 1  ↻",
                "Уголок 2  ↻",
                "Уголок 3  ↻",
                "Уголок 4  ↻",
                "Проверить",
            ],
            Self::Signal => &["Короткая  ·", "Длинная  —", "Стереть", "Отправить"],
            Self::Observe => &["Короткая  ·", "Длинная  —", "Стереть", "Записать"],
            Self::Probe => &[
                "Включить питание",
                "Проверить луч «туда»",
                "Проверить луч «обратно»",
            ],
            Self::Guard => &["Включить щит", "Проверить слева", "Проверить справа"],
            Self::Glass => &["Посылка с пером", "Посылка с бокалом", "Посылка с лапой"],
            Self::Crew => &["Трое котиков", "Четверо котиков", "Там никого нет"],
            Self::Fault => &["Новую печку", "Уголь и линзу для маяка", "Антенну"],
            Self::Order => &["Кирпич и стекло", "Дрова и карта", "Уголь и линза"],
            Self::Kit => &["Складной мост", "Фонари", "Беру этот!"],
            Self::Trial => &["Позвать тень"],
            Self::Shutter => &["Закрыть ставню"],
            Self::Card => &["Перевернуть", "Взять с собой"],
            Self::Load => &["Погрузить"],
            Self::Sled => &["Отпустить тормоз"],
            Self::Cat => &["Понятно!"],
            _ => &["Готово"],
        }
    }

    /// Что видно на приборе, словами.
    pub fn readout(self, hands: &Hands) -> String {
        let marks = hands.marks();
        let is_on = |lamp: u8| marks >> lamp & 1 == 1;
        let sign = |lamp, on: &'static str, off: &'static str| if is_on(lamp) { on } else { off };
        match self {
            Self::Bearing | Self::Trail | Self::Stow => chart::readout(self, hands),
            Self::Deck | Self::DeckFar | Self::Tunnel | Self::TunnelFar => {
                crossing::readout(hands, self)
            }
            Self::Scope => scope::readout(hands),
            _ if self.is_ray() => {
                "Линия идёт слева. Поворачивай уголки 1–4, пока она не дойдёт до кольца.".into()
            }
            Self::Signal | Self::Observe => {
                let tape = match hands {
                    Hands::Tape(tape) if !tape.is_empty() => {
                        let signs = tape.iter().map(|&long| if long { "—  " } else { "·  " });
                        signs.collect()
                    }
                    _ => String::from("пока пусто"),
                };
                format!("Твоя запись:   {tape}")
            }
            Self::Probe => format!(
                "Питание: {}   ·   Луч «туда»: {}   ·   Луч «обратно»: {}",
                sign(0, "горит", "выключено"),
                sign(1, "сломан!", "?"),
                sign(2, "сломан!", "?"),
            ),
            Self::Guard => format!(
                "Щит: {}   ·   Слева: {}   ·   Справа: {}",
                sign(0, "включён", "выключен"),
                sign(1, "дыра!", "?"),
                sign(2, "дыра!", "?"),
            ),
            Self::Kit => match marks {
                0 => "Посмотри оба набора и выбери один.",
                1 => "Мост: перекинешь через трещину и пройдёшь поверху.",
                _ => "Фонари: осветишь тёмный ход и пройдёшь понизу.",
            }
            .into(),
            Self::Card => match marks {
                0 => "Спереди: дом с двумя трубами.",
                _ => "Сзади: точка, точка, тире — и подпись «Почта Снега».",
            }
            .into(),
            _ => String::new(),
        }
    }
}

impl Hands {
    pub fn marks(&self) -> u8 {
        match self {
            Self::Marks(marks) => *marks,
            _ => 0,
        }
    }
}

impl Dial {
    /// Нажать кнопку. `true` — дело сделано. Неверный ответ прибор не сбрасывает.
    pub fn press(&mut self, device: Device, button: usize) -> bool {
        if button >= device.options().len() {
            return false;
        }
        self.note.clear();
        match self.turn(device, button) {
            Ok(done) => done,
            Err(note) => {
                self.note = note;
                false
            }
        }
    }

    /// `Err` — прибор ответил, что не так.
    fn turn(&mut self, device: Device, button: usize) -> Result<bool, String> {
        let marks = self.hands.marks();
        let is_last = button + 1 == device.options().len();
        match device {
            Device::Bearing | Device::Trail | Device::Stow => {
                return chart::press(&mut self.hands, device, button);
            }
            Device::Deck | Device::DeckFar | Device::Tunnel | Device::TunnelFar => {
                return crossing::press(&mut self.hands, device, button);
            }
            Device::Scope => return scope::press(&mut self.hands, button),
            _ if device.is_ray() => {
                if !is_last {
                    self.hands = Hands::Marks(marks ^ 1 << button);
                } else if device.trace(marks).last() == Some(&device.outlet()) {
                    return Ok(true);
                } else {
                    return Err(
                        "Линия уходит мимо кольца. Поверни уголок, после которого она сворачивает не туда."
                            .into(),
                    );
                }
            }
            Device::Signal | Device::Observe => {
                let mut tape = match core::mem::take(&mut self.hands) {
                    Hands::Tape(tape) => tape,
                    _ => Vec::new(),
                };
                match button {
                    0 | 1 => {
                        // Помнит три последние.
                        tape.push(button == 1);
                        let extra = tape.len().saturating_sub(CALL.len());
                        tape.drain(..extra);
                    }
                    2 => tape.clear(),
                    _ if tape == CALL => return Ok(true),
                    _ => {
                        self.hands = Hands::Tape(Vec::new());
                        return Err(
                            "Не тот рисунок. Посмотри ещё раз: сколько коротких и сколько длинных?"
                                .into(),
                        );
                    }
                }
                self.hands = Hands::Tape(tape);
            }
            Device::Probe | Device::Guard => {
                if button > 0 && marks & 1 == 0 {
                    return Err(match device {
                        Device::Probe => "Сначала включи питание.",
                        _ => "Сначала включи щит.",
                    }
                    .into());
                }
                let marks = marks | 1 << button;
                self.hands = Hands::Marks(marks);
                return Ok(marks == 7);
            }
            Device::Kit => match button {
                0 | 1 => self.hands = Hands::Marks(button as u8 + 1),
                _ if marks > 0 => return Ok(true),
                _ => return Err("Сначала выбери: мост или фонари.".into()),
            },
            Device::Card => match button {
                0 => self.hands = Hands::Marks(1 - marks),
                _ if marks == 1 => return Ok(true),
                _ => return Err("Сначала переверни открытку: сзади тоже что-то есть.".into()),
            },
            Device::Glass => return guess(button == 1, GLASS),
            Device::Crew => return guess(button == 0, CREW),
            Device::Fault => return guess(button == 1, FAULT),
            Device::Order => return guess(button == 2, ORDER),
            _ => return Ok(true),
        }
        Ok(false)
    }
}

fn guess(is_right: bool, wrong: &str) -> Result<bool, String> {
    if is_right {
        Ok(true)
    } else {
        Err(wrong.into())
    }
}
