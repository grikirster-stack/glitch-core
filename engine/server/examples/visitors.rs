//! Проба сервера: толпа котиков приходит, бегает, прыгает и копает. По ней видно, скольких выдержит машина.
//!
//!     cargo run --release -p mur-server --example visitors -- 127.0.0.1:24642 10 60
//!
//! Первый котик считает мир сам, как настоящая игра, и сверяет его с сервером. Остальные только шлют кнопки: иначе проба
//! мерила бы себя.
//!
//! Дальше можно дописать реплики: последний котик скажет их своими словами, раз в четыре секунды по одной, а первый
//! напечатает, что из них услышал и что потом поправили.

use mur_glitch_core::{
    chat::{Line, Words},
    hero::Keys,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Lands,
    world::{Command, Crossing, GameWorld, Guest, Input, Player, Purse, Sower},
};
use mur_glitch_net::{Next, Status, Udp, Visit};
use std::{
    net::{Ipv4Addr, SocketAddr},
    time::{Duration, Instant},
};

const STEP: Duration = Duration::from_nanos(1_000_000_000 / 60);
/// Столько шагов ждём, пока впустят всех.
const PATIENCE: u32 = 30 * 60;
/// Раз в столько шагов последний котик говорит следующую реплику.
const TALK: usize = 4 * 60;
const NAMES: [&str; 12] = [
    "Пушок",
    "Клёпа",
    "Снежок",
    "Ириска",
    "Барсик",
    "Мята",
    "Рыжик",
    "Тучка",
    "Кнопка",
    "Хвостик",
    "Дымок",
    "Варежка",
];

struct Cat {
    visit: Visit,
    world: Option<GameWorld>,
    dice: u32,
    input: Input,
    turns: u32,
}

impl Cat {
    fn new(server: SocketAddr, number: u32) -> Self {
        let me = Guest {
            uid: 900_000 + i64::from(number),
            player: Player {
                hotbar: 10,
                skills: Skills(0),
                auto_step: false,
            },
            purse: Purse::default(),
            book: Lands::default(),
            album: Lands::default(),
            laurels: Default::default(),
            sower: Sower {
                nick: NAMES[(number as usize - 1) % NAMES.len()].into(),
                ..Sower::default()
            },
            // Все разные: так видно, кто есть кто.
            look: Some((number.wrapping_mul(2_654_435_761) >> 16) as u16),
            sewn: Default::default(),
            word: None,
            greets: Default::default(),
        };
        let wire = Udp::bind(Ipv4Addr::LOCALHOST, 0).expect("порт для гостя");
        Self {
            visit: Visit::new(Box::new(wire), server, me),
            world: None,
            dice: number * 7919 + 1,
            input: Input::default(),
            turns: 0,
        }
    }

    fn roll(&mut self, sides: u32) -> u32 {
        self.dice = self
            .dice
            .wrapping_mul(1_664_525)
            .wrapping_add(1_013_904_223);
        (self.dice >> 16) % sides
    }

    fn step(&mut self, tick: u32, counts: bool, at: Vec2, deeds: Vec<Command>) {
        if tick.is_multiple_of(40) {
            let [left, right, jump, dig] = [3, 3, 3, 2].map(|sides| self.roll(sides) == 0);
            let (x, y) = (
                f64::from(self.roll(60)) - 30.,
                f64::from(self.roll(40)) - 10.,
            );
            self.input = Input {
                keys: Keys {
                    left,
                    right,
                    jump,
                    ..Keys::default()
                },
                hands: Hands {
                    at: at.offset(x, y),
                    dig,
                    ..Hands::default()
                },
                ..Input::default()
            };
        }
        self.visit.step(self.input, deeds);
        while let Some(next) = self.visit.due() {
            match next {
                Next::World(bytes) if counts => self.world = GameWorld::from_snapshot(&bytes),
                Next::World(_) => {}
                Next::Turn(turn) => {
                    self.turns += 1;
                    if let Some(world) = &mut self.world {
                        world.take_turn(&turn);
                        for crossing in &turn.crossings {
                            match crossing {
                                Crossing::Say(_, n, words) => println!("слышно {n}: {words}"),
                                Crossing::Mend(n, words) => println!("поправка {n}: {words}"),
                                _ => (),
                            }
                        }
                    }
                }
            }
            if let Some(world) = &mut self.world {
                self.visit.played(world);
                if let Some(seat) = world.seat_of(self.visit.uid()) {
                    world.pass_turn(seat);
                }
            }
        }
    }
}

fn main() {
    let mut args = std::env::args().skip(1);
    let server = args.next().expect("адрес сервера: 127.0.0.1:24642");
    let server: SocketAddr = server.parse().expect("адрес и порт");
    assert!(
        server.ip().is_loopback(),
        "проба только для своего локального сервера"
    );
    let mut number = |or: u32| args.next().map_or(or, |arg| arg.parse().expect("число"));
    let (count, seconds) = (number(1), number(30));
    let words: Vec<String> = args.collect();
    assert!((1..=mur_glitch_net::SERVER_SEATS as u32).contains(&count));
    assert!((1..=3600).contains(&seconds));
    let mut cats: Vec<Cat> = (1..=count).map(|number| Cat::new(server, number)).collect();
    let began = Instant::now();
    let mut due = began;
    let mut positions = vec![Vec2::default(); cats.len()];
    // Время идёт, когда впустили всех: на занятом компьютере дорога до мира бывает и в несколько секунд.
    let (mut tick, mut patience) = (0, PATIENCE);
    while tick < seconds * 60 {
        if tick.is_multiple_of(40) {
            if let Some(world) = &cats[0].world {
                for (index, cat) in cats.iter().enumerate() {
                    if let Some(who) = world.seat_of(cat.visit.uid()) {
                        positions[index] = world.cat(who).position;
                    }
                }
            }
        }
        for (i, cat) in cats.iter_mut().enumerate() {
            // Приходят по одному, а не все разом.
            if tick >= i as u32 * 20 {
                let next = words
                    .get(tick as usize / TALK)
                    .filter(|_| i + 1 == count as usize);
                let next = next.filter(|_| tick as usize % TALK == TALK - 1);
                let say = |words: &String| Command::Say(Words::Text(Line::new(words)));
                let deeds = next.map(say).into_iter().collect();
                cat.step(tick, i == 0, positions[i], deeds);
            }
        }
        // Отстали — не догоняем: за пропущенные шаги никто бы не ответил, и показалось бы, что связь пропала.
        due = (due + STEP).max(Instant::now());
        std::thread::sleep(due - Instant::now());
        let is_in = |cat: &Cat| cat.visit.status() == Status::Playing;
        if tick >= count * 20 && patience > 0 && !cats.iter().all(is_in) {
            patience -= 1;
            continue;
        }
        if tick % 600 == 599 {
            let first = &cats[0];
            let elapsed = began.elapsed().as_secs_f64().max(0.001);
            println!(
                "{:3.0} с: играют {}/{count}, ходов у первого {}, дорога {:.0} мс, к нему {:.1} КБ/с, от него {:.1}",
                elapsed,
                cats.iter().filter(|cat| is_in(cat)).count(),
                first.turns,
                first.visit.lag() * 1000.,
                first.visit.traffic().received as f64 / elapsed / 1024.,
                first.visit.traffic().sent as f64 / elapsed / 1024.,
            );
        }
        tick += 1;
    }
    let odd: Vec<_> = cats.iter().map(|cat| cat.visit.status()).collect();
    for cat in &mut cats {
        cat.visit.leave();
    }
    let odd: Vec<_> = odd
        .iter()
        .filter(|&&status| status != Status::Playing)
        .collect();
    assert!(odd.is_empty(), "не все доиграли: {odd:?}");
}
