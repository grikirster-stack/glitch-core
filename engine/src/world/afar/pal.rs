//! Котёнок звезды: где он сейчас, как стучит и что говорит (docs/adr/0039-answer-me.md, глава 6). Его слова и нрав —
//! в [`crate::afar`], дом ему строит [`crate::worldgen::Den`], а рисует его клиент.
//!
//! Стук слышно с любого места звезды, и всегда с той стороны, где котёнок: ближе — громче. Подружиться с ним можно
//! сколько угодно раз не сумев: он не обижается и никуда не денется.

use super::super::{GameWorld, Memo, Reply, Speech, StoryStep, STEP};
use crate::{
    afar::{
        pal::{chat, meeting, runaway, RUNS},
        tales::tale,
        temper, Name, Temper, ROUND,
    },
    body::{cell_of, center, TILE},
    catalog::Tile,
    godot::Variant,
    hero::Hero,
    inventory::Stack,
    knock::Hit,
    math::Vec2,
    sound::Sound,
    state::State,
    terrain::WIDTH,
    worldgen::{Cell, Den},
};
use alloc::{format, string::String, vec, vec::Vec};

/// Отстучал — и столько секунд слушает, не идёт ли кто.
const LISTENS: f64 = 3.0;
/// С такого расстояния он слышит гостя и зовёт словами, пиксели.
const HEARS: f64 = 170.0;
/// До него достаёт клавиша E.
const TALK: f64 = 46.0;
/// Реплику, которую только что начали, E не проглатывает.
const SKIP: f64 = 0.4;
/// Ближе этого проказник срывается с места и бежит столько клеток, столько пикселей в секунду.
const STARTLES: f64 = 58.0;
const RUN: i32 = 15;
const PACE: f64 = 215.0;
/// На такой уступ он вспрыгнет, а с такого спрыгнет, клетки. По склону за шаг — не больше стольких пикселей.
const UP: i32 = 3;
const DOWN: i32 = 8;
const SLOPE: f64 = 5.0;
/// Из-под лапок выкопали землю — он съезжает вниз, пикселей в секунду.
const FALL: f64 = 140.0;
/// Как часто он смотрит на крышу и на свет.
const LOOK: f64 = 0.25;
/// Крыша — это твердь не выше стольких клеток над тремя столбцами коробки.
const ROOF: i32 = 4;
/// С таким светом рядом уже не страшно.
const BRIGHT: f64 = 0.3;
/// Подружиться издали нельзя: крышу и лампу ставят рядом.
const BESIDE: f64 = 260.0;
/// Деления громкости: на каждом из этих расстояний стук становится тише.
const STAGES: [f64; 7] = [64.0, 150.0, 270.0, 420.0, 620.0, 860.0, 1150.0];
/// Громче этого стук уже не станет.
pub const LOUDEST: u32 = STAGES.len() as u32 + 1;
/// Далёкий стук доносится отсюда, пиксели: сторона верная, а громкость решает расстояние.
const EARSHOT: f64 = 420.0;

/// Котёнок, который живёт на этой звезде.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Pal {
    /// Имя звезды. Оно же и его.
    pub name: Name,
    pub temper: Temper,
    /// Точка под лапками, пиксели мира, и куда он смотрит: 1 — вправо, −1 — влево.
    pub at: Vec2,
    pub facing: i32,
    /// С ним уже подружились.
    pub is_friend: bool,
    /// Часы рисунка.
    pub time: f64,
    /// Сколько секунд назад он стукнул и сколько назад подружились. До того — очень давно.
    pub struck: f64,
    pub cheer: f64,
    /// Через сколько секунд он постучит снова и сколько уже стучит.
    wait: f64,
    knock: Option<f64>,
    /// Который это стук: по счёту карточка сверяет, громче ли стало.
    beats: u32,
    /// Куда он бежит и сколько раз уже убегал.
    goal: Option<f64>,
    runs: usize,
    look: f64,
    /// Он услышал гостя и позвал его.
    is_met: bool,
    /// Сколько секунд его ищут.
    sought: f64,
    /// Облачка, которые он ещё скажет. Первое уже висит, и висит столько секунд.
    lines: Vec<String>,
    age: f64,
    /// Сколько раз с ним поговорили, когда уже подружились.
    asked: usize,
}

/// То, чего ещё не было, было очень давно.
const LONG_AGO: f64 = 1e6;
/// Так встречает тот, кто прилетал в гости последним.
const VISITED: &str = "А я у тебя в гостях был! Всем соседям рассказал, как у тебя хорошо!";

impl Pal {
    pub(in crate::world) fn new(name: Name, den: &Den) -> Self {
        Self {
            name,
            temper: den.temper,
            at: den.seat(),
            facing: 1,
            is_friend: false,
            time: 0.0,
            struck: LONG_AGO,
            cheer: LONG_AGO,
            wait: 1.0,
            knock: None,
            beats: 0,
            goal: None,
            runs: 0,
            look: 0.0,
            is_met: false,
            sought: 0.0,
            lines: Vec::new(),
            age: 0.0,
            asked: 0,
        }
    }

    /// Котёнок и его дом из файла. `None` — это не звезда.
    pub(in crate::world) fn read(game: Option<&Variant>) -> Option<(Self, Den)> {
        let file = game?.get("pal")?;
        let number = |key| file.int(key, 0);
        let den = Den {
            temper: Temper::ALL[number("temper").rem_euclid(ROUND as i64) as usize],
            cell: Cell {
                x: number("x") as i32,
                y: number("y") as i32,
            },
        };
        let own = Self::new(Name::numbered(file.int("name", -1))?, &den);
        let seat = own.at;
        let pal = Self {
            at: Vec2::new(file.float("at_x", seat.x()), file.float("at_y", seat.y())),
            is_friend: file.flag("friend", false),
            is_met: file.flag("met", false),
            runs: number("runs").clamp(0, RUNS as i64) as usize,
            sought: file.float("sought", 0.0),
            ..own
        };
        Some((pal, den))
    }

    pub(in crate::world) fn save(&self, den: &Den, game: &mut Variant) {
        let mut file = Variant::Nil;
        file.set("name", self.name.number());
        file.set("temper", self.temper as i64);
        file.set("x", i64::from(den.cell.x));
        file.set("y", i64::from(den.cell.y));
        file.set("at_x", self.at.x());
        file.set("at_y", self.at.y());
        file.set("friend", self.is_friend);
        // Котик уже знает, где он и чего ждёт: пошёл к сундуку за бревном и закрыл игру — искать снова не надо.
        file.set("met", self.is_met);
        file.set("runs", self.runs as i64);
        file.set("sought", self.sought);
        game.set("pal", file);
    }

    /// Что он говорит сейчас.
    pub fn speech(&self) -> Option<Speech> {
        let text = self.lines.first()?;
        Some(Speech {
            text: text.clone(),
            age: self.age,
            left: lasts(text) - self.age,
        })
    }

    /// Бежит ли он.
    pub fn runs(&self) -> bool {
        self.goal.is_some()
    }

    /// Проказник набегался: больше не убежит.
    pub fn is_tired(&self) -> bool {
        self.temper == Temper::Rascal && self.runs >= RUNS && self.goal.is_none()
    }

    /// Он услышал гостя, и гость теперь знает, где он.
    pub fn is_met(&self) -> bool {
        self.is_met || self.is_friend
    }

    /// Который это стук по счёту и сколько секунд его уже ищут.
    pub(in crate::world) fn beats(&self) -> u32 {
        self.beats
    }

    pub(in crate::world) fn sought(&self) -> f64 {
        self.sought
    }

    /// Середина его тела.
    pub fn body(&self) -> Vec2 {
        self.at.offset(0.0, -8.0)
    }

    fn say(&mut self, lines: Vec<String>) {
        (self.lines, self.age) = (lines, 0.0);
    }

    /// Облачко дочитали — висит следующее.
    fn turn_page(&mut self) {
        if !self.lines.is_empty() {
            self.lines.remove(0);
        }
        self.age = 0.0;
    }

    fn breathe(&mut self) {
        self.time += STEP;
        self.struck += STEP;
        self.cheer += STEP;
        self.age += STEP;
        if self
            .lines
            .first()
            .is_some_and(|line| self.age >= lasts(line))
        {
            self.turn_page();
        }
    }

    fn face(&mut self, x: f64) {
        self.facing = if x >= self.at.x() { 1 } else { -1 };
    }

    /// Удары, которые прозвучали за этот шаг. Отстучал — слушает.
    fn beat(&mut self) -> Vec<Hit> {
        let Some(before) = self.knock else {
            self.wait -= STEP;
            if self.wait <= 0.0 {
                self.knock = Some(-STEP);
                self.beats += 1;
            }
            return Vec::new();
        };
        let now = before + STEP;
        let score = self.temper.score(Some(self.name.notes()), 0.0);
        let hits = score.iter().filter(|hit| hit.at > before && hit.at <= now);
        let hits: Vec<Hit> = hits.copied().collect();
        if now > score[score.len() - 1].at {
            (self.knock, self.wait) = (None, LISTENS);
        } else {
            self.knock = Some(now);
        }
        if !hits.is_empty() {
            self.struck = 0.0;
        }
        hits
    }
}

/// Сколько секунд висит облачко: чтобы ребёнок успел прочитать.
fn lasts(line: &str) -> f64 {
    1.8 + 0.06 * line.chars().count() as f64
}

/// Делений громкости на таком расстоянии: от одного до [`LOUDEST`].
fn loudness(away: f64) -> u32 {
    LOUDEST - STAGES.iter().filter(|&&stage| away > stage).count() as u32
}

impl GameWorld {
    pub(in crate::world) fn save_pal(&self, game: &mut Variant) {
        match (&self.pal, &self.land.den) {
            (Some(pal), Some(den)) => pal.save(den, game),
            _ => game.set_or_drop("pal", None::<Variant>),
        }
    }

    /// Котёнок звезды, если мы на ней. Улетает вся игра — он замер, а во вселенной улетают только те, кто в кабине.
    pub(in crate::world) fn tend_pal(&mut self) {
        let is_leaving = self.voyage.flight.is_some() && !self.takes_riders();
        if self.on_paper || is_leaving {
            return;
        }
        let guest = self.pal_guest();
        let Some(pal) = &mut self.pal else {
            return;
        };
        pal.breathe();
        if pal.goal.is_some() {
            return self.run_pal();
        }
        if let Some((_, at)) = guest {
            pal.face(at.x());
        }
        if pal.is_friend {
            return self.settle_pal();
        }
        if guest.is_some() {
            pal.sought += STEP;
        }
        // Пока он говорит, не стучит.
        let hits = if pal.lines.is_empty() {
            pal.beat()
        } else {
            Vec::new()
        };
        let away = guest.map_or(f64::INFINITY, |(away, _)| away);
        let calls = away < HEARS && !pal.is_met;
        pal.is_met |= calls;
        for hit in hits {
            self.hear_pal(hit);
        }
        if calls {
            self.call_guest();
            self.note_found();
        }
        self.settle_pal();
        self.win_pal(guest);
    }

    /// Ближайший к нему котик под открытым небом и расстояние до него.
    fn pal_guest(&self) -> Option<(f64, Vec2)> {
        let at = self.pal.as_ref()?.body();
        let sees = |hero: &&Hero| !hero.is_dead() && !hero.indoors;
        let guests = self.cats().filter(sees).map(|hero| hero.position);
        let guests = guests.map(|place| (place.distance_to(at), place));
        guests.min_by(|(a, _), (b, _)| a.total_cmp(b))
    }

    /// Услышал шаги рядом и позвал. Молчун не говорит: о нём скажет лента.
    fn call_guest(&mut self) {
        let Some(pal) = &mut self.pal else {
            return;
        };
        let (temper, at) = (pal.temper, pal.at);
        pal.say(vec![temper.plea().into()]);
        if temper == Temper::Silent {
            self.recite_all("Кто-то мигает в темноте и молчит. Посвети ему: поставь рядом лампу!");
        } else {
            self.hear_from(at, Sound::CatMeow, -12.0, 1.35..=1.5);
        }
    }

    /// Его нашли те, кто дошёл сюда сам.
    fn note_found(&mut self) {
        let Some(at) = self.pal.as_ref().map(Pal::body) else {
            return;
        };
        self.each_cat(|world| {
            if world.hero.position.distance_to(at) < HEARS {
                world.jot(Memo::Story(StoryStep::AfarFound));
            }
        });
    }

    /// Стук слышно издалека: сторона — его, а громкость — по расстоянию.
    fn hear_pal(&mut self, hit: Hit) {
        let Some(at) = self.pal.as_ref().map(Pal::body) else {
            return;
        };
        self.each_cat(|world| {
            let way = at - world.hero.position;
            let away = way.length();
            let from = world.hero.position + way * (EARSHOT / away.max(EARSHOT));
            let volume = -17.0 + 1.6 * f64::from(loudness(away));
            let sound = if hit.is_long {
                Sound::KnockDong
            } else {
                Sound::KnockDing
            };
            world.overhear(from, sound, volume, hit.voice());
        });
    }

    /// Насколько громко его стук у котика, чей ход: до [`LOUDEST`].
    pub fn pal_loudness(&self) -> u32 {
        let pal = self.pal.as_ref();
        pal.map_or(0, |pal| {
            loudness(self.hero.position.distance_to(pal.body()))
        })
    }

    // ------------------------------------------------------------------ НОГИ

    /// Верхолаз сидит на когтеточке, а остальные стоят на земле.
    fn settle_pal(&mut self) {
        let Some(pal) = self
            .pal
            .as_ref()
            .filter(|pal| pal.temper != Temper::Climber)
        else {
            return;
        };
        let at = self.paws_down(pal.at);
        if let Some(pal) = &mut self.pal {
            pal.at = at;
        }
    }

    /// Где лапки окажутся через шаг, если стоять в этой точке: под ними должна быть земля. Раскопали — котёнок
    /// съезжает вниз, заложили блоком — вылезает наверх.
    pub(in crate::world) fn paws_down(&self, at: Vec2) -> Vec2 {
        let (x, y) = (at.x(), at.y());
        let is_solid = |y: f64| {
            let (column, row) = cell_of(Vec2::new(x, y));
            self.cells.solid(self.cells.tile(column, row))
        };
        let next = if is_solid(y - 1.0) {
            y - TILE
        } else if is_solid(y) {
            y
        } else {
            let next = y + FALL * STEP;
            if is_solid(next) {
                f64::from(cell_of(Vec2::new(x, next)).1) * TILE
            } else {
                next
            }
        };
        Vec2 {
            y: next as f32,
            ..at
        }
    }

    /// Шаг по земле на столько пикселей в эту сторону: на уступ он вспрыгнет, с уступа спрыгнет. `None` — дальше
    /// стена, обрыв или вода.
    pub(in crate::world) fn pal_step(&self, at: Vec2, side: i32, stride: f64) -> Option<Vec2> {
        let x = at.x() + f64::from(side) * stride;
        let (column, _) = cell_of(Vec2::new(x, 0.0));
        let floor = self.pal_floor(column, cell_of(at).1)?;
        let climb = f64::from(floor) * TILE - at.y();
        Some(Vec2::new(x, at.y() + climb.clamp(-SLOPE, SLOPE)))
    }

    /// Ряд пола в столбце, если шагнуть туда с пола в ряду `row`. `None` — стена, обрыв или вода.
    pub(in crate::world) fn pal_floor(&self, column: i32, row: i32) -> Option<i32> {
        let tile = |y: i32| self.cells.tile(column, y);
        let is_solid = |y: i32| self.cells.solid(tile(y));
        let is_wet = |y: i32| crate::catalog::Tile(tile(y)).is_liquid();
        let floor = if is_solid(row - 1) {
            (row - UP..row).rev().find(|&y| !is_solid(y - 1))?
        } else {
            (row..=row + DOWN).find(|&y| is_solid(y))?
        };
        (!is_wet(floor - 1) && (6..WIDTH as i32 - 6).contains(&column)).then_some(floor)
    }

    /// До какого столбца он добежит в эту сторону.
    fn pal_way(&self, (x, row): (i32, i32), side: i32) -> i32 {
        let (mut last, mut floor) = (x, row);
        for step in 1..=RUN {
            let Some(next) = self.pal_floor(x + side * step, floor) else {
                break;
            };
            (last, floor) = (x + side * step, next);
        }
        last
    }

    /// Проказник убегает от гостя, а если там стена — мимо него.
    fn startle_pal(&mut self, from: Vec2) {
        let Some(at) = self.pal.as_ref().map(|pal| pal.at) else {
            return;
        };
        let here = cell_of(at);
        let away = if at.x() >= from.x() { 1 } else { -1 };
        let ways = [away, -away].map(|side| self.pal_way(here, side));
        let far = |column: i32| (column - here.0).abs();
        let goal = if far(ways[0]) * 2 >= RUN || far(ways[0]) >= far(ways[1]) {
            ways[0]
        } else {
            ways[1]
        };
        let Some(pal) = &mut self.pal else {
            return;
        };
        pal.say(vec![runaway(pal.runs).into()]);
        pal.runs += 1;
        pal.knock = None;
        pal.goal = Some(center((goal, 0)).x());
        self.hear_from(at, Sound::CatMeow, -10.0, 1.5..=1.7);
    }

    fn run_pal(&mut self) {
        let Some((at, goal)) = self.pal.as_ref().and_then(|pal| Some((pal.at, pal.goal?))) else {
            return;
        };
        let side = if goal >= at.x() { 1 } else { -1 };
        let stride = PACE * STEP;
        let next = self.pal_step(at, side, stride);
        let is_over = (goal - at.x()).abs() <= stride || next.is_none();
        let Some(pal) = &mut self.pal else {
            return;
        };
        pal.facing = side;
        pal.at = next.unwrap_or(at);
        if is_over {
            (pal.goal, pal.wait) = (None, LISTENS * 0.5);
        }
    }

    // ------------------------------------------------------------------ ДРУЖБА

    /// Чего он ждёт, могло уже случиться: гость подошёл, над коробкой крыша, в норе светло.
    fn win_pal(&mut self, guest: Option<(f64, Vec2)>) {
        let Some((away, at)) = guest else {
            return;
        };
        let Some(pal) = &mut self.pal else {
            return;
        };
        let temper = pal.temper;
        if temper == Temper::Rascal && pal.runs < RUNS && away < STARTLES {
            return self.startle_pal(at);
        }
        pal.look -= STEP;
        if pal.look > 0.0 || away > BESIDE {
            return;
        }
        pal.look = LOOK;
        let is_won = match temper {
            Temper::Homebody => self.pal_roof() == 3,
            Temper::Silent => self.is_pal_lit(),
            _ => false,
        };
        if is_won {
            self.befriend_pal();
        }
    }

    /// Столбцы его коробки, над которыми крыши ещё нет, и куда положить блок: на клетку выше ушек.
    fn roof_gaps(&self) -> Vec<Cell> {
        let Some(at) = self.pal.as_ref().map(Pal::body) else {
            return Vec::new();
        };
        let (x, y) = cell_of(at);
        let is_open = |x: &i32| {
            let mut rows = y - ROOF..y;
            !rows.any(|y| self.cells.solid(self.cells.tile(*x, y)))
        };
        let columns = (x - 1..=x + 1).filter(is_open);
        columns.map(|x| Cell { x, y: y - 2 }).collect()
    }

    /// Над сколькими столбцами его коробки из трёх уже есть крыша.
    pub fn pal_roof(&self) -> u32 {
        3 - self.roof_gaps().len() as u32
    }

    /// Куда положить следующий блок крыши.
    pub(in crate::world) fn roof_gap(&self) -> Option<Cell> {
        self.roof_gaps().first().copied()
    }

    /// Свободная клетка рядом с ним, куда поставить лампу: лучше с той стороны, где котика нет.
    pub(in crate::world) fn lamp_spot(&self) -> Option<Cell> {
        let at = self.pal.as_ref()?.body();
        let (x, y) = cell_of(at);
        let away = if self.hero.position.x() > at.x() {
            -1
        } else {
            1
        };
        let spots = [2 * away, away, -2 * away, -away];
        let mut spots = spots.map(|aside| Cell { x: x + aside, y }).into_iter();
        spots.find(|&Cell { x, y }| Tile(self.cells.tile(x, y)) == Tile::AIR)
    }

    /// Светло ли у него.
    pub fn is_pal_lit(&self) -> bool {
        self.pal.as_ref().is_some_and(|pal| {
            let (x, y) = cell_of(pal.body());
            self.lights.at(x, y) >= BRIGHT
        })
    }

    /// До него достаёт клавиша E: середина его тела.
    pub fn pal_at_hand(&self) -> Option<Vec2> {
        let pal = self.pal.as_ref().filter(|pal| pal.goal.is_none())?;
        let at = pal.body();
        let is_near = !self.hero.indoors && self.hero.position.distance_to(at) < TALK;
        is_near.then_some(at)
    }

    /// E у котёнка: дослушать, подружиться или узнать, чего он ждёт. Певуну поют в окне клиента.
    pub(in crate::world) fn ask_pal(&mut self) -> Option<Reply> {
        let pal = self.pal.as_mut()?;
        if !pal.lines.is_empty() && pal.is_friend {
            if pal.age >= SKIP {
                pal.turn_page();
            }
            return None;
        }
        if pal.is_friend {
            // Кто недавно гостил у котика, вспоминает об этом первым делом.
            let is_visitor = pal.asked == 0 && self.afar.horn.last == Some(pal.name);
            let words = if is_visitor {
                VISITED
            } else {
                chat(pal.temper, pal.asked)
            };
            pal.asked += 1;
            pal.say(vec![words.into()]);
            let at = pal.at;
            self.hear_from(at, Sound::CatMeow, -12.0, 1.35..=1.5);
            return None;
        }
        let temper = pal.temper;
        pal.is_met = true;
        match temper {
            Temper::Digger | Temper::Climber | Temper::Rascal => self.befriend_pal(),
            Temper::Sweet if self.share_treat() => self.befriend_pal(),
            Temper::Singer => return Some(Reply::Sings),
            _ => self.call_guest(),
        }
        None
    }

    /// Отдать сластёне еду: из лапы, а нет её там — первую из рюкзака.
    fn share_treat(&mut self) -> bool {
        let is_food =
            |stack: &&Stack| !stack.is_empty() && self.catalog.item(stack.item).food > 0.0;
        let held = Some(self.bag.selected_stack());
        let held = held.as_ref().filter(is_food).map(|stack| stack.item);
        let any = || self.bag.slots.iter().find(is_food).map(|stack| stack.item);
        let Some(treat) = held.or_else(any) else {
            return false;
        };
        self.bag.remove(treat, 1)
    }

    /// Спеть певуну имя. `true` — это оно.
    pub fn sing_to_pal(&mut self, name: Name) -> bool {
        let Some(at) = self
            .pal
            .as_ref()
            .filter(|pal| !pal.is_friend)
            .map(|pal| pal.at)
        else {
            return false;
        };
        let is_singer = |pal: &Pal| pal.temper == Temper::Singer;
        if self.pal_at_hand().is_none() || !self.pal.as_ref().is_some_and(is_singer) {
            return false;
        }
        if self.star_name() == Some(name) {
            self.befriend_pal();
            return true;
        }
        if let Some(pal) = &mut self.pal {
            pal.say(vec!["Красиво! Но это не я. Попробуй ещё: я подожду.".into()]);
        }
        self.hear_from(at, Sound::CatMeow, -12.0, 1.2..=1.3);
        false
    }

    /// Подружились: он радуется, говорит свою строчку сказки и дарит колокольчик.
    fn befriend_pal(&mut self) {
        let number = self.afar.count();
        let next = temper(self.home, number + 1);
        let Some(pal) = &mut self.pal else {
            return;
        };
        let (name, at) = (pal.name, pal.at);
        let told = (tale(number / ROUND), number % ROUND);
        let lines = meeting(pal.temper, name.keepsake(), told, next);
        pal.say(lines);
        (pal.is_friend, pal.is_met) = (true, true);
        (pal.knock, pal.cheer) = (None, 0.0);
        self.befriend_star(name);
        self.jot_all(Memo::Story(StoryStep::AfarFriend));
        self.hear_from(at, Sound::CatMeow, -8.0, 1.5..=1.6);
        self.hear(Sound::Pickup, -4.0, 1.4);
        self.recite_all(&format!(
            "Новый друг! Колокольчик «{}» теперь у тебя: вези его домой, на Большое дерево.",
            name.title()
        ));
    }

    /// Встреча снова: колокольчик друга давно висит на дереве.
    pub(in crate::world) fn greet_friend(&mut self) {
        let is_friend = self
            .star_name()
            .is_some_and(|name| self.afar.is_friend(name));
        if let Some(pal) = &mut self.pal {
            pal.is_friend |= is_friend;
            pal.lines.clear();
        }
    }
}
