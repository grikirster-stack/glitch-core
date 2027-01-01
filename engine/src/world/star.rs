//! Звёздочки (scripts/entities/shuriken.gd). Ниндзя бросает их в героя, взмах отбивает их обратно,
//! а ту, что воткнулась в стену, герой забирает и бросает сам.

use super::{ninja::touches, GameWorld, Input, Ninja, Omen, STEP};
use crate::{
    body::{cell_of, Ray},
    catalog::{balance::*, Item},
    hero::{Hero, Hurt, SIZE},
    inventory::Stack,
    math::Vec2,
    paws::REACH,
    sound::Sound,
    state::State,
    terrain::{HEIGHT, WIDTH},
};

/// Скорость вращения рисунка.
const SPIN: f64 = 18.0;
/// Отбитая расколдовывает ниндзя ближе стольких пикселей. Голова у него на столько выше середины.
const FREES: f64 = 13.0;
const HEAD_UP: f64 = 8.0;
/// Звёздочка ниндзя задевает тень ближе стольких пикселей, а та, что бросил герой, — чуть дальше.
const SHADE_HIT: f64 = 12.0;
const AIMED_HIT: f64 = 14.0;
/// А червя — настолько ближе к голове или колечку.
const WORM_HIT: f64 = 12.0;
/// Взмах отбивает звёздочку ближе стольких пикселей к герою или к курсору.
const PARRY: f64 = 26.0;
const PARRY_AIMED: f64 = 14.0;
const PARRY_CD: f64 = 0.3;
/// Отбитая летит быстрее и столько секунд, а отскочившая от резины — не меньше `BOUNCED_LIFE`.
const PARRY_SPEED: f64 = SHURIKEN_SPEED * 1.4;
const PARRY_LIFE: f64 = 2.0;
const BOUNCED_LIFE: f64 = 1.5;
/// Как громко герой бросает.
const THROW_NOISE: f64 = 20.0;
/// Ближе стольких пикселей к воткнувшейся звёздочке герою подсказывают, что её можно забрать.
const TEACH: f64 = 160.0;

/// Кто бросил звёздочку.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
enum Thrower {
    Hero,
    /// Ниндзя под этим номером.
    Ninja(u32),
}

#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Star {
    pub position: Vec2,
    pub velocity: Vec2,
    /// Золотая: героя не ранит. Её отбил или бросил он сам, а может, она отскочила от резины.
    pub golden: bool,
    /// Часы вращения.
    pub spin: f64,
    thrower: Thrower,
    /// Чья это заслуга, если она попадёт: номер игрока, который бросил её или отбил.
    owner: Option<i64>,
    life: f64,
    bounces: i32,
}

impl Star {
    fn new(
        thrower: Thrower,
        owner: Option<i64>,
        position: Vec2,
        velocity: Vec2,
        life: f64,
    ) -> Self {
        Self {
            position,
            velocity,
            golden: owner.is_some(),
            spin: 0.0,
            thrower,
            owner,
            life,
            bounces: 0,
        }
    }

    pub(super) fn of_ninja(number: u32, position: Vec2, velocity: Vec2) -> Self {
        let thrower = Thrower::Ninja(number);
        Self::new(thrower, None, position, velocity, SHURIKEN_LIFE)
    }

    /// Звёздочка в числах: по ним её сверяют с игрой.
    pub fn numbers(&self) -> [f64; 9] {
        [
            self.position.x(),
            self.position.y(),
            self.velocity.x(),
            self.velocity.y(),
            self.life,
            self.spin,
            u8::from(self.golden).into(),
            u8::from(self.thrower == Thrower::Hero).into(),
            self.bounces.into(),
        ]
    }

    /// Летит дальше или нет.
    fn step(&mut self, world: &mut GameWorld) -> bool {
        self.spin += STEP * SPIN;
        self.life -= STEP;
        let thrown = self.thrower == Thrower::Hero;
        if self.life <= 0.0 {
            // Звёздочка ниндзя гаснет, а свою герой ещё подберёт.
            if thrown {
                world.drop_star(self.position);
            }
            return false;
        }
        let next = self.position + self.velocity * STEP;
        if world.space().def_at(next).solid {
            if self.bounces_off(world, next) {
                return true;
            }
            self.stick(world, next);
            return false;
        }
        self.position = next;
        let hit = if thrown {
            self.hits_foe(world)
        } else if self.golden {
            self.frees(world)
        } else {
            self.hits_shade(world) || self.hits_hero(world)
        };
        !hit
    }

    /// Откуда ударила: точка позади неё.
    fn behind(&self) -> Vec2 {
        self.position - self.velocity.normalized() * 40.0
    }

    /// Резина звёздочку не держит: та летит дальше золотой.
    fn bounces_off(&mut self, world: &mut GameWorld, next: Vec2) -> bool {
        let space = world.space();
        if self.bounces >= RUBBER_STAR_BOUNCES || !space.def_at(next).rubber {
            return false;
        }
        let Vec2 { x, y } = self.position;
        let beside = space.def_at(Vec2 { x: next.x, y }).solid;
        let below = space.def_at(Vec2 { x, y: next.y }).solid;
        if beside || !below {
            self.velocity.x = -self.velocity.x;
        }
        if below || !beside {
            self.velocity.y = -self.velocity.y;
        }
        self.bounces += 1;
        self.golden = true;
        self.life = self.life.max(BOUNCED_LIFE);
        let at = self.position;
        world.omens.push(Omen::Rebound { at });
        true
    }

    /// Воткнулась в клетку и торчит в ней вещью.
    fn stick(&self, world: &mut GameWorld, next: Vec2) {
        let tip = self.position + self.velocity.normalized() * 3.0;
        world
            .drops
            .stick(Stack::new(Item::NINJA_STAR, 1), tip, cell_of(next));
        let at = self.position;
        // Рассказываем один раз и тому, кто звёздочек ещё не держал.
        let teach = world.cat_within(at, TEACH).filter(|&who| {
            world.as_cat(who, |world| {
                let known = world.bag.seen.contains(Item::NINJA_STAR);
                !known && !core::mem::replace(&mut world.lessons.star, true)
            })
        });
        world.omens.push(Omen::Stuck { at, teach });
    }

    /// Звёздочка героя попала в ниндзя, в тень, в птицу или в дикого червя.
    fn hits_foe(&self, world: &mut GameWorld) -> bool {
        let (at, from) = (self.position, world.hero.position);
        let target = |ninja: &Ninja| touches((ninja.position, SIZE), 4.0, at);
        world.strike_ninja(target, STAR_THROW_DMG, from, true)
            || world.strike_shade(at, AIMED_HIT, STAR_THROW_DMG, from, None)
            || world.strike_bird(at)
            || world.strike_wild(at, WORM_HIT, STAR_THROW_DMG)
    }

    /// Отбитая расколдовывает ниндзя сразу.
    fn frees(&self, world: &mut GameWorld) -> bool {
        let at = self.position;
        let target = |ninja: &Ninja| ninja.position.distance_to(at) < FREES;
        world.strike_ninja(
            target,
            SHURIKEN_REFLECT_DMG,
            self.behind(),
            self.owner.is_some(),
        )
    }

    /// Тени и ниндзя не дружат: раненая тень идёт к тому, кто бросил, а не к герою.
    fn hits_shade(&self, world: &mut GameWorld) -> bool {
        let from = world.ninja_of(self).map(|ninja| ninja.position);
        let from = from.unwrap_or(self.behind());
        let at = self.position;
        let hit = world.strike_shade(at, SHADE_HIT, SHURIKEN_SHADE_DMG, from, Some(SHADE_GRUDGE));
        if hit {
            world.omens.push(Omen::Scratched { at });
        }
        hit
    }

    fn hits_hero(&self, world: &mut GameWorld) -> bool {
        let at = self.position;
        let mut cats = world.cats();
        // Новенького ниндзя не замечают. Летели в другого — мимо него и пролетят.
        let fits = |hero: &Hero| hero.is_outside() && hero.quiet == 0;
        let hit =
            cats.position(|hero| fits(hero) && touches((hero.position, hero.size()), 2.0, at));
        drop(cats);
        let push = self.velocity.normalized() * SHURIKEN_KNOCK;
        if let Some(who) = hit {
            world.as_cat(who, |world| {
                if world.hero.strike(SHURIKEN_DMG, push, Hurt::Ninja) {
                    world.omens.push(Omen::Pricked { at });
                    world.check_life();
                }
            });
        }
        hit.is_some()
    }
}

impl GameWorld {
    /// Долетит ли звёздочка от одной точки до другой.
    pub(super) fn is_clear(&self, from: Vec2, to: Vec2) -> bool {
        let space = self.space();
        let wall = space.first_on_ray(Ray::Sight, from, to, |_, _| false);
        wall.is_none()
    }

    /// Летят первые `flying` звёздочек: остальные бросили на этом шаге. Ту, что бросил или отбил котик,
    /// мир видит его глазами.
    pub(super) fn move_stars(&mut self, flying: usize) {
        let mut stars = core::mem::take(&mut self.stars);
        let thrown = stars.split_off(flying);
        stars.retain_mut(|star| match star.owner.and_then(|uid| self.seat_of(uid)) {
            Some(who) => self.as_cat(who, |world| star.step(world)),
            None => star.step(self),
        });
        stars.extend(thrown);
        self.stars = stars;
    }

    /// Ниндзя, который бросил звёздочку, если он ещё здесь.
    fn ninja_of(&self, star: &Star) -> Option<&Ninja> {
        let thrower = |ninja: &&Ninja| star.thrower == Thrower::Ninja(ninja.number);
        self.ninjas.iter().find(thrower)
    }

    /// Ударить первого заколдованного ниндзя, который подходит. `false` — такого нет.
    pub(super) fn strike_ninja(
        &mut self,
        target: impl Fn(&Ninja) -> bool,
        damage: f64,
        from: Vec2,
        by_hero: bool,
    ) -> bool {
        let mut squad = core::mem::take(&mut self.ninjas);
        let mut spelled = squad.iter_mut().filter(|ninja| ninja.is_spelled());
        let hit = spelled.find(|ninja| target(ninja));
        let found = hit.is_some();
        if let Some(ninja) = hit {
            self.hurt_ninja(ninja, damage, from, by_hero);
        }
        self.ninjas = squad;
        found
    }

    /// Звёздочка задела тень. `grudge` — её бросил ниндзя: столько секунд тень идёт к нему.
    fn strike_shade(
        &mut self,
        at: Vec2,
        reach: f64,
        damage: f64,
        from: Vec2,
        grudge: Option<f64>,
    ) -> bool {
        let mut pack = core::mem::take(&mut self.phantoms);
        let mut alive = pack.iter_mut().filter(|shade| shade.alive);
        let hit = alive.find(|shade| shade.position.distance_to(at) < reach);
        let found = hit.is_some();
        if let Some(shade) = hit {
            self.hurt_phantom(shade, damage, from, grudge.is_some());
            if let Some(seconds) = grudge.filter(|_| shade.alive) {
                shade.grudge(seconds, from);
            }
        }
        self.phantoms = pack;
        found
    }

    /// Герой бросает звёздочку из лапы туда, куда показывает (`Player._throw_star`).
    pub(super) fn throw_star(&mut self, input: Input) {
        if self.paws.throw > 0.0 {
            return;
        }
        let (hero, aim) = (&mut self.hero, input.hands.at);
        let hand = hero.position.offset(0.0, -4.0);
        let mut way = aim - hand;
        if !aim.x.is_finite() || !aim.y.is_finite() || way.length() < 2.0 {
            way = Vec2::new(hero.facing.into(), 0.0);
        }
        // Направление выравнивают дважды: сначала герой, потом звёздочка.
        let velocity = way.normalized().normalized() * STAR_THROW_SPEED;
        hero.make_noise(THROW_NOISE);
        self.paws.throw = STAR_THROW_CD;
        self.bag.spend_held();
        let owner = Some(self.uid);
        let star = Star::new(Thrower::Hero, owner, hand, velocity, STAR_THROW_LIFE);
        self.stars.push(star);
        self.hear(Sound::Hit, -10.0, 2.6);
    }

    /// Брошенная звёздочка никуда не попала и падает вещью.
    fn drop_star(&mut self, at: Vec2) {
        let (x, y) = cell_of(at);
        if (0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y) {
            self.drops.toss(Stack::new(Item::NINJA_STAR, 1), at);
        }
    }

    /// Чужая звёздочка, которую сейчас отбил бы взмах: она летит рядом с героем или под курсором.
    pub(super) fn star_to_parry(&self, aim: Vec2) -> Option<usize> {
        let hero = self.hero.position;
        let near = |star: &Star| {
            let away = star.position.distance_to(hero);
            away < PARRY || star.position.distance_to(aim) < PARRY_AIMED && away < REACH
        };
        let mut stars = self.stars.iter();
        stars.position(|star| !star.golden && near(star))
    }

    pub(super) fn parry(&mut self, aim: Vec2) -> bool {
        let Some(i) = self.star_to_parry(aim) else {
            return false;
        };
        let mut star = self.stars[i];
        let thrower = self.ninja_of(&star).filter(|ninja| ninja.is_spelled());
        let way = match thrower {
            Some(ninja) => self.way_back(star.position, ninja.position) - star.position,
            None => star.velocity * -1.0,
        };
        star.velocity = way.normalized() * PARRY_SPEED;
        (star.golden, star.owner, star.life) = (true, Some(self.uid), PARRY_LIFE);
        self.stars[i] = star;
        self.hero.claws = PARRY_CD;
        let at = star.position;
        self.omens.push(Omen::Parried { at });
        true
    }

    /// Куда летит отбитая: в середину ниндзя, а закрыта она бугром — ему в голову.
    fn way_back(&self, from: Vec2, ninja: Vec2) -> Vec2 {
        let head = ninja - Vec2::new(0.0, HEAD_UP);
        if !self.is_clear(from, ninja) && self.is_clear(from, head) {
            head
        } else {
            ninja
        }
    }
}
