//! Рейс к соседям: котик остался ждать у прежнего сервера, а игра стучится в другой (`Voyage._start_link_hop`). Адресов у
//! соседа несколько — из интернета и на том же компьютере. Спрашиваем все сразу и входим там, где ответили. Никто не
//! ответил или там не пускают — возвращаемся туда, откуда улетели. Из [дома](super::visit) дорога та же, только возвращаться
//! по сети не надо: он и так у котика.
use mur_glitch_core::world::{Guest, Input, Sister};
use mur_glitch_net::{Answer, End, Next, Place, Probe, Refusal, Status, Udp, Visit, Wire};
use std::net::SocketAddr;

/// Новый провод к серверу. `None` — сети нет.
pub(in crate::scene) type Wires = Box<dyn FnMut() -> Option<Box<dyn Wire>>>;

pub(in crate::scene) fn wires() -> Wires {
    Box::new(|| Some(Box::new(Udp::anywhere().ok()?)))
}

enum Road {
    /// Спрашиваем по всем адресам, где этот мир.
    Asking(Vec<Probe>),
    Knocking(Visit),
}

pub(super) struct Hop {
    /// Как зовётся мир, в который летим, и тот, откуда.
    to: String,
    from: String,
    /// Сервер, от которого улетели. `None` — летим из дома.
    home: Option<SocketAddr>,
    me: Guest,
    secret: u64,
    road: Road,
    /// Соседний мир не ответил, и мы летим обратно.
    returns: bool,
    wires: Wires,
}

/// Куда привела дорога.
pub(super) enum Landing {
    /// Снимок мира и связь с ним. `true` — это соседний мир, `false` — тот, откуда улетели.
    World(Vec<u8>, Visit, bool),
    Lost(End),
}

impl Hop {
    pub fn new(
        to: &Sister,
        from: String,
        home: Option<SocketAddr>,
        me: (Guest, u64),
        mut wires: Wires,
    ) -> Self {
        let near = home.map(|home| Place::At(SocketAddr::new(home.ip(), to.port)));
        let far = to.hosts.iter().filter_map(|host| Place::read(host));
        let places = near.into_iter().chain(far);
        let probes = places.filter_map(|place| Some(Probe::new(wires()?, place)));
        Self {
            to: to.name.clone(),
            from,
            home,
            road: Road::Asking(probes.collect()),
            me: me.0,
            secret: me.1,
            returns: false,
            wires,
        }
    }

    /// Строка под звёздами.
    pub fn words(&self) -> String {
        match self.returns {
            true => format!("Возвращаемся в мир «{}»…", self.from),
            false => format!("Летим в мир «{}»…", self.to),
        }
    }

    fn knock(&mut self, at: SocketAddr) -> Option<Landing> {
        let Some(wire) = (self.wires)() else {
            return Some(Landing::Lost(End::Silent));
        };
        let visit = Visit::new(wire, at, self.me.clone());
        self.road = Road::Knocking(visit.with_secret(self.secret));
        None
    }

    /// Не вышло: летим обратно, а не ответил и прежний сервер — рейс окончен. Из дома стучаться обратно незачем.
    fn turn_back(&mut self, end: End) -> Option<Landing> {
        let Some(home) = self.home.filter(|_| !self.returns) else {
            return Some(Landing::Lost(end));
        };
        self.returns = true;
        self.knock(home)
    }

    /// Прошёл шаг.
    pub fn step(&mut self) -> Option<Landing> {
        match &mut self.road {
            Road::Asking(probes) => {
                probes.iter_mut().for_each(Probe::step);
                let is_there = |probe: &Probe| match probe.answer() {
                    // На том же порту мог подняться и другой мир.
                    Answer::Here(found) if found.is_same => {
                        let title = found.about.as_ref().map(|about| about.title.as_str());
                        title
                            .is_some_and(|title| title.starts_with(&self.to))
                            .then_some(found.at)
                    }
                    _ => None,
                };
                if let Some(at) = probes.iter().find_map(is_there) {
                    return self.knock(at);
                }
                let waits = |probe: &Probe| *probe.answer() == Answer::Waiting;
                if probes.iter().any(waits) {
                    return None;
                }
                let is_other =
                    |probe: &Probe| matches!(probe.answer(), Answer::Here(found) if !found.is_same);
                let end = match probes.iter().any(is_other) {
                    true => End::Refused(Refusal::Build),
                    false => End::Silent,
                };
                self.turn_back(end)
            }
            Road::Knocking(visit) => {
                visit.step(Input::default(), Vec::new());
                if let Some(Next::World(bytes)) = visit.due() {
                    let road = std::mem::replace(&mut self.road, Road::Asking(Vec::new()));
                    let Road::Knocking(visit) = road else {
                        return None;
                    };
                    return Some(Landing::World(bytes, visit, !self.returns));
                }
                match visit.status() {
                    Status::Over(end) => self.turn_back(end),
                    _ => None,
                }
            }
        }
    }
}
