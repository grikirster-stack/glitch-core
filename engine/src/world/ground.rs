//! Мир под лапами героя: постройки, лианы, уступы домов и гондолы.

use super::{Cabin, GameWorld, Input, STEP};
use crate::{
    body::{Space, Walker},
    flora::{self, Fir},
    hero::{self, Ground},
    houses::Ledges,
    math::Vec2,
    room::Room,
    worldgen::{yard, Cell, Liana, Place, PlantKind},
};
use alloc::vec::Vec;

impl GameWorld {
    /// Кнопка полёта на телефоне. Вернёт true, если котик взлетел или сложил лапки.
    pub fn set_flying(&mut self, on: bool) -> bool {
        let allowed = self.is_workshop()
            && !self.hero.is_dead()
            && self.hero.nap.is_none()
            && self.hero.ride.is_none()
            && !self.hero.indoors;
        self.hero.set_flying(on && allowed)
    }

    /// Клетки мира для тех, кто по ним ходит.
    pub fn space(&self) -> Space<'_> {
        Space {
            catalog: &self.catalog,
            tiles: self.cells.tiles(),
        }
    }

    /// Стоит ли в клетке постройка или вода, хотя бы плёнкой на полу: на месте этой клетки котик не
    /// окажется, откуда бы его ни вынули.
    pub fn is_occupied(&self, x: i32, y: i32) -> bool {
        self.building_at(Cell { x, y }).is_some() || self.cells.water_at(x, y) > 0
    }

    /// Ход котика. Рекорды лыжника считает табло.
    pub(super) fn walk(&mut self, input: Input) {
        self.hold_potion();
        self.hero.recover(&self.traits, STEP);
        let alive = !self.hero.is_dead();
        if alive {
            self.gifts.step();
            self.tire(input.keys.sprint);
            self.tick_rent(STEP);
        }
        let mut hero = self.hero;
        self.stride(&mut hero, &input);
        let falls_in = self.hero.ride.is_none() && hero.ride.is_some();
        self.hero = hero;
        if falls_in {
            self.sit_down();
        }
        self.check_life();
        if alive {
            self.score();
            let runs = input.keys.sprint && !self.traits.exhausted;
            self.hero.rustle(runs, STEP);
            self.hear_steps(runs);
            self.step_on_cube();
        }
    }

    /// Стоит ли над лагерем Большое дерево.
    pub fn yard_stands(&self) -> bool {
        yard::stands(self.land.camp, self.land.biome, |x, y| {
            self.cells.tile(x, y)
        })
    }

    /// Видимые куски лианы по её номеру: сдвиг от верха и длина (`World.liana_runs`). Без своего
    /// дерева лианы нет. Последняя в списке висит у ствола Большого дерева.
    pub fn liana_runs(&self, number: usize) -> Vec<(i32, i32)> {
        let liana = &self.land.lianas[number];
        let held = match liana.anchor {
            Some(tree) => self.plants.get(tree).is_some_and(|tree| tree.alive),
            None => number + 1 < self.land.lianas.len() || self.yard_stands(),
        };
        if held {
            flora::runs(&self.cells, liana)
        } else {
            Vec::new()
        }
    }
}

impl Ground for GameWorld {
    fn is_workshop(&self) -> bool {
        GameWorld::is_workshop(self)
    }

    fn is_occupied(&self, x: i32, y: i32) -> bool {
        GameWorld::is_occupied(self, x, y)
    }

    /// Под Большим деревом лежит листва (`World.yard_soft`), а улица Мурграда в пещере и нора
    /// разведчика выстланы мхом (`village_soft`). Мох проверяют первым, как в Godot.
    fn softness(&self, x: i32, y: i32) -> Option<hero::Soft> {
        /// Крона от ствола и слой листвы под настилом лагеря, клеток.
        const CROWN: i32 = 17;
        const LEAVES: i32 = 2;
        const STREET: i32 = 52;
        let land = &self.land;
        let mission = self.mission.as_ref();
        if mission.is_some_and(|mission| mission.is_shaft_snow(x, y)) {
            return Some(hero::Soft::Drift);
        }
        let mossy = land.village.as_ref().is_some_and(|village| {
            let street = village.place == Place::Deep && y == village.cell.y;
            village.burrow.contains(x, y) || street && (x - village.cell.x).abs() <= STREET
        });
        let ground = usize::try_from(x).ok().and_then(|x| land.surface.get(x));
        let shaded = (x - land.camp.x).abs() <= CROWN
            && ground.is_some_and(|&ground| y <= i32::from(ground) + LEAVES);
        if mossy {
            Some(hero::Soft::Moss)
        } else {
            (shaded && self.yard_stands()).then_some(hero::Soft::Leaves)
        }
    }

    /// Лужа у лагеря — корытце между двумя вещами: без этого котик, который идёт сам, остался бы в ней.
    fn wades(&self) -> bool {
        !self.bell_only
    }

    /// Дома котолёт садится на батут у лагеря: ровного места под открытым небом рядом больше нет. Прыгнешь у дверцы —
    /// и улетишь выше домика, а раскачаешься — разобьёшься за двором. Поэтому под котолётом резина не пружинит.
    fn is_pressed(&self, x: i32, y: i32) -> bool {
        let rocket = self.voyage.rocket.as_ref().filter(|_| !self.bell_only);
        rocket.is_some_and(|rocket| {
            let Cell { x: middle, y: over } = rocket.cell;
            (x - middle).abs() <= 1 && y == over + 1
        })
    }

    /// Лианы не перекрываются, в клетке бывает только одна.
    fn has_liana(&self, x: i32, y: i32) -> bool {
        let row = |liana: &Liana| y - liana.top.y;
        let covers = |liana: &Liana| liana.top.x == x && (0..liana.len).contains(&row(liana));
        let lianas = &self.land.lianas;
        lianas.iter().position(covers).is_some_and(|number| {
            let mut runs = self.liana_runs(number).into_iter();
            runs.any(|(from, len)| (from..from + len).contains(&row(&lianas[number])))
        })
    }

    fn firs(&self, x: f64, reach: f64) -> Vec<Fir> {
        let (biome, seconds) = (self.land.biome, self.clock.seconds);
        let plants = self.plants.iter().enumerate();
        let firs = plants.filter(|(_, plant)| {
            let is_near = (plant.root.x() - x).abs() <= reach;
            is_near && plant.kind == PlantKind::Spruce && plant.is_grown(seconds)
        });
        firs.map(|(number, plant)| Fir::new(number, plant.root, biome))
            .collect()
    }

    fn ledges(&self) -> &[Ledges] {
        &self.ledges
    }

    fn room(&self) -> Option<&Room> {
        GameWorld::room(self)
    }

    fn seat(&self, cabin: i64) -> Option<Vec2> {
        let perch = self.perch(cabin);
        perch.or_else(|| self.cable.cabin(cabin).map(Cabin::seat))
    }

    /// У станции на земле под гондолой пол, и котик встаёт на него сам.
    fn cabin_in_shaft(&self, at: Vec2) -> Option<i64> {
        let cabin = self.cable.cabin_near(at, 0.)?;
        let sole = Vec2::new(hero::SIZE.x(), 4.);
        let under = cabin.floor().offset(-sole.x() * 0.5, 0.);
        let has_floor = self.space().blocked_from(Walker::Hero, under, sole);
        (!cabin.is_moving && !has_floor).then_some(cabin.id)
    }
}
