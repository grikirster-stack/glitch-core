//! Постройки на пути луча — оптика (ADR-005) и логика на лучах (docs/logic.md).
//! Правила каждой взяты из её скрипта в scripts/machines: `beam_pass`, `beam_emit`,
//! `beam_reset_inputs` и `logic_step`.

use super::{BLUE, GREEN, RED, WHITE};
use crate::{
    catalog::balance::{
        ACCUMULATOR_CAP, BEAM_BLOCK_COST, BEAM_LEN, BEAM_LEN_EMBER, BEAM_LEN_WHITE, BLINK_TICKS,
        COUNTER_BASES, COUNTER_CARRY_TICKS, DELAY_TICKS,
    },
    state::State,
    terrain::WIDTH,
};
use core::mem::take;

/// Секунд без входа, после которых накопитель светит сам.
const STORE_IDLE: f64 = 0.5;

/// Строка — положение зеркала, столбец — направление луча. Положения 0–3 дают угол 90°,
/// 4–7 — пологое зеркало, которое переводит прямой луч в диагональный и обратно.
const MIRROR: [[u8; 8]; 8] = [
    [3, 2, 1, 0, 6, 5, 4, 7],
    [1, 0, 3, 2, 4, 7, 6, 5],
    [3, 2, 1, 0, 6, 5, 4, 7],
    [1, 0, 3, 2, 4, 7, 6, 5],
    [7, 6, 5, 4, 3, 2, 1, 0],
    [4, 7, 6, 5, 0, 3, 2, 1],
    [7, 6, 5, 4, 3, 2, 1, 0],
    [4, 7, 6, 5, 0, 3, 2, 1],
];

/// Маска, собранная на прошлом проходе, и та, что собирается сейчас. Постройка решает
/// по прошлой: в текущем проходе дошли ещё не все лучи.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Seen {
    pub last: u8,
    pub now: u8,
}

impl Seen {
    fn next(&mut self) {
        self.last = take(&mut self.now);
    }
}

/// Луч на входе или выходе постройки.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Signal {
    pub dir: u8,
    pub color: u8,
}

/// Вход, который ловит миг зажигания луча. Первое чтение после постройки или загрузки
/// только запоминает, горел ли он: схема не должна сработать сама.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Pulse {
    pub last: Option<Signal>,
    pub now: Option<Signal>,
    pub was_lit: bool,
    /// Лучи хотя бы раз перестроены, вход прочитан.
    pub rebuilt: bool,
    pub primed: bool,
}

impl Pulse {
    fn next(&mut self) {
        self.last = self.now.take();
        self.rebuilt = true;
    }

    fn step(&mut self) -> Option<Signal> {
        if !self.rebuilt {
            return None;
        }
        let known = core::mem::replace(&mut self.primed, true);
        let was_lit = core::mem::replace(&mut self.was_lit, self.last.is_some());
        self.last.filter(|_| known && !was_lit)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Accumulator {
    /// Секунды луча в запасе и его цвет.
    pub stored: f64,
    pub color: u8,
    /// Рубильник «отдавать» — светит и при живом входе.
    pub giving: bool,
    pub idle: f64,
    pub emitting: bool,
    /// Цвет входа, принятого на прошлом и на текущем проходе.
    pub fed: Seen,
}

#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Delay {
    /// Что вошло на последних тактах, по кругу.
    pub ring: [Option<Signal>; 32],
    pub head: usize,
    pub last: Option<Signal>,
    pub now: Option<Signal>,
    pub out: Option<Signal>,
}

/// У табло вход каждого экрана свой. Вспышки всей группы запоминает её
/// первый экран. Эти данные переживают откат такта, но не загрузку мира из файла.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Printer {
    pub(crate) light: Seen,
    pub(crate) top: Seen,
    pub(crate) rebuilt: bool,
    pub(crate) primed: bool,
    pub(crate) hold: bool,
    pub(crate) top_was: bool,
    pub(crate) acc: u8,
    pub(crate) first: u8,
    pub(crate) until: i64,
}

#[derive(Clone, Copy, Debug, PartialEq, State)]
pub enum Device {
    /// Луч кончается, но постройка видит цвет сильного луча: маяк, ядро, сирена, грядка.
    /// Прочие постройки (сундук, верстак) ведут себя так же, их цвет никто не читает.
    Wall {
        lit: u8,
    },
    /// Цвет пламени задаёт топка, 0 — не горит. Тонкий красный луч велит горелке стоять.
    Burner {
        flame: u8,
        stopped: bool,
        order: bool,
    },
    /// Белый луч днём под открытым небом.
    Collector {
        on: bool,
    },
    /// Огонёк: тонкий луч, который видит только логика.
    Ember {
        color: u8,
        on: bool,
    },
    Accumulator(Accumulator),
    /// Раздвоитель (`split`) пропускает половину света прямо.
    Mirror {
        split: bool,
    },
    Prism,
    /// Складывает цвета с трёх граней и светит в четвёртую.
    Mixer {
        colors: Seen,
        /// Самый длинный вход прошлого и текущего прохода.
        reach: i32,
        reach_now: i32,
        accepted: bool,
    },
    /// Цветное стекло пропускает свои каналы.
    Glass {
        filter: u8,
        passed: Seen,
    },
    /// Заслонка пропускает луч вдоль оси. Луч в бок закрывает её, а в режиме «ДА» открывает.
    Shutter {
        yes: bool,
        side: Seen,
        passed: Seen,
    },
    /// Рычаг, кнопка, плитка, датчик и всё, что пропускает луч по условию.
    Gate {
        open: bool,
        passed: Seen,
    },
    Blinker {
        open: bool,
        passed: Seen,
    },
    Delay(Delay),
    /// Защёлка: каждый импульс включает или гасит её собственный луч.
    Latch {
        on: bool,
        out: Signal,
        input: Pulse,
    },
    /// Разряд счётчика. На переносе до такта `carry` светит дальше по ходу импульса.
    Counter {
        value: u8,
        carry: Option<i64>,
        out: Signal,
        input: Pulse,
    },
    /// Входы — биты граней, вес у каждой свой.
    Neuron {
        weights: [i8; 4],
        threshold: i8,
        firing: bool,
        sides: Seen,
    },
    /// Лампа, раздатчик, динамит, опора канатки: луч гаснет, постройка видит его цвет.
    Eye(Seen),
    /// Пульт заводного котика: луч гаснет, а зажёгся — `rang` держится, пока мир не пустит котика.
    Start {
        input: Pulse,
        rang: bool,
    },
    /// Рабочее место и копилка читают в луче приказ: чистый красный — «стой» и замок, чистый
    /// зелёный — «сюда», сильный белый — ночная смена. Смеси проходят мимо. В маске приказы лежат
    /// битами [`RED`], [`GREEN`] и [`BLUE`].
    Order(Seen),
    Screen(Printer),
}

impl Device {
    pub fn mixer() -> Self {
        Self::Mixer {
            colors: Seen::default(),
            reach: 0,
            reach_now: 0,
            accepted: false,
        }
    }

    pub fn glass(filter: u8) -> Self {
        Self::Glass {
            filter,
            passed: Seen::default(),
        }
    }

    pub fn shutter(yes: bool) -> Self {
        Self::Shutter {
            yes,
            side: Seen::default(),
            passed: Seen::default(),
        }
    }

    pub fn gate(open: bool) -> Self {
        Self::Gate {
            open,
            passed: Seen::default(),
        }
    }

    pub fn blinker() -> Self {
        Self::Blinker {
            open: true,
            passed: Seen::default(),
        }
    }

    pub fn delay() -> Self {
        Self::Delay(Delay {
            ring: [None; 32],
            head: 0,
            last: None,
            now: None,
            out: None,
        })
    }

    pub fn latch() -> Self {
        Self::Latch {
            on: false,
            out: Signal { dir: 0, color: RED },
            input: Pulse::default(),
        }
    }

    pub fn start() -> Self {
        Self::Start {
            input: Pulse::default(),
            rang: false,
        }
    }

    pub fn counter() -> Self {
        let out = Signal { dir: 0, color: RED };
        Self::Counter {
            value: 0,
            carry: None,
            out,
            input: Pulse::default(),
        }
    }

    pub fn neuron(weights: [i8; 4], threshold: i8) -> Self {
        Self::Neuron {
            weights,
            threshold,
            firing: false,
            sides: Seen::default(),
        }
    }

    pub fn accumulator(stored: f64, color: u8, giving: bool) -> Self {
        let fed = Seen::default();
        Self::Accumulator(Accumulator {
            stored,
            color,
            giving,
            idle: STORE_IDLE,
            emitting: false,
            fed,
        })
    }

    /// Луч входит в постройку, а не гаснет на её стенке.
    pub(super) fn takes_light(&self) -> bool {
        !matches!(
            self,
            Self::Wall { .. } | Self::Collector { .. } | Self::Ember { .. }
        )
    }

    /// От постройки зависит дальнейший путь луча, поэтому проход надо повторять.
    pub(super) fn needs_passes(&self) -> bool {
        self.takes_light() && !matches!(self, Self::Burner { .. })
    }

    /// Накопитель не копит тонкий луч огонька.
    pub(super) fn takes_thin(&self) -> bool {
        !matches!(self, Self::Accumulator(_))
    }
}

/// Постройка в клетке `y * WIDTH + x`.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Placed {
    pub cell: usize,
    /// Положение. У задержки, мигалки и счётчика это настройка, а не сторона.
    pub dir: u8,
    pub device: Device,
}

/// Луч, выходящий из источника.
pub(super) struct Shine {
    pub out: Signal,
    pub length: i32,
    pub thin: bool,
}

/// До трёх выходов. Нулевой цвет — выхода нет.
pub(super) type Outs = [Signal; 3];

const DARK: Outs = [Signal { dir: 0, color: 0 }; 3];

fn one(dir: u8, color: u8) -> Outs {
    let mut outs = DARK;
    outs[0] = Signal { dir, color };
    outs
}

impl Placed {
    /// Клетка столбцом и рядом.
    pub fn at(&self) -> super::Cell {
        [self.cell % WIDTH, self.cell / WIDTH].map(|part| part as i32)
    }

    /// Следующее положение, как по ПКМ.
    pub fn turn(&mut self, positions: u8) {
        if let Device::Neuron { weights, .. } = &mut self.device {
            // «Левый» вход остаётся тем же входом: веса поворачиваются вместе с корпусом.
            weights.rotate_right(1);
        }
        self.face((self.dir + 1) % positions);
    }

    /// Встать в это положение. Память входов при этом стирается.
    pub fn face(&mut self, dir: u8) {
        self.dir = dir;
        match &mut self.device {
            Device::Mixer { .. } => _ = self.next_pass(),
            Device::Accumulator(_) => {
                self.next_pass();
                if let Device::Accumulator(store) = &mut self.device {
                    store.idle = STORE_IDLE;
                }
            }
            Device::Shutter { side, .. } => *side = Seen::default(),
            Device::Counter { value, carry, .. } => {
                *value = 0;
                *carry = None;
            }
            Device::Neuron { sides, .. } => *sides = Seen::default(),
            _ => {}
        }
    }

    pub(super) fn shine(&self) -> Option<Shine> {
        let strong = |color| Shine {
            out: Signal {
                dir: self.dir,
                color,
            },
            length: if color == WHITE {
                BEAM_LEN_WHITE
            } else {
                BEAM_LEN
            },
            thin: false,
        };
        let thin = |out| Shine {
            out,
            length: BEAM_LEN_EMBER,
            thin: true,
        };
        match self.device {
            Device::Burner {
                flame,
                stopped: false,
                ..
            } if flame != 0 => Some(strong(flame)),
            Device::Collector { on: true } => Some(strong(WHITE)),
            Device::Accumulator(store) => store.ready().then(|| strong(store.color)),
            Device::Ember { color, on: true } => Some(thin(Signal {
                dir: self.dir,
                color,
            })),
            Device::Delay(delay) => delay.out.map(thin),
            Device::Latch { on: true, out, .. } => Some(thin(out)),
            Device::Counter {
                carry: Some(_),
                out,
                ..
            } => Some(thin(out)),
            Device::Neuron { firing: true, .. } => Some(thin(Signal {
                dir: self.dir,
                color: GREEN,
            })),
            _ => None,
        }
    }

    /// Начать новый проход: собранное становится прошлым. `true` — рабочему месту сменили приказ.
    pub(super) fn next_pass(&mut self) -> bool {
        match &mut self.device {
            Device::Burner { order, .. } => *order = false,
            Device::Mixer {
                colors,
                reach,
                reach_now,
                accepted,
            } => {
                colors.next();
                *reach = take(reach_now);
                *accepted = false;
            }
            Device::Glass { passed, .. }
            | Device::Gate { passed, .. }
            | Device::Blinker { passed, .. } => passed.next(),
            Device::Shutter { side, passed, .. } => {
                side.next();
                passed.next();
            }
            Device::Accumulator(store) => {
                store.fed.next();
                store.emitting = store.wants_out();
            }
            Device::Delay(delay) => delay.last = delay.now.take(),
            Device::Latch { input, .. }
            | Device::Counter { input, .. }
            | Device::Start { input, .. } => input.next(),
            Device::Neuron { sides, .. } => sides.next(),
            Device::Eye(seen) => seen.next(),
            Device::Order(seen) => {
                let is_new = seen.now != seen.last;
                seen.next();
                return is_new;
            }
            Device::Screen(p) => {
                p.light.next();
                p.top.next();
                p.rebuilt = true;
            }
            _ => {}
        }
        false
    }

    /// Луч вошёл, двигаясь в сторону `from`. Возвращает лучи, которые выходят.
    pub(super) fn pass(&mut self, Signal { dir: from, color }: Signal, thin: bool) -> Outs {
        let nose = self.dir & 3;
        let into_nose = from & 3 == (nose + 2) & 3;
        match &mut self.device {
            Device::Burner { order, .. } => *order |= thin && color == RED,
            Device::Mirror { split } => {
                let turned = MIRROR[usize::from(self.dir & 7)][usize::from(from)];
                let mut outs = one(turned, color);
                if *split && turned != from {
                    outs = [Signal { dir: from, color }, outs[0], outs[1]];
                }
                return outs;
            }
            Device::Prism => {
                let ahead = from & 3;
                if color != WHITE {
                    return one(ahead, color);
                }
                let out = |turn, color| Signal {
                    dir: (ahead + turn) & 3,
                    color,
                };
                return [out(0, RED), out(3, GREEN), out(1, BLUE)];
            }
            Device::Mixer {
                colors, accepted, ..
            } => {
                *accepted = !into_nose;
                if *accepted {
                    colors.now |= color;
                    return one(nose, colors.last);
                }
            }
            Device::Glass { filter, passed } => {
                passed.now |= color & *filter;
                return one(from, color & *filter);
            }
            Device::Shutter { yes, side, passed } if from < 4 => {
                if from & 1 != self.dir & 1 {
                    side.now |= color;
                } else if *yes == (side.last != 0) {
                    passed.now |= color;
                    return one(from, color);
                }
            }
            Device::Gate { open: true, passed } | Device::Blinker { open: true, passed } => {
                passed.now |= color;
                return one(from, color);
            }
            Device::Accumulator(store) if !into_nose => store.take(color),
            Device::Delay(delay) => {
                let mixed = color | delay.now.map_or(0, |signal| signal.color);
                delay.now = Some(Signal {
                    dir: from,
                    color: mixed,
                });
            }
            Device::Latch { input, .. }
            | Device::Counter { input, .. }
            | Device::Start { input, .. } => {
                input.now.get_or_insert(Signal { dir: from, color });
            }
            Device::Neuron { sides, .. } if from < 4 && !into_nose => {
                sides.now |= 1 << ((from + 2) & 3);
            }
            Device::Eye(seen) => seen.now |= color,
            Device::Screen(p) => {
                if from == 1 {
                    p.top.now |= color;
                } else {
                    p.light.now |= color;
                }
            }
            Device::Order(seen) => {
                seen.now |= match color {
                    RED | GREEN => color,
                    WHITE if !thin => BLUE,
                    _ => 0,
                }
            }
            _ => {}
        }
        DARK
    }

    /// Сколько клеток осталось лучу на выходе и какой у него полный запас.
    pub(super) fn budget(&mut self, left: i32, budget: i32, thin: bool) -> (i32, i32) {
        match &mut self.device {
            Device::Mixer {
                colors,
                reach,
                reach_now,
                accepted,
            } => {
                if *accepted {
                    *reach_now = budget.max(*reach_now);
                }
                let base = if colors.last == WHITE {
                    BEAM_LEN_WHITE
                } else {
                    *reach
                };
                let out = (base - BEAM_BLOCK_COST).max(0);
                (out, out)
            }
            // Сильный луч раздвоитель делит пополам, ниточке огонька длины хватает на обе.
            Device::Mirror { split: true } if !thin => (left / 2, budget),
            _ => (left - 1, budget),
        }
    }

    /// Такт логики. `true` — луч изменился и карту надо перестроить.
    pub(super) fn step(&mut self, tick: i64) -> bool {
        let setting = usize::from(self.dir);
        match &mut self.device {
            Device::Burner { stopped, order, .. } => core::mem::replace(stopped, *order) != *order,
            Device::Blinker { open, .. } => {
                let half = i64::from(BLINK_TICKS[setting % BLINK_TICKS.len()]);
                let next = tick.div_euclid(half) % 2 == 0;
                core::mem::replace(open, next) != next
            }
            Device::Delay(delay) => {
                let size = delay.ring.len();
                delay.ring[delay.head] = delay.last;
                // Вошедшее на этом такте уже считается прошедшим один такт.
                let back = DELAY_TICKS[setting % DELAY_TICKS.len()] as usize - 1;
                let next = delay.ring[(delay.head + size - back) % size];
                delay.head = (delay.head + 1) % size;
                core::mem::replace(&mut delay.out, next) != next
            }
            Device::Latch { on, out, input } => {
                let Some(signal) = input.step() else {
                    return false;
                };
                *on = !*on;
                if *on {
                    *out = signal;
                }
                true
            }
            Device::Counter {
                value,
                carry,
                out,
                input,
            } => {
                let ended = carry.is_some_and(|until| tick >= until);
                if ended {
                    *carry = None;
                }
                let Some(signal) = input.step() else {
                    return ended;
                };
                *value += 1;
                if i32::from(*value) < COUNTER_BASES[setting % COUNTER_BASES.len()] {
                    return ended;
                }
                *value = 0;
                *out = signal;
                *carry = Some(tick + i64::from(COUNTER_CARRY_TICKS));
                true
            }
            Device::Neuron {
                weights,
                threshold,
                firing,
                sides,
            } => {
                let lit = super::neuron_inputs(setting, sides.last);
                let sum = super::neuron_sum(weights.map(i32::from), lit);
                let next = sum >= i32::from(*threshold);
                core::mem::replace(firing, next) != next
            }
            Device::Start { input, rang } => {
                *rang |= input.step().is_some();
                false
            }
            _ => false,
        }
    }
}

impl Accumulator {
    fn ready(&self) -> bool {
        self.emitting && self.stored > 0.0 && self.color != 0
    }

    fn wants_out(&self) -> bool {
        self.stored > 0.0 && self.color != 0 && (self.giving || self.idle >= STORE_IDLE)
    }

    /// Чужой цвет поверх запаса не берём.
    fn take(&mut self, color: u8) {
        if self.stored > 0.0 && self.color != 0 && self.color != color {
            return;
        }
        if self.color == 0 {
            self.color = color;
        }
        self.fed.now = color;
    }

    /// Переключить рубильник между «копить» и «отдавать».
    pub fn switch(&mut self) {
        self.giving = !self.giving;
        self.emitting = self.wants_out();
    }

    /// Кадр длиной `seconds`. `true` — луч зажёгся или погас.
    pub(crate) fn advance(&mut self, seconds: f64) -> bool {
        let input = self.fed.last;
        self.idle = if input != 0 { 0.0 } else { self.idle + seconds };
        let fits = self.stored <= 0.0 || self.color == 0 || self.color == self.fed.now;
        let out = self.wants_out();
        if input != 0 && !self.giving && fits {
            self.stored = (self.stored + seconds).min(ACCUMULATOR_CAP);
        } else if out {
            self.stored = (self.stored - seconds).max(0.0);
            if self.stored == 0.0 {
                self.color = 0;
            }
        }
        let on = out && self.stored > 0.0 && self.color != 0;
        core::mem::replace(&mut self.emitting, on) != on
    }
}
