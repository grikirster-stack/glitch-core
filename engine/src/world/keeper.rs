//! Сосед мира за делом (scripts/machines/keeper_post.gd). Раз в две секунды он сверяет мир с рисунками файла мира, берёт
//! из своего сундука блоки и чинит. Нужного блока нет — копает его в шахте под табличкой или рубит дерево, а чего сам не
//! добудет, того ждёт от игроков. Всё цело — строит следующую постройку «на вырост», а потом засевает гелем пустоты
//! своих шахт.
//!
//! Считает его каждый мир сам, как и остальных жителей, поэтому по сети о нём ничего не говорят. Что он держит — в
//! [`rules`], куда ходит — в [`trip`], шахта зарастает в [`gel`], библиотека — в [`shelf`], что он придумал сам — в
//! [`head`], [`yard`] и [`lot`], чужое в его сундуке — в [`chest`], слова — в [`words`], как он отозвался на стук — в
//! [`recall`], а кого и что помнит — в [`memory`]. Чем он занят, пока в мире никого, — в [`alone`].

mod alone;
mod chest;
mod gel;
mod head;
mod lot;
mod memory;
mod recall;
pub(super) mod report;
mod rules;
mod save;
mod shelf;
mod trade;
mod trip;
mod words;
mod yard;

pub use alone::Solo;
pub use head::{Idea, Plan};
pub(super) use lot::is_template;
pub use memory::{Memory, When};
pub use recall::Part;
pub(super) use rules::Print;
pub use words::{Line, Voice};

use super::{work::Ground, GameWorld, Work, STEP};
use crate::{
    body::{cell_of, center, TILE},
    catalog::{balance::GEL_EVERY, Item, Tile},
    dna::Patch,
    keeper::{Case, Charter},
    math::Vec2,
    state::State,
    worldgen::{town::Town, Area, Cell},
};
use alloc::{string::String, vec::Vec};
use core::mem::take;

/// Где он стоит дома: точка под лапками от середины таблички.
const HOME: Vec2 = Vec2 { x: -11.0, y: 8.0 };
/// Раз в столько секунд он сверяет мир с рисунками.
const SCAN: f64 = 2.0;
/// Вышивает он по клетке раз в столько секунд, а готовый рисунок носит столько смен.
const STITCH: f64 = 12.0;
const WEAR: i64 = 2;
/// Ниток у него столько: в подарок, за сделанные блоки и за каждую смену.
const THREADS: i64 = 8;
const BLOCKS_FOR_THREAD: i64 = 4;
const THREADS_A_DAY: i64 = 2;
/// Клеток в рисунке.
const CELLS: i64 = size_of::<Patch>() as i64;

/// Вещи и сколько их, в том порядке, в котором они попались.
type Counts = Vec<(Item, u32)>;

fn count_of(counts: &[(Item, u32)], item: Item) -> u32 {
    let known = counts.iter().find(|(known, _)| *known == item);
    known.map_or(0, |&(_, count)| count)
}

fn add(counts: &mut Counts, item: Item, count: u32) {
    match counts.iter_mut().find(|(known, _)| *known == item) {
        Some((_, known)) => *known += count,
        None => counts.push((item, count)),
    }
}

/// Убавить. Кончилась — вещь из списка уходит.
fn spend(counts: &mut Counts, item: Item, count: u32) {
    if let Some(i) = counts.iter().position(|(known, _)| *known == item) {
        counts[i].1 = counts[i].1.saturating_sub(count);
        if counts[i].1 == 0 {
            counts.remove(i);
        }
    }
}

/// Дома он, в пути или за работой. Порядок — как в игре.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Duty {
    #[default]
    Home,
    Goes,
    Works,
    Returns,
    /// Дома и ждёт блоков, которых ему не добыть.
    Waits,
}

/// Зачем он вышел.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Job {
    /// Чинить и строить.
    #[default]
    Fix,
    Dig,
    Chop,
    /// Засевать гелем пустоты своих шахт.
    Sow,
    /// Брать блоки из ничьего сундука.
    Take,
}

/// Что он сделал за жизнь мира. Из этого складывается строка хроники.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Tally {
    pub fixed: i64,
    pub tidied: i64,
    pub trips: i64,
    pub fed: i64,
    pub dug: i64,
    pub chopped: i64,
    pub sown: i64,
    pub grown: i64,
}

/// Нашивка: которую из устава он вышивает, сколько клеток готово и в какую смену закончил.
#[derive(Clone, Copy, Debug, PartialEq, State)]
struct Sewing {
    number: usize,
    done: i64,
    day: i64,
    wait: f64,
}

/// Постройки «на вырост»: за сколько он уже взялся, в какую смену закончил последнюю и строит ли сейчас.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
struct Library {
    begun: usize,
    day: i64,
    is_busy: bool,
}

/// Постройка, которую он придумал сам (`KeeperPost.works`).
#[derive(Clone, Debug, PartialEq, State)]
pub struct Own {
    site: i64,
    /// Какая она у него по счёту.
    number: i64,
    pub area: Area,
    /// Под какими столбцами он подсыпал землю и насколько.
    fill: Vec<(i32, i32)>,
    name: String,
    rows: Vec<String>,
    /// Знак рисунка и блок, как его зовут в файле мира.
    legend: Vec<(String, String)>,
    is_busy: bool,
    helpers: Vec<String>,
}

/// Сосед мира.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Keeper {
    pub duty: Duty,
    pub job: Job,
    /// Куда он идёт: клетки от таблички.
    pub trip: (i32, i32),
    /// Дорога, точки от середины таблички, и её длина. Пусто — дороги нет, идёт напрямик дымком.
    road: Vec<Vec2>,
    long: f64,
    pub progress: f64,
    facing: i32,
    /// Что у него в лапках.
    pub cargo: Tile,
    /// Чего он ждёт от игроков, сначала то, чего нужно больше.
    pub asks: Vec<(Item, u32)>,
    pub tally: Tally,
    /// Сколько шахт он уже открыл.
    mines: i32,
    /// Какой по счёту запас файла мира лежал в его сундуке и что из него не влезло.
    kit: i64,
    kit_left: Counts,
    /// В какую смену он выкатывал мячик на площадку.
    balls: Vec<(String, i64)>,
    /// Какими он застал свои области и порт.
    area_shots: Vec<Vec<u8>>,
    port_shot: Vec<u8>,
    sewing: Sewing,
    library: Library,
    works: Vec<Own>,
    alone: alone::Alone,
    head: head::Head,
    /// Сколько секунд он отдыхает после своей постройки и сколько её нечем достроить.
    rest: f64,
    stall: f64,
    voice: words::Voice,
    recall: recall::Recall,
    /// Свои часы.
    clock: f64,
    /// Сколько осталось идти, сколько занимает дорога, до следующего блока и до следующей сверки.
    timer: f64,
    span: f64,
    beat: f64,
    scan: f64,
    /// Что в сумке, что он нашёл, чужое из этого по хозяевам и какие клетки ещё не сделаны.
    bag: Counts,
    finds: Counts,
    finds_of: Vec<(i64, Counts)>,
    todo: Vec<Cell>,
    skips: Vec<(Cell, u32)>,
    /// Чего не хватило в последней сверке. За чем он пошёл, сколько нужно и сколько уже добыл.
    short: Counts,
    want: Item,
    needs: u32,
    got: u32,
    tree: usize,
    mine: i32,
    /// Выкопанные им клетки и что в них было. Где посеян гель и когда он прорастёт.
    dug: Vec<(Cell, u8)>,
    gel: Vec<(Cell, f64)>,
    sow_wait: f64,
    grow_wait: f64,
    /// Кто сколько нужных блоков положил и сколько из этого уже в хронике, кто помогал на этой стройке.
    gave: Vec<(String, i64)>,
    noted: Vec<(String, i64)>,
    build_help: Vec<(String, i64)>,
    /// Таблички помощников: постройка и ники.
    pub(super) plaques: Vec<(String, Vec<String>)>,
    /// Что в его сундуке не его: блоки игроков с его построек и то, что они положили сами.
    back: chest::Book,
    lent: chest::Book,
    /// Кто поставил блок на клетку его постройки и какой.
    placed: Vec<(Cell, i64, u8)>,
    /// Через сколько секунд он выставит к табличке то, что ему не пригодится.
    junk: Option<f64>,
}

impl Default for Keeper {
    fn default() -> Self {
        Self {
            duty: Duty::Home,
            job: Job::Fix,
            trip: (0, 0),
            road: Vec::new(),
            long: 0.0,
            progress: 0.0,
            facing: 1,
            cargo: Tile::AIR,
            asks: Vec::new(),
            tally: Tally::default(),
            mines: 1,
            kit: 0,
            kit_left: Vec::new(),
            balls: Vec::new(),
            area_shots: Vec::new(),
            port_shot: Vec::new(),
            sewing: Sewing {
                number: 0,
                done: 0,
                day: 0,
                wait: STITCH,
            },
            library: Library::default(),
            works: Vec::new(),
            alone: alone::Alone::default(),
            head: head::Head::default(),
            rest: 0.0,
            stall: 0.0,
            voice: words::Voice::default(),
            recall: recall::Recall::default(),
            clock: 0.0,
            timer: 0.0,
            span: 1.0,
            beat: 0.0,
            scan: 1.0,
            bag: Vec::new(),
            finds: Vec::new(),
            finds_of: Vec::new(),
            todo: Vec::new(),
            skips: Vec::new(),
            short: Vec::new(),
            want: Item::NONE,
            needs: 0,
            got: 0,
            tree: 0,
            mine: 0,
            dug: Vec::new(),
            gel: Vec::new(),
            sow_wait: GEL_EVERY,
            grow_wait: 1.0,
            gave: Vec::new(),
            noted: Vec::new(),
            build_help: Vec::new(),
            plaques: Vec::new(),
            back: Vec::new(),
            lent: Vec::new(),
            placed: Vec::new(),
            junk: None,
        }
    }
}

/// Как он стоит в этом кадре.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Stance {
    /// Точка под лапками: от середины таблички или, у [`GameWorld::keeper_stance`], в мире.
    pub at: Vec2,
    pub facing: i32,
    pub walks: bool,
    /// Дороги нет: сквозь стену он идёт дымком.
    pub is_smoke: bool,
}

impl Keeper {
    /// Где он сейчас (`keeper_spot`).
    pub fn stance(&self) -> Stance {
        let is_home = matches!(self.duty, Duty::Home | Duty::Waits);
        if is_home || self.trip == (0, 0) {
            // У таблички он глядит вправо, а на того, кому рассказывает, — в упор.
            return Stance {
                at: HOME,
                facing: if self.is_telling() { self.facing } else { 1 },
                walks: false,
                is_smoke: false,
            };
        }
        let back = if self.duty == Duty::Returns { -1 } else { 1 };
        let walks = self.duty != Duty::Works;
        let share = self.progress.clamp(0.0, 1.0);
        let (right, down) = self.trip;
        if self.road.len() < 2 || self.long <= 0.0 {
            let way = Vec2::new(right.into(), down.into()) * TILE * share;
            let side = if right < 0 { -1 } else { 1 };
            return Stance {
                at: (HOME + way).rounded(),
                facing: side * back,
                walks,
                is_smoke: true,
            };
        }
        let want = self.long * share;
        let mut passed = 0.0;
        let last = self.road.len() - 2;
        for (i, pair) in self.road.windows(2).enumerate() {
            let (from, to) = (pair[0], pair[1]);
            let part = to.distance_to(from);
            if passed + part < want && i < last {
                passed += part;
                continue;
            }
            let share = ((want - passed) / part.max(0.001)).clamp(0.0, 1.0);
            let right = to.x() - from.x();
            let facing = match right {
                _ if right.abs() <= 0.5 => self.facing,
                _ if right > 0.0 => back,
                _ => -back,
            };
            return Stance {
                at: from.lerp(to, share).rounded(),
                facing,
                walks,
                is_smoke: false,
            };
        }
        unreachable!("в дороге хотя бы один отрезок")
    }

    /// Что он говорит.
    pub fn voice(&self) -> &Voice {
        &self.voice
    }

    /// Сосед в числах: по ним его сверяют с игрой.
    pub fn numbers(&self) -> Vec<i64> {
        let (case, number, wrote) = self.voice.numbers();
        let own = [
            self.duty as i64,
            self.job as i64,
            self.trip.0.into(),
            self.trip.1.into(),
            self.road.len() as i64,
            self.cargo.0.into(),
            case,
            number,
            wrote,
            self.library.begun as i64,
            self.library.is_busy.into(),
            self.sewing.number as i64,
            self.sewing.done,
            self.todo.len() as i64,
            self.want.0.into(),
            self.needs.into(),
            self.got.into(),
            self.mines.into(),
            self.gel.len() as i64,
            self.dug.len() as i64,
        ];
        let asks = self.asks.iter();
        let asks = asks.flat_map(|&(item, count)| [i64::from(item.0), count.into()]);
        own.into_iter().chain(asks).collect()
    }

    /// Несёт ли он блок: с пустой сумкой он только возвращается.
    pub fn carries(&self) -> bool {
        self.cargo != Tile::AIR && matches!(self.duty, Duty::Goes | Duty::Works)
    }

    /// Сколько у него ниток (`threads`).
    fn threads(&self, day: i64) -> i64 {
        let blocks = self.tally.fixed + self.tally.tidied;
        let threads = THREADS + blocks / BLOCKS_FOR_THREAD + (day - 1).max(0) * THREADS_A_DAY;
        threads.min(CELLS)
    }

    /// Что вышито у него на грудке: рисунок до того стежка, до которого он дошёл.
    pub fn patch(&self, charter: &Charter) -> Option<Patch> {
        let drawing = self.drawing(charter)?;
        let mut left = self.sewing.done;
        let sewn = drawing.map(|thread| {
            let is_done = thread != 0 && left > 0;
            left -= i64::from(is_done);
            if is_done {
                thread
            } else {
                0
            }
        });
        (self.sewing.done > 0).then_some(sewn)
    }

    fn drawing(&self, charter: &Charter) -> Option<Patch> {
        let count = charter.patches.len();
        (count > 0).then(|| charter.patches[self.sewing.number % count])
    }
}

/// Где он живёт и по какому уставу.
#[derive(Clone, Copy)]
struct Post<'a> {
    cell: Cell,
    town: &'a Town,
    charter: &'a Charter,
}

impl Post<'_> {
    fn middle(&self) -> Vec2 {
        center((self.cell.x, self.cell.y))
    }

    /// Сколько секунд он ставит блок.
    fn beat(&self) -> f64 {
        1.0 / self.charter.pace.max(0.25)
    }
}

/// Осталось ли ждать. Часы дальше нуля не идут.
fn wind_down(left: &mut f64) {
    *left = (*left - STEP).max(0.0);
}

impl GameWorld {
    /// Кто держит этот мир (`WorldPack.keeper`).
    pub fn charter(&self) -> Option<&Charter> {
        self.land.town.as_ref()?.builds.charter.as_ref()
    }

    /// Номер постройки с табличкой соседа.
    fn keeper_post(&self) -> Option<usize> {
        self.charter()?;
        let is_post = |building: &super::Building| matches!(building.work, Work::Keeper(_));
        self.buildings.iter().position(is_post)
    }

    /// Клетка его таблички.
    pub(super) fn keeper_cell(&self) -> Option<Cell> {
        Some(self.buildings[self.keeper_post()?].cell)
    }

    pub fn keeper(&self) -> Option<&Keeper> {
        match &self.buildings[self.keeper_post()?].work {
            Work::Keeper(keeper) => Some(keeper),
            _ => None,
        }
    }

    /// Как он стоит, место — в мире. Без дороги он дымком идёт только сквозь стены, а на открытом месте его видно.
    pub fn keeper_stance(&self) -> Option<Stance> {
        let post = &self.buildings[self.keeper_post()?];
        let stance = self.keeper()?.stance();
        let at = center((post.cell.x, post.cell.y)) + stance.at;
        let (x, y) = cell_of(at.offset(0.0, -6.0));
        Some(Stance {
            at,
            is_smoke: stance.is_smoke && !Ground(&self.cells).is_open(Cell { x, y }),
            ..stance
        })
    }

    /// Сколько секунд он на экране: по этим часам он дышит и перебирает лапками.
    pub fn keeper_time(&self) -> f64 {
        let post = self.keeper_post();
        post.map_or(0.0, |i| self.buildings[i].work_time)
    }

    /// Взять соседа из его постройки: пока он занят, остальной мир свободен.
    fn with_keeper<T>(
        &mut self,
        i: usize,
        act: impl FnOnce(&mut Self, &mut Keeper, &Post) -> T,
    ) -> Option<T> {
        let town = self.land.town.clone()?;
        let post = Post {
            cell: self.buildings[i].cell,
            town: &town,
            charter: town.builds.charter.as_ref()?,
        };
        let mut work = take(&mut self.buildings[i].work);
        let done = match &mut work {
            Work::Keeper(keeper) => Some(act(self, keeper, &post)),
            _ => None,
        };
        self.buildings[i].work = work;
        done
    }

    /// Шаг соседа (`KeeperPost._process`).
    pub(super) fn run_keeper(&mut self, i: usize) {
        self.buildings[i].work_time += STEP;
        self.with_keeper(i, |world, keeper, post| {
            keeper.voice.breathe();
            world.live_keeper(keeper, post);
            // Лицом туда, куда идёт, а по стене вверх — куда шёл.
            if !keeper.road.is_empty() {
                keeper.facing = keeper.stance().facing;
            }
            world.buildings[i].progress = keeper.progress;
        });
    }

    /// Шаг одного соседа, пока остальной мир стоит: так его сверяют с игрой.
    pub fn step_keeper(&mut self) {
        if let Some(i) = self.keeper_post() {
            self.run_keeper(i);
        }
    }

    /// Стоит ли в этой клетке его табличка.
    pub fn is_keeper_post(&self, cell: Cell) -> bool {
        let post = self.keeper_post();
        post.is_some_and(|i| self.buildings[i].cell == cell)
    }

    /// Что он сделал за жизнь мира — словами хроники (`Chronicle._counts_now`).
    pub(super) fn keeper_deeds(&self) -> Option<[(&'static str, i64); 6]> {
        let Tally {
            fixed,
            tidied,
            fed,
            dug,
            chopped,
            sown,
            ..
        } = self.keeper()?.tally;
        Some([
            ("fix", fixed),
            ("tidy", tidied),
            ("dig", dug),
            ("chop", chopped),
            ("fuel", fed),
            ("sow", sown),
        ])
    }

    fn live_keeper(&mut self, keeper: &mut Keeper, post: &Post) {
        keeper.clock += STEP;
        keeper.voice.tick();
        if !keeper.is_inventing() && !keeper.is_waiting_for_plan() {
            keeper.rest += STEP;
        }
        // В пустом мире отвечать, здороваться и рассказывать некому.
        let is_alone = self.on_paper;
        if !is_alone {
            self.answer_phrase(keeper, post);
        }
        if let Some(left) = &mut keeper.junk {
            wind_down(left);
        }
        wind_down(&mut keeper.sow_wait);
        if !keeper.gel.is_empty() {
            keeper.grow_wait -= STEP;
            if keeper.grow_wait <= 0.0 {
                keeper.grow_wait = 1.0;
                self.grow_gel(keeper);
            }
        }
        let waits = !is_alone && self.mind_guests(keeper, post);
        if !is_alone {
            self.watch_viewers(keeper);
        }
        match keeper.duty {
            Duty::Goes | Duty::Works if waits => keeper.hurry_home(),
            Duty::Home | Duty::Waits => {
                if !is_alone && self.recall(keeper, post, waits) {
                    return;
                }
                if keeper.junk == Some(0.0) {
                    self.put_junk_out(keeper, post);
                }
                if !is_alone {
                    self.greet_cats(keeper, post);
                }
                self.sew_patch(keeper, post);
                keeper.scan -= STEP;
                // У таблички ждут — он никуда не уходит.
                if keeper.scan <= 0.0 && !waits {
                    keeper.scan = SCAN;
                    self.plan_trip(keeper, post);
                }
            }
            Duty::Goes => {
                keeper.timer -= STEP;
                let left = keeper.timer / keeper.span.max(0.1);
                keeper.progress = (1.0 - left).clamp(0.0, 1.0);
                if keeper.timer <= 0.0 {
                    keeper.progress = 1.0;
                    keeper.duty = Duty::Works;
                    keeper.beat = post.beat();
                }
            }
            Duty::Works => {
                keeper.beat -= STEP;
                if keeper.beat <= 0.0 {
                    keeper.beat = post.beat();
                    if !self.do_job(keeper, post) {
                        keeper.duty = Duty::Returns;
                        keeper.timer = keeper.span;
                        keeper.cargo = Tile::AIR;
                    }
                }
            }
            Duty::Returns => {
                keeper.timer -= STEP;
                keeper.progress = (keeper.timer / keeper.span.max(0.1)).clamp(0.0, 1.0);
                if keeper.timer <= 0.0 {
                    self.unload_keeper(keeper, post);
                }
            }
        }
    }

    /// Стежок у таблички. Готовый рисунок он носит две смены, потом распарывает и берётся за следующий
    /// (`_tick_patch`).
    fn sew_patch(&mut self, keeper: &mut Keeper, post: &Post) {
        keeper.sewing.wait -= STEP;
        if keeper.sewing.wait > 0.0 {
            return;
        }
        keeper.sewing.wait = STITCH;
        let Some(drawing) = keeper.drawing(post.charter) else {
            return;
        };
        let day = self.clock.day;
        let total = drawing.iter().filter(|&&thread| thread != 0).count() as i64;
        if keeper.sewing.done < total {
            if keeper.sewing.done < keeper.threads(day) {
                keeper.sewing.done += 1;
                if keeper.sewing.done >= total {
                    keeper.sewing.day = day;
                    self.keeper_says(keeper, post, Case::Patch);
                }
            }
            return;
        }
        let sewing = &mut keeper.sewing;
        if sewing.day <= 0 {
            // В старой записи смены нет: будем считать, что закончил сегодня.
            sewing.day = day;
        }
        let count = post.charter.patches.len();
        if count > 1 && day >= sewing.day + WEAR {
            (sewing.number, sewing.done, sewing.day) = ((sewing.number + 1) % count, 0, 0);
        }
    }
}
