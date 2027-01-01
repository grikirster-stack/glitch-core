//! Сеть «Мур-Глитч» (ADR-041). По ней ходят только кнопки и дела из окон, а мир каждый считает сам: ядро
//! от одинакового ввода даёт одинаковый мир до бита.
//!
//! [`Host`] собирает ход из того, что прислали игроки, и рассылает его. [`Visit`] — друг в этом мире: шлёт
//! свой ввод, получает ходы по порядку, а при входе — снимок. Обоих клиент видит через [`Link`]. Своих часов
//! у сети нет: клиент зовёт её раз в шаг мира, 60 раз в секунду.
//!
//! Дома мир находится сам ([`Search`]). Другу из другого дома нужен код ([`Invite`]), а роутер хозяина должен
//! его впустить ([`Door`]).

#![forbid(unsafe_code)]

extern crate alloc;

mod code;
mod cushion;
mod door;
pub mod ether;
mod host;
mod invite;
mod link;
mod packet;
mod pipe;
mod place;
mod porch;
mod probe;
mod rebuff;
mod report;
mod search;
mod sip;
mod squeeze;
mod visit;
mod wire;

pub use door::{Door, Gate, Passage, Trouble};
pub use host::{Caller, Host, Locks};
pub use invite::Invite;
pub use link::{Link, Next};
pub use packet::{About, Refusal};
pub use place::{Lookup, Place};
pub use probe::{Answer, Probe};
pub use rebuff::Rebuff;
pub use report::{Quota, Reason, Report, Verdict};
pub use search::{Found, Search};
pub use sip::sip;
pub use visit::{End, Status, Visit};
pub use wire::{own_address, spell, Traffic, Udp, Wire};

// `#[derive(State)]` ищет его в корне крейта.
use mur_glitch_core::state;
use std::hash::{BuildHasher, RandomState};
use wire::is_home;

/// По этим портам ищут игру: на одном устройстве миров может быть несколько. У версии на Godot порты
/// другие, и вместе они не мешаются.
pub const PORT: u16 = 24662;
pub const PORTS: u16 = 4;
/// Порт выделенного сервера. Дома находят и его.
pub const SERVER: u16 = 24642;
/// На выделенном мире нет места хозяина: все сорок мест гостевые.
pub const SERVER_SEATS: usize = 40;

/// Сколько котиков помещается в открытый мир вместе с хозяином (`Balance.MP_MAX_PLAYERS`).
pub const SEATS: usize = 4;

/// Номер сборки: отпечаток ядра и сети. С другим номером миры разошлись бы, поэтому и не играем.
pub const BUILD: u32 = match u32::from_str_radix(env!("MUR_BUILD"), 10) {
    Ok(build) => build,
    Err(_) => panic!("build.rs пишет число"),
};

/// Шагов мира в секунде.
const SECOND: u32 = 60;
/// Раз в столько ходов миры сверяются.
const CHECK: u64 = 600;

/// Виды сообщений от хозяина и от гостя.
mod kind {
    pub const TURN: u8 = 0;
    pub const WORLD: u8 = 1;
    /// Мир, в котором для гостя всё начинается заново: его перевели в другой край, или прежний мир сломался.
    pub const LAND: u8 = 2;

    pub const INPUT: u8 = 0;
    pub const DEED: u8 = 1;
    pub const DIGEST: u8 = 2;
    pub const HELLO: u8 = 3;
    /// Жалоба гостя: только серверу, другим гостям её не пересылают.
    pub const REPORT: u8 = 4;
    /// «Вижу новый край»: дальше кнопки и дела — о нём.
    pub const SETTLED: u8 = 5;
    /// «Мой мир сломался, пришли свой»: у хозяина он цел или уже починен.
    pub const LOST: u8 = 6;
}

/// Случайное число без чужих пакетов: им стандартная библиотека солит свои словари.
fn lot() -> u32 {
    RandomState::new().hash_one(()) as u32
}

/// Байты целиком, и ни одного лишнего.
fn read<T: state::State>(mut bytes: &[u8]) -> Option<T> {
    let value = T::read(&mut bytes)?;
    bytes.is_empty().then_some(value)
}

fn write<T: state::State>(value: &T) -> Vec<u8> {
    let mut out = Vec::new();
    value.write(&mut out);
    out
}
