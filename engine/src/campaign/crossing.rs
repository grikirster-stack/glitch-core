//! Переход через трещину (scripts/campaign/flight_crossing.gd): мост на двух опорах или фонари на поворотах
//! тёмного хода.

use super::device::{Device, Hands};
use crate::{state::State, worldgen::Cell};
use alloc::{format, string::String, vec::Vec};

pub(super) const BRIDGE: [&str; 4] = [
    "Левая опора  →",
    "Правая опора  →",
    "Поменять балки местами",
    "Проверить мост",
];
pub(super) const TUNNEL: [&str; 4] = [
    "←  Назад",
    "Вперёд  →",
    "Поставить / убрать фонарь",
    "Проверить",
];

/// Ходы с поворотами, по клеткам.
const NEAR: [(i32, i32); 9] = [
    (0, 1),
    (1, 1),
    (2, 1),
    (3, 1),
    (3, 2),
    (3, 3),
    (4, 3),
    (5, 3),
    (6, 3),
];
const FAR: [(i32, i32); 11] = [
    (0, 3),
    (1, 3),
    (1, 2),
    (1, 1),
    (2, 1),
    (3, 1),
    (4, 1),
    (5, 1),
    (5, 2),
    (5, 3),
    (5, 4),
];

/// На каких столбиках стоят опоры и поменяли ли балки местами.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Bridge {
    pub left: u8,
    pub right: u8,
    pub swapped: bool,
}

/// На каком повороте сейчас стоим и где уже фонари, в порядке, как их ставили.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Tunnel {
    pub at: usize,
    pub lamps: Vec<usize>,
}

impl Default for Tunnel {
    fn default() -> Self {
        Self {
            at: 1,
            lamps: Vec::new(),
        }
    }
}

impl Tunnel {
    /// Все ли фонари на поворотах этого хода.
    pub(crate) fn fits(&self, device: Device) -> bool {
        let last = lane(device).len() - 2;
        let mut places = self.lamps.iter().chain([&self.at]);
        places.all(|place| (1..=last).contains(place))
    }
}

pub fn bridge(hands: &Hands) -> Bridge {
    match hands {
        Hands::Bridge(bridge) => *bridge,
        _ => Bridge::default(),
    }
}

pub fn tunnel(hands: &Hands) -> Tunnel {
    match hands {
        Hands::Tunnel(tunnel) => tunnel.clone(),
        _ => Tunnel::default(),
    }
}

pub fn lane(device: Device) -> Vec<Cell> {
    let lane = match device {
        Device::TunnelFar => &FAR[..],
        _ => &NEAR[..],
    };
    lane.iter().map(|&(x, y)| Cell { x, y }).collect()
}

/// До какой клетки хода достаёт свет: за угол без фонаря он не заворачивает.
pub fn lit(lane: &[Cell], lamps: &[usize]) -> usize {
    let is_corner = |&i: &usize| {
        let (before, here, after) = (lane[i - 1], lane[i], lane[i + 1]);
        (here.x - before.x, here.y - before.y) != (after.x - here.x, after.y - here.y)
    };
    let last = lane.len() - 1;
    let mut dark = (1..last).filter(is_corner).filter(|i| !lamps.contains(i));
    dark.next().unwrap_or(last)
}

pub(super) fn readout(hands: &Hands, device: Device) -> String {
    if matches!(device, Device::Tunnel | Device::TunnelFar) {
        return "Свет идёт только прямо. Поставь фонарь на каждом повороте — и светлая дорожка дойдёт до конца. Белое колечко — где ты сейчас.".into();
    }
    let (left, right) = if bridge(hands).swapped {
        (4, 2)
    } else {
        (2, 4)
    };
    format!("Серый столбик — крепкий камень, штрихи — рыхлая земля. Голубые опоры должны стоять на камне, а жёлтые балки — доставать до них. Слева балка в {left} шага, справа — в {right}.")
}

pub(super) fn press(hands: &mut Hands, device: Device, button: usize) -> Result<bool, String> {
    match device {
        Device::Tunnel | Device::TunnelFar => light(hands, device, button),
        _ => build(hands, device, button),
    }
}

fn build(hands: &mut Hands, device: Device, button: usize) -> Result<bool, String> {
    let mut bridge = bridge(hands);
    match button {
        0 => bridge.left = (bridge.left + 1) % 4,
        1 => bridge.right = (bridge.right + 1) % 4,
        2 => bridge.swapped = !bridge.swapped,
        _ => {
            let is_far = device == Device::DeckFar;
            let (left, right) = if is_far { (3, 2) } else { (1, 0) };
            let steady = Bridge {
                left,
                right,
                swapped: is_far,
            };
            if bridge == steady {
                return Ok(true);
            }
            return Err("Мост шатается. Каждая опора должна стоять на сером столбике, и до неё должна доставать балка.".into());
        }
    }
    *hands = Hands::Bridge(bridge);
    Ok(false)
}

fn light(hands: &mut Hands, device: Device, button: usize) -> Result<bool, String> {
    let lane = lane(device);
    let mut tunnel = tunnel(hands);
    // Концы хода светлые и так.
    let corners = lane.len() - 2;
    let stock = if device == Device::TunnelFar { 3 } else { 2 };
    let mut answer = Ok(false);
    match button {
        0 => tunnel.at = (tunnel.at + corners - 2) % corners + 1,
        1 => tunnel.at = tunnel.at % corners + 1,
        2 => match tunnel.lamps.iter().position(|&lamp| lamp == tunnel.at) {
            Some(i) => drop(tunnel.lamps.remove(i)),
            None if tunnel.lamps.len() < stock => tunnel.lamps.push(tunnel.at),
            None => answer = Err("Фонари кончились. Убери один и поставь его на повороте.".into()),
        },
        _ if lit(&lane, &tunnel.lamps) + 1 == lane.len() => return Ok(true),
        _ => {
            answer = Err("Дальше темно. Поставь фонарь там, где кончается светлая дорожка.".into());
        }
    }
    *hands = Hands::Tunnel(tunnel);
    answer
}
