//! Жители и горожане играют с мячиком (scripts/entities/ball_chaser.gd, ADR-022 §§ 9–10). Мячик лёг на
//! улице соседа — он подбегает, встаёт за ним и пинает навесом к котику. Котик отошёл, но мячик у него на
//! экране, — соседи пасуют друг другу, и мячик останавливается у того, кому его отдали.
//!
//! К мячику бежит тот, чьё место ближе. Мячик в постройке — на плитке, в воротах — они не трогают, через
//! яму и стену за ним не бегут, а без зрителя не играют.

use super::{lob, lob_to_rest, Ball};
use crate::{
    ball::RADIUS,
    body::{cell_of, nearly},
    catalog::balance::*,
    math::Vec2,
    state::State,
    world::{folk::Walker, GameWorld, STEP},
    worldgen::Cell,
};
use alloc::{borrow::ToOwned, string::String};

/// Как часто сосед оглядывается на мячики.
const LOOK: f64 = 0.25;
/// Встаёт в стольких пикселях от мячика.
const STAND_OFF: f64 = 9.0;
/// Столько секунд машет лапой. Мячик улетел из-под лап у того, кто был ближе `SWING_NEAR`, — он всё
/// равно махнёт.
const SWING: f64 = 0.35;
const SWING_NEAR: f64 = 20.0;
/// Мячик на полу соседа, если низ мячика не дальше стольких пикселей от его ступней.
const FLOOR_SLOP: f64 = 6.0;
/// Котик стоит над мячиком — пинают на столько в сторону. Ближе `OVER` он «над ним».
const ASIDE: f64 = 64.0;
const OVER: f64 = 20.0;
/// Пас котику летит вбок не медленнее и не быстрее этого.
const PASS_RUN: (f64, f64) = (70.0, 240.0);
/// Что говорит, отдавая пас, и сколько секунд висит облачко.
const CALLS: [&str; 4] = ["Лови!", "Пас!", "Держи мячик!", "Давай ещё!"];
const CALL: f64 = 1.6;

/// Как сосед играет.
#[derive(Clone, Debug, PartialEq, State)]
pub(in crate::world) struct Chaser {
    /// Его место: к мячику бежит тот, чьё ближе.
    post: f64,
    /// Улица, где мячик — его дело, и где он гуляет сам.
    pub zone: (f64, f64),
    walk: (f64, f64),
    /// Высота его пола.
    feet: f64,
    /// Улица ещё дотянется до середины пути к соседу: её меряют, когда впервые посмотрят на мячик.
    is_shared: bool,
    play: Play,
    /// Через сколько секунд снова посмотрит на мячики и захочет играть.
    look: f64,
    rest: f64,
    /// Сколько раз он пнул мячик и сколько раз при этом что-то сказал.
    kicks: usize,
    calls: usize,
}

#[derive(Clone, Copy, Debug, PartialEq, State)]
enum Play {
    Idle,
    /// Бежит к мячику или уже ждёт у него.
    Chase {
        /// Номер мячика и сколько секунд он с тех пор лежит.
        ball: u32,
        lain: f64,
        /// Куда встать и как быстро туда бежать.
        stand: f64,
        speed: f64,
        is_ready: bool,
    },
    /// Машет лапой, столько ещё секунд.
    Swing(f64),
}

/// Сосед, который играет с мячиком: житель или горожанин.
pub(in crate::world) trait Neighbor {
    fn body(&self) -> &Walker;
    fn body_mut(&mut self) -> &mut Walker;
    /// Сказать что-то на столько секунд.
    fn call(&mut self, words: String, seconds: f64);

    fn chaser(&self) -> &Chaser {
        &self.body().chaser
    }

    fn chaser_mut(&mut self) -> &mut Chaser {
        &mut self.body_mut().chaser
    }
}

/// Кому пас и где он.
#[derive(Clone, Copy)]
struct Pass {
    to: f64,
    /// Это котик, а не сосед.
    is_hero: bool,
}

/// С какой скоростью бежать к мячику издалека: чем дальше, тем быстрее.
fn pace(way: f64) -> f64 {
    (way / NPC_BALL_RUN_TIME).clamp(NPC_BALL_RUN, NPC_BALL_SPRINT)
}

impl Chaser {
    /// `is_shared` — улица соседа тянется до середины пути к другому, а пока вокруг `zone`.
    pub fn new(post: f64, feet: f64, zone: (f64, f64), walk: (f64, f64), is_shared: bool) -> Self {
        Self {
            post,
            zone,
            walk,
            feet,
            is_shared,
            play: Play::Idle,
            look: 0.0,
            rest: 0.0,
            kicks: 0,
            calls: 0,
        }
    }

    /// Замахнулся: у рисунка лапа вперёд и подскок.
    pub fn swings(&self) -> bool {
        matches!(self.play, Play::Swing(_))
    }

    /// Забыть о мячике: ночь, гость, мышка.
    pub fn stop(&mut self) {
        self.play = Play::Idle;
    }

    /// Сосед в числах: по ним его сверяют с игрой.
    pub fn numbers(&self) -> [f64; 5] {
        let (state, lain) = match self.play {
            Play::Idle => (0.0, 0.0),
            Play::Chase { lain, is_ready, .. } => (1.0 + f64::from(u8::from(is_ready)), lain),
            Play::Swing(_) => (3.0, 0.0),
        };
        [state, lain, self.rest, self.zone.0, self.zone.1]
    }

    /// Сколько мячик должен пролежать до удара: столько бегут к нему с дальнего края прогулки.
    fn wait(&self, x: f64) -> f64 {
        let far = (x - self.walk.0).abs().max((self.walk.1 - x).abs()) + STAND_OFF;
        far / pace(far) + NPC_BALL_WAIT
    }

    fn shares_floor(&self, other: &Self) -> bool {
        (other.feet - self.feet).abs() <= FLOOR_SLOP
    }
}

/// Улица соседа `who`: до середины пути к другому слева и справа на том же полу, а где его нет —
/// небольшой кусок.
fn share_street<T: Neighbor>(group: &[T], who: usize) -> (f64, f64) {
    let own = group[who].chaser();
    let (mut left, mut right) = (f64::INFINITY, f64::INFINITY);
    for (i, other) in group.iter().map(Neighbor::chaser).enumerate() {
        let gap = other.post - own.post;
        if i == who || !own.shares_floor(other) {
            continue;
        } else if gap < 0.0 {
            left = left.min(-gap);
        } else if gap > 0.0 {
            right = right.min(gap);
        }
    }
    let half = |gap: f64| {
        if gap.is_finite() {
            (gap * 0.5).min(NPC_BALL_FAR)
        } else {
            NPC_BALL_ZONE
        }
    };
    (own.post - half(left), own.post + half(right))
}

/// Лежит ли мячик на улице соседа и на его полу.
fn covers<T: Neighbor>(group: &mut [T], who: usize, at: Vec2) -> bool {
    if group[who].chaser().is_shared {
        let zone = share_street(group, who);
        let chaser = group[who].chaser_mut();
        (chaser.zone, chaser.is_shared) = (zone, false);
    }
    let chaser = group[who].chaser();
    let (left, right) = chaser.zone;
    let is_low = (at.y() + RADIUS - chaser.feet).abs() <= FLOOR_SLOP;
    (left..=right).contains(&at.x()) && is_low
}

/// Он ближе к мячику, чем другие, чья улица его накрыла. Из равных — первый.
fn is_nearest<T: Neighbor>(group: &mut [T], who: usize, at: Vec2) -> bool {
    let away = |chaser: &Chaser| (chaser.post - at.x()).abs();
    let own = away(group[who].chaser());
    for other in 0..group.len() {
        if other == who || !covers(group, other, at) {
            continue;
        }
        let gap = away(group[other].chaser());
        if gap < own || other < who && nearly(gap, own) {
            return false;
        }
    }
    true
}

impl GameWorld {
    /// Шаг соседа `who`. `true` — он занят мячиком: гулять и смотреть на котика ему некогда.
    pub(in crate::world) fn play_ball<T: Neighbor>(&mut self, group: &mut [T], who: usize) -> bool {
        let chaser = group[who].chaser_mut();
        chaser.rest = (chaser.rest - STEP).max(0.0);
        if let Play::Swing(left) = &mut chaser.play {
            *left -= STEP;
            if *left <= 0.0 {
                (chaser.play, chaser.rest) = (Play::Idle, NPC_BALL_REST);
            }
            return true;
        }
        chaser.look = (chaser.look - STEP).max(0.0);
        if chaser.play == Play::Idle {
            if self.balls.list.is_empty() || chaser.look > 0.0 || chaser.rest > 0.0 {
                return false;
            }
            chaser.look = LOOK;
            if !self.spot_ball(group, who) {
                return false;
            }
        }
        self.chase_ball(group, who)
    }

    /// Найти мячик, за которым сосед побежит.
    fn spot_ball<T: Neighbor>(&self, group: &mut [T], who: usize) -> bool {
        let mut balls = self.balls.list.iter();
        let Some(ball) = balls.find(|ball| ball.is_resting() && self.wants(group, who, ball))
        else {
            return false;
        };
        // Встаёт за мячиком, с той стороны, откуда бить.
        let at = ball.position;
        let pass = self
            .choose_pass(group, who, at)
            .map_or(at.x(), |pass| pass.to);
        let stand = at.x() - (pass - at.x()).signum() * STAND_OFF;
        let body = group[who].body_mut();
        body.chaser.play = Play::Chase {
            ball: ball.number,
            lain: 0.0,
            stand,
            speed: pace((stand - body.at.x()).abs()),
            is_ready: false,
        };
        true
    }

    /// Мячик на улице соседа и ближе всех к его месту, не в постройке, дорога к нему ровная, и есть кому
    /// отдать пас.
    fn wants<T: Neighbor>(&self, group: &mut [T], who: usize, ball: &Ball) -> bool {
        let at = ball.position;
        let (x, y) = cell_of(at);
        if !covers(group, who, at) || self.building_at(Cell { x, y }).is_some() {
            return false;
        }
        let body = group[who].body();
        let (left, right) = body.chaser.walk;
        self.choose_pass(group, who, at).is_some()
            && body.is_clear(&self.cells, left.min(at.x()), right.max(at.x()))
            && is_nearest(group, who, at)
    }

    /// Котику рядом, а если он дальше, но мячик у него на экране, — соседу.
    fn choose_pass<T: Neighbor>(&self, group: &[T], who: usize, at: Vec2) -> Option<Pass> {
        let x = at.x();
        if let Some(hero) = self.playmate(at, NPC_BALL_PASS) {
            let is_aside = (hero.x() - x).abs() > OVER;
            let home = if group[who].chaser().post >= x {
                ASIDE
            } else {
                -ASIDE
            };
            return Some(Pass {
                to: if is_aside { hero.x() } else { x + home },
                is_hero: true,
            });
        }
        self.playmate(at, NPC_BALL_WATCH)?;
        // Ближний к мячику сосед на том же полу, до которого он докатится.
        let body = group[who].body();
        let mut best = None;
        let mut limit = NPC_BALL_MATE;
        for (i, other) in group.iter().map(Neighbor::chaser).enumerate() {
            let away = (other.post - x).abs();
            let is_mate = i != who && body.chaser.shares_floor(other) && away < limit;
            if is_mate && away > STAND_OFF * 2.0 && body.is_clear(&self.cells, x, other.post) {
                (best, limit) = (Some(other.post), away);
            }
        }
        best.map(|to| Pass { to, is_hero: false })
    }

    /// Бежит к мячику, ждёт у него и бьёт.
    fn chase_ball<T: Neighbor>(&mut self, group: &mut [T], who: usize) -> bool {
        let chaser = group[who].chaser_mut();
        let Play::Chase {
            ball: number,
            stand,
            speed,
            is_ready,
            ..
        } = chaser.play
        else {
            return false;
        };
        let Some(ball) = self.balls.find(number) else {
            chaser.stop();
            return false;
        };
        let (at, run) = (ball.position, ball.velocity.x());
        let x = group[who].body().at.x();
        if !ball.is_resting() {
            // Мячик улетел из-под лап.
            let is_near = is_ready || (x - stand).abs() <= SWING_NEAR;
            if is_near {
                let to_hero = self.playmate(at, NPC_BALL_PASS).is_some();
                swing(&mut group[who], run, to_hero);
            } else {
                group[who].chaser_mut().stop();
            }
            return is_near;
        }
        if group[who].chaser().look <= 0.0 {
            group[who].chaser_mut().look = LOOK;
            if !self.wants(group, who, ball) {
                group[who].chaser_mut().stop();
                return false;
            }
        }
        let way = stand - x;
        let is_there = way.abs() <= 1.0;
        let body = group[who].body_mut();
        let Play::Chase { lain, is_ready, .. } = &mut body.chaser.play else {
            return false;
        };
        *lain += STEP;
        *is_ready = is_there;
        let is_time = *lain >= body.chaser.wait(at.x());
        if !is_there {
            body.facing = if way > 0.0 { 1 } else { -1 };
            body.walk(way.signum() * way.abs().min(speed * STEP));
            return true;
        }
        body.face(at.x());
        if is_time {
            self.pass_ball(group, who, number, at);
        }
        true
    }

    /// Удар. Котику — навесом, чтобы мячик прилетел к нему, соседу — чтобы остановился у его места.
    fn pass_ball<T: Neighbor>(&mut self, group: &mut [T], who: usize, number: u32, at: Vec2) {
        let Some(pass) = self.choose_pass(group, who, at) else {
            group[who].chaser_mut().stop();
            return;
        };
        let way = pass.to - at.x();
        let side = if way >= 0.0 { 1.0 } else { -1.0 };
        let velocity = if pass.is_hero {
            let Vec2 { x, y } = lob(way, NPC_BALL_UP, self.ball_gravity());
            let run = f64::from(x).abs().clamp(PASS_RUN.0, PASS_RUN.1);
            Vec2::new(side * run, y.into())
        } else {
            lob_to_rest(way, NPC_BALL_UP, self.ball_gravity())
        };
        self.bat_ball(number, velocity);
        swing(&mut group[who], side, pass.is_hero);
    }
}

/// Взмах лапой в эту сторону. Пас котику — через раз со словом.
fn swing<T: Neighbor>(cat: &mut T, side: f64, to_hero: bool) {
    let body = cat.body_mut();
    if side != 0.0 {
        body.facing = if side > 0.0 { 1 } else { -1 };
    }
    body.stride = 0.0;
    let is_silent = body.speech.is_none();
    let chaser = &mut body.chaser;
    chaser.play = Play::Swing(SWING);
    chaser.kicks += 1;
    if to_hero && is_silent && chaser.kicks % 2 == 1 {
        let words = CALLS[chaser.calls % CALLS.len()];
        chaser.calls += 1;
        cat.call(words.to_owned(), CALL);
    }
}
