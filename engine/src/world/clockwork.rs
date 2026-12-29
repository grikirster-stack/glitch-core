//! Пульт заводного котика (scripts/machines/clockwork_console.gd, ADR-008). Котик у пульта выполняет ленту:
//! по одной команде, по порядку, ровно как записано. Не может — встаёт, показывает команду красным и
//! говорит почему: программу чинит тот, кто её собрал. Команды и правка ленты — в [`crate::clockwork`],
//! дела лапами — в [`deeds`], ответы окну — в [`window`].
//!
//! Пускает его кнопка в окне или луч: зажёгся в пульте — и котик пошёл. Ходит он по тем же клеткам, что и
//! работники, и дальше поводка от пульта не отходит.

mod deeds;
mod window;

pub use window::ConsoleOp;

use super::{item, work::Ground, GameWorld, Work, STEP};
use crate::{
    beams::Device,
    body::{center, TILE},
    catalog::{
        balance::{
            CLOCKWORK_CARRY, CLOCKWORK_LEASH, CLOCKWORK_PAINT, CLOCKWORK_TICK, CLOCKWORK_TICK_SLOW,
        },
        Catalog, Item,
    },
    clockwork::{
        tasks::{Run, Solved},
        Blocks, Cmd, Tape, Why, LONG, MOST,
    },
    godot::Variant,
    inventory::Stack,
    math::Vec2,
    sound::Sound,
    state::State,
    worldgen::Cell,
};
use alloc::vec::Vec;
use core::mem::take;

/// От «пуска» до первой команды и из клетки в клетку, секунд.
const START: f64 = 0.2;
const RIDE: f64 = 0.3;
/// Столько клеток блоков котик проходит за такт без единого дела, а дальше думает до следующего такта.
const THOUGHTS: usize = 128;
/// Докопал и стоит дольше стольких секунд — ждёт, что руду заберут.
const CALLS: f64 = 5.0;

/// Что с программой.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Phase {
    #[default]
    Idle,
    Runs,
    /// Лента пройдена до конца.
    Done,
    /// Котик встал на команде, и вот почему.
    Stuck(Why),
}

/// Где котик: клетка от пульта и куда он смотрит, 1 — вправо, −1 — влево.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Post {
    pub at: (i32, i32),
    pub facing: i32,
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Console {
    pub tape: Tape,
    pub phase: Phase,
    /// Клетка ленты, которую котик выполняет или на которой встал, и следующая.
    pub now: Option<usize>,
    next: usize,
    /// Сколько кругов осталось «повтори» в каждой клетке, считая идущий.
    rounds: [u8; LONG],
    /// Куда котик ушёл. `None` — стоит у пульта, как поставили.
    away: Option<Post>,
    /// Такт вдвое длиннее.
    pub slow: bool,
    /// Сколько команд выполнено с пуска, по кругу.
    steps: u8,
    /// Груз в лапах и сундук, из которого он взят: «на место» вернёт его туда.
    pub cargo: Stack,
    source: Option<Cell>,
    /// Что брать из сундука. [`Item::NONE`] — то, что лежит первым.
    pub want: Item,
    /// Покрашенный пол: клетки от пульта, старые первыми.
    pub paint: Vec<(i32, i32)>,
    /// Счёт этого пуска. Пульт из файла его не помнит, и задачек такой пуск не решает.
    run: Option<Run>,
    /// Кто пустил котика: ему и задачки. Луч пускает для хозяина мира.
    boss: i64,
    /// Через сколько секунд следующая команда и сколько котик уже стоит после ленты или отказа.
    wait: f64,
    stood: f64,
    /// Отказ, о котором он уже сказал: почему, на какой команде и в какой клетке. Тот же самый — молча.
    refused: Option<(Why, usize, (i32, i32))>,
    /// Откуда он едет, точек от середины пульта, и какую долю пути проехал.
    from: Vec2,
    ride: f64,
}

/// Откуда он ушёл бы, если бы не стоял у пульта, и сундук, из которого ничего не брали: так их пишет игра.
const HOME: Post = Post {
    at: (0, 0),
    facing: 1,
};
const NOWHERE: Cell = Cell { x: -1, y: -1 };

/// Дальше поводка котик не ходит, не ставит и не копает.
fn is_far(at: (i32, i32)) -> bool {
    is_beyond(at, CLOCKWORK_LEASH)
}

fn is_beyond((right, down): (i32, i32), leash: i32) -> bool {
    right.abs().max(down.abs()) > leash
}

impl Phase {
    fn number(self) -> u8 {
        match self {
            Self::Idle => 0,
            Self::Runs => 1,
            Self::Done => 2,
            Self::Stuck(_) => 3,
        }
    }
}

impl Post {
    fn step(self, right: i32, down: i32) -> Self {
        let (x, y) = self.at;
        Self {
            at: (x + right, y + down),
            ..self
        }
    }

    /// Клетка перед ним.
    fn ahead(self) -> Self {
        self.step(self.facing, 0)
    }

    /// Где лапы, точек от середины пульта.
    fn feet(self) -> Vec2 {
        let (x, y) = self.at;
        Vec2::new(f64::from(x) * TILE, f64::from(y) * TILE + 8.0)
    }
}

impl Console {
    /// Лента пройдена до конца, и в ней было хоть одно дело (`ran_tape`).
    pub(super) fn has_run_tape(&self) -> bool {
        self.phase == Phase::Done && self.steps > 0
    }

    pub fn read(saved: &Variant, catalog: &Catalog) -> Self {
        let cells = saved.list("tape").iter();
        let tape = Tape::new(cells.filter_map(|cell| Cmd::read(cell.as_int()?)));
        let long = tape.len() as i64;
        let phase = match saved.int("run", 0).clamp(0, 3) {
            1 => Phase::Runs,
            2 => Phase::Done,
            3 => Why::read(saved.int("why", 0)).map_or(Phase::Idle, Phase::Stuck),
            _ => Phase::Idle,
        };
        let mut rounds = [0; LONG];
        for (i, (round, left)) in rounds.iter_mut().zip(saved.list("reps")).enumerate() {
            if tape.times(i).is_some() {
                *round = left.as_int().unwrap_or(0).clamp(0, MOST.into()) as u8;
            }
        }
        let away = Post {
            at: match saved.get("cat") {
                Some(&Variant::Vector2i([x, y])) => (x, y),
                _ => (0, 0),
            },
            facing: if saved.int("face", 1) < 0 { -1 } else { 1 },
        };
        let cargo = match saved.list("hold") {
            [id, count] => {
                let count = count.as_int().unwrap_or(0).clamp(0, CLOCKWORK_CARRY.into());
                Stack::new(id.as_int().map_or(Item::NONE, item), count as u32)
            }
            _ => Stack::EMPTY,
        };
        let is_held = !cargo.is_empty() && cargo.item != Item::NONE;
        let want = item(saved.int("want", 0));
        let mut paint: Vec<(i32, i32)> = Vec::new();
        // Кривая запись — пол чистый.
        let (spots, odd) = saved.list("paint").as_chunks();
        for [right, down] in spots.iter().take(CLOCKWORK_PAINT as usize) {
            let part = |part: &Variant| part.as_int().unwrap_or(0) as i32;
            let spot = (part(right), part(down));
            if odd.is_empty() && !is_far(spot) && !paint.contains(&spot) {
                paint.push(spot);
            }
        }
        Self {
            phase,
            now: usize::try_from(saved.int("cur", -1).clamp(-1, long - 1)).ok(),
            next: saved.int("pc", 0).clamp(0, long) as usize,
            tape,
            rounds,
            away: (!saved.flag("at_home", true)).then_some(away),
            slow: saved.flag("slow", false),
            steps: saved.int("steps", 0) as u8,
            cargo: if is_held { cargo } else { Stack::EMPTY },
            source: saved
                .get("hold_from")
                .and_then(super::cell)
                .filter(|_| is_held),
            want: if catalog.can_order(want) {
                want
            } else {
                Item::NONE
            },
            paint,
            run: None,
            boss: 0,
            wait: saved.float("left", 0.0).clamp(0.0, CLOCKWORK_TICK_SLOW),
            stood: 0.0,
            refused: None,
            from: Vec2::default(),
            ride: 1.0,
        }
    }

    pub fn save(&self, file: &mut Variant) {
        file.set("tape", self.tape.numbers().collect::<Variant>());
        file.set("run", self.phase.number());
        file.set("why", self.why().map_or(0, Why::number));
        file.set("pc", self.next as i64);
        file.set("cur", self.now.map_or(-1, |now| now as i64));
        file.set("at_home", self.away.is_none());
        let Post { at, facing } = self.away.unwrap_or(HOME);
        file.set("cat", Variant::Vector2i([at.0, at.1]));
        file.set("face", facing);
        file.set("slow", self.slow);
        file.set("steps", self.steps);
        file.set("left", self.wait);
        file.set("want", self.want.0);
        let is_going = self.rounds.iter().any(|&round| round > 0);
        let rounds = self.rounds[..self.tape.len()].iter();
        let rounds = rounds.map(|&round| i64::from(round)).collect::<Variant>();
        file.set_or_drop("reps", is_going.then_some(rounds));
        let is_held = !self.cargo.is_empty();
        let cargo = [i64::from(self.cargo.item.0), self.cargo.count.into()];
        file.set_or_drop("hold", is_held.then(|| Variant::from_iter(cargo)));
        let Cell { x, y } = self.source.unwrap_or(NOWHERE);
        file.set_or_drop("hold_from", is_held.then_some(Variant::Vector2i([x, y])));
        let paint = self
            .paint
            .iter()
            .flat_map(|&(x, y)| [i64::from(x), y.into()]);
        let paint = (!self.paint.is_empty()).then(|| paint.collect::<Variant>());
        file.set_or_drop("paint", paint);
    }

    /// Почему котик встал.
    pub fn why(&self) -> Option<Why> {
        match self.phase {
            Phase::Stuck(why) => Some(why),
            _ => None,
        }
    }

    /// Сколько секунд занимает команда.
    fn tick(&self) -> f64 {
        if self.slow {
            CLOCKWORK_TICK_SLOW
        } else {
            CLOCKWORK_TICK
        }
    }

    /// Число на клетке «повтори»: пока котик идёт по её блоку — сколько кругов осталось, а потом —
    /// сколько он повторяет (`reps_shown`).
    pub fn rounds_shown(&self, i: usize) -> Option<u8> {
        let times = self.tape.times(i)?;
        let left = self.rounds[i];
        let is_inside = |now: usize| self.tape.loops(now).contains(&i);
        let goes = left > 0 && self.now.is_some_and(is_inside);
        Some(if goes { left } else { times })
    }

    /// Возит ли лента груз: за «возьми» на ней есть «положи».
    pub(super) fn hauls(&self) -> bool {
        let mut cmds = self.tape.cmds().iter();
        cmds.any(|&cmd| cmd == Cmd::Take) && cmds.any(|&cmd| cmd == Cmd::Put)
    }

    /// Прибавить к счёту этого пуска.
    fn count(&mut self, add: impl FnOnce(&mut Run)) {
        if let Some(run) = &mut self.run {
            add(run);
        }
    }

    /// Готовая лента из схемы. Ленту игрока она не сотрёт (`set_starter`).
    pub(super) fn set_starter(&mut self, number: i64) {
        if let Some(tape) = Tape::starter(number).filter(|_| self.tape.is_empty()) {
            self.tape = tape;
            self.halt();
        }
    }

    /// Программа остановлена, котик остаётся, где стоит (`stop`, `_edited`).
    fn halt(&mut self) {
        self.phase = Phase::Idle;
        (self.now, self.next) = (None, 0);
        self.wait = 0.0;
        self.refused = None;
        self.rounds = [0; LONG];
    }

    /// Где котик нарисован по дороге в эту точку. На ступеньку он сначала поднимается, с уступа сначала
    /// съезжает вперёд: наискосок он шёл бы сквозь угол блока (`_cat_px`).
    fn slide(&self, to: Vec2) -> Vec2 {
        let (from, share) = (self.from, self.ride);
        if share >= 1.0 {
            return to;
        }
        let way = to - from;
        let is_step = way.x().abs() > 0.5 && way.x().abs() <= TILE + 0.5 && way.y().abs() > 0.5;
        if is_step {
            let (lead, lag) = (1.0 - (1.0 - share) * (1.0 - share), share * share);
            let (x, y) = if way.y() < 0.0 {
                (lag, lead)
            } else {
                (lead, lag)
            };
            return Vec2::new(from.x() + way.x() * x, from.y() + way.y() * y).rounded();
        }
        // Дальний путь — возврат к пульту и падение: быстро вначале и мягко в конце.
        let share = if from.distance_to(to) > TILE * 1.5 {
            1.0 - (1.0 - share) * (1.0 - share)
        } else {
            share
        };
        from.lerp(to, share).rounded()
    }

    /// Сколько секунд котик стоит после ленты или отказа.
    pub fn stood(&self) -> f64 {
        self.stood
    }

    /// Пульт в числах: по ним его сверяют с игрой.
    pub fn numbers(&self) -> Vec<f64> {
        let place = |cell: Option<usize>| cell.map_or(-1.0, |cell| cell as f64);
        let Post { at, facing } = self.away.unwrap_or(HOME);
        let source = self.source.unwrap_or(NOWHERE);
        let own = [
            self.phase.number().into(),
            self.why().map_or(0, Why::number).into(),
            place(self.now),
            self.next as f64,
            u8::from(self.away.is_none()).into(),
            at.0.into(),
            at.1.into(),
            facing.into(),
            self.steps.into(),
            self.wait,
            self.stood,
            self.cargo.item.0.into(),
            self.cargo.count.into(),
            source.x.into(),
            source.y.into(),
            self.want.0.into(),
            self.paint.len() as f64,
        ];
        let rounds = self.rounds.map(f64::from);
        own.into_iter().chain(rounds).collect()
    }
}

impl GameWorld {
    /// Пульт под этим номером постройки.
    pub fn console(&self, i: usize) -> Option<&Console> {
        match &self.buildings.get(i)?.work {
            Work::Console(console) => Some(console),
            _ => None,
        }
    }

    /// Где лапы его котика, точек от середины пульта, и куда он смотрит.
    pub fn clockwork_cat(&self, i: usize) -> Option<(Vec2, i32)> {
        let console = self.console(i)?;
        let post = self.post(i, console);
        Some((console.slide(post.feet()), post.facing))
    }

    /// Где в мире котик, который сейчас едет из клетки в клетку. Стоит, хоть и заведённый, — `None` (`patrols`).
    pub(super) fn riding_cat(&self, i: usize) -> Option<Vec2> {
        let console = self.console(i)?;
        let rides = console.phase == Phase::Runs && console.ride < 1.0;
        let (at, _) = self.clockwork_cat(i).filter(|_| rides)?;
        let Cell { x, y } = self.buildings[i].cell;
        Some(center((x, y)) + at)
    }

    /// Клетка мира, в которой стоит котик: на плитку он наступает ею.
    pub(super) fn clockwork_cell(&self, i: usize) -> Option<Cell> {
        Some(self.cell_of_post(i, self.post(i, self.console(i)?)))
    }

    /// Клетка мира, до которой от пульта столько клеток.
    fn cell_of_post(&self, i: usize, Post { at, .. }: Post) -> Cell {
        let Cell { x, y } = self.buildings[i].cell;
        Cell {
            x: x + at.0,
            y: y + at.1,
        }
    }

    /// Где котик и куда смотрит (`where`, `facing`).
    fn post(&self, i: usize, console: &Console) -> Post {
        console.away.unwrap_or_else(|| self.home_post(i))
    }

    /// Где он стоит у пульта: сбоку, а если там не встать — у самого пульта (`home`).
    fn home_post(&self, i: usize) -> Post {
        let facing = self.home_side(i);
        let beside = Post {
            at: (facing, 0),
            facing,
        };
        if self.is_floor(i, beside) {
            beside
        } else {
            Post { facing, ..HOME }
        }
    }

    /// Стоит ли он у пульта лицом от него.
    pub(super) fn is_cat_home(&self, i: usize, console: &Console) -> bool {
        self.post(i, console) == self.home_post(i)
    }

    fn home_side(&self, i: usize) -> i32 {
        if self.beams.placed()[i].dir == 0 {
            1
        } else {
            -1
        }
    }

    /// Пройдёт ли котик сквозь эту клетку и есть ли в ней пол.
    fn is_open_to_cat(&self, i: usize, post: Post) -> bool {
        Ground(&self.cells).is_open(self.cell_of_post(i, post))
    }

    fn is_floor(&self, i: usize, post: Post) -> bool {
        Ground(&self.cells).has_floor(self.cell_of_post(i, post))
    }

    /// Взять пульт в руки: пока котик работает, остальной мир свободен.
    fn with_console<T>(
        &mut self,
        i: usize,
        act: impl FnOnce(&mut Self, &mut Console) -> T,
    ) -> Option<T> {
        let mut work = take(&mut self.buildings[i].work);
        let done = match &mut work {
            Work::Console(console) => Some(act(self, console)),
            _ => None,
        };
        self.buildings[i].work = work;
        done
    }

    /// Шаг пульта (`_process`).
    pub(super) fn run_console(&mut self, i: usize) {
        self.with_console(i, |world, console| {
            console.ride = (console.ride + STEP / RIDE).min(1.0);
            // Мигалка пускает котика и в отказе: пуск и новый отказ — один такт, и стоит он всё дольше.
            console.stood = match console.phase {
                Phase::Done | Phase::Stuck(_) => console.stood + STEP,
                Phase::Idle | Phase::Runs => 0.0,
            };
            if console.phase == Phase::Runs {
                console.wait -= STEP;
                if console.wait <= 0.0 {
                    world.advance(i, console);
                }
            }
        });
    }

    /// Луч зажёгся в пульте — это «пуск». Котик, который уже идёт, нового луча не слышит, а тот, что встал,
    /// пробует первую команду сразу: «сундук пуст» не мигает (`logic_step`).
    pub(super) fn start_consoles(&mut self) {
        for i in 0..self.buildings.len() {
            let mut is_lit = false;
            self.beams.tune(i, |device| {
                if let Device::Start { rang, .. } = device {
                    is_lit = take(rang);
                }
                false
            });
            if !is_lit {
                continue;
            }
            self.with_console(i, |world, console| {
                let is_stuck = console.why().is_some();
                if console.phase != Phase::Runs && world.wind_up(i, console, None) && is_stuck {
                    console.wait = 0.0;
                    world.advance(i, console);
                }
            });
        }
    }

    /// Пуск: лента с первой клетки, а котик — оттуда, где стоит. `player` — кто нажал кнопку, без него пустил
    /// луч. `false` — лента пуста или котик её не понимает: блоки не сходятся (`run`).
    fn wind_up(&mut self, i: usize, console: &mut Console, player: Option<i64>) -> bool {
        if console.tape.is_empty() {
            return false;
        }
        if player.is_some() {
            console.refused = None;
        }
        console.rounds = [0; LONG];
        (console.now, console.next) = (None, 0);
        if let Some((why, cell)) = console.tape.blocks().flaw {
            console.now = Some(cell);
            self.refuse(i, console, why);
            return false;
        }
        let post = self.post(i, console);
        console.away = Some(post);
        console.steps = 0;
        console.run = Some(Run {
            beam: player.is_none(),
            from: post.at,
            ..Run::default()
        });
        console.boss = player.unwrap_or(0);
        console.phase = Phase::Runs;
        console.wait = START;
        true
    }

    /// Такт: следующая команда ленты. Клетки блоков по дороге к ней такта не занимают. После последней
    /// команды котик стоит ещё такт — и «готово».
    fn advance(&mut self, i: usize, console: &mut Console) {
        self.sink_cat(i, console);
        let blocks = console.tape.blocks();
        if let Some((why, cell)) = blocks.flaw {
            // Блоки не сходятся в ленте из файла.
            console.now = Some(cell);
            return self.refuse(i, console, why);
        }
        // «Пока», в которые котик в этот такт уже вошёл: бит — клетка ленты.
        let (mut thoughts, mut entered) = (0, 0_u32);
        while let Some(cmd) = console.tape.get(console.next).filter(|cmd| cmd.is_block()) {
            let bit = 1 << console.next;
            let loops = cmd == Cmd::While && self.sees_way(i, console);
            if thoughts >= THOUGHTS || loops && entered & bit != 0 {
                // Круг без единого дела: мир за него не изменился, и следующий был бы таким же.
                console.now = Some(console.next);
                console.wait += console.tick();
                return;
            }
            thoughts += 1;
            if loops {
                entered |= bit;
            }
            self.branch(i, console, &blocks);
        }
        let Some(cmd) = console.tape.get(console.next) else {
            console.phase = Phase::Done;
            (console.now, console.wait) = (None, 0.0);
            console.rounds = [0; LONG];
            if console.has_run_tape() {
                self.credit_deed(i);
            }
            return self.finish_run(console);
        };
        console.now = Some(console.next);
        if let Err(why) = self.follow_tape(i, console, cmd) {
            return self.refuse(i, console, why);
        }
        self.hear_deed(i, console, cmd);
        console.refused = None;
        console.next += 1;
        console.steps = console.steps.wrapping_add(1);
        console.wait += console.tick();
    }

    /// Клетка блока: куда лента идёт дальше. Блоки в ней сходятся (`_branch`).
    fn branch(&self, i: usize, console: &mut Console, blocks: &Blocks) {
        let cell = console.next;
        let head = blocks.head[cell].unwrap_or(cell);
        let end = blocks.close[head].unwrap_or(cell);
        console.next = match console.tape.get(cell) {
            Some(Cmd::Repeat(times)) => {
                console.rounds[cell] = times;
                cell + 1
            }
            Some(Cmd::While) if self.sees_way(i, console) => {
                console.count(|run| run.whiles += 1);
                cell + 1
            }
            Some(Cmd::If) if !self.sees_way(i, console) => {
                console.count(|run| run.yes += 1);
                cell + 1
            }
            Some(Cmd::If) => match blocks.middle[head] {
                Some(middle) => {
                    console.count(|run| run.no += 1);
                    middle + 1
                }
                None => end + 1,
            },
            // Первая ветка «если» дошла до «иначе».
            Some(Cmd::While | Cmd::Else) => end + 1,
            _ => match console.tape.get(head) {
                Some(Cmd::Repeat(_)) => {
                    console.count(|run| run.rounds += 1);
                    let left = &mut console.rounds[head];
                    *left = left.saturating_sub(1);
                    if *left > 0 {
                        head + 1
                    } else {
                        cell + 1
                    }
                }
                Some(Cmd::While) => head,
                _ => cell + 1,
            },
        };
    }

    /// Лента пройдена до конца: счёт пуска решает задачки (`_finished`).
    fn finish_run(&mut self, console: &Console) {
        if let Some(run) = &console.run {
            let is_back = console.away.is_some_and(|post| post.at == run.from);
            let solved = Solved::by(run, console.steps.into(), is_back);
            self.award(console.boss, solved);
        }
    }

    /// Кто пустил котика этого пульта в последний раз. `None` — пульта в этой клетке уже нет.
    pub(super) fn clockwork_boss(&self, cell: Cell) -> Option<i64> {
        Some(self.console(self.building_at(cell)?)?.boss)
    }

    /// Задачки — тому, кто пустил котика. Ушёл, пока котик шёл по ленте, — сказать некому.
    pub(super) fn award(&mut self, boss: i64, solved: Solved) {
        if let Some(who) = self.seat_of(boss) {
            self.as_cat(who, |world| world.solved.add(solved));
        }
    }

    /// Отказ: команда не выполнена, программа стоит. Луч пускает котика снова, и тот же отказ на том же
    /// месте подряд звучит один раз (`_refuse`).
    fn refuse(&mut self, i: usize, console: &mut Console, why: Why) {
        console.phase = Phase::Stuck(why);
        console.wait = 0.0;
        let at = console.away.unwrap_or(HOME).at;
        let refused = Some((why, console.now.unwrap_or(0), at));
        if console.refused != refused {
            console.refused = refused;
            self.hear_clockwork(i, console, Sound::Power, -12.0, 0.6);
        }
    }

    /// Программа выполнила команду (`_tick_sound`). О мячике скажет удар.
    fn hear_deed(&mut self, i: usize, console: &Console, cmd: Cmd) {
        let (sound, volume, pitch) = match cmd {
            Cmd::Step => (Sound::Place, -20.0, 1.7),
            Cmd::Turn => (Sound::Place, -20.0, 1.3),
            Cmd::Up => (Sound::Place, -18.0, 2.1),
            Cmd::Down => (Sound::Place, -18.0, 1.0),
            Cmd::Take => (Sound::Pickup, -16.0, 1.2),
            Cmd::Put => (Sound::Pickup, -16.0, 0.85),
            Cmd::Paint => (Sound::Place, -18.0, 2.6),
            Cmd::Place => (Sound::Place, -12.0, 1.1),
            Cmd::Dig | Cmd::Delve => (Sound::Break, -12.0, 1.1),
            _ => return,
        };
        self.hear_clockwork(i, console, sound, volume, pitch);
    }

    /// Звук из клетки котика.
    fn hear_clockwork(
        &mut self,
        i: usize,
        console: &Console,
        sound: Sound,
        volume: f64,
        pitch: f64,
    ) {
        let cell = self.cell_of_post(i, self.post(i, console));
        self.hear_at(cell, sound, volume, pitch);
    }

    /// Котик поехал в другую клетку.
    fn go(&self, i: usize, console: &mut Console, to: Post) {
        console.from = console.slide(self.post(i, console).feet());
        console.ride = 0.0;
        console.away = Some(to);
    }

    /// На место: котик снова у пульта, груз — в сундуке, из которого взят, а пол чистый (`go_home`).
    fn send_home(&mut self, i: usize, console: &mut Console) {
        console.from = console.slide(self.post(i, console).feet());
        console.ride = 0.0;
        console.halt();
        self.empty_paws(i, console);
        console.paint.clear();
        console.away = None;
    }

    /// Пульт повернули: котик встаёт с другой стороны.
    pub(super) fn turn_console(&mut self, i: usize) {
        self.with_console(i, |world, console| world.send_home(i, console));
    }

    /// Пульт снимают: груз из лап не пропадает.
    pub(super) fn close_console(&mut self, i: usize) {
        self.with_console(i, |world, console| world.empty_paws(i, console));
    }

    /// Котик докопал и стоит, а в сундуке у пульта что-то лежит: руду пора забрать (`ore_waits`).
    pub(super) fn waits_with_ore(&self, i: usize, chest: usize) -> bool {
        let digs = |console: &Console| {
            let digs = console.tape.has(Cmd::Dig) || console.tape.has(Cmd::Delve);
            digs && console.stood >= CALLS
        };
        let slots = || {
            self.buildings[chest]
                .chest
                .iter()
                .flat_map(|chest| &chest.slots)
        };
        self.console(i).is_some_and(digs)
            && self.console_chest(i) == Some(chest)
            && slots().any(|slot| !slot.is_empty())
    }
}
