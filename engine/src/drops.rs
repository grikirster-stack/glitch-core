//! Вещи на земле: падают, складываются в кучки, летят в лапы и со временем
//! рассыпаются (scripts/entities/item_entity.gd).
//!
//! Котиков может быть несколько: вещь тянется к ближайшему из тех, кому она пойдёт в лапы.

use crate::body::{cell_of, center, Space, Walker, TILE};
use crate::catalog::{balance::*, Catalog, Item};
use crate::cells::Cells;
use crate::hero::{Hero, Traits};
use crate::inventory::{Inventory, Stack};
use crate::math::{floor, Vec2};
use crate::rng::Rng;
use crate::state::State;
use crate::worldgen::Cell;
use alloc::vec::Vec;
use core::f64::consts::TAU;

/// Столько секунд лежит вещь, которую никто не берёт. Под конец она мигает.
const LIFETIME: f64 = 300.;
const WARNING: f64 = 30.;
/// На столько клеток вокруг одинаковые кучки складываются.
const MERGE: i32 = 2;
/// Ближе этого вещь летит к герою, а вплотную попадает в рюкзак.
pub(crate) const MAGNET: f64 = 70.;
const PICKUP: f64 = 14.;
/// Вещь трогается с места плавно и разгоняется за PULL_RAMP секунд.
const PULL_FROM: f64 = 150.;
const PULL_TO: f64 = 560.;
const PULL_RAMP: f64 = 0.3;
/// Когда снова попробовать, если рюкзак полон.
const FULL_RETRY: f64 = 1.;
/// Сколько секунд только что выпавшая вещь не идёт в лапы. Брошенная раздатчиком и воткнутая в
/// стену — чуть меньше.
const FRESH: f64 = 0.45;
const LAUNCHED: f64 = 0.3;
const PINNED: f64 = 0.3;
/// Кучек, которые ждут без срока, больше не бывает.
pub const KEEP_MAX: usize = 240;
const GRAVITY: f64 = 900.;
const BODY: Vec2 = Vec2 { x: 10., y: 10. };
/// Кто выбросил вещь, файл не помнит: пока рядом хоть кто-то, она не идёт в лапы никому.
pub(crate) const ANYONE: i64 = -1;

#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Drop {
    pub stack: Stack,
    /// Середина вещи вместе с покачиванием.
    pub position: Vec2,
    pub velocity: Vec2,
    pub grounded: bool,
    pub age: f64,
    /// Ждёт без срока: герой хотел её взять, но рюкзак был полон, или её высыпала постройка.
    pub keeps: bool,
    /// Столько секунд вещь ещё не тянется к герою.
    pub delay: f64,
    /// Её выбросил герой с таким номером профиля. Пока он не отойдёт, в лапы ему она не вернётся.
    pub thrown: bool,
    pub(crate) thrower: i64,
    /// Клетка, в которую вещь воткнулась. Она торчит недолго и сама к герою не летит, а без
    /// клетки падает и лежит, как все.
    pub pin: Option<(i32, i32)>,
    /// Сундук, из которого её взял раздатчик: так кормушка узнаёт, кто её кормит. Файл этого не помнит.
    pub(crate) chest: Option<Cell>,
    /// Котик, которого она ждёт: её положила на землю его постройка, пока его не было на сервере. Ноль — берёт любой.
    pub kept_for: i64,
    /// Которой по счёту появилась в этом мире.
    number: u32,
    /// Сколько секунд вещь уже летит к герою.
    pull: Option<f64>,
    bob: f32,
    /// Клетка, где лежит кучка. С вещами в воздухе и семечками с памятью не складывают.
    pile: Option<(i32, i32)>,
    /// При каком номере клеток вещь последний раз смотрела на пол.
    floor_seen: Option<u32>,
}

/// Что случилось с вещью. Первым — место того, кому она шла в лапы.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub enum Event {
    Taken(usize, Stack),
    /// Рюкзак полон, вещь осталась ждать.
    Full(usize, Stack),
    /// Срок вышел.
    Crumbled(Vec2),
}

/// Кому отдадут вещь, которая ждёт этого котика: ему и тем, с кем он делит хозяйство. `None` — любому.
pub type Heirs = (i64, Option<Vec<i64>>);

/// Кому вещи идут в лапы.
pub struct Taker<'a> {
    /// Номер его профиля.
    pub uid: i64,
    pub hero: &'a Hero,
    pub bag: &'a mut Inventory,
    pub traits: &'a Traits,
}

#[derive(State)]
pub struct Drops {
    pub list: Vec<Drop>,
    /// События последнего шага.
    pub events: Vec<Event>,
    rng: Rng,
    /// Сколько вещей уже появилось.
    born: u32,
}

impl Drops {
    pub fn new(seed: i64) -> Self {
        Self {
            list: Vec::new(),
            events: Vec::new(),
            rng: Rng::new(seed),
            born: 0,
        }
    }

    /// Роняет вещь: она подпрыгивает в случайную сторону. То, что выпало за шаг,
    /// кладите после step — двигаться оно начнёт на следующем.
    pub fn toss(&mut self, stack: Stack, at: Vec2) {
        let velocity = self.leap();
        self.push(Drop {
            velocity,
            ..Drop::new(stack, at)
        });
    }

    /// Кладёт вещь в мир и возвращает её номер для [`Drops::find`].
    fn push(&mut self, mut drop: Drop) -> u32 {
        self.enroll(&mut drop);
        self.list.push(drop);
        drop.number
    }

    /// Даёт номер вещи, которую мир держит не в этом списке, например мешку.
    pub(crate) fn enroll(&mut self, drop: &mut Drop) {
        self.born += 1;
        drop.number = self.born;
    }

    /// Скорость, с которой подпрыгивает новая вещь.
    pub(crate) fn leap(&mut self) -> Vec2 {
        Vec2 {
            x: self.rng.range(-40., 40.),
            y: self.rng.range(-130., -70.),
        }
    }

    /// То же для начинки постройки. С `keeps` вещь ждёт хозяина без срока.
    pub fn spill(&mut self, stack: Stack, at: Vec2, keeps: bool) {
        self.toss(stack, at);
        if keeps {
            let last = self.list.len() - 1;
            self.list[last].keeps = true;
            self.limit_kept(last);
        }
    }

    /// Кладёт вещь, не подбрасывая: она просто упадёт.
    pub(crate) fn lay(&mut self, stack: Stack, at: Vec2) {
        self.push(Drop::new(stack, at));
    }

    /// Герой бросает вещь вперёд, дальше, чем она притягивается: другу, а не себе. `uid` — номер его
    /// профиля.
    pub fn throw(&mut self, uid: i64, hero: &Hero, stack: Stack) {
        let (forward, up) = DROP_THROW;
        self.push(Drop {
            velocity: Vec2 {
                x: hero.facing as f32 * forward,
                y: up,
            },
            delay: DROP_PICKUP_DELAY,
            thrown: true,
            thrower: uid,
            ..Drop::new(stack, hero.position.offset(0., -4.))
        });
    }

    /// Раздатчик бросает вещь из этого сундука. Возвращает номер для [`Drops::find`].
    pub(crate) fn launch(&mut self, stack: Stack, at: Vec2, velocity: Vec2, chest: Cell) -> u32 {
        self.push(Drop {
            velocity,
            delay: LAUNCHED,
            chest: Some(chest),
            ..Drop::new(stack, at)
        })
    }

    /// Последняя появившаяся вещь ждёт этого котика (`ItemEntity.wait_for`): другим в лапы не идёт, и срока у неё нет.
    /// Ноль — никого не ждёт.
    pub(crate) fn hold_last(&mut self, uid: i64) {
        let last = self.list.len() - 1;
        if uid != 0 {
            (self.list[last].kept_for, self.list[last].keeps) = (uid, true);
            self.limit_kept(last);
        }
    }

    /// Вещи этого котика больше никого не ждут. Лежащие складываются с такими же рядом.
    pub(crate) fn release(&mut self, uid: i64) {
        for i in 0..self.list.len() {
            if self.list[i].kept_for == uid {
                self.list[i].kept_for = 0;
                if self.list[i].pile.take().is_some() {
                    self.settle(i, self.list[i]);
                }
            }
        }
    }

    /// Звёздочка воткнулась в клетку. Торчит их немного: лишняя, самая старая, рассыпается.
    pub(crate) fn stick(&mut self, stack: Stack, at: Vec2, cell: (i32, i32)) {
        let pinned = |drop: &Drop| drop.pin.is_some();
        while self.list.iter().filter(|drop| pinned(drop)).count() >= STAR_STUCK_MAX as usize {
            let oldest = self.list.iter().position(pinned);
            let oldest = self.list.remove(oldest.expect("звёздочка торчит"));
            self.events.push(Event::Crumbled(oldest.position));
        }
        self.push(Drop {
            delay: PINNED,
            pin: Some(cell),
            ..Drop::new(stack, at)
        });
    }

    /// Вещь с таким номером, если её ещё не подобрали и она не легла в чужую кучку.
    pub(crate) fn find(&self, number: u32) -> Option<&Drop> {
        let mut known = self.list.iter();
        known.find(|drop| drop.number == number && !drop.stack.is_empty())
    }

    /// Лежит ли кучка таких вещей в клетке, которая подходит.
    pub(crate) fn lies(&self, item: Item, fits: impl Fn(i32, i32) -> bool) -> bool {
        let mut piles = self.list.iter().filter(|drop| drop.stack.item == item);
        piles.any(|drop| drop.pile.is_some_and(|(x, y)| fits(x, y)))
    }

    /// Место в списке у кучки таких вещей в этой клетке. Кучек там бывает несколько: у каждого, кого они ждут, своя.
    pub(crate) fn pile(
        &self,
        item: Item,
        cell: (i32, i32),
        fits: impl Fn(&Drop) -> bool,
    ) -> Option<usize> {
        let is_here = |drop: &Drop| drop.stack.item == item && drop.pile == Some(cell);
        let mut drops = self.list.iter();
        drops.position(|drop| is_here(drop) && fits(drop))
    }

    /// Забрать столько вещей из кучки с этим местом. Пустая исчезает.
    pub(crate) fn take_from(&mut self, place: usize, count: u32) {
        self.list[place].stack.take(count);
        if self.list[place].stack.is_empty() {
            self.list.remove(place);
        }
    }

    /// Сколько вещей появилось в мире: у следующей номер больше.
    pub fn born(&self) -> u32 {
        self.born
    }

    /// Возвращает вещь из сохранения. Лежащая сразу складывается с такой же рядом.
    pub fn restore(&mut self, drop: Drop) -> u32 {
        let number = self.push(drop);
        if drop.grounded {
            let last = self.list.len() - 1;
            self.settle(last, self.list[last]);
        }
        number
    }

    /// Один шаг игры, после хода героев. `heirs` — кому отдадут вещи, которые кого-то ждут. В ответе — кто подошёл к
    /// такой вещи зря и кого она ждёт.
    pub fn step(
        &mut self,
        catalog: &Catalog,
        cells: &Cells,
        takers: &mut [Taker],
        heirs: &[Heirs],
        dt: f64,
    ) -> Vec<(usize, i64)> {
        self.events.clear();
        let mut refused = Vec::new();
        let tiles = cells.tiles();
        let space = &Space { catalog, tiles };
        for i in 0..self.list.len() {
            let mut drop = self.list[i];
            let owners = heirs.iter().find(|(uid, _)| *uid == drop.kept_for);
            let owners = owners.and_then(|(_, owners)| owners.as_deref());
            if let Some(who) = owners.and_then(|owners| drop.refuses(takers, owners)) {
                refused.push((who, drop.kept_for));
            }
            match drop.live(space, cells.revision(), takers, owners, dt) {
                Fate::Crumbled => {
                    self.events.push(Event::Crumbled(drop.position));
                    self.list[i].stack = Stack::EMPTY;
                }
                Fate::Landed => self.settle(i, drop),
                Fate::Reached(who) => {
                    self.list[i] = drop;
                    self.collect(i, catalog, who, takers[who].bag);
                }
                Fate::Goes => self.list[i] = drop,
            }
        }
        self.list.retain(|drop| !drop.stack.is_empty());
        refused
    }

    /// Шаг мешка погибшего. Он падает и летит к котику, как вещь, но в кучки не ложится. Из него
    /// берут всё, что влезет, остальное ждёт внутри. `owners` — номера тех, кому он отдаст вещи, без них
    /// берёт любой.
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn step_sack(
        &mut self,
        drop: &mut Drop,
        sack: &mut Vec<Stack>,
        owners: Option<&[i64]>,
        catalog: &Catalog,
        cells: &Cells,
        takers: &mut [Taker],
        dt: f64,
    ) {
        let tiles = cells.tiles();
        let space = &Space { catalog, tiles };
        let Fate::Reached(who) = drop.live(space, cells.revision(), takers, owners, dt) else {
            return;
        };
        for stack in sack.iter_mut() {
            let Stack { count, .. } = *stack;
            let left = takers[who].bag.add(catalog, *stack);
            if left.count < count {
                let count = count - left.count;
                self.events
                    .push(Event::Taken(who, Stack { count, ..*stack }));
            }
            *stack = left;
        }
        sack.retain(|stack| !stack.is_empty());
        if let Some(first) = sack.first() {
            self.events.push(Event::Full(who, *first));
            drop.stack = Stack::new(first.item, 1);
            drop.wait();
        }
    }

    fn collect(&mut self, i: usize, catalog: &Catalog, who: usize, bag: &mut Inventory) {
        let Stack { count, .. } = self.list[i].stack;
        let drop = &mut self.list[i];
        let left = bag.add(catalog, drop.stack);
        if left.count < count {
            let count = count - left.count;
            let taken = Stack {
                count,
                ..drop.stack
            };
            self.events.push(Event::Taken(who, taken));
        }
        drop.stack = left;
        if left.is_empty() {
            return;
        }
        // Герой хотел её взять — подождёт, пока он разгрузится.
        self.events.push(Event::Full(who, left));
        drop.wait();
        self.limit_kept(i);
    }

    /// Забытая добыча не копится без конца: у самой старой кучки снова пошёл срок.
    fn limit_kept(&mut self, latest: usize) {
        let kept = |drop: &Drop| drop.keeps && !drop.stack.is_empty();
        if self.list.iter().filter(|drop| kept(drop)).count() <= KEEP_MAX {
            return;
        }
        let mut oldest: Option<&mut Drop> = None;
        for (i, drop) in self.list.iter_mut().enumerate() {
            if i != latest && kept(drop) && oldest.as_ref().is_none_or(|old| drop.age > old.age) {
                oldest = Some(drop);
            }
        }
        if let Some(drop) = oldest {
            drop.keeps = false;
            drop.age = 0.;
        }
    }

    /// Вещь легла: складывается с такой же кучкой рядом или начинает свою. Та, что ждёт хозяина, — только со своими:
    /// иначе она стала бы ничьей, стоило бросить рядом такую же.
    fn settle(&mut self, i: usize, mut drop: Drop) {
        if drop.stack.dna == 0 {
            let (x, y) = cell_of(drop.position);
            let close = |at: i32, to: i32| (at - to).abs() <= MERGE;
            let piles = self.list.iter_mut().enumerate().filter(|(k, other)| {
                let near = |(px, py)| close(px, x) && close(py, y);
                let is_same =
                    other.stack.item == drop.stack.item && other.kept_for == drop.kept_for;
                *k != i && is_same && other.pile.is_some_and(near)
            });
            match piles.min_by_key(|(_, other)| other.pile.map(|(px, py)| (py, px))) {
                Some((_, pile)) => {
                    pile.stack.count += drop.stack.count;
                    pile.age = pile.age.min(drop.age);
                    pile.keeps |= drop.keeps;
                    if drop.thrown {
                        (pile.thrown, pile.thrower) = (true, drop.thrower);
                    }
                    drop.stack = Stack::EMPTY;
                }
                None => drop.pile = Some((x, y)),
            }
        }
        self.list[i] = drop;
    }
}

/// Что вышло из шага вещи.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Fate {
    /// Срок вышел.
    Crumbled,
    /// Легла на пол.
    Landed,
    /// Долетела до лап того, кто на этом месте.
    Reached(usize),
    /// Лежит или ещё летит.
    Goes,
}

impl Drop {
    /// Один шаг: вещь стареет, тянется к герою или падает. `owners` — единственные, кому она достанется.
    fn live(
        &mut self,
        space: &Space,
        revision: u32,
        takers: &[Taker],
        owners: Option<&[i64]>,
        dt: f64,
    ) -> Fate {
        self.age += dt;
        self.delay = (self.delay - dt).max(0.);
        if !self.keeps && self.age >= self.term().0 {
            return Fate::Crumbled;
        }
        let leave = f64::from(DROP_LEAVE_CELLS) * TILE;
        let still_near = takers.iter().any(|Taker { uid, hero, .. }| {
            let near = self.position.distance_to(hero.position) <= leave;
            self.shuns(*uid) && !hero.is_dead() && near
        });
        self.thrown &= still_near;
        self.check_floor(space, revision);

        let near = self.wanted_by(takers, owners);
        if self.pull.is_some() && near.is_none() {
            self.pull = None;
            self.grounded = false;
        }
        if let Some(who) = near {
            let Taker { hero, traits, .. } = &takers[who];
            let away = self.position.distance_to(hero.position);
            if self.pull.is_none() && self.delay <= 0. && away < self.reach(traits) {
                self.pull = Some(0.);
                self.pin = None;
                self.lift();
            }
            if self.pull.is_some() {
                self.fly(hero, away, dt);
                return if away < PICKUP {
                    Fate::Reached(who)
                } else {
                    Fate::Goes
                };
            }
        }
        if let Some((x, y)) = self.pin {
            self.pin = self.pin.filter(|_| space.def(x, y).solid);
            return Fate::Goes;
        }
        if !self.grounded && self.fall(space, dt) {
            return Fate::Landed;
        }
        self.sway();
        Fate::Goes
    }

    /// Он её выбросил, и в лапы ему она пока не идёт.
    pub(crate) fn shuns(&self, uid: i64) -> bool {
        self.thrown && (self.thrower == ANYONE || self.thrower == uid)
    }

    /// К кому она тянется: к ближайшему из тех, кто её возьмёт. В дом и к погибшему вещи не летят.
    fn wanted_by(&self, takers: &[Taker], owners: Option<&[i64]>) -> Option<usize> {
        let mut best: Option<(f64, usize)> = None;
        for (who, Taker { uid, hero, .. }) in takers.iter().enumerate() {
            let is_his = owners.is_none_or(|owners| owners.contains(uid));
            if !is_his || !hero.is_outside() || self.shuns(*uid) {
                continue;
            }
            let gap = self.position.distance_squared_to(hero.position);
            if best.is_none_or(|(near, _)| gap < near) {
                best = Some((gap, who));
            }
        }
        best.map(|(_, who)| who)
    }

    /// Издалека ли она летит к такому котику. За воткнувшейся вещью надо подойти.
    fn reach(&self, traits: &Traits) -> f64 {
        match self.pin {
            Some(_) => STAR_PICK_DIST,
            None => MAGNET * traits.magnet,
        }
    }

    /// Кто подошёл к ней зря: из тех, кому можно, рядом нет никого, а ждёт она не его.
    fn refuses(&self, takers: &[Taker], owners: &[i64]) -> Option<usize> {
        if self.wanted_by(takers, Some(owners)).is_some() {
            return None;
        }
        let near = self.wanted_by(takers, None)?;
        let Taker { hero, traits, .. } = &takers[near];
        (self.position.distance_to(hero.position) < self.reach(traits)).then_some(near)
    }

    /// Сколько секунд вещь живёт и сколько из них под конец мигает.
    fn term(&self) -> (f64, f64) {
        match self.pin {
            Some(_) => (STAR_STUCK_TIME, STAR_STUCK_WARN),
            None => (LIFETIME, WARNING),
        }
    }

    /// Рюкзак полон: вещь падает обратно и ждёт без срока, а через секунду пробует снова.
    fn wait(&mut self) {
        self.keeps = true;
        self.pull = None;
        self.grounded = false;
        self.velocity = Vec2::default();
        self.delay = FULL_RETRY;
    }

    /// Вещь, которая только что появилась и ещё неподвижна.
    pub fn new(stack: Stack, position: Vec2) -> Self {
        Self {
            stack,
            position,
            delay: FRESH,
            ..Self::default()
        }
    }

    /// Мешок вернули: он вылетает отсюда с такой скоростью и столько секунд не тянется к герою.
    pub(crate) fn fling(&mut self, at: Vec2, velocity: Vec2, seconds: f64) {
        *self = Self {
            velocity,
            delay: seconds,
            keeps: self.keeps,
            number: self.number,
            ..Self::new(self.stack, at)
        };
    }

    pub fn number(&self) -> u32 {
        self.number
    }

    /// Место без покачивания: так вещь пишется в сохранение.
    pub fn rest(&self) -> Vec2 {
        Vec2 {
            y: self.position.y - self.bob,
            ..self.position
        }
    }

    /// Летит ли вещь к герою.
    pub fn is_pulled(&self) -> bool {
        self.pull.is_some()
    }

    /// Мигает ли вещь перед тем, как рассыпаться.
    pub fn is_fading(&self) -> bool {
        let (life, warning) = self.term();
        !self.keeps && life - self.age <= warning
    }

    /// Вещь покидает кучку: летит в лапы или вниз.
    fn lift(&mut self) {
        self.position = self.rest();
        self.bob = 0.;
        self.pile = None;
    }

    /// Пол под вещью могли выкопать. Смотрим только после перемен в мире, как игра,
    /// поэтому вещь, зажатая сбоку стеной, до них может висеть в воздухе.
    fn check_floor(&mut self, space: &Space, revision: u32) {
        let looked = self.floor_seen == Some(revision);
        if !self.grounded || self.pull.is_some() || looked {
            return;
        }
        self.floor_seen = Some(revision);
        let at = self.rest();
        let under = Vec2::new(at.x() - 5., at.y() + 5.5);
        let holds = space.blocked_from(Walker::Thing, under, Vec2 { x: 10., y: 1. });
        // Засыпанную вещь держит сама порода.
        if holds || space.def_at(at).solid {
            return;
        }
        self.lift();
        self.grounded = false;
        self.velocity = Vec2::default();
        if space.blocked(Walker::Thing, self.position, BODY) {
            // Соседнюю клетку застроили по самый край: зажатая сбоку вещь повисла бы.
            let middle = center(cell_of(self.position)).x();
            let room = (TILE - BODY.x()) * 0.5;
            self.position.x = self.position.x().clamp(middle - room, middle + room) as f32;
        }
    }

    fn fly(&mut self, hero: &Hero, away: f64, dt: f64) {
        let time = self.pull.unwrap_or(0.) + dt;
        self.pull = Some(time);
        let ramp = (time / PULL_RAMP).clamp(0., 1.);
        let speed = PULL_FROM + (PULL_TO - PULL_FROM) * (ramp * ramp * ramp);
        let way = (hero.position - self.position).normalized();
        self.position = self.position + way * away.min(speed * dt);
    }

    /// Кадр падения. true — вещь легла на пол.
    fn fall(&mut self, space: &Space, dt: f64) -> bool {
        self.velocity.y = (self.velocity.y() + GRAVITY * dt) as f32;
        let moved = space.move_body(Walker::Thing, self.position, self.velocity * dt, BODY);
        self.position = moved.position;
        let (vx, vy) = (self.velocity.x(), self.velocity.y());
        let bounce = |speed: f64, side: (i32, i32)| {
            let fast = speed.abs() >= RUBBER_THING_MIN;
            (fast && space.rubber_beside(moved.position, BODY, side))
                .then_some((-speed * RUBBER_THING_K) as f32)
        };
        let side = |speed: f64| if speed > 0. { 1 } else { -1 };
        if moved.hit_x {
            self.velocity.x = bounce(vx, (side(vx), 0)).unwrap_or(0.);
        }
        if !moved.hit_y {
            return false;
        }
        let thrown_back = bounce(vy, (0, side(vy)));
        self.velocity.y = thrown_back.unwrap_or(0.);
        // Стукнулась о потолок — падает дальше.
        if thrown_back.is_some() || vy < 0. {
            return false;
        }
        self.velocity.x = (self.velocity.x() * 0.7) as f32;
        self.grounded = true;
        true
    }

    /// Лежащая вещь покачивается на пиксель: round(sin(3 · age)) без синуса.
    fn sway(&mut self) {
        if !self.grounded {
            return;
        }
        let turns = self.age * 3. / TAU;
        let bob = match (turns - f64::from(floor(turns))) * 12. {
            part if (1. ..=5.).contains(&part) => 1.,
            part if (7. ..=11.).contains(&part) => -1.,
            _ => 0.,
        };
        self.position.y = self.rest().y + bob;
        self.bob = bob;
    }
}
