//! Провод в памяти. На нём проверяют игру на плохой связи: теряются и опаздывают пакеты всякий раз одни
//! и те же.

use crate::{Wire, PORT};
use std::{
    cell::RefCell,
    collections::{BTreeMap, BTreeSet},
    net::{IpAddr, Ipv4Addr, SocketAddr},
    rc::Rc,
};

/// Какая связь.
#[derive(Clone, Copy, Debug, Default)]
pub struct Air {
    /// Шагов в пути и на сколько пакет может задержаться сверх того.
    pub delay: u32,
    pub jitter: u32,
    /// Процент потерянных.
    pub loss: u32,
}

#[derive(Clone)]
pub struct Ether(Rc<RefCell<Sky>>);

struct Sky {
    air: Air,
    tick: u32,
    dice: u32,
    /// Когда долетит, откуда и что.
    boxes: BTreeMap<SocketAddr, Vec<(u32, SocketAddr, Vec<u8>)>>,
    cut: BTreeSet<SocketAddr>,
}

impl Ether {
    pub fn new(air: Air) -> Self {
        Self(Rc::new(RefCell::new(Sky {
            air,
            tick: 0,
            dice: 1,
            boxes: BTreeMap::new(),
            cut: BTreeSet::new(),
        })))
    }

    pub fn address(number: u8) -> SocketAddr {
        (Ipv4Addr::new(10, 0, 0, number), PORT).into()
    }

    /// Провод устройства с этим номером.
    pub fn wire(&self, number: u8) -> Box<dyn Wire> {
        self.wire_at(Self::address(number))
    }

    /// Провод из любого места, даже из другого дома.
    pub fn wire_at(&self, own: SocketAddr) -> Box<dyn Wire> {
        self.0.borrow_mut().boxes.insert(own, Vec::new());
        Box::new(End {
            ether: self.clone(),
            own,
        })
    }

    /// Прошёл шаг.
    pub fn tick(&self) {
        self.0.borrow_mut().tick += 1;
    }

    pub fn set(&self, air: Air) {
        self.0.borrow_mut().air = air;
    }

    /// Выдернуть провод или воткнуть обратно.
    pub fn cut(&self, number: u8, off: bool) {
        let mut sky = self.0.borrow_mut();
        let own = Self::address(number);
        if off {
            sky.cut.insert(own);
        } else {
            sky.cut.remove(&own);
        }
    }
}

impl Sky {
    fn roll(&mut self, sides: u32) -> u32 {
        self.dice = self
            .dice
            .wrapping_mul(1_664_525)
            .wrapping_add(1_013_904_223);
        (self.dice >> 16) % sides.max(1)
    }
}

struct End {
    ether: Ether,
    own: SocketAddr,
}

impl Wire for End {
    fn send(&mut self, to: SocketAddr, packet: &[u8]) {
        let mut sky = self.ether.0.borrow_mut();
        let everyone = to.ip() == IpAddr::V4(Ipv4Addr::BROADCAST);
        let all = sky.boxes.keys().copied();
        let fits = |&at: &SocketAddr| at != self.own && at.port() == to.port();
        let targets: Vec<_> = all
            .filter(|at| fits(at) && (everyone || *at == to))
            .collect();
        for to in targets {
            let is_lost = sky.roll(100) < sky.air.loss;
            let land = sky.tick + sky.air.delay + {
                let jitter = sky.air.jitter;
                sky.roll(jitter + 1)
            };
            if !is_lost && !sky.cut.contains(&to) && !sky.cut.contains(&self.own) {
                let mail = sky.boxes.get_mut(&to).expect("этот адрес из списка");
                mail.push((land, self.own, packet.to_vec()));
            }
        }
    }

    fn receive(&mut self) -> Option<(SocketAddr, Vec<u8>)> {
        let mut sky = self.ether.0.borrow_mut();
        let now = sky.tick;
        let mail = sky.boxes.get_mut(&self.own)?;
        let landed = mail.iter().position(|(land, ..)| *land <= now)?;
        let (_, from, packet) = mail.remove(landed);
        Some((from, packet))
    }
}
