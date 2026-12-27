//! Камень выбирает столбец заранее, а крышу в нём замечает только в момент вылета.
use super::Eruption;
use crate::{
    body::TILE,
    catalog::{
        balance::{VOLCANO_ERUPT, VOLCANO_LOOT, VOLCANO_ROCKS, VOLCANO_ROCK_HIT},
        Item,
    },
    hero::Hero,
    inventory::Stack,
    math::Vec2,
    rng::Rng,
    sound::{mixer::HEARING, Sound},
    state::State,
    terrain::WIDTH,
    world::GameWorld,
    worldgen::{
        volcano::{HALF, RIM},
        Volcano,
    },
};

#[derive(Clone, Copy, State)]
pub struct Rock {
    pub x: i32,
    /// До вылета ряд неизвестен, как в Volcano._plan_rocks.
    pub y: i32,
    pub t: f64,
    pub tall: f64,
    pub down: bool,
    pub loot: Option<(Item, i32)>,
}

impl Rock {
    pub const FLY: f64 = 1.8;
    const REACH: f64 = 24.0;

    /// Точка падения в пикселях мира.
    pub fn at(&self) -> Vec2 {
        Vec2::new(f64::from(self.x) * TILE + 8.0, f64::from(self.y) * TILE)
    }
}

impl Eruption {
    pub(super) fn plan_rocks(&mut self, v: Volcano) {
        let mut rng = Rng::new(i64::from(self.key));
        let n = VOLCANO_ROCKS;
        let mut loot = [None; VOLCANO_ROCKS as usize];
        for (place, stack) in loot.iter_mut().zip(VOLCANO_LOOT) {
            *place = Some(stack);
        }
        self.rocks.clear();
        for i in 0..n {
            let side = if i % 2 == 0 { 1 } else { -1 };
            let dx = side * rng.int(RIM + 3, HALF + 6);
            let t = 1.0
                + (VOLCANO_ERUPT - Rock::FLY - 2.0) * (f64::from(i) + f64::from(rng.randf()) * 0.8)
                    / f64::from(n);
            self.rocks.push(Rock {
                x: (v.x + dx).clamp(2, WIDTH as i32 - 3),
                y: -1,
                t,
                tall: rng.between(90.0, 170.0),
                down: false,
                loot: None,
            });
        }
        // Только теперь перемешиваем добычу, после всех бросков на высоту.
        rng.shuffle(&mut loot);
        for (rock, stack) in self.rocks.iter_mut().zip(loot) {
            rock.loot = stack;
        }
    }
}

impl GameWorld {
    pub(super) fn fly_rocks(&mut self, v: Volcano) {
        for i in 0..self.eruption.rocks.len() {
            let rock = self.eruption.rocks[i];
            let t = self.eruption.age - rock.t;
            if t < 0.0 || rock.down {
                continue;
            }
            if rock.y < 0 {
                self.eruption.rocks[i].y = self.volcano_ground_y(v, rock.x);
            }
            if t >= Rock::FLY {
                self.eruption.rocks[i].down = true;
                self.land_rock(self.eruption.rocks[i]);
            }
        }
    }

    fn land_rock(&mut self, rock: Rock) {
        let at = rock.at();
        let is_heard = |hero: &Hero| (hero.position - at).length() <= HEARING;
        if self.cats().any(is_heard) {
            self.eruption.impacts.push(at);
            self.hear_from(at, Sound::Blast, -12.0, 1.5);
        }
        self.each_cat(|world| {
            let gap = world.hero.position - at;
            if gap.length() > Rock::REACH {
                return;
            }
            let x = if gap.x() == 0.0 {
                0.0
            } else {
                gap.x().signum() * 120.0
            };
            world.volcano_hit(VOLCANO_ROCK_HIT, Vec2::new(x, -120.0));
        });
        if let Some((item, count)) = rock.loot.filter(|_| !self.is_workshop()) {
            self.drops
                .toss(Stack::new(item, count as u32), at.offset(0.0, -10.0));
        }
    }
}
