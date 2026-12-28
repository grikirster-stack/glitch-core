//! Дела двора, за которые вырастают места за озером (scripts/world/star_echo_yard.gd). Первый результат остаётся
//! навсегда: смена может кончиться, постройку заберут, а цветок вырастят позже.

use super::super::{building::is_fair_neighbor, place, GameWorld, Work};
use crate::{
    catalog::{Machine as Kind, Tile},
    echo::song::Shape,
    worldgen::Cell,
};

/// Что вырастет за дело такой постройки. Прилавок и двери на луче платят иначе: за продажу и за открытую створку.
fn shape_of(kind: Kind) -> Option<Shape> {
    Some(match kind {
        Kind::Rod => Shape::Lake,
        Kind::Bench | Kind::Oven => Shape::Cottage,
        Kind::WormBurrow => Shape::Mountain,
        Kind::Cart => Shape::Bridge,
        Kind::SignalLamp | Kind::Siren | Kind::Guard => Shape::Beacon,
        Kind::Clockwork => Shape::Mill,
        _ => return None,
    })
}

impl GameWorld {
    /// Постройка сделала своё дело: рыбку, доску, пирог, рейс.
    pub(in crate::world) fn credit_deed(&mut self, i: usize) {
        if let Some(shape) = shape_of(self.buildings[i].kind) {
            self.credit(i, shape);
        }
    }

    /// Во дворе впервые сделали дело, за которое вырастет это место.
    pub(in crate::world) fn credit(&mut self, i: usize, shape: Shape) {
        let is_news = !self.echo.song.knows(shape) && self.has_saga();
        if is_news && self.is_yards(i) {
            self.echo.song.remember(shape);
        }
    }

    /// Дело ли это своего двора. У работников и норы есть хозяин, у остальных построек — тот, кто их поставил. С
    /// друзьями история общая: годится постройка любого, но не соседа по ярмарке.
    fn is_yards(&self, i: usize) -> bool {
        let building = &self.buildings[i];
        if building.kept {
            return false;
        }
        let has_owner = matches!(
            building.kind,
            Kind::Rod | Kind::Bench | Kind::Cart | Kind::Guard | Kind::Stall | Kind::WormBurrow
        );
        let owner = self.owner(i).filter(|_| has_owner);
        if self.is_open_to_friends() {
            let is_bots = |uid: i64| is_fair_neighbor(uid);
            return !is_bots(building.builder) && !owner.is_some_and(is_bots);
        }
        let is_own = |uid: i64| uid == 0 || uid == self.uid;
        is_own(building.builder) && (!has_owner || owner.is_some_and(is_own))
    }

    /// Дела, которые двор успел сделать до того, как из озера потянулась лапа. Из общих доходов их не угадать:
    /// рыбку ловят и лапкой, а товар продают из рук.
    pub(super) fn recall_deeds(&mut self) {
        for i in 0..self.buildings.len() {
            if self.has_worked(i) {
                self.credit_deed(i);
            }
        }
        for (door, source) in self.beams.openers().to_vec() {
            self.credit_door(door, source);
        }
    }

    /// Луч этого источника держит дверь открытой.
    pub(in crate::world) fn credit_door(&mut self, door: usize, source: usize) {
        let Cell { x, y } = place(door);
        if Tile(self.cells.tile(x, y)) == Tile::LIGHT_DOOR_OPEN {
            self.credit(source, Shape::Gate);
        }
    }

    /// Осталось ли на постройке хоть одно сделанное дело.
    fn has_worked(&self, i: usize) -> bool {
        match &self.buildings[i].work {
            Work::Place(place) => place.moved > 0,
            Work::Oven(oven) => oven.has_baked(),
            Work::Burrow(home) => home.worm.as_ref().is_some_and(|worm| worm.trips > 0),
            Work::Lamp(color, ..) => *color != 0,
            Work::Siren(siren) => siren.has_sounded(),
            Work::Console(console) => console.has_run_tape(),
            _ => false,
        }
    }
}
