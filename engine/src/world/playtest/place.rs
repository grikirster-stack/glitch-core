//! Где котик: улица, двор у дерева, дом, пещера, небо.

use super::{
    super::{GameWorld, Port},
    Record,
};
use crate::{
    body::cell_of,
    terrain::{Biome, WIDTH},
    worldgen::{yard, STREET},
    yard::visible,
};
use alloc::{format, string::String};

/// Мимоходом заглянуть — ещё не место: столько секунд он должен там пробыть.
const SETTLE: i64 = 5;
/// Деревня кончается не у самых крайних домов: столько клеток в стороны, вверх и вниз — ещё она.
const PAD: i32 = 4;
const UP: i32 = 25;
const DOWN: i32 = 3;
/// Глубже этого — уже пещера, а выше — небо, клетки от травы.
const CAVE: i32 = 6;
const SKY: i32 = -14;

impl GameWorld {
    /// Как зовётся этот край или звезда: «Снег», «звезда «Мур-ви-лу»».
    pub(super) fn harbour_words(&self) -> String {
        let port = self.harbour();
        let name = self.port_name(port);
        match port.land() {
            Some(_) => name,
            None => format!("звезда «{name}»"),
        }
    }

    /// Где сейчас котик и на сколько клеток он под травой. Глубину знает только пещера.
    pub(super) fn whereabouts(&self) -> (String, Option<i32>) {
        if self.is_story() {
            return ("глава".into(), None);
        }
        if self.hero.indoors {
            return ("в доме".into(), None);
        }
        // Звезда берёт землю у одного из краёв, но это не он.
        let is_home = self.harbour() == Port::Land(Biome::Meadow);
        let (x, y) = cell_of(self.hero.position);
        let column = x.clamp(0, WIDTH as i32 - 1) as usize;
        let depth = y - i32::from(self.land.surface[column]);
        let in_village = self.land.village.as_ref().is_some_and(|village| {
            let (x, y) = (x - village.cell.x, y - village.cell.y);
            (STREET.0 - PAD..=STREET.1 + PAD).contains(&x) && (-UP..=DOWN).contains(&y)
        });
        let in_yard = || visible(self) && yard::area(self.land.camp).contains(x, y);
        let place = match depth {
            _ if in_village && is_home => "Мурград",
            _ if in_village => "деревня",
            _ if in_yard() => "двор у Большого дерева",
            depth if depth > CAVE => "пещера",
            depth if depth < SKY => "небо",
            _ if is_home => "луг",
            _ => "на поверхности",
        };
        let depth = Some(depth).filter(|_| place == "пещера");
        if is_home {
            (place.into(), depth)
        } else {
            (format!("{} · {place}", self.harbour_words()), depth)
        }
    }
}

/// Место, где котик задержался.
#[derive(Clone, Debug, Default)]
pub(super) struct Stay {
    pub place: String,
    /// Куда он зашёл теперь и сколько он там секунд.
    next: String,
    seconds: i64,
}

impl Stay {
    /// Ещё секунда здесь. `true` — он перешёл сюда.
    fn watch(&mut self, place: &str) -> bool {
        if self.place.is_empty() {
            self.place = place.into();
        }
        if self.next != place {
            (self.next, self.seconds) = (place.into(), 0);
        }
        self.seconds += 1;
        let is_moved = self.place != place && self.seconds >= SETTLE;
        if is_moved {
            self.place = place.into();
        }
        is_moved
    }
}

impl Record {
    pub(super) fn watch_place(&mut self, world: &GameWorld) {
        let (place, depth) = world.whereabouts();
        self.deepest = self.deepest.max(depth.unwrap_or(0));
        if self.stay.watch(&place) {
            let depth = depth.map(|depth| format!(" (глубина {depth})"));
            self.say(&format!("→ {place}{}", depth.unwrap_or_default()));
        }
        self.places.add(&self.stay.place, 1);
    }
}
