//! Ход в нескольких байтах. Чаще всего игроки держат то же, что и шаг назад, поэтому пишем только перемены.

use crate::state::State;
use mur_glitch_core::{
    hero::Keys,
    math::Vec2,
    paws::Hands,
    world::{Command, Crossing, Input, Turn},
};

/// Целое без знака, по семь бит в байте: мелкие занимают один.
pub(crate) fn whole(mut value: u64, out: &mut Vec<u8>) {
    while value > 127 {
        out.push(value as u8 | 128);
        value >>= 7;
    }
    out.push(value as u8);
}

pub(crate) fn read_whole(input: &mut &[u8]) -> Option<u64> {
    let mut value = 0;
    for shift in (0..64).step_by(7) {
        let byte = u8::read(input)?;
        value |= u64::from(byte & 127) << shift;
        if byte < 128 {
            return Some(value);
        }
    }
    None
}

/// Со знаком: чем ближе к нулю, тем короче.
fn signed(value: i64, out: &mut Vec<u8>) {
    whole((value << 1 ^ value >> 63) as u64, out);
}

fn read_signed(input: &mut &[u8]) -> Option<i64> {
    let value = read_whole(input)?;
    Some((value >> 1) as i64 ^ -((value & 1) as i64))
}

/// Ввод, каким он доедет: кнопки битами, прицел в четвертях точки.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub(crate) struct Press {
    held: u32,
    x: i32,
    y: i32,
}

impl From<&Input> for Press {
    fn from(input: &Input) -> Self {
        let Input {
            keys,
            hands,
            take,
            touch,
            points,
            pulse,
            rocket,
            busy,
        } = *input;
        // Первые семь помещаются в один байт, поэтому тут те, что нажимают чаще.
        let buttons = [
            keys.left,
            keys.right,
            keys.jump,
            hands.dig,
            keys.up,
            keys.down,
            keys.sprint,
            hands.place,
            touch,
            take,
            pulse,
            rocket,
            busy,
            points,
        ];
        let held = buttons.iter().rev();
        let quarters = |points: f64| (points * 4.).round() as i32;
        Self {
            held: held.fold(0, |held, &button| held << 1 | u32::from(button)),
            x: quarters(hands.at.x()),
            y: quarters(hands.at.y()),
        }
    }
}

impl From<Press> for Input {
    fn from(press: Press) -> Self {
        let on = |button: u32| press.held >> button & 1 != 0;
        let pixels = |quarters: i32| f64::from(quarters) / 4.;
        Self {
            keys: Keys {
                left: on(0),
                right: on(1),
                jump: on(2),
                up: on(4),
                down: on(5),
                sprint: on(6),
            },
            hands: Hands {
                at: Vec2::new(pixels(press.x), pixels(press.y)),
                dig: on(3),
                place: on(7),
            },
            touch: on(8),
            take: on(9),
            pulse: on(10),
            rocket: on(11),
            busy: on(12),
            points: on(13),
        }
    }
}

impl Press {
    /// Кнопки движения: лево, право, прыжок, вверх, вниз и бег.
    const KEYS: u32 = 0b111_0111;

    pub fn keys(self) -> u32 {
        self.held & Self::KEYS
    }

    /// То же без движения: кнопки лап.
    pub fn paws(self) -> Self {
        Self {
            held: self.held & !Self::KEYS,
            ..self
        }
    }

    /// Кнопки обоих: нажатие, которое длилось один шаг, не должно пропасть.
    pub fn with(self, earlier: Self) -> Self {
        Self {
            held: self.held | earlier.held,
            ..self
        }
    }

    /// Дописать перемены. В ответе 1, если сменились кнопки, и ещё 2, если прицел.
    pub fn write_after(self, last: Self, out: &mut Vec<u8>) -> u8 {
        let mut changed = 0;
        if self.held != last.held {
            changed |= 1;
            whole(self.held.into(), out);
        }
        if (self.x, self.y) != (last.x, last.y) {
            changed |= 2;
            signed(i64::from(self.x) - i64::from(last.x), out);
            signed(i64::from(self.y) - i64::from(last.y), out);
        }
        changed
    }

    pub fn read_after(last: Self, changed: u8, input: &mut &[u8]) -> Option<Self> {
        let mut press = last;
        if changed & 1 != 0 {
            press.held = read_whole(input)?.try_into().ok()?;
        }
        if changed & 2 != 0 {
            let mut moved = |from: i32| {
                let to = i64::from(from).checked_add(read_signed(input)?)?;
                i32::try_from(to).ok()
            };
            (press.x, press.y) = (moved(last.x)?, moved(last.y)?);
        }
        Some(press)
    }
}

/// Чем кончился прошлый ход: от этого считаются перемены следующего.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(crate) struct Past {
    unix: i64,
    presses: Vec<Press>,
}

/// Что стало с вводом, который прислал котик.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(crate) struct Meal {
    /// Сколько присланного сыграно. Сюда входит и то, что хозяин раньше сыграл за котика сам, не дождавшись.
    pub eaten: u64,
    /// Своего ввода на этот ход не нашлось: котик делает то же, что делал.
    pub is_late: bool,
}

impl Meal {
    /// Тот, за кого играют здесь же: ждать его не приходится.
    pub const AT_HOME: Self = Self {
        eaten: 0,
        is_late: true,
    };
    /// Двух битов хватает на обычные дни: котик бежит — по вводу на ход, стоит — его ввод уже сыгран.
    const USUAL: [Self; 3] = [
        Self::AT_HOME,
        Self {
            eaten: 1,
            is_late: false,
        },
        Self {
            eaten: 1,
            is_late: true,
        },
    ];

    fn whole(self) -> u64 {
        self.eaten << 1 | u64::from(self.is_late)
    }
}

impl From<u64> for Meal {
    fn from(whole: u64) -> Self {
        Self {
            eaten: whole >> 1,
            is_late: whole & 1 != 0,
        }
    }
}

/// Ход и что ушло на него у каждого, по местам.
#[derive(Debug)]
pub(crate) struct Move {
    pub turn: Turn,
    pub meals: Vec<Meal>,
}

impl Past {
    /// В первом байте три флага и число мест. Только для большой команды нужен ещё байт.
    const EXTENDED: u8 = 31;

    /// Хозяин мира один и ещё ничего не нажал.
    pub fn alone() -> Self {
        Self {
            unix: 0,
            presses: vec![Press::default()],
        }
    }

    pub fn encode(&mut self, turn: &Turn, meals: &[Meal]) -> Vec<u8> {
        let players = turn.inputs.len();
        assert!(players <= crate::SERVER_SEATS && meals.len() == players);
        let moved = turn.crossings.iter().any(Crossing::moves_seats);
        assert!(players == self.presses.len() || moved);
        let clock = turn.unix != self.unix;
        let flags = [clock, !turn.crossings.is_empty(), !turn.deeds.is_empty()];
        let flags = flags.iter().rev();
        let short = (players as u8).min(Self::EXTENDED);
        let mut out = vec![flags.fold(short, |out, &flag| out << 1 | u8::from(flag))];
        if short == Self::EXTENDED {
            out.push(players as u8 - short);
        }
        if clock {
            signed(turn.unix.wrapping_sub(self.unix), &mut out);
        }
        if !turn.crossings.is_empty() {
            turn.crossings.write(&mut out);
        }
        if moved {
            // Прошлый ввод уже не о тех.
            self.presses = vec![Press::default(); players];
        }

        let mut marks = vec![0; players.div_ceil(2)];
        let mut body = Vec::new();
        for (who, (input, meal)) in turn.inputs.iter().zip(meals).enumerate() {
            let usual = Meal::USUAL.iter().position(|usual| usual == meal);
            // Три — число дальше отдельно.
            let usual = usual.unwrap_or_else(|| {
                whole(meal.whole(), &mut body);
                Meal::USUAL.len()
            });
            let press = Press::from(input);
            let last = core::mem::replace(&mut self.presses[who], press);
            let mark = press.write_after(last, &mut body) << 2 | usual as u8;
            marks[who / 2] |= mark << (who % 2 * 4);
        }
        out.extend(marks);
        out.extend(body);
        if !turn.deeds.is_empty() {
            let deeds = turn.deeds.iter();
            let deeds: Vec<(u8, Command)> = deeds
                .map(|(who, deed)| (*who as u8, deed.clone()))
                .collect();
            deeds.write(&mut out);
        }
        self.unix = turn.unix;
        out
    }

    /// `None` — ход испорчен. После этого прошлому верить нельзя.
    pub fn decode(&mut self, mut bytes: &[u8]) -> Option<Move> {
        let input = &mut bytes;
        let head = u8::read(input)?;
        let short = head >> 3;
        let extra = if short == Self::EXTENDED {
            u8::read(input)?
        } else {
            0
        };
        let players = usize::from(short) + usize::from(extra);
        if players > crate::SERVER_SEATS {
            return None;
        }
        if head & 1 != 0 {
            self.unix = self.unix.wrapping_add(read_signed(input)?);
        }
        let mut crossings = Vec::<Crossing>::new();
        if head & 2 != 0 {
            crossings = State::read(input)?;
        }
        if crossings.iter().any(Crossing::moves_seats) {
            self.presses = vec![Press::default(); players];
        }
        if self.presses.len() != players {
            return None;
        }
        let marks = u8::read_list(players.div_ceil(2), input)?;
        let mut meals = Vec::with_capacity(players);
        for (who, press) in self.presses.iter_mut().enumerate() {
            let mark = marks[who / 2] >> (who % 2 * 4) & 15;
            meals.push(match Meal::USUAL.get(usize::from(mark & 3)) {
                Some(&usual) => usual,
                None => read_whole(input)?.into(),
            });
            *press = Press::read_after(*press, mark >> 2, input)?;
        }
        let mut deeds = Vec::<(u8, Command)>::new();
        if head & 4 != 0 {
            deeds = State::read(input)?;
        }
        let deeds = deeds.into_iter();
        let turn = Turn {
            unix: self.unix,
            crossings,
            inputs: self.presses.iter().map(|&press| press.into()).collect(),
            deeds: deeds.map(|(who, deed)| (who.into(), deed)).collect(),
        };
        input.is_empty().then_some(Move { turn, meals })
    }
}

#[test]
fn words_of_the_server_do_not_send_everyones_buttons_again() {
    let mut input = Input::default();
    (input.keys.right, input.hands.at) = (true, Vec2::new(300.25, -40.5));
    let mut turn = Turn {
        inputs: vec![input; crate::SERVER_SEATS],
        crossings: vec![Crossing::Notice(String::new())],
        ..Turn::default()
    };
    let presses = vec![Press::default(); crate::SERVER_SEATS];
    let mut writer = Past { unix: 0, presses };
    let mut reader = writer.clone();
    let meals = vec![Meal::USUAL[1]; crate::SERVER_SEATS];
    let mut size = |turn: &Turn| {
        let bytes = writer.encode(turn, &meals);
        let read = reader.decode(&bytes).unwrap().turn;
        assert!(read
            .inputs
            .iter()
            .all(|read| Press::from(read) == Press::from(&input)));
        assert_eq!(read.crossings.len(), turn.crossings.len());
        bytes.len()
    };
    let first = size(&turn);
    // Кнопки те же, а сказано ещё раз. Кто-то вошёл или вышел — места сдвинулись, и кнопки шлём заново.
    let said = size(&turn);
    turn.crossings = vec![Crossing::Part(7)];
    let moved = size(&turn);
    assert!(
        said < 50 && first > 200 && moved > 200,
        "{first} {said} {moved}"
    );
}

#[test]
fn both_small_and_large_teams_fit_the_turn_header() {
    for count in [0, 1, 4, 30, 31, 32, crate::SERVER_SEATS] {
        let turn = Turn {
            inputs: vec![Input::default(); count],
            ..Turn::default()
        };
        let mut writer = Past {
            unix: 0,
            presses: vec![Press::default(); count],
        };
        let mut reader = writer.clone();
        let meals = vec![Meal::USUAL[2]; count];
        let bytes = writer.encode(&turn, &meals);
        assert_eq!(
            bytes.len(),
            1 + usize::from(count >= 31) + count.div_ceil(2)
        );
        let received = reader.decode(&bytes).unwrap();
        assert_eq!(received.turn.inputs.len(), count);
        assert_eq!(received.meals, meals);
    }
}
