//! Проба мира: гость приходит, двенадцать секунд стоит на месте и уходит. Набор сервера пускает её в копию мира, прежде
//! чем поставить новую версию (tools/server/rust_worlds.py).

use mur_glitch_core::{
    skills::Skills,
    terrain::Lands,
    world::{GameWorld, Guest, Input, Player, Purse, Sower, PROBE},
};
use mur_glitch_net::{End, Next, Refusal, Status, Udp, Visit, Wire};
use std::{
    net::{Ipv4Addr, SocketAddr, ToSocketAddrs},
    thread::sleep,
    time::{Duration, Instant},
};

const STEP: Duration = Duration::from_nanos(1_000_000_000 / 60);
/// Миры сверяются раз в десять секунд игры, и ещё две — на ответ.
const TURNS: u32 = 12 * 60;

/// Чем кончилась проба, в которой гостя пустили.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Stay {
    /// Байт в снимке мира.
    pub world: usize,
    /// Сколько раз мир гостя разошёлся с сервером. Играть можно и так, но это ошибка в игре.
    pub repairs: u32,
}

pub struct Trial {
    visit: Visit,
    world: Option<GameWorld>,
    turns: u32,
    stay: Stay,
}

impl Trial {
    pub fn new(wire: Box<dyn Wire>, server: SocketAddr) -> Self {
        let me = Guest {
            // Номер всегда один: сколько ни пробуй, котик в мире останется тот же.
            uid: PROBE,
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
                nick: "Проба".into(),
                ..Sower::default()
            },
            look: None,
            sewn: Default::default(),
            word: None,
            greets: Default::default(),
        };
        Self {
            visit: Visit::new(wire, server, me),
            world: None,
            turns: 0,
            stay: Stay {
                world: 0,
                repairs: 0,
            },
        }
    }

    /// Прошла шестидесятая доля секунды. `Some` — проба кончилась.
    pub fn step(&mut self) -> Option<Result<Stay, &'static str>> {
        self.visit.step(Input::default(), Vec::new());
        while let Some(next) = self.visit.due() {
            match (next, &mut self.world) {
                (Next::World(bytes), world) => {
                    self.stay.world = bytes.len();
                    self.stay.repairs += u32::from(world.is_some());
                    *world = GameWorld::from_snapshot(&bytes);
                }
                (Next::Turn(turn), Some(world)) => {
                    world.take_turn(&turn);
                    self.turns += 1;
                }
                (Next::Turn(_), None) => {}
            }
            let Some(world) = &mut self.world else {
                return Some(Err("мир пришёл, но не открылся"));
            };
            self.visit.played(world);
            if let Some(seat) = world.seat_of(PROBE) {
                world.pass_turn(seat);
            }
        }
        match self.visit.status() {
            Status::Over(end) => Some(Err(words(end))),
            _ if self.turns < TURNS => None,
            _ => {
                self.visit.leave();
                Some(Ok(self.stay))
            }
        }
    }
}

fn words(end: End) -> &'static str {
    match end {
        End::Silent => "мир не отвечает",
        End::Refused(Refusal::Gone) => "мир ответил, но гостя не узнал",
        End::Closed => "мир закрылся",
        End::Refused(Refusal::Build) => "у сервера другая версия игры",
        End::Refused(Refusal::Full) => "все места заняты",
        End::Refused(Refusal::Same) => "другая проба уже там",
        End::Refused(Refusal::Barred) => "пробе закрыт вход",
        End::Refused(Refusal::Stranger) => "котик с номером пробы — чужой",
    }
}

/// Сходить в мир по этому адресу, `имя:порт` или числами.
pub fn visit(place: &str) -> Result<Stay, String> {
    let found = place.to_socket_addrs().map_err(|error| error.to_string())?;
    let server = found.into_iter().find(SocketAddr::is_ipv4);
    let server = server.ok_or("такого адреса нет")?;
    let own = match server.ip().is_loopback() {
        true => Ipv4Addr::LOCALHOST,
        false => Ipv4Addr::UNSPECIFIED,
    };
    let wire = Udp::bind(own, 0).map_err(|error| error.to_string())?;
    let mut trial = Trial::new(Box::new(wire), server);
    let mut due = Instant::now();
    loop {
        if let Some(end) = trial.step() {
            return end.map_err(String::from);
        }
        due = (due + STEP).max(Instant::now());
        sleep(due - Instant::now());
    }
}
