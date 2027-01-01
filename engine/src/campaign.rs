//! Кампания «Первый рейс Мурграда»: шесть глав, их станции и приборы на них (scripts/campaign). Как глава идёт в
//! мире, решает [`crate::world::Mission`]. Шестая, «Стук из-под снега», есть только здесь: в Godot глав пять.

pub mod book;
pub mod chart;
pub mod comic;
pub mod crossing;
pub mod device;
pub mod picture;
pub mod poke;
pub mod props;
pub mod scenery;
pub mod scope;
pub(crate) mod sketch;
mod things;

pub use book::{Book, Episode, Spot};
pub use device::{Device, Dial, Hands};

use crate::state::State;
use alloc::string::String;

/// Трое из «Снега» в том порядке, в каком идут за котиком: Уголёк, Ива и Тиша.
pub const TRIO: [Station; 3] = [Station::Ember, Station::Iva, Station::Tisha];
/// Мир кампании: базы глав стоят на его рельефе.
pub const SEED: i64 = 31337;

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd, State)]
pub enum Chapter {
    Postcard,
    Radio,
    Cargo,
    Launch,
    Snow,
    Mine,
}

impl Chapter {
    pub const ALL: [Self; 6] = [
        Self::Postcard,
        Self::Radio,
        Self::Cargo,
        Self::Launch,
        Self::Snow,
        Self::Mine,
    ];

    /// Имя главы в профиле: по нему игра помнит, что пройдено.
    pub fn id(self) -> &'static str {
        match self {
            Self::Postcard => "postcard",
            Self::Radio => "post_radio",
            Self::Cargo => "post_cargo",
            Self::Launch => "post_launch",
            Self::Snow => "post_snow",
            Self::Mine => "post_mine",
        }
    }

    /// Номер, каким главу называют игроку.
    pub fn number(self) -> usize {
        self as usize + 1
    }

    pub fn next(self) -> Option<Self> {
        Self::ALL.get(self.number()).copied()
    }

    /// Первая глава открыта всегда, остальные — после предыдущей.
    pub fn is_open(self, done: &[String]) -> bool {
        let before = (self as usize).checked_sub(1).map(|i| Self::ALL[i].id());
        before.is_none_or(|before| done.iter().any(|id| id == before))
    }

    pub fn book(self) -> &'static Book {
        Book::of(self)
    }
}

/// Третий ящик котолёта: чем котик перейдёт трещину в «Снегу».
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Cargo {
    /// Складной мост.
    #[default]
    Bridge,
    /// Фонари.
    Light,
}

impl Cargo {
    pub fn id(self) -> &'static str {
        match self {
            Self::Bridge => "bridge",
            Self::Light => "light",
        }
    }

    /// Набор из профиля. Незнакомый — мост.
    pub fn from_id(id: &str) -> Self {
        match id {
            "light" => Self::Light,
            _ => Self::Bridge,
        }
    }
}

/// Станция на пути рейса.
#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd, State)]
pub enum Station {
    Table,
    Shutter,
    Puddle,
    Roof,
    Creek,
    Vine,
    Loft,
    Card,
    Scope,
    Ryzh,
    Probe,
    Eaves,
    Workshop,
    Glass,
    Forge,
    Receive,
    Call,
    Crew,
    Fault,
    Manifest,
    Order,
    Sled,
    Timber,
    Bridge,
    Drain,
    Gate,
    Coal,
    Tracks,
    Lens,
    Unload,
    Kit,
    Hull,
    Shield,
    West,
    East,
    Defend,
    Trial,
    Arcs,
    Fuel,
    Land,
    Crate,
    Prints,
    Iva,
    Pipe,
    Tisha,
    Cross1,
    Cross2,
    Ember,
    Home,
    Stove,
    Stair,
    Ridge,
    Beacon,
    Reply,
    Wake,
    Hark,
    Drift,
    Lid,
    Rope,
    Cage,
    Depth,
    Torch,
    Wick,
    Rubble,
    Wall,
    Rise,
    Bell,
}

impl Station {
    /// Кто из троих котиков ждёт у станции шестой главы: она тот же Тиша, та же Ива и тот же Уголёк.
    pub fn actor(self) -> Self {
        match self {
            Self::Wake => Self::Tisha,
            Self::Lid => Self::Iva,
            Self::Bell => Self::Ember,
            own => own,
        }
    }

    /// Имя, под которым станцию помнит путевой журнал.
    pub fn name(self) -> &'static str {
        match self {
            Self::Table => "table",
            Self::Shutter => "shutter",
            Self::Puddle => "puddle",
            Self::Roof => "roof",
            Self::Creek => "creek",
            Self::Vine => "vine",
            Self::Loft => "loft",
            Self::Card => "card",
            Self::Scope => "scope",
            Self::Ryzh => "ryzh",
            Self::Probe => "probe",
            Self::Eaves => "eaves",
            Self::Workshop => "workshop",
            Self::Glass => "glass",
            Self::Forge => "forge",
            Self::Receive => "receive",
            Self::Call => "call",
            Self::Crew => "crew",
            Self::Fault => "fault",
            Self::Manifest => "manifest",
            Self::Order => "order",
            Self::Sled => "sled",
            Self::Timber => "timber",
            Self::Bridge => "bridge",
            Self::Drain => "drain",
            Self::Gate => "gate",
            Self::Coal => "coal",
            Self::Tracks => "tracks",
            Self::Lens => "lens",
            Self::Unload => "unload",
            Self::Kit => "kit",
            Self::Hull => "hull",
            Self::Shield => "shield",
            Self::West => "west",
            Self::East => "east",
            Self::Defend => "defend",
            Self::Trial => "trial",
            Self::Arcs => "arcs",
            Self::Fuel => "fuel",
            Self::Land => "land",
            Self::Crate => "crate",
            Self::Prints => "prints",
            Self::Iva => "iva",
            Self::Pipe => "pipe",
            Self::Tisha => "tisha",
            Self::Cross1 => "cross1",
            Self::Cross2 => "cross2",
            Self::Ember => "ember",
            Self::Home => "home",
            Self::Stove => "stove",
            Self::Stair => "stair",
            Self::Ridge => "ridge",
            Self::Beacon => "beacon",
            Self::Reply => "reply",
            Self::Wake => "wake",
            Self::Hark => "hark",
            Self::Drift => "drift",
            Self::Lid => "lid",
            Self::Rope => "rope",
            Self::Cage => "cage",
            Self::Depth => "depth",
            Self::Torch => "torch",
            Self::Wick => "wick",
            Self::Rubble => "rubble",
            Self::Wall => "wall",
            Self::Rise => "rise",
            Self::Bell => "bell",
        }
    }

    pub fn from_name(name: &str) -> Option<Self> {
        let mut spots = Chapter::ALL
            .into_iter()
            .flat_map(|chapter| chapter.book().spots);
        let spot = spots.find(|spot| spot.station.name() == name);
        spot.map(|spot| spot.station)
    }
}
