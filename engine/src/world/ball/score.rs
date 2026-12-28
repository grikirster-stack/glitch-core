//! Ворота и баскетбольное кольцо (scripts/machines/toy_goal.gd, toy_hoop.gd, ADR-022): мячик влетел —
//! счёт растёт, гремит салют, а луч, пока висит «ГОЛ!», проходит насквозь. Сетка ворот держит мячик и
//! выкатывает его на поле, а сквозь кольцо он падает.

use super::{Ball, Paw};
use crate::{
    ball::RADIUS,
    body::center,
    canvas::Rect,
    catalog::balance::*,
    clockwork::tasks::{Solved, Task},
    godot::Variant,
    math::Vec2,
    sound::Sound,
    state::State,
    world::{Firework, GameWorld, Work, STEP},
    worldgen::Cell,
};
use alloc::{format, vec::Vec};

/// Мячик, упавший на ворота, откатывается за них не медленнее этого: на перекладине он не лежит.
const ROLL_OFF: f64 = 70.0;
/// Кольцо от середины стойки: где оно начинается у щита, где кончается и на сколько выше клетки висит.
const RING: (f64, f64) = (3.0, 22.0);
const RING_UP: f64 = 38.0;
/// Мяч попал, если прошёл не ближе этого к краям кольца. Сквозь сетку он падает не быстрее `NET_FALL`.
const RING_MARGIN: f64 = 2.5;
const NET_FALL: f64 = 130.0;
/// Дальше этого от кольца мяч его не заденет.
const RING_ZONE: (f64, f64) = (48.0, 64.0);
/// Столько секунд колышется сетка.
const SWISH: f64 = 0.8;

/// Чем ворота отличаются от кольца.
struct Rules {
    /// Клеток в высоту: над ними салют.
    tall: i32,
    /// До скольки растёт счёт и сколько секунд висит надпись.
    most: i32,
    flash: f64,
    /// Что говорят о попадании: возглас, чем забили и где счёт.
    words: [&'static str; 3],
    /// Что отвечают на E: счёт обнулён, а то и так был ноль.
    cleared: [&'static str; 2],
    /// Громкость салюта и его тон.
    sound: (f64, f64),
}

const GOAL: Rules = Rules {
    tall: 3,
    most: GOAL_MAX,
    flash: GOAL_FLASH,
    words: ["Гол!", "Удар", "В этих воротах"],
    cleared: [
        "Счёт этих ворот обнулён.",
        "Счёт этих ворот и так ноль. Забей в них мячик!",
    ],
    sound: (-6.0, 1.1),
};
const HOOP: Rules = Rules {
    tall: 4,
    most: HOOP_MAX,
    flash: HOOP_FLASH,
    words: ["Попал!", "Бросок", "В этом кольце"],
    cleared: [
        "Счёт этого кольца обнулён.",
        "Счёт этого кольца и так ноль. Брось в него мяч!",
    ],
    sound: (-8.0, 1.3),
};

/// Счёт ворот или кольца.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Score {
    pub count: i32,
    /// Сколько секунд ещё висит «ГОЛ!» или «ПОПАЛ!» и колышется сетка кольца.
    pub flash: f64,
    pub swish: f64,
    /// Номер последнего попадания, по кругу: от него зависит вид салюта.
    hits: u8,
    /// Мячики в сетке ворот и сколько секунд им ещё лежать.
    held: Vec<(u32, f64)>,
    /// Где был каждый мячик шаг назад: по этому видно, с какой стороны он пришёл.
    seen: Vec<(u32, Vec2)>,
}

impl Score {
    pub(in crate::world) fn read(saved: &Variant) -> Self {
        Self {
            count: saved.int("score", 0).clamp(0, GOAL_MAX.into()) as i32,
            ..Self::default()
        }
    }

    pub(in crate::world) fn save(&self, file: &mut Variant) {
        file.set("score", self.count);
    }

    /// Номер последнего попадания и сколько мячиков лежит в сетке: по ним счёт сверяют с игрой.
    pub fn marks(&self) -> (u8, usize) {
        (self.hits, self.held.len())
    }

    /// Постройку повернули. Мячики в сетке отпущены: створ теперь с другой стороны.
    pub(in crate::world) fn turn(&mut self) {
        self.held.clear();
        self.seen.clear();
    }

    /// Запомнить, где мячик. Возвращает его место шаг назад, а новый стоял тут же.
    fn follow(&mut self, ball: &Ball) -> Vec2 {
        let at = ball.position;
        let mut places = self.seen.iter_mut();
        if let Some((_, seen)) = places.find(|(number, _)| *number == ball.number) {
            return core::mem::replace(seen, at);
        }
        self.seen.push((ball.number, at));
        at
    }

    /// Мячик забрали — о нём забывают.
    fn forget_gone(&mut self, balls: &[Ball]) {
        let stays = |number| balls.iter().any(|ball| ball.number == number);
        self.seen.retain(|(number, _)| stays(*number));
        self.held.retain(|(number, _)| stays(*number));
    }

    /// Надпись гаснет, сетка успокаивается. `true` — погасла на этом шаге.
    pub(in crate::world) fn fade(&mut self) -> bool {
        let shines = self.flash > 0.0;
        self.flash = (self.flash - STEP).max(0.0);
        self.swish = (self.swish - STEP).max(0.0);
        shines && self.flash <= 0.0
    }
}

impl Work {
    /// Счёт, если это ворота или кольцо.
    pub fn score(&self) -> Option<&Score> {
        match self {
            Self::Goal(score) | Self::Hoop(score) => Some(score),
            _ => None,
        }
    }

    pub(in crate::world) fn score_mut(&mut self) -> Option<&mut Score> {
        match self {
            Self::Goal(score) | Self::Hoop(score) => Some(score),
            _ => None,
        }
    }
}

/// Створ ворот: их клетка и две над ней.
fn mouth(Cell { x, y }: Cell) -> Rect {
    let corner = |cell: i32| (cell * 16) as f32;
    Rect::new(
        corner(x),
        corner(y + 1 - GOAL.tall),
        16.0,
        corner(GOAL.tall),
    )
}

impl GameWorld {
    /// Куда смотрят ворота или кольцо: 1 — вправо, −1 — влево.
    fn side_of(&self, i: usize) -> f64 {
        if self.beams.placed()[i].dir % 2 == 0 {
            1.0
        } else {
            -1.0
        }
    }

    /// Ворота смотрят на мячики до котиков: в кадре Godot постройки ходят первыми.
    pub(in crate::world) fn watch_goals(&mut self) {
        for i in 0..self.buildings.len() {
            if matches!(self.buildings[i].work, Work::Goal(_)) {
                self.watch_balls(i, Self::guard_goal);
            }
        }
    }

    /// Кольца смотрят на них последними: отбитый мяч не успевает показаться по ту сторону щита.
    pub(super) fn watch_hoops(&mut self) {
        for i in 0..self.buildings.len() {
            if matches!(self.buildings[i].work, Work::Hoop(_)) {
                self.watch_balls(i, Self::guard_hoop);
            }
        }
    }

    fn watch_balls(&mut self, i: usize, guard: fn(&mut Self, usize, &mut Score, &mut Ball)) {
        let Some(score) = self.buildings[i].work.score_mut() else {
            return;
        };
        let mut score = core::mem::take(score);
        let mut balls = core::mem::take(&mut self.balls.list);
        for ball in &mut balls {
            guard(self, i, &mut score, ball);
        }
        score.forget_gone(&balls);
        self.balls.list = balls;
        if let Some(place) = self.buildings[i].work.score_mut() {
            *place = score;
        }
    }

    fn guard_goal(&mut self, i: usize, score: &mut Score, ball: &mut Ball) {
        let mouth = mouth(self.buildings[i].cell);
        let (from, at) = (score.follow(ball), ball.position);
        let held = score
            .held
            .iter()
            .position(|(number, _)| *number == ball.number);
        if let Some(place) = held {
            let left = &mut score.held[place].1;
            *left -= STEP;
            if *left > 0.0 {
                // Из сетки он не выкатывается.
                let (low, high) = (f64::from(mouth.x), f64::from(mouth.right()));
                ball.position.x = at.x().clamp(low + RADIUS, high - RADIUS) as f32;
                ball.velocity.x = 0.0;
            } else {
                score.held.remove(place);
                self.return_ball(i, mouth, ball);
            }
            score.follow(ball);
        } else if mouth.contains(at.x, at.y) && !mouth.contains(from.x, from.y) {
            self.enter_goal(i, score, ball, from);
        }
    }

    /// Ворота выкатывают мячик на поле. Касанием это не считается.
    fn return_ball(&mut self, i: usize, mouth: Rect, ball: &mut Ball) {
        let side = self.side_of(i);
        let edge = if side > 0.0 { mouth.right() } else { mouth.x };
        ball.position.x = (f64::from(edge) + side * (RADIUS + 1.0)) as f32;
        ball.velocity = Vec2::new(side * GOAL_RETURN, -GOAL_RETURN_UP);
        ball.wake();
        self.hear_at(self.buildings[i].cell, Sound::Boing, -10.0, 1.3);
    }

    /// Мячик вошёл в створ. Спереди — гол, а сзади и сверху его отбивает сетка.
    fn enter_goal(&mut self, i: usize, score: &mut Score, ball: &mut Ball, from: Vec2) {
        let (mouth, side) = (mouth(self.buildings[i].cell), self.side_of(i));
        let (front, back) = if side > 0.0 {
            (mouth.right(), mouth.x)
        } else {
            (mouth.x, mouth.right())
        };
        let (run, fall) = (ball.velocity.x(), ball.velocity.y());
        if (from.x() - f64::from(front)) * side >= 0.0 {
            ball.velocity = Vec2::new(0.0, fall.min(0.0) * 0.3);
            score.held.push((ball.number, GOAL_HOLD));
            self.add_goal(i, score, ball, &GOAL);
        } else if from.y < mouth.y {
            // Сверху — перекладина: мячик подпрыгивает и летит за ворота.
            ball.position.y = (f64::from(mouth.y) - RADIUS) as f32;
            let away = (run.abs() * BALL_WALL).max(ROLL_OFF);
            ball.velocity = Vec2::new(-side * away, -fall.abs() * BALL_WALL);
        } else {
            ball.position.x = (f64::from(back) - side * RADIUS) as f32;
            ball.velocity.x = (-run * BALL_WALL) as f32;
        }
        score.follow(ball);
    }

    fn guard_hoop(&mut self, i: usize, score: &mut Score, ball: &mut Ball) {
        let Cell { x, y } = self.buildings[i].cell;
        let from = score.follow(ball);
        let gap = ball.position - center((x, y)).offset(0.0, -RING_UP);
        if gap.x().abs() < RING_ZONE.0 && gap.y().abs() < RING_ZONE.1 {
            if !self.meet_board(i, ball, from) {
                self.meet_ring(i, score, ball, from);
            }
            score.follow(ball);
        }
    }

    /// Щит кольца: мяч не пролетает его ни спереди, ни сзади. `true` — отскочил.
    fn meet_board(&mut self, i: usize, ball: &mut Ball, from: Vec2) -> bool {
        const TOUCH: f64 = RADIUS - 0.01;
        let Cell { x, y } = self.buildings[i].cell;
        let (post, side) = (center((x, y)), self.side_of(i));
        let (top, ring) = (
            post.y() + 8.0 - f64::from(HOOP.tall * 16),
            post.y() - RING_UP,
        );
        let at = ball.position;
        if at.y() <= top - RADIUS || at.y() >= ring + 4.0 + RADIUS {
            return false;
        }
        let (face, back) = (post.x() + side * RING.0, post.x() - side);
        // На сколько мяч впереди щита и на сколько за ним.
        let ahead = |at: Vec2| (at.x() - face) * side;
        let behind = |at: Vec2| (back - at.x()) * side;
        let run = ball.velocity.x() * side;
        let hits_front = ahead(from) >= TOUCH && ahead(at) < RADIUS;
        let hits_back = behind(from) >= TOUCH && behind(at) < RADIUS;
        let is_bounced = hits_front || hits_back;
        if !is_bounced && (ahead(at) >= RADIUS || behind(at) >= RADIUS) {
            return false;
        }
        // Упал на торец щита — соскальзывает на ближнюю сторону.
        let is_front = if is_bounced {
            hits_front
        } else {
            (at.x() - (face + back) * 0.5) * side >= 0.0
        };
        let (edge, way) = if is_front { (face, 1.0) } else { (back, -1.0) };
        let away = if is_bounced {
            run.abs() * BALL_WALL
        } else {
            (run * way).max(0.0)
        };
        ball.position.x = (edge + side * way * RADIUS) as f32;
        ball.velocity.x = (side * way * away) as f32;
        self.knock(i, ball);
        is_bounced
    }

    /// Кольцо: сверху вниз — попал, мимо середины — отскок от дужки, а снизу не пускает сетка.
    fn meet_ring(&mut self, i: usize, score: &mut Score, ball: &mut Ball, from: Vec2) {
        let Cell { x, y } = self.buildings[i].cell;
        let (post, side, at) = (center((x, y)), self.side_of(i), ball.position);
        let ring = post.y() - RING_UP;
        let (near, rim) = (post.x() + side * RING.0, post.x() + side * RING.1);
        let (low, high) = (near.min(rim), near.max(rim));
        let (run, fall) = (ball.velocity.x(), ball.velocity.y());
        if from.y() < ring && at.y() >= ring {
            let share = (ring - from.y()) / (at.y() - from.y()).max(0.001);
            let x = from.x() + (at.x() - from.x()) * share;
            if x >= low + RING_MARGIN && x <= high - RING_MARGIN {
                ball.velocity = Vec2::new(run * 0.25, fall.min(NET_FALL));
                score.swish = SWISH;
                self.add_goal(i, score, ball, &HOOP);
            } else if x > low - RADIUS && x < high + RADIUS {
                // С дужки он скатывается от стойки.
                ball.position.y = (ring - 0.5) as f32;
                ball.velocity = Vec2::new(run + side * 40.0, -fall.abs() * BALL_WALL);
                self.knock(i, ball);
            }
        } else if from.y() > ring && at.y() <= ring && at.x() >= low && at.x() <= high {
            ball.position.y = (ring + 0.5) as f32;
            ball.velocity.y = (fall.abs() * BALL_WALL) as f32;
            self.knock(i, ball);
        }
    }

    /// Стук мяча о щит и дужку.
    fn knock(&mut self, i: usize, ball: &Ball) {
        if ball.velocity.length() >= 60.0 {
            self.hear_at(self.buildings[i].cell, Sound::Boing, -14.0, 1.5);
        }
    }

    /// Счёт вырос. Над постройкой салют, луч проходит сквозь неё, а всем рядом говорят, кто забил.
    fn add_goal(&mut self, i: usize, score: &mut Score, ball: &Ball, rules: &Rules) {
        score.count = (score.count + 1).min(rules.most);
        score.hits = score.hits.wrapping_add(1);
        score.flash = rules.flash;
        self.open_gate(i, true);
        let cell = self.buildings[i].cell;
        let at = center((cell.x, cell.y));
        self.fireworks.push(Firework::Burst {
            at: at.offset(0.0, f64::from(-(rules.tall + 3) * 16)),
            look: score.hits.into(),
        });
        let (volume, pitch) = rules.sound;
        self.hear_at(cell, Sound::FireworkWhoosh, volume, pitch);

        let [shout, deed, place] = rules.words;
        let program = match ball.toucher {
            Some(Paw::Clockwork(console)) => self.clockwork_boss(console),
            _ => None,
        };
        let who = match ball.toucher {
            Some(Paw::Giant) => "Большой Мур",
            _ if program.is_some() => "заводной котик",
            _ => ball.last_player(self).map_or("", |who| self.nick_of(who)),
        };
        let words = match who {
            "" => format!("{shout} {place} уже {}.", score.count),
            nick => format!("{shout} {deed} — {nick}. {place} уже {}.", score.count),
        };
        self.each_cat(|world| {
            if world.hero.position.distance_to(at) <= GOAL_TELL {
                world.said.push(words.clone());
                world.hero.feats.cheered = true;
            }
        });
        // Мячик мог докатиться и после конца ленты: пинок был программы.
        if let Some(boss) = program.filter(|_| rules.tall == GOAL.tall) {
            self.award(boss, Solved::just(Task::Goal));
        }
    }

    /// Клавиша E: счёт с нуля.
    pub(in crate::world) fn clear_score(&mut self, i: usize) {
        let work = &mut self.buildings[i].work;
        let rules = if matches!(work, Work::Hoop(_)) {
            HOOP
        } else {
            GOAL
        };
        let count = work
            .score_mut()
            .map(|score| core::mem::take(&mut score.count));
        let [cleared, empty] = rules.cleared;
        let words = if count == Some(0) { empty } else { cleared };
        self.said.push(words.into());
    }

    /// Середина кольца, в которое целят: ближнего к точке, не дальше `reach`.
    pub(super) fn hoop_near(&self, at: Vec2, reach: f64) -> Option<Vec2> {
        let mut best = None;
        let mut limit = reach;
        for (i, building) in self.buildings.iter().enumerate() {
            if !matches!(building.work, Work::Hoop(_)) {
                continue;
            }
            let middle = self.side_of(i) * (RING.0 + RING.1) * 0.5;
            let ring = center((building.cell.x, building.cell.y)).offset(middle, -RING_UP);
            let away = ring.distance_to(at);
            if away <= limit {
                (best, limit) = (Some(ring), away);
            }
        }
        best
    }
}
