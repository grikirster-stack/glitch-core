//! Чего не хватает двору котика и что в нём поправить: об этом спрашивает карточка «Сейчас»
//! (`FarmGoal._needs`, `_free_rod`, `_school_step` и `_shop_step` из scripts/world/farm_goal.gd).

use super::{Cell, GameWorld, Job, Rod, Trade, Workplace};
use crate::{
    body::center,
    catalog::{
        balance::{FISH_MIN, FISH_RESTOCK, WORKER_SKILL_PRICE},
        Item,
    },
    math::Vec2,
    state::State,
    world::fish::Water,
};
use alloc::vec::Vec;

/// Чего не хватает.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub(in crate::world) enum Lack {
    /// Сундука у рабочего места: складывать некуда.
    Chest,
    /// Копилки: нечем платить работнику.
    Pail,
    /// Мальков в своём пруду: сама рыба там не заведётся.
    Fry,
}

#[derive(Clone, Copy, Debug)]
pub(in crate::world) struct Need {
    pub lack: Lack,
    /// Номер рабочего места, которое ждёт.
    pub place: usize,
    /// Работник там уже есть.
    pub is_hired: bool,
}

impl GameWorld {
    fn own_places(&self) -> impl Iterator<Item = (usize, &Workplace)> {
        self.places()
            .filter(|(_, place)| place.owner == Some(self.uid))
    }

    /// Чего двору не хватает: сперва там, где без этого стоит работник, потом копилки, потом свободным
    /// местам. `is_led` — вела ли карточка к пруду у удочки в этой клетке: тогда поведёт и за второй
    /// рыбкой.
    pub(in crate::world) fn farm_needs(&self, is_led: impl Fn(Cell) -> bool) -> Vec<Need> {
        let mut needs = Vec::new();
        let mut ponds = Vec::new();
        for (i, place) in self.own_places() {
            let cell = self.buildings[i].cell;
            // Сундук с замочком открывают, а не ставят второй.
            let has_store = || !self.own_chests(i).is_empty() || self.has_locked_chest(i);
            let lack = match &place.job {
                Job::Basket(_) | Job::Bench(_) | Job::Lumber(_) if !has_store() => Lack::Chest,
                // Две удочки у одного пруда — дело одно.
                Job::Rod(rod)
                    if !ponds.contains(&rod.pond) && self.is_pond_bare(rod, cell, is_led(cell)) =>
                {
                    ponds.push(rod.pond);
                    Lack::Fry
                }
                _ => continue,
            };
            needs.push(Need {
                lack,
                place: i,
                is_hired: place.worker.is_some(),
            });
        }
        let hired = self.own_places().find(|(_, place)| place.worker.is_some());
        let has_pail = self.pails(Some(self.uid)).next().is_some();
        if let Some((place, _)) = hired.filter(|_| !has_pail) {
            needs.push(Need {
                lack: Lack::Pail,
                place,
                is_hired: true,
            });
        }
        needs.sort_by_key(|need| !need.is_hired);
        needs
    }

    /// Ждёт ли мальков свой пруд у этой удочки. Дикое озеро заселяют не котики.
    fn is_pond_bare(&self, rod: &Rod, Cell { x, y }: Cell, is_led: bool) -> bool {
        let few = if is_led { FISH_MIN as i32 } else { 1 };
        let water = Cell {
            x: x + rod.water.0,
            y: y + rod.water.1,
        };
        let is_bare = rod.has_pond() && rod.fish < few;
        is_bare && self.lake_at(water, 0).is_none() && !self.is_pond_locked(rod)
    }

    fn is_pond_locked(&self, rod: &Rod) -> bool {
        let is_its = |water: &&Water| Some(water.cell) == rod.pond;
        let pond = self.waters.list.iter().find(is_its);
        pond.is_some_and(|pond| self.pond_keeper(pond, Some(self.uid)).is_some())
    }

    /// Своя свободная удочка у другой воды, где клюёт, — ближайшая к этой.
    pub(in crate::world) fn rod_for_fry(&self, i: usize) -> Option<usize> {
        let (pond, here) = (self.rod(i)?.pond, self.buildings[i].cell);
        let bites = |&(_, place): &(usize, &Workplace)| match &place.job {
            Job::Rod(rod) => {
                let other = rod.pond != pond && rod.fish >= FISH_MIN as i32;
                other && place.worker.is_none() && !self.is_pond_locked(rod)
            }
            _ => false,
        };
        let away = |&(n, _): &(usize, &Workplace)| {
            let Cell { x, y } = self.buildings[n].cell;
            (x - here.x).pow(2) + (y - here.y).pow(2)
        };
        let rods = self.own_places().filter(bites);
        rods.min_by_key(away).map(|(n, _)| n)
    }

    /// Есть ли в копилке или в кошельке рыбки, которых выпускают у этой удочки.
    pub(in crate::world) fn has_fry(&self, i: usize) -> bool {
        let mut pails = self.pails(Some(self.uid));
        let stocked =
            self.linked_pail(i).is_some() && pails.any(|(_, pail)| pail.fish >= FISH_RESTOCK);
        stocked
            || self
                .purse
                .fish
                .is_none_or(|fish| fish >= FISH_RESTOCK.into())
    }

    /// Кого учить первым и за сколько рыбок, если их в копилках уже хватает и на рассвет. `None` — и
    /// тогда, когда кто-то уже учён: дорогу хозяин знает.
    pub(in crate::world) fn first_lesson(&self) -> Option<(&'static str, i32)> {
        let worker = self.pupil().filter(|_| !self.has_taught())?;
        let price = WORKER_SKILL_PRICE[usize::from(worker.stars)];
        let need = price + self.wages(Some(self.uid));
        (self.treasury(Some(self.uid)) >= need).then(|| (worker.nick(), price))
    }

    /// Прилавок котика, который торгует, и ящик с урожаем, до которого он не достаёт.
    pub(in crate::world) fn open_shop(&self) -> Option<(usize, Option<usize>)> {
        let trades = |&(i, _): &(usize, &Workplace)| {
            let stall = self.stall(i);
            stall.is_some_and(|stall| stall.trade != Trade::Spare)
        };
        let shops = self.own_places().filter(trades).map(|(i, _)| i);
        let first = shops.min_by_key(|&i| {
            let Cell { x, y } = self.buildings[i].cell;
            (x, y)
        })?;
        Some((first, self.far_harvest(first)))
    }

    /// Поставил ли котик хоть одну такую постройку.
    pub(in crate::world) fn has_built(&self, item: Item) -> bool {
        let mut built = self.buildings.iter().enumerate();
        built.any(|(i, building)| self.is_mine(i) && building.kind.item() == Some(item))
    }

    /// Где ближайшее к точке свободное место котика.
    pub(in crate::world) fn vacancy(&self, at: Vec2) -> Option<Vec2> {
        let is_free =
            |(_, place): &(usize, &Workplace)| place.worker.is_none() && place.is_hiring();
        let places = self.own_places().filter(is_free).map(|(i, _)| {
            let Cell { x, y } = self.buildings[i].cell;
            center((x, y))
        });
        places.min_by(|a, b| a.distance_to(at).total_cmp(&b.distance_to(at)))
    }
}
