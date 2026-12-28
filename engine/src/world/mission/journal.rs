//! Путевой журнал — запись мира, к которой приписана глава: этап, что сделано и что стоит на приборах
//! (`FirstFlight._checkpoint`, `_story`, `_read_story`).

use super::{Mission, Stop};
use crate::{
    campaign::{
        chart::Walk,
        crossing::{Bridge, Tunnel},
        scope::Sight,
        Cargo, Chapter, Device, Dial, Hands, Station,
    },
    godot::{Dictionary, Variant},
    math::Vec2,
    world::{GameWorld, Pace},
    worldgen::Cell,
};
use alloc::{string::String, vec::Vec};

/// Точки пути округляют до стольких пикселей.
const GRID: f64 = 8.0;

/// Глава из файла мира.
pub(in crate::world) struct Log {
    chapter: Chapter,
    stage: usize,
    deaths: i64,
    /// Сколько секунд она уже идёт.
    elapsed: f64,
    post: Variant,
}

impl Log {
    /// Забрать главу из записи мира. `None` — это обычная игра.
    pub fn take(file: &mut Variant) -> Option<Self> {
        let id = file.take("chapter");
        let chapter = Chapter::ALL
            .into_iter()
            .find(|chapter| Some(chapter.id()) == id.as_str());
        let log = chapter.map(|chapter| Self {
            chapter,
            stage: usize::try_from(file.int("episode", 0)).unwrap_or(0),
            deaths: file.int("deaths", 0),
            elapsed: file.float("elapsed", 0.0),
            post: file.take("post"),
        });
        for key in ["chapter", "episode", "deaths", "elapsed", "post"] {
            file.set_or_drop(key, None::<i64>);
        }
        log
    }
}

impl Stop {
    fn name(self) -> &'static str {
        match self {
            Self::Station(station) => station.name(),
            Self::Crate => "@cargo",
            Self::Sled => "@sled",
        }
    }

    fn from_name(name: &str) -> Option<Self> {
        match name {
            "@cargo" => Some(Self::Crate),
            "@sled" => Some(Self::Sled),
            name => Station::from_name(name).map(Self::Station),
        }
    }
}

impl Mission {
    /// Приписать главу к записи мира. `now` — секунды с начала игры, `deaths` — сколько раз котик погиб.
    pub(in crate::world) fn save(&self, file: &mut Variant, now: f64, deaths: i64) {
        let found = self.found.iter().map(|station| station.name());
        let dials = self.dials.iter();
        let dials = dials.map(|(stop, dial)| (stop.name().into(), save_dial(dial)));
        let party = self.party.iter();
        let party = party.map(|&at| (at * (1.0 / GRID)).rounded() * GRID);
        let mut post = Variant::Dictionary(Dictionary::default());
        post.set("f", list(found));
        post.set("c", Variant::Dictionary(Dictionary(dials.collect())));
        post.set("r", self.presses);
        post.set("k", self.cargo.id());
        post.set("p", list(party));
        post.set("b", self.braked);
        post.set("w", self.raids as i64);
        post.set("again", self.again);
        file.set("chapter", self.chapter.id());
        file.set("episode", self.stage as i64);
        file.set("deaths", deaths);
        file.set("elapsed", now - self.began);
        file.set("post", post);
    }
}

impl GameWorld {
    /// Продолжить главу из журнала. Мир уже такой, каким его оставили.
    pub(in crate::world) fn resume_chapter(&mut self, log: Log) {
        let Log { chapter, post, .. } = log;
        let cargo = Cargo::from_id(post.text("k", ""));
        let mut mission = Mission::new(chapter, &self.land, cargo, post.flag("again", false));
        let found = post.list("f").iter().filter_map(Variant::as_str);
        mission.found = found.filter_map(Station::from_name).collect();
        mission.presses = u32::try_from(post.int("r", 0)).unwrap_or(0);
        mission.party = post.list("p").iter().filter_map(point).collect();
        mission.braked = post.flag("b", true);
        mission.raids = usize::try_from(post.int("w", 0)).unwrap_or(0);
        let dials = post.get("c").and_then(Variant::as_dictionary);
        let dials = dials.into_iter().flat_map(|dials| &dials.0);
        let dials = dials.filter_map(|(name, dial)| {
            let stop = Stop::from_name(name.as_str()?)?;
            Some((stop, read_dial(mission.device(stop), dial)))
        });
        mission.dials = dials.collect();
        mission.began = self.clock.seconds - log.elapsed;
        self.deaths = log.deaths;
        self.clock.pace = Pace::Story;
        // Между последним делом и проверкой задач может успеть записаться
        // журнал. Не завершаем главу при чтении, пока игра не открыла
        // кошелёк и звёзды игрока. Задачи проверит первый шаг главы.
        let episodes = chapter.book().episodes;
        mission.stage = log.stage.min(episodes.len() - 1);
        let line = episodes[mission.stage].line;
        self.mission = Some(mission);
        self.cast_villagers();
        self.tell_all(line);
        self.tell_all("Продолжаем с того места, где остановились.");
    }
}

fn list<T: Into<Variant>>(items: impl Iterator<Item = T>) -> Variant {
    items.map(Into::into).collect()
}

fn point(saved: &Variant) -> Option<Vec2> {
    match *saved {
        Variant::Vector2([x, y]) => Some(Vec2 { x, y }),
        _ => None,
    }
}

fn save_dial(dial: &Dial) -> Variant {
    let mut file = Variant::Dictionary(Dictionary::default());
    match &dial.hands {
        Hands::Plain => {}
        Hands::Marks(marks) => file.set("n", *marks),
        Hands::Tape(tape) => {
            let signs = tape.iter().map(|&long| if long { 'l' } else { 's' });
            file.set("tape", signs.collect::<String>().as_str());
        }
        Hands::Walk(walk) => {
            file.set("p", walk.at);
            file.set("boxes", list(walk.boxes.iter().copied()));
            file.set("flags", walk.flags);
        }
        Hands::Scope(sight) => {
            let (x, y) = sight.at;
            file.set("p", Variant::Vector2i([x.into(), y.into()]));
            file.set("world", sight.land);
            file.set("zoom", sight.zoom);
        }
        Hands::Bridge(bridge) => {
            file.set("a", bridge.left);
            file.set("z", bridge.right);
            file.set("swap", bridge.swapped);
        }
        Hands::Tunnel(tunnel) => {
            file.set("at", tunnel.at as i64);
            file.set("lamps", list(tunnel.lamps.iter().map(|&lamp| lamp as i64)));
        }
    }
    if !dial.note.is_empty() {
        file.set("note", dial.note.as_str());
    }
    file
}

/// Прибор из записи. Чего он не знает, то как у нетронутого.
fn read_dial(device: Device, saved: &Variant) -> Dial {
    let cell = |saved: &Variant| match *saved {
        Variant::Vector2i([x, y]) => Some(Cell { x, y }),
        _ => None,
    };
    let small = |key, most: u8| saved.int(key, 0).clamp(0, most.into()) as u8;
    let hands = match device {
        Device::Bearing | Device::Trail | Device::Stow => {
            let boxes = saved.list("boxes").iter().filter_map(cell).collect();
            let walk = saved.get("p").and_then(cell).map(|at| Walk {
                at,
                boxes,
                flags: small("flags", 3),
            });
            walk.filter(|walk| walk.fits(device)).map(Hands::Walk)
        }
        Device::Scope => {
            let Cell { x, y } = saved.get("p").and_then(cell).unwrap_or(Cell { x: 0, y: 0 });
            Some(Hands::Scope(Sight {
                land: small("world", 2),
                at: (x.clamp(-5, 5) as i8, y.clamp(-3, 3) as i8),
                zoom: small("zoom", 2),
            }))
        }
        Device::Deck | Device::DeckFar => Some(Hands::Bridge(Bridge {
            left: small("a", 3),
            right: small("z", 3),
            swapped: saved.flag("swap", false),
        })),
        Device::Tunnel | Device::TunnelFar => {
            let place = |saved: &Variant| usize::try_from(saved.as_int()?).ok();
            let lamps: Vec<usize> = saved.list("lamps").iter().filter_map(place).collect();
            let at = saved.get("at").and_then(place).unwrap_or(1);
            let tunnel = Tunnel { at, lamps };
            tunnel.fits(device).then_some(Hands::Tunnel(tunnel))
        }
        Device::Signal | Device::Observe => {
            let signs = saved.text("tape", "").chars().take(3);
            Some(Hands::Tape(signs.map(|sign| sign == 'l').collect()))
        }
        _ => saved.get("n").map(|_| Hands::Marks(small("n", 15))),
    };
    Dial {
        hands: hands.unwrap_or_default(),
        note: saved.text("note", "").into(),
    }
}
