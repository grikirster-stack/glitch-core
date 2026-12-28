//! Поток байт в обе стороны поверх UDP. Каждый пакет повторяет всё, чего на том конце ещё не подтвердили,
//! поэтому потерянный пакет никого не задерживает. Что в один пакет не влезает, идёт кусками.

use crate::code::{read_whole, whole};
use std::collections::BTreeMap;

/// Байт потока в одном пакете: такой пройдёт целиком через любую сеть.
const PIECE: usize = 1100;
/// Кусков за шаг и байт в пути без подтверждения.
const BURST: usize = 4;
const WINDOW: u64 = 48 * PIECE as u64;
/// Пишем раз в столько шагов.
const PACE: u32 = 2;

#[derive(Default)]
pub(crate) struct Pipe {
    /// Чего ещё не подтвердили. Первый из этих байт стоит в потоке на месте `known`.
    out: Vec<u8>,
    known: u64,
    /// Докуда дошли, пока шлём кусками, и сколько шагов ждём подтверждения.
    sent: u64,
    stuck: u32,
    /// Столько байт встречного потока пришло подряд.
    have: u64,
    /// Пришли, но ещё не разобраны.
    inbox: Vec<u8>,
    /// Куски, которые обогнали потерянный.
    early: BTreeMap<u64, Vec<u8>>,
    tick: u32,
    /// Когда отправили байт с этого места: по нему меряем дорогу.
    probe: Option<(u64, u32)>,
    /// Шагов туда и обратно.
    pub lag: f64,
}

impl Pipe {
    /// Послать сообщение. Видов бывает восемь: на вид идут три младших бита заголовка.
    pub fn tell(&mut self, kind: u8, body: &[u8]) {
        debug_assert!(kind < 8);
        whole((body.len() as u64) << 3 | u64::from(kind), &mut self.out);
        self.out.extend(body);
    }

    /// Сообщения, которые пришли целиком. `None` — поток испорчен: таких длинных не бывает.
    pub fn heard(&mut self, longest: usize) -> Option<Vec<(u8, Vec<u8>)>> {
        let mut messages = Vec::new();
        let mut rest = &self.inbox[..];
        while let Some((kind, length, body)) = head(rest) {
            if length > longest {
                return None;
            }
            let Some((body, after)) = body.split_at_checked(length) else {
                break;
            };
            messages.push((kind, body.to_vec()));
            rest = after;
        }
        let read = self.inbox.len() - rest.len();
        self.inbox.drain(..read);
        Some(messages)
    }

    /// Какая доля длинного сообщения уже здесь.
    pub fn progress(&self) -> f64 {
        head(&self.inbox).map_or(0., |(_, length, body)| {
            body.len() as f64 / length.max(1) as f64
        })
    }

    /// Прошёл шаг. `post` отправляет куски: сколько подтвердить, откуда кусок и сам кусок. Пустой тоже нужен:
    /// по нему видно, что связь есть.
    pub fn step(&mut self, mut post: impl FnMut(u64, u64, &[u8])) {
        self.tick = self.tick.wrapping_add(1);
        let due = self.tick.is_multiple_of(PACE);
        let end = self.known + self.out.len() as u64;
        if self.out.len() <= PIECE {
            if due {
                post(self.have, self.known, &self.out);
                self.sent = end;
                self.time(end);
            }
            return;
        }
        self.stuck += 1;
        if f64::from(self.stuck) > (self.lag * 1.5 + 8.).min(60.) {
            (self.sent, self.stuck) = (self.known, 0);
        }
        let edge = end.min(self.known + WINDOW);
        let mut quiet = due;
        for _ in 0..BURST {
            if self.sent >= edge {
                break;
            }
            let from = (self.sent - self.known) as usize;
            let to = (from + PIECE).min((edge - self.known) as usize);
            post(self.have, self.sent, &self.out[from..to]);
            self.sent += (to - from) as u64;
            self.time(self.sent);
            quiet = false;
        }
        if quiet {
            post(self.have, self.sent, &[]);
        }
    }

    fn time(&mut self, end: u64) {
        if self.probe.is_none() && end > self.known {
            self.probe = Some((end, self.tick));
        }
    }

    /// Пришёл пакет.
    pub fn accept(&mut self, ack: u64, from: u64, bytes: &[u8]) {
        let fresh = ack.checked_sub(self.known);
        let fresh = fresh.filter(|fresh| (1..=self.out.len() as u64).contains(fresh));
        if let Some(fresh) = fresh {
            self.out.drain(..fresh as usize);
            self.known = ack;
            self.sent = self.sent.max(ack);
            self.stuck = 0;
        }
        if let Some((_, start)) = self.probe.filter(|&(end, _)| end <= self.known) {
            let lag = f64::from(self.tick.wrapping_sub(start));
            self.lag += (lag - self.lag) * if self.lag == 0. { 1. } else { 0.1 };
            self.probe = None;
        }
        if from > self.have {
            if from <= self.have + WINDOW && self.early.len() < 64 {
                self.early.insert(from, bytes.to_vec());
            }
            return;
        }
        self.take(from, bytes);
        while let Some(next) = self.early.first_entry() {
            if *next.key() > self.have {
                break;
            }
            let (from, bytes) = next.remove_entry();
            self.take(from, &bytes);
        }
    }

    /// Начало куска могло прийти и раньше.
    fn take(&mut self, from: u64, bytes: &[u8]) {
        let old = usize::try_from(self.have - from).unwrap_or(usize::MAX);
        if let Some(fresh) = bytes.get(old..) {
            self.inbox.extend(fresh);
            self.have += fresh.len() as u64;
        }
    }
}

/// Вид первого сообщения, его длина и всё, что за ними. `None` — ещё не пришли и они.
fn head(mut bytes: &[u8]) -> Option<(u8, usize, &[u8])> {
    let head = read_whole(&mut bytes)?;
    let length = usize::try_from(head >> 3).unwrap_or(usize::MAX);
    Some((head as u8 & 7, length, bytes))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::VecDeque;

    /// Два конца, между которыми пакеты теряются и обгоняют друг друга.
    fn talk(loss: u32, ticks: u32, mut each: impl FnMut(u32, &mut [Pipe; 2])) -> [Pipe; 2] {
        let mut ends = [Pipe::default(), Pipe::default()];
        let mut flying = VecDeque::new();
        let mut dice = 1_u32;
        let mut roll = |sides: u32| {
            dice = dice.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            (dice >> 16) % sides
        };
        for tick in 0..ticks {
            each(tick, &mut ends);
            for (who, end) in ends.iter_mut().enumerate() {
                end.step(|ack, from, bytes| {
                    if roll(100) >= loss {
                        let land = tick + 2 + roll(5);
                        flying.push_back((land, 1 - who, ack, from, bytes.to_vec()));
                    }
                });
            }
            for _ in 0..flying.len() {
                let (land, to, ack, from, bytes) = flying.pop_front().unwrap();
                if land > tick {
                    flying.push_back((land, to, ack, from, bytes));
                } else {
                    ends[to].accept(ack, from, &bytes);
                }
            }
        }
        ends
    }

    #[test]
    fn everything_arrives_once_and_in_order() {
        for loss in [0, 10, 50] {
            let mut heard = [Vec::new(), Vec::new()];
            talk(loss, 3000, |tick, ends| {
                for (who, end) in ends.iter_mut().enumerate() {
                    if tick < 1500 {
                        end.tell(who as u8, &tick.to_le_bytes());
                    }
                    heard[who].extend(end.heard(64).unwrap());
                }
            });
            for (who, heard) in heard.into_iter().enumerate() {
                let sent = (0..1500_u32).map(|tick| (1 - who as u8, tick.to_le_bytes().to_vec()));
                assert!(heard == sent.collect::<Vec<_>>(), "потери {loss}%");
            }
        }
    }

    #[test]
    fn a_whole_world_fits_through_in_a_second() {
        let world: Vec<u8> = (0..110_000_u64).map(|i| ((i * i) >> 7) as u8).collect();
        for (loss, limit) in [(0, 60), (5, 180)] {
            let mut came = None;
            talk(loss, 400, |tick, [host, guest]| {
                if tick == 0 {
                    host.tell(1, &world);
                }
                if came.is_none() {
                    let part = guest.progress();
                    assert!((0. ..=1.).contains(&part));
                    let messages = guest.heard(1 << 20).unwrap();
                    came = (messages == [(1, world.clone())]).then_some(tick);
                }
            });
            assert!(came.is_some_and(|tick| tick <= limit), "{loss}%: {came:?}");
        }
    }

    #[test]
    fn rubbish_does_not_break_the_stream() {
        let mut end = Pipe::default();
        end.tell(0, b"cat");
        end.accept(u64::MAX, u64::MAX, b"rubbish");
        end.accept(100, 5, b"later");
        end.accept(0, u64::MAX - 2, &[]);
        assert_eq!((end.known, end.have, end.early.len()), (0, 0, 1));
        end.accept(4, 0, &[2 << 3, b'o', b'k', 77, 88, b'x', b'y']);
        assert_eq!((end.known, end.have), (4, 10));
        assert_eq!(end.heard(1000).unwrap(), [(0, b"ok".to_vec())]);
        // Длина больше любой честной: у заголовка 77 она 9.
        assert!(end.heard(8).is_none());
    }
}
