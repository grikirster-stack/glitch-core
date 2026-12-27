//! Мур и мячик (ADR-022 § 9): спокойный Мур подходит к мячику и с замахом отбивает его лапой навесом к
//! котику — выходит игра в пас. За мячиком он от дома не уходит, а без котика рядом не играет. Наигрался —
//! отдыхает. Наград за это нет.

use super::{sign, GameWorld, Giant, HEARTS, STEP, TELL_GAP};
use crate::{catalog::balance::*, math::Vec2, sound::Sound, state::State, world::ball::Ball};

/// Как часто он оглядывается на мячики. Идёт дольше стольких секунд и не дошёл — бросает.
const LOOK: f64 = 0.2;
const WALK: f64 = 6.0;
/// Мячик по росту: от «чуть выше головы» до пола под лапами.
const TALL: (f64, f64) = (-35.0, 25.0);
/// Замахнулся, а мячик чуть откатился — всё равно попадёт.
const SLACK: f64 = 10.0;
/// Котик вплотную — отбивает на столько перед собой.
const CLOSE: f64 = 24.0;
const AHEAD: f64 = 48.0;
/// Пас летит вбок не медленнее и не быстрее этого.
const RUN: (f64, f64) = (80.0, 330.0);

const PLAYS: &str = "Большой Мур отбил мячик лапой: он играет с тобой в пас!";

#[derive(Clone, Debug, State)]
pub(super) struct Play {
    /// Номер мячика, с которым играет.
    ball: Option<u32>,
    look: f64,
    /// Сколько секунд к нему идёт.
    walked: f64,
    pub windup: f64,
    pub rest: f64,
    /// Наигрался или упёрся: столько секунд на мячики не смотрит.
    pub bored: f64,
    /// Удары подряд и когда бил в прошлый раз, по часам мира.
    pub run: i32,
    last: f64,
}

impl Play {
    pub fn new() -> Self {
        Self {
            ball: None,
            look: 0.0,
            walked: 0.0,
            windup: 0.0,
            rest: 0.0,
            bored: 0.0,
            run: 0,
            last: f64::NEG_INFINITY,
        }
    }

    /// Спит, сердится, идёт домой — не до мячика.
    pub fn stop(&mut self) {
        (self.ball, self.windup) = (None, 0.0);
    }

    /// Шёл к мячику и не дошёл: лбом в стену не стоит.
    pub fn give_up(&mut self) {
        if self.ball.take().is_some() {
            self.bored = self.bored.max(GIANT_BALL_GIVE_UP);
        }
    }
}

fn is_tall(gap: Vec2) -> bool {
    TALL.0 < gap.y() && gap.y() < TALL.1
}

fn in_paw(gap: Vec2, slack: f64) -> bool {
    gap.x().abs() <= GIANT_PAW_REACH + slack && is_tall(gap)
}

impl Giant {
    /// Занят мячиком: с какой скоростью к нему идти. `None` — гуляет, как обычно.
    pub(super) fn play_ball(&mut self, world: &mut GameWorld) -> Option<f64> {
        let play = &mut self.play;
        if play.windup > 0.0 {
            play.windup -= STEP;
            if play.windup <= 0.0 {
                self.bat(world);
            }
            return Some(0.0);
        }
        play.look -= STEP;
        if play.look <= 0.0 {
            play.look = LOOK;
            let seen = self.find_ball(world);
            if seen != self.play.ball {
                self.play.walked = 0.0;
            }
            self.play.ball = seen;
        }
        let ball = self.play.ball.and_then(|number| world.balls.find(number));
        let Some(ball) = ball.filter(|ball| self.likes(world, ball)) else {
            self.play.ball = None;
            return None;
        };
        let gap = ball.position - self.body.position;
        if gap.x().abs() > 2.0 {
            self.facing = if gap.x > 0.0 { 1 } else { -1 };
        }
        let play = &mut self.play;
        if in_paw(gap, 0.0) {
            play.walked = 0.0;
            if play.rest <= 0.0 {
                play.windup = GIANT_BALL_WINDUP;
            }
        } else if gap.x().abs() > GIANT_PAW_REACH * 0.5 {
            play.walked += STEP;
            if play.walked > WALK {
                play.walked = 0.0;
                play.give_up();
                return None;
            }
            return Some(sign(gap.x()) * GIANT_BALL_SPEED);
        }
        Some(0.0)
    }

    /// Ближайший мячик, с которым он станет играть.
    fn find_ball(&self, world: &GameWorld) -> Option<u32> {
        if self.play.bored > 0.0 {
            return None;
        }
        let at = self.body.position;
        let balls = world
            .balls
            .list
            .iter()
            .filter(|ball| self.likes(world, ball));
        let away = |ball: &Ball| ball.position.distance_to(at);
        let best = balls.min_by(|a, b| away(a).total_cmp(&away(b)))?;
        world.playmate(at, GIANT_BALL_PASS)?;
        Some(best.number)
    }

    /// Годится ли мячик: на виду, не дальше прогулки от дома, не в воде и не в постройке. Лежащий — только
    /// на его полу, а летящего он провожает взглядом и ждёт.
    fn likes(&self, world: &GameWorld, ball: &Ball) -> bool {
        let gap = ball.position - self.body.position;
        let is_near = gap.length() <= GIANT_BALL_SEE;
        let from_home = (ball.position.x() - self.home.x()).abs();
        is_near
            && from_home <= GIANT_WANDER + GIANT_PAW_REACH
            && !ball.afloat
            && !world.is_in_scheme(ball)
            && (!ball.is_resting() || is_tall(gap))
    }

    /// Удар лапой навесом к ближайшему котику. Пока он замахивался, мячик мог и укатиться.
    fn bat(&mut self, world: &mut GameWorld) {
        self.play.rest = GIANT_BALL_GAP;
        let at = self.body.position;
        let ball = self.play.ball.and_then(|number| world.balls.find(number));
        let ball = ball.filter(|ball| !world.is_in_scheme(ball));
        let Some(ball) = ball.filter(|ball| in_paw(ball.position - at, SLACK)) else {
            return;
        };
        let (number, from) = (ball.number, ball.position);
        let Some(who) = world.playmate(at, GIANT_BALL_PASS) else {
            return;
        };
        let gap = world.cat(who).position.x - from.x;
        let way = if gap.abs() < CLOSE as f32 {
            f64::from(self.facing) * AHEAD
        } else {
            gap.into()
        };
        self.facing = if way > 0.0 { 1 } else { -1 };
        world.lob_ball(number, way, GIANT_BALL_UP, RUN);
        self.hear(world, Sound::Hit, -6.0, 0.6);
        let now = world.clock.seconds;
        let is_rally = (0.0..=GIANT_BALL_RALLY).contains(&(now - self.play.last));
        self.play.run = if is_rally { self.play.run + 1 } else { 1 };
        self.play.last = now;
        if self.play.run % GIANT_BALL_HAPPY == 0 {
            self.hearts = HEARTS;
            self.hear(world, Sound::CatMeow, -8.0, 0.6);
        }
        if self.play.run >= GIANT_BALL_TIRED {
            (self.play.run, self.play.ball) = (0, None);
            self.play.bored = GIANT_BALL_REST;
        }
        world.as_cat(who, |world| {
            if !(0.0..TELL_GAP).contains(&(now - world.lessons.passes)) {
                world.lessons.passes = now;
                world.said.push(PLAYS.into());
            }
        });
    }
}
