//! Мячик (scripts/entities/toy_ball.gd, ADR-022): резиновый, прыгучий, с ним просто играют. Его бросают
//! правой кнопкой, пинают на бегу, головой и взмахом лапы, набивают в воздухе и забирают клавишей E.
//! В воде и в лаве он плавает, от резины скачет почти без потерь, а скат крыши ловит его и катит вниз.
//! Соседи и Большой Мур отбивают его котику, соседи — и друг другу ([`chase`]), а забивают его в ворота и
//! в кольцо ([`score`]).
//!
//! В файл мира мячик идёт вещью, которая лежит там же: загрузил мир — подобрал.

pub(super) mod chase;
mod score;

pub use score::Score;

use super::{giant, mob::sign, ninja::touches, work::words::plural, GameWorld, Input, Omen, STEP};
use crate::{
    ball::{Skin, RADIUS},
    body::{cell_of, Walker},
    canvas::Rect,
    catalog::{balance::*, Item},
    hero::ledges,
    inventory::Stack,
    math::{move_toward, sqrt, Vec2},
    paws::REACH,
    sound::Sound,
    state::State,
    worldgen::Cell,
};
use alloc::{format, vec::Vec};

const SIZE: Vec2 = Vec2 { x: 10.0, y: 10.0 };
const GRAVITY: f64 = 900.0;
/// Вода выталкивает его вверх и вязко тормозит.
const BUOYANCY: f64 = 1500.0;
const WATER_DRAG: f64 = 3.2;
/// Столько секунд не шевелится — и засыпает: будят его лапы и яма под ним.
const SLEEP_AFTER: f64 = 1.0;
/// Медленнее этого он лежит. Лежащий мячик соседи и подбегают пнуть.
const REST_SPEED: f64 = 14.0;
/// Шар по скату катится, а не скользит, и разгоняется слабее.
const LEDGE_ROLL: f64 = 5.0 / 7.0;
const LEDGE_HOLD: f64 = 1.5;
/// Бросают из точки на столько выше середины тела. Не показали, куда мяч должен упасть, — он летит в
/// кольцо, которое висело бы на столько впереди.
const HAND_UP: f64 = 6.0;
const AHEAD: Vec2 = Vec2 { x: 96.0, y: -32.0 };
/// Столько секунд бросивший своего мячика не задевает.
const THROWN_REST: f64 = 0.3;
/// Столько секунд лапа отдыхает после удара по мячику.
const KICK_CD: f64 = 0.3;
/// Столько секунд Большой Мур не задевает мячик, который отбил лапой, и тот, что отскочил от его пуза.
const BAT_REST: f64 = 0.6;
const BELLY_REST: f64 = 0.35;

/// Мячики мира.
#[derive(Clone, Debug, Default, State)]
pub struct Balls {
    /// Старые первыми.
    pub list: Vec<Ball>,
    /// Сколько их уже было: по этому счёту мячик получает номер.
    pub(super) born: u32,
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Ball {
    pub position: Vec2,
    pub velocity: Vec2,
    pub skin: Skin,
    /// На сколько он повернулся, пока катился.
    pub spin: f64,
    /// Лежит или катится по полу.
    pub grounded: bool,
    /// Плавает.
    pub afloat: bool,
    /// Лежит на уступе дома: на столько точек тот опускается за точку вправо.
    ledge: Option<f64>,
    /// Сколько раз подряд его коснулись в воздухе и чья лапа была последней, если не соседа.
    pub juggles: i32,
    toucher: Option<Paw>,
    /// Кого он пока не замечает и сколько ещё секунд: иначе он лип бы к лапам.
    rests: Vec<(Paw, f64)>,
    /// Сколько секунд он не шевелится.
    still: f64,
    pub number: u32,
}

/// Чья лапа трогает мячик.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
enum Paw {
    /// Котик с этим номером профиля.
    Cat(i64),
    /// Большой Мур.
    Giant,
    /// Заводной котик этого пульта.
    Clockwork(Cell),
}

impl Balls {
    /// Мячик под этим номером, если его не забрали.
    pub(super) fn find(&self, number: u32) -> Option<&Ball> {
        self.list.iter().find(|ball| ball.number == number)
    }

    /// Ближайший к точке, но ближе `reach`.
    fn near(&self, at: Vec2, reach: f64) -> Option<usize> {
        let away = self.list.iter().map(|ball| ball.position.distance_to(at));
        let near = away.enumerate().filter(|&(_, away)| away < reach);
        near.min_by(|(_, a), (_, b)| a.total_cmp(b)).map(|(i, _)| i)
    }
}

/// Пас навесом: мячик, пущенный вверх со скоростью `up`, упадёт на ту же высоту в `way` точках сбоку, но
/// вбок летит не медленнее и не быстрее `run`.
fn lob(way: f64, up: f64, gravity: f64, run: (f64, f64)) -> Vec2 {
    let speed = (way * gravity / (2.0 * up.max(1.0))) as f32;
    let speed = f64::from(speed).abs().clamp(run.0, run.1);
    Vec2::new(if way < 0.0 { -speed } else { speed }, -up)
}

/// Сколько он прокатится по ровному полу: полёт, отскоки и качение до остановки (`ToyBall.flat_reach`).
fn roll_out(mut run: f64, mut up: f64, gravity: f64) -> f64 {
    let mut way = 0.0;
    for _ in 0..16 {
        way += run * 2.0 * up / gravity;
        if up * BALL_BOUNCE < BALL_REST {
            break;
        }
        up *= BALL_BOUNCE;
        run *= BALL_FLOOR_KEEP;
    }
    way + run * run / (2.0 * BALL_ROLL)
}

/// Удар, после которого он остановится в `way` точках сбоку. Дальше, чем долетает, он не остановится.
fn lob_to_rest(way: f64, up: f64, gravity: f64) -> Vec2 {
    let (mut low, mut high) = (0.0, BALL_MAX_SPEED);
    for _ in 0..24 {
        let middle = (low + high) * 0.5;
        if roll_out(middle, up.max(1.0), gravity) < way.abs() {
            low = middle;
        } else {
            high = middle;
        }
    }
    Vec2::new(way.signum() * (low + high) * 0.5, -up)
}

/// Скорость, с которой мяч упадёт в точку сверху, дугой. Он летит шагами, сначала скорость, потом место,
/// поэтому за то же время падает чуть ниже, чем по формуле.
fn arc(from: Vec2, to: Vec2, gravity: f64) -> Vec2 {
    let way = to - from;
    let time = (way.length() / BASKET_THROW).clamp(BASKET_T_MIN, BASKET_T_MAX);
    let up = way.y() / time - 0.5 * gravity * (time + STEP);
    Vec2::new(way.x() / time, up).limit_length(BALL_MAX_SPEED)
}

impl Ball {
    /// Мячик в числах: по ним его сверяют с игрой.
    pub fn numbers(&self) -> [f64; 11] {
        let paint = match self.skin {
            Skin::Plain | Skin::Basket => 0,
            Skin::Patch(first, second) => first | second << 4,
        };
        [
            self.position.x(),
            self.position.y(),
            self.velocity.x(),
            self.velocity.y(),
            self.spin,
            u8::from(self.grounded).into(),
            u8::from(self.afloat).into(),
            self.juggles.into(),
            self.still,
            self.item().0.into(),
            paint.into(),
        ]
    }

    /// Чем он лежит в рюкзаке.
    pub fn item(&self) -> Item {
        match self.skin {
            Skin::Basket => Item::BASKETBALL,
            Skin::Plain | Skin::Patch(..) => Item::BALL,
        }
    }

    /// Лежит на полу и почти не катится.
    pub(super) fn is_resting(&self) -> bool {
        self.grounded && !self.afloat && self.velocity.length() < REST_SPEED
    }

    fn wake(&mut self) {
        (self.still, self.grounded, self.ledge) = (0.0, false, None);
    }

    fn ignore(&mut self, paw: Paw, seconds: f64) {
        self.rests.retain(|(other, _)| *other != paw);
        self.rests.push((paw, seconds));
    }

    fn ignores(&self, paw: Paw) -> bool {
        self.rests.iter().any(|(other, _)| *other == paw)
    }

    /// Лапа котика коснулась его. `in_air` — он ещё не упал с прошлого касания.
    fn touch(&mut self, uid: i64, in_air: bool) {
        self.ignore(Paw::Cat(uid), BALL_TOUCH_CD);
        self.toucher = Some(Paw::Cat(uid));
        self.juggles += i32::from(in_air);
        self.wake();
    }

    fn is_flying(&self) -> bool {
        !self.grounded && !self.afloat
    }

    fn step(&mut self, world: &mut GameWorld) {
        for (_, rest) in &mut self.rests {
            *rest -= STEP;
        }
        self.rests.retain(|(_, rest)| *rest > 0.0);
        if self.still >= SLEEP_AFTER {
            self.meet_cats(world);
            if self.still >= SLEEP_AFTER {
                if !self.has_floor(world) {
                    self.wake();
                }
                return;
            }
        }
        let gravity = GRAVITY * world.traits.world_gravity;
        self.afloat = world.space().tile_at(self.position).is_liquid();
        if self.afloat {
            self.velocity.y = (self.velocity.y() + (GRAVITY - BUOYANCY) * STEP) as f32;
            self.velocity = self.velocity - self.velocity * (WATER_DRAG * STEP).min(1.0);
        } else {
            let fall = self.velocity.y() + gravity * STEP;
            self.velocity.y = fall.min(BALL_MAX_SPEED) as f32;
        }
        self.velocity = self.velocity.limit_length(BALL_MAX_SPEED);
        self.go(world);
        if self.grounded {
            let mut run = self.velocity.x();
            if let Some(dip) = self.ledge.filter(|dip| dip.abs() > 0.001) {
                let along = dip / sqrt(1.0 + dip * dip);
                run = f64::from((run + gravity * along * LEDGE_ROLL * STEP) as f32);
            }
            self.velocity.x = move_toward(run, 0.0, BALL_ROLL * STEP) as f32;
        }
        self.spin += self.velocity.x() * STEP / RADIUS;
        self.meet_cats(world);
        self.meet_giant(world);
        self.still = if self.grounded && self.velocity.length() < 2.0 {
            self.still + STEP
        } else {
            0.0
        };
    }

    /// Летит на шаг вперёд и отскакивает от всего, что встретит.
    fn go(&mut self, world: &mut GameWorld) {
        let (from, fall) = (self.position, self.velocity.y());
        let space = world.space();
        let moved = space.move_body(Walker::Thing, from, self.velocity * STEP, SIZE);
        self.position = moved.position;
        let mut hits = moved.hit_y;
        if hits {
            self.ledge = None;
        } else if fall > 0.0 && !self.afloat {
            // Падал сквозь уступ дома — лёг на него или отскочил.
            let ledge = ledges::catch_ball(&world.ledges, RADIUS, from, self.position);
            if let Some((y, dip)) = ledge {
                self.position.y = (y - RADIUS) as f32;
                self.ledge = Some(dip);
                hits = true;
            }
        }
        if hits && fall > 0.0 {
            self.land(world, fall);
        } else if hits {
            self.velocity.y = (-self.velocity.y() * BALL_WALL) as f32;
            self.thud(world, fall.abs());
        } else if self.velocity.y().abs() > 1.0 {
            (self.grounded, self.ledge) = (false, None);
        }
        if moved.hit_x {
            let run = self.velocity.x();
            let side = if run > 0.0 { 1 } else { -1 };
            let is_rubber = world.space().rubber_beside(self.position, SIZE, (side, 0));
            let bounce = if is_rubber {
                BALL_BOUNCE_RUBBER
            } else {
                BALL_WALL
            };
            self.thud(world, run.abs());
            self.velocity.x = (-run * bounce) as f32;
        }
    }

    /// Упал на пол с такой скоростью: отскочил, а если медленно — лёг и катится. Набивать его больше не
    /// выйдет.
    fn land(&mut self, world: &mut GameWorld, fall: f64) {
        let is_rubber = world.space().rubber_beside(self.position, SIZE, (0, 1));
        let bounce = if is_rubber {
            BALL_BOUNCE_RUBBER
        } else {
            BALL_BOUNCE
        };
        if fall * bounce < BALL_REST {
            self.velocity.y = 0.0;
            if !core::mem::replace(&mut self.grounded, true) {
                self.end_juggle(world);
            }
            return;
        }
        self.velocity.y = (-fall * bounce) as f32;
        self.velocity.x = (self.velocity.x() * BALL_FLOOR_KEEP) as f32;
        self.grounded = false;
        self.thud(world, fall);
        self.end_juggle(world);
    }

    /// Сколько раз подряд его подбросили, говорят тому, кто коснулся последним.
    fn end_juggle(&mut self, world: &mut GameWorld) {
        let count = core::mem::take(&mut self.juggles);
        let player = self.last_player(world);
        let Some(who) = player.filter(|_| count >= BALL_JUGGLE_SAY) else {
            return;
        };
        let times = plural(count.into(), ["раз", "раза", "раз"]);
        let words = format!("Мячик подлетел {count} {times} подряд!");
        world.as_cat(who, |world| world.said.push(words));
    }

    /// Место котика, который коснулся его последним.
    fn last_player(&self, world: &GameWorld) -> Option<usize> {
        match self.toucher? {
            Paw::Cat(uid) => world.seat_of(uid),
            Paw::Giant | Paw::Clockwork(_) => None,
        }
    }

    fn has_floor(&self, world: &GameWorld) -> bool {
        let corner = self.position - SIZE * 0.5 + Vec2::new(0.0, 2.0);
        let on_ledge = || ledges::holds_ball(&world.ledges, RADIUS, self.position, LEDGE_HOLD);
        world.space().blocked_from(Walker::Thing, corner, SIZE)
            || self.ledge.is_some() && on_ledge()
    }

    fn thud(&self, world: &mut GameWorld, speed: f64) {
        if speed < 90.0 {
            return;
        }
        let share = (speed / 400.0).min(1.0);
        world.hear_from(self.position, Sound::Boing, -22.0 + 12.0 * share, 1.9);
    }

    /// Живые котики на улице, до которых он долетел или докатился.
    fn meet_cats(&mut self, world: &mut GameWorld) {
        for who in 0..world.players() {
            let (cat, uid) = (world.cat(who), world.uid_of(who));
            let is_open = cat.is_outside() && !self.ignores(Paw::Cat(uid));
            let body = (cat.position, cat.size());
            if is_open && touches(body, RADIUS - 1.0, self.position) {
                self.bump(world, who);
            }
        }
    }

    /// Большой Мур — мягкая стенка: мячик, который в него летит, отскакивает от пуза и падает у лап, а
    /// оттуда Мур его отобьёт. Лежащий и тот, что катится прочь, он не толкает.
    fn meet_giant(&mut self, world: &mut GameWorld) {
        let Some(giant) = world.giant.as_ref().filter(|_| !self.ignores(Paw::Giant)) else {
            return;
        };
        let gap = self.position - giant.body.position;
        let reach = giant::SIZE * 0.5 + Vec2::new(RADIUS - 1.0, RADIUS - 1.0);
        let run = self.velocity.x();
        let side = if gap.x().abs() > 0.5 {
            gap.x().signum()
        } else {
            -sign(run)
        };
        let is_near = gap.x().abs() <= reach.x() && gap.y().abs() <= reach.y();
        if !is_near || run * side >= -30.0 {
            return;
        }
        self.velocity.x = (side * (run.abs() * GIANT_BELLY).max(30.0)) as f32;
        self.ignore(Paw::Giant, BELLY_REST);
        world.hear_from(self.position, Sound::Step, -12.0, 1.1);
    }

    /// Котик задел его телом: на бегу, головой или наступил.
    fn bump(&mut self, world: &mut GameWorld, who: usize) {
        let (cat, uid) = (world.cat(who), world.uid_of(who));
        let (run, fall) = (cat.velocity.x(), cat.velocity.y());
        let gap = self.position - cat.position;
        let half = cat.size().y() * 0.5;
        let side = if gap.x().abs() > 0.5 {
            gap.x().signum()
        } else {
            cat.facing.into()
        };
        let in_air = self.is_flying();
        let (x, y) = (self.velocity.x(), self.velocity.y());
        self.velocity = if gap.y() < -half + 4.0 && fall < 60.0 {
            // Удар головой: вверх и немного туда, куда котик идёт.
            let up = BALL_HEADER.max(BALL_HEADER - fall * 0.5);
            Vec2::new(run * 0.7 + side * 25.0, -up)
        } else if gap.y() > half - 4.0 && fall > 40.0 {
            // Наступил сверху — мячик выскальзывает вбок.
            Vec2::new(side * 170.0 + run * 0.5, -90.0)
        } else if run.abs() >= 20.0 {
            let up = 95.0 + run.abs() * 0.35;
            let ahead = run * BALL_DRIBBLE + run.signum() * 35.0;
            Vec2::new(ahead, y.min(-up))
        } else if x.abs() >= 30.0 || y.abs() >= 30.0 {
            // Котик стоит, и мячик отскакивает от него, как от мягкой стенки.
            Vec2::new(side * (x.abs() * 0.5).max(40.0), y)
        } else {
            return;
        };
        self.touch(uid, in_air);
        world.hear_from(self.position, Sound::Step, -9.0, 1.7);
    }
}

impl GameWorld {
    /// Летят и катятся мячики, которые были здесь до этого шага. Тех, чей номер больше `born`, бросили на
    /// нём самом: они двинутся со следующего.
    pub(super) fn move_balls(&mut self, born: u32) {
        let mut balls = core::mem::take(&mut self.balls.list);
        for ball in balls.iter_mut().filter(|ball| ball.number <= born) {
            ball.step(self);
        }
        self.balls.list = balls;
        self.watch_hoops();
    }

    /// Котик бросает мячик из лапы туда, куда показывает, а баскетбольный — дугой в эту точку. Показал
    /// рядом с кольцом — мяч летит в его середину (`Player._throw_ball`).
    pub(super) fn throw_ball(&mut self, input: Input) {
        if self.paws.throw > 0.0 {
            return;
        }
        let (hero, aim) = (&self.hero, input.hands.at);
        let hand = hero.position.offset(0.0, -HAND_UP);
        let ahead = f64::from(hero.facing);
        let is_aimed = aim.x.is_finite() && aim.y.is_finite() && (aim - hand).length() >= 2.0;
        let (skin, velocity) = if self.bag.selected_stack().item == Item::BASKETBALL {
            let hoop = || self.hoop_near(aim, BASKET_AIM).unwrap_or(aim);
            let to = if is_aimed {
                hoop()
            } else {
                hand + Vec2::new(ahead * AHEAD.x(), AHEAD.y())
            };
            (Skin::Basket, arc(hand, to, self.ball_gravity()))
        } else {
            let way = if is_aimed {
                aim - hand
            } else {
                Vec2::new(ahead, 0.0)
            };
            let velocity = way.normalized() * BALL_THROW + Vec2::new(0.0, -BALL_THROW_UP);
            (Skin::of(self.sower.dna), velocity)
        };
        self.paws.throw = STAR_THROW_CD;
        self.bag.spend_held();
        let thrower = Paw::Cat(self.uid);
        let rests = Vec::from([(thrower, THROWN_REST)]);
        self.add_ball(hand, velocity, skin, Some(thrower), rests);
        self.hear(Sound::Place, -10.0, 1.6);
    }

    fn ball_gravity(&self) -> f64 {
        GRAVITY * self.traits.world_gravity
    }

    /// Мячик выкатился сам, ничьей лапой: так его даёт сосед по миру.
    pub(super) fn roll_ball_out(&mut self, at: Vec2, velocity: Vec2, item: Item) {
        let skin = if item == Item::BASKETBALL {
            Skin::Basket
        } else {
            Skin::Plain
        };
        self.add_ball(at, velocity, skin, None, Vec::new());
    }

    /// Новый мячик. Лишний, самый старый, ложится вещью.
    fn add_ball(
        &mut self,
        position: Vec2,
        velocity: Vec2,
        skin: Skin,
        toucher: Option<Paw>,
        rests: Vec<(Paw, f64)>,
    ) {
        while self.balls.list.len() >= BALL_MAX as usize {
            let oldest = self.balls.list.remove(0);
            self.drops
                .lay(Stack::new(oldest.item(), 1), oldest.position);
        }
        self.balls.born += 1;
        self.balls.list.push(Ball {
            position,
            velocity,
            skin,
            spin: 0.0,
            grounded: false,
            afloat: false,
            ledge: None,
            juggles: 0,
            toucher,
            rests,
            still: 0.0,
            number: self.balls.born,
        });
    }

    /// Мячик, по которому придётся взмах лапы.
    pub(super) fn ball_at_hand(&self, at: Vec2) -> Option<usize> {
        let near = self.balls.near(at, BALL_KICK_AIM);
        let away = |i: usize| self.balls.list[i].position.distance_to(self.hero.position);
        near.filter(|&i| away(i) <= REACH)
    }

    /// Взмах: мячик летит от котика в сторону прицела, а с прицелом на самом котике — вперёд.
    pub(super) fn kick_ball(&mut self, i: usize, at: Vec2) {
        self.hero.claws = KICK_CD;
        let mut way = at - self.hero.position;
        if way.length() < 6.0 {
            way = Vec2::new(self.hero.facing.into(), -0.3);
        }
        let ball = &mut self.balls.list[i];
        let in_air = ball.is_flying();
        ball.velocity = way.normalized() * BALL_KICK + Vec2::new(0.0, -110.0);
        ball.touch(self.uid, in_air);
        let at = ball.position;
        self.omens.push(Omen::Kicked { at });
    }

    /// Большой Мур отбивает мячик навесом: на `way` точек вбок со скоростью `run`, от и до.
    pub(super) fn lob_ball(&mut self, number: u32, way: f64, up: f64, run: (f64, f64)) {
        let velocity = lob(way, up, self.ball_gravity(), run);
        self.bat_ball(number, velocity, Some(Paw::Giant));
    }

    /// Заводной котик пинает ближайший к столбцу `x` мячик из этой рамки: по ровному полу тот ляжет в пяти
    /// клетках, и по нему можно рассчитать ленту. `false` — пинать нечего (`ClockworkConsole._kick`).
    pub(super) fn kick_from(&mut self, zone: Rect, x: f64, side: f64, console: Cell) -> bool {
        let gap = |ball: &&Ball| (ball.position.x() - x).abs();
        let near = self.balls.list.iter();
        let near = near.filter(|ball| zone.contains(ball.position.x, ball.position.y));
        let Some(ball) = near.min_by(|a, b| gap(a).total_cmp(&gap(b))) else {
            return false;
        };
        let (number, way) = (ball.number, side * f64::from(CLOCKWORK_KICK_CELLS * 16));
        let velocity = lob_to_rest(way, CLOCKWORK_KICK_UP, self.ball_gravity());
        self.bat_ball(number, velocity, Some(Paw::Clockwork(console)));
        true
    }

    /// Лапа соседа, Большого Мура или заводного котика: серия набивания кончилась, мячик летит с этой
    /// скоростью.
    fn bat_ball(&mut self, number: u32, velocity: Vec2, paw: Option<Paw>) {
        let mut balls = core::mem::take(&mut self.balls.list);
        if let Some(ball) = balls.iter_mut().find(|ball| ball.number == number) {
            ball.end_juggle(self);
            ball.velocity = velocity.limit_length(BALL_MAX_SPEED);
            ball.toucher = paw;
            if let Some(paw) = paw {
                ball.ignore(paw, BAT_REST);
            }
            ball.wake();
            self.hear_from(ball.position, Sound::Hit, -10.0, 1.3);
        }
        self.balls.list = balls;
    }

    /// Мячик, который котик заберёт клавишей E.
    pub fn ball_beside(&self) -> Option<usize> {
        self.balls.near(self.hero.position, BALL_PICK)
    }

    /// Забрать его в рюкзак. `false` — места нет, мячик остался.
    pub(super) fn take_ball(&mut self, i: usize) -> bool {
        let stack = Stack::new(self.balls.list[i].item(), 1);
        let fits = self.bag.add(&self.catalog, stack).is_empty();
        if fits {
            self.balls.list.remove(i);
            self.hear(Sound::Pickup, -8.0, 1.3);
        }
        fits
    }

    /// Место ближайшего живого котика на улице, не дальше `limit`: ему и пас.
    pub(super) fn playmate(&self, at: Vec2, limit: f64) -> Option<usize> {
        let who = self.cat_near(at, |hero| hero.is_outside())?;
        (self.cat(who).position.distance_to(at) < limit).then_some(who)
    }

    /// Мячик в постройке: на нажимной плитке, в воротах. Чужие лапы его оттуда не выбивают.
    pub(super) fn is_in_scheme(&self, ball: &Ball) -> bool {
        let (x, y) = cell_of(ball.position);
        self.building_at(Cell { x, y }).is_some()
    }
}
