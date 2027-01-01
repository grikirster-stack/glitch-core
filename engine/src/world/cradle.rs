//! Новый мир котёнка (docs/adr/0039-answer-me.md, глава 5, «Свой сад»). Семечко посажено через линзу — и на карте котолёта
//! появляется место, куда можно прилететь. Там ждут семеро и сам котёнок, а всё, у чего есть имя, стоит на парящих
//! островках.
//!
//! Правил четыре. Имя складывают из поющих кубиков, и по нему вырастает место. Поставленный блок не кончается: котёнок
//! повторяет за гостем. Унести отсюда ничего нельзя: имя — не сила. И бояться тут некого: снов у котёнка ещё не было.
//!
//! Имена есть у всех — и к следующему возвращению котёнок рисует что-то сам ([`own`]), а друзья со звёзд слетают сюда на дачу
//! ([`homes`]). Построена первая — и в новом мире бывает вечер ([`evening`]), а вечером — сказка на ночь ([`bedtime`]). Уснул
//! под неё котёнок — и на поляну выходит двойник: он ждёт, когда ему дадут имя ([`twin`]).
//!
//! Рисунки мест, кубики и слова — в [`crate::cradle`], земля — в `worldgen::cradle`. На Godot этого мира нет.

mod bedtime;
mod evening;
mod homes;
mod own;
mod twin;

use super::{GameWorld, Memo, Speech, StoryStep, STEP};
use crate::{
    afar::ROUND,
    body::{cell_of, center, TILE},
    catalog::{Item, Tile},
    cradle::{
        self, cube,
        drawing::{Corner, Drawing, NIGHTS},
        evening as night, toy, voice, words, Brick, Model, Site,
    },
    echo::{
        chant::Chant,
        song::{compose, pitch, Promise, Shape, DRAWINGS, SCALE},
    },
    godot::Variant,
    hero::{self, Traits},
    inventory::Stack,
    math::Vec2,
    paws::Event,
    sound::Sound,
    state::State,
    terrain::{Biome, WIDTH},
    worldgen::{cradle::PLANK_BACK, Cell, Isle, Place, Plan, World},
};
use alloc::{format, string::String, vec::Vec};
use bedtime::Bedtime;
use evening::Evening;
pub use evening::Hour;
use homes::Homes;
use twin::Twin;
pub use twin::TwinShow;

/// Где стоят семеро, по порядку гаммы, и котёнок: клеток от середины поляны, а на ней самой — грядка.
const SEATS: [f64; 7] = [-18.5, -14.5, -10.5, 5.5, 9.0, 12.5, 16.0];
const KITTEN: f64 = 2.4;
/// На столько клеток левее садится котолёт.
const SHIP: i32 = -5;
/// До того, кто стоит на поляне, достаёт клавиша E.
const TALK: f64 = 34.0;
/// Реплику, которую только что начали, E не проглатывает.
const SKIP: f64 = 0.4;
/// Кубики на камне не трогали столько секунд — имя сложено.
const READS: f64 = 1.1;
/// Через столько секунд вырастает следующий ряд.
const GROWS: f64 = 0.22;
/// Насколько быстрее тут копают.
const DIG: f64 = 2.5;
/// На столько клеток вглубь земли видно карту.
const SHOWN: usize = 4;
/// Утро, которое не кончается, пока не попросишь.
const DAWN: f64 = 0.27;
/// Сколько секунд расходится круг от кубика, который спел.
pub const RING: f64 = 0.9;
/// На столько точек в стороне от камня отзывается место, у которого такое имя уже есть: дальше его не расслышать.
const CALLS: f64 = 330.0;

/// С кем тут говорят: один из семёрки по порядку гаммы, котёнок, цветок из семечка, друг со звезды — по порядку дач — или
/// двойник.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Host {
    Seat(u8),
    Kitten,
    Flower,
    Friend(u8),
    Twin,
}

impl Host {
    /// Котики: семеро и котёнок.
    pub fn cats() -> impl Iterator<Item = Self> {
        (0..SEATS.len() as u8).map(Self::Seat).chain([Self::Kitten])
    }

    fn number(self) -> usize {
        match self {
            Self::Seat(seat) => seat.into(),
            Self::Kitten | Self::Flower => SEATS.len(),
            Self::Friend(friend) => SEATS.len() + 1 + usize::from(friend),
            Self::Twin => SEATS.len() + 1 + ROUND,
        }
    }
}

/// Кубик только что спел: где, каким голосом и сколько секунд назад.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Ring {
    pub cell: Cell,
    pub color: u8,
    pub age: f64,
}

/// Место растёт: какой это островок, который ряд следующий и сколько его ещё ждать.
#[derive(Clone, Debug, PartialEq, State)]
struct Growth {
    isle: usize,
    row: i32,
    wait: f64,
    /// Клетки, где в тот миг стоял котик.
    late: Vec<Cell>,
}

/// Новый мир: что стоит на его островках и кто что сказал.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Cradle {
    /// Места по порядку островков: сперва девять, которые тут были с самого начала, за ними рисунки котёнка.
    places: Vec<Site>,
    /// Где висят островки, на которых он рисует.
    own: Vec<Cell>,
    /// Рисунок, который вырос только что: котёнок ещё стоит рядом и радуется.
    proud: Option<usize>,
    homes: Homes,
    evening: Evening,
    bedtime: Bedtime,
    twin: Twin,
    /// Часы рисунка.
    pub time: f64,
    /// Кто говорит, что и сколько секунд.
    speech: Option<(Host, String)>,
    age: f64,
    /// Сколько раз с кем поговорили.
    asked: Vec<u32>,
    pub rings: Vec<Ring>,
    /// Что стоит на камне без имени, на каком островке и сколько секунд.
    reading: Option<(usize, Vec<u8>, f64)>,
    growth: Option<Growth>,
    chant: Chant,
    /// О том, что блоки не кончаются, уже сказано.
    is_told: bool,
    /// Сюда только что прилетели впервые.
    is_new: bool,
}

impl Cradle {
    pub(super) fn new(places: Vec<Site>) -> Self {
        Self {
            places,
            own: Vec::new(),
            proud: None,
            homes: Homes::default(),
            evening: Evening::default(),
            bedtime: Bedtime::default(),
            twin: Twin::default(),
            time: 0.0,
            speech: None,
            age: 0.0,
            asked: [0].repeat(SEATS.len() + 2 + ROUND),
            rings: Vec::new(),
            reading: None,
            growth: None,
            chant: Chant::default(),
            is_told: false,
            is_new: true,
        }
    }

    /// Новый мир из файла. `None` — это не он.
    pub(super) fn read(game: Option<&Variant>) -> Option<Self> {
        let file = game?.get("cradle")?;
        let place = |saved: &Variant| {
            let shape = usize::try_from(saved.int("shape", -1)).ok();
            let shape = shape.and_then(|shape| Shape::ALL.get(shape).copied())?;
            Some(Site {
                model: Model::Known(shape),
                notes: read_notes(saved)?,
            })
        };
        let places: Option<Vec<Site>> = file.list("places").iter().map(place).collect();
        let places = places.filter(|places| places.len() == Shape::ALL.len())?;
        let mut cradle = Self {
            is_told: file.flag("told", false),
            homes: Homes::read(file),
            evening: Evening::read(file),
            bedtime: Bedtime::read(file),
            twin: Twin::read(file),
            is_new: false,
            ..Self::new(places)
        };
        for saved in file.list("own").iter().take(DRAWINGS) {
            // Рисунок новее этой сборки пропускаем: клетки островка из файла никуда не денутся.
            if let Some((site, cell)) = own::read(saved) {
                cradle.places.push(site);
                cradle.own.push(cell);
            }
        }
        Some(cradle)
    }

    fn save(&self) -> Variant {
        let (known, own) = self.places.split_at(Shape::ALL.len());
        let place = |place: &Site| {
            let mut file = Variant::Nil;
            file.set("shape", place.model.shape() as i64);
            file.set("notes", save_notes(place));
            file
        };
        let mut file = Variant::Nil;
        file.set("places", known.iter().map(place).collect::<Variant>());
        file.set("told", self.is_told);
        // Прежние сборки ждут ровно девять мест, поэтому рисунки лежат отдельно.
        if !own.is_empty() {
            let own = own.iter().zip(&self.own);
            let own = own.map(|(site, &cell)| own::save(site, cell));
            file.set("own", own.collect::<Variant>());
        }
        self.homes.save(&mut file);
        self.evening.save(&mut file);
        self.bedtime.save(&mut file);
        self.twin.save(&mut file);
        file
    }

    /// Места по порядку островков.
    pub fn places(&self) -> &[Site] {
        &self.places
    }

    /// Где висят островки, на которых рисует котёнок.
    pub fn own_cells(&self) -> &[Cell] {
        &self.own
    }

    /// Кто сейчас говорит и что.
    pub fn speech(&self) -> Option<(Host, Speech)> {
        let (who, text) = self.speech.as_ref()?;
        let speech = Speech {
            text: text.clone(),
            age: self.age,
            left: lasts(text) - self.age,
        };
        Some((*who, speech))
    }

    /// Поёт поляна, растёт место, сам поёт кубик или рассказывают сказку: музыка подождёт.
    pub(super) fn is_busy(&self) -> bool {
        let is_singing = self.chant.left > 0 || !self.rings.is_empty();
        is_singing || self.growth.is_some() || self.tells_tale()
    }

    /// Каким местом сейчас поёт поляна и насколько громко: от единицы до нуля.
    pub fn sings(&self) -> (u8, f64) {
        (self.chant.voice, self.chant.pulse)
    }

    /// Островок, на котором место сейчас растёт, и ряд, до которого оно доросло.
    pub fn growing(&self) -> Option<(usize, i32)> {
        let growth = self.growth.as_ref()?;
        Some((growth.isle, growth.row))
    }

    /// У какого островка уже есть имя из этих кубиков.
    pub fn namesake(&self, sung: &[u8]) -> Option<usize> {
        let notes = read_name(sung)?;
        self.places.iter().position(|place| place.notes == notes)
    }

    /// Имя на камне сложили, а его уже носит другое место: какой это островок и какой тот.
    pub fn refused(&self) -> Option<(usize, usize)> {
        let (isle, sung, held) = self.reading.as_ref()?;
        let other = self.namesake(sung).filter(|_| *held >= READS)?;
        Some((*isle, other))
    }

    /// Все имена подряд, от ближнего островка к дальнему.
    fn whole_song(&self) -> Vec<u8> {
        let notes = self.places.iter().flat_map(|place| &place.notes);
        notes.copied().collect()
    }

    /// Чей слог прозвучит следующим: островок и кубик на его камне. Поют или одно место, или все сразу.
    fn next_sung(&self) -> Option<(usize, usize)> {
        let sung = &self.chant.notes;
        let mut n = sung.len().checked_sub(self.chant.left)?;
        if let Some(own) = self.places.iter().position(|place| place.notes == *sung) {
            return Some((own, n));
        }
        for (i, place) in self.places.iter().enumerate() {
            if n < place.notes.len() {
                return Some((i, n));
            }
            n -= place.notes.len();
        }
        None
    }

    fn say(&mut self, who: Host, text: String) {
        (self.speech, self.age) = (Some((who, text)), 0.0);
    }

    fn breathe(&mut self) -> Option<u8> {
        self.time += STEP;
        self.age += STEP;
        let is_over = |(_, text): &(Host, String)| self.age >= lasts(text);
        if self.speech.as_ref().is_some_and(is_over) {
            self.speech = None;
        }
        self.rings.iter_mut().for_each(|ring| ring.age += STEP);
        self.rings.retain(|ring| ring.age < RING);
        self.chant.step(STEP).map(|(voice, _)| voice)
    }
}

/// Имя места из файла. `None` — такого не споёшь.
fn read_notes(saved: &Variant) -> Option<Vec<u8>> {
    let notes = saved.list("notes").iter();
    let notes: Vec<u8> = notes
        .filter_map(|note| u8::try_from(note.as_int()?).ok())
        .collect();
    let is_sung = notes.iter().all(|note| SCALE.contains(note)) && notes.len() <= 3;
    is_sung.then_some(notes)
}

fn save_notes(site: &Site) -> Variant {
    let notes = site.notes.iter().map(|&note| Variant::Int(note.into()));
    notes.collect()
}

/// Имя из кубиков на камне. «Ми-на», «ра-на» и «ви-на» котёнок допевает сам, а один кубик — ещё не имя.
fn read_name(sung: &[u8]) -> Option<Vec<u8>> {
    match *sung {
        [] | [_] => None,
        [first, second] => Some(compose(first, second, 2)),
        _ => Some(sung.to_vec()),
    }
}

/// Сколько секунд висит облачко: чтобы ребёнок успел прочитать.
fn lasts(line: &str) -> f64 {
    1.8 + 0.06 * line.chars().count() as f64
}

impl GameWorld {
    // ------------------------------------------------------------------ ГДЕ МЫ

    /// Мы в новом мире котёнка.
    pub fn is_cradle(&self) -> bool {
        self.cradle.is_some()
    }

    /// Мы не в краю Мурры: на звезде или в новом мире. Ни ярмарки, ни ночных гостей, ни дороги дальше тут нет.
    pub fn is_beyond(&self) -> bool {
        self.is_star() || self.is_cradle()
    }

    /// Знает ли котолёт дорогу в новый мир: семечко там уже растёт.
    pub(super) fn knows_cradle(&self) -> bool {
        self.echo.song.gift != 0 && self.has_prologue() && self.reaches_stars() && !self.bell_only
    }

    /// Первая посадка: земля у нового мира своя, а имена — те, что дали дома.
    pub(super) fn discover_cradle(&self, player: super::Player) -> Self {
        let places = cradle::places(&self.echo.song);
        let seed = i64::from(crate::hash::text(&format!("{}/cradle", self.home))) % 2_000_000_000;
        let plan = Plan::Cradle(places.clone(), Vec::new());
        let land = World::planned(plan, self.home, seed, Biome::Meadow, Some(Place::Surface));
        let mut next = Self::start(land, player);
        next.cradle = Some(Cradle::new(places));
        // Тумана тут нет: островки и поляна сразу есть и на карте.
        for (x, &grass) in next.land.surface.iter().enumerate() {
            for y in 0..usize::from(grass) + SHOWN {
                next.explored[y * WIDTH + x] = 1;
            }
        }
        next
    }

    pub(super) fn save_cradle(&self, game: &mut Variant) {
        game.set_or_drop("cradle", self.cradle.as_ref().map(Cradle::save));
    }

    /// Где садится котолёт.
    pub(super) fn cradle_pad(&self) -> Option<Cell> {
        let Cell { x, y } = self.land.camp;
        self.is_cradle().then_some(Cell { x: x + SHIP, y })
    }

    /// Солнце тут стоит, пока цветок не споёт.
    pub(super) fn cradle_sun(&self) -> Option<f64> {
        Some(self.cradle.as_ref()?.evening.sun())
    }

    /// Падать тут не больно, а копать легко.
    pub(super) fn cradle_traits(&self, traits: Traits) -> Traits {
        if !self.is_cradle() {
            return traits;
        }
        Traits {
            world_fall_damage: 0.0,
            dig: DIG * traits.dig,
            ..traits
        }
    }

    /// Не кончаются ли тут блоки: так в мастерской и в новом мире.
    pub(super) fn builds_freely(&self) -> bool {
        self.is_workshop() || self.is_cradle()
    }

    /// Поющие кубики живут только тут: дома они замолчали бы.
    pub(super) fn leave_toys(&mut self) {
        if !self.is_cradle() {
            return;
        }
        let is_toy = |stack: &Stack| (Item::CUSTOM_0.0..=Item::CUSTOM_7.0).contains(&stack.item.0);
        let slots = self.bag.slots.iter_mut();
        for slot in slots.filter(|slot| is_toy(slot)) {
            *slot = Stack::EMPTY;
        }
    }

    // ------------------------------------------------------------------ КТО ТУТ ЖДЁТ

    /// Точка под лапками того, кто стоит на поляне, а у цветка — под грядкой. Котёнок, который что-то нарисовал, ждёт у рисунка.
    pub fn host_place(&self, who: Host) -> Vec2 {
        if let Some(isle) = self.kitten_isle().filter(|_| who == Host::Kitten) {
            let Cell { x, y } = isle.porch();
            return center((x, y)).offset(0.0, TILE * 0.5);
        }
        let Cell { x, y } = self.land.camp;
        let bed = center((x, y)).offset(0.0, TILE * 0.5);
        let aside = match who {
            Host::Seat(seat) => SEATS[usize::from(seat) % SEATS.len()],
            Host::Kitten => KITTEN,
            Host::Flower => 0.0,
            Host::Friend(friend) => return self.friend_place(friend),
            Host::Twin => {
                let x = self.cradle.as_ref().and_then(Cradle::twin_x);
                return Vec2::new(x.unwrap_or(bed.x()), bed.y());
            }
        };
        bed.offset(aside * TILE, 0.0)
    }

    /// Кто из них под рукой: ближайший.
    fn host_near(&self) -> Option<(Host, Vec2)> {
        let cradle = self.cradle.as_ref()?;
        let friends = cradle.homes().len() as u8;
        if self.hero.indoors {
            return None;
        }
        let hero = self.hero.position;
        let hosts = Host::cats().chain([Host::Flower]);
        let hosts = hosts.chain((0..friends).map(Host::Friend));
        let hosts = hosts.chain(cradle.is_twin_open().then_some(Host::Twin));
        let hosts = hosts.map(|who| (who, self.host_place(who).offset(0.0, -8.0)));
        let near = hosts.filter(|(_, at)| hero.distance_to(*at) < TALK);
        // Двойник ждёт имени — цветок и соседи рядом подождут.
        let is_first = cradle.is_twin_first();
        let rank = |(who, at): &(Host, Vec2)| {
            let waits = !is_first || *who != Host::Twin;
            (waits, hero.distance_to(*at))
        };
        near.min_by(|a, b| {
            let [a, b] = [a, b].map(rank);
            a.0.cmp(&b.0).then(a.1.total_cmp(&b.1))
        })
    }

    /// До кого на поляне достаёт клавиша E: кто это и середина его тела.
    pub fn host_at_hand(&self) -> Option<(Host, Vec2)> {
        self.host_near()
    }

    /// Держит ли тот, до кого достаёт E, кубик для этого котика.
    pub fn holds_gift(&self) -> bool {
        let near = self.host_near().map(|(who, _)| who);
        matches!(near, Some(Host::Seat(seat)) if self.bag.count_of(toy(seat.into())) == 0)
    }

    /// E у того, кто ждёт на поляне. Из семёрки каждый сперва даёт кубик со своим голосом, а потом рассказывает. Есть у
    /// котика яблоко — они меняются.
    pub(super) fn ask_host(&mut self) {
        let (Some((who, at)), Some(cradle)) = (self.host_near(), &self.cradle) else {
            return;
        };
        // Кубик ждёт каждого, даже если с соседом по игре только что говорили.
        let speaks = cradle
            .speech
            .as_ref()
            .is_some_and(|(other, _)| *other == who);
        if speaks && cradle.age < SKIP && !self.holds_gift() {
            return;
        }
        let line = match who {
            Host::Seat(seat) => self.seat_line(seat.into()),
            Host::Kitten if self.ask_tale() => return,
            Host::Kitten => self
                .mumble()
                .or_else(|| self.wake_kitten())
                .unwrap_or_else(|| self.kitten_line()),
            Host::Flower => return self.wake_flower(at),
            Host::Friend(friend) => self.friend_line(friend),
            Host::Twin => self.twin_line(),
        };
        if let Some(cradle) = &mut self.cradle {
            cradle.say(who, line);
        }
        let pitch = match who {
            Host::Kitten => 1.35..=1.5,
            Host::Friend(_) => 1.5..=1.7,
            Host::Twin => 0.85..=0.95,
            _ => 0.95..=1.15,
        };
        self.hear_from(at, Sound::CatMeow, -12.0, pitch);
    }

    /// Цветок поёт все имена: из них и вышла песня этого мира. Под неё темнеет и светает.
    fn wake_flower(&mut self, at: Vec2) {
        let Some(cradle) = self.cradle.as_mut().filter(|it| !it.is_lulling()) else {
            return;
        };
        cradle.chant = Chant::new(cradle.whole_song(), Shape::Grove, at, false);
        self.turn_day();
    }

    /// Котёнок радуется тому, кто прилетел. А если он ждёт у своего рисунка, радуется за него мастер.
    pub(super) fn greet_from_cradle(&mut self) {
        let is_new = self.cradle.as_ref().is_some_and(|cradle| cradle.is_new);
        let secret = self.echo.song.said.secret.filter(|_| !is_new);
        let (who, line) = if self.kitten_isle().is_some() {
            (Host::Seat(own::MASTER), words::BUILDER.into())
        } else if let Some(word) = secret {
            let turn = self.next_turn(Host::Kitten) as usize;
            (Host::Kitten, words::password(&word.title(), turn))
        } else {
            (Host::Kitten, self.kitten_line())
        };
        if let Some(cradle) = &mut self.cradle {
            cradle.say(who, line);
        }
    }

    /// Что говорит лента после посадки: в первый раз и во все остальные.
    pub(super) fn cradle_greeting(&self) -> String {
        let is_new = self.cradle.as_ref().is_some_and(|cradle| cradle.is_new);
        let words = if self.kitten_isle().is_some() {
            words::BACK_TO_DRAWING
        } else if is_new {
            words::LANDED
        } else {
            words::BACK
        };
        words.into()
    }

    fn seat_line(&mut self, seat: usize) -> String {
        let toy = toy(seat);
        if self.bag.count_of(toy) == 0 {
            let left = self.bag.add(&self.catalog, Stack::new(toy, 1));
            if !left.is_empty() {
                return words::NO_ROOM.into();
            }
            self.hear(Sound::Pickup, -8.0, pitch(SCALE[seat]));
            return match self.bag.remove(Item::APPLE, 1) {
                true => words::thanks(seat),
                false => words::gift(seat),
            };
        }
        let turn = self.next_turn(Host::Seat(seat as u8));
        let camp = self.land.camp.x;
        let cradle = self.cradle.as_ref();
        if cradle.is_some_and(Cradle::is_dark) {
            return night::SEVEN[seat].into();
        }
        let places = cradle.map_or(&[][..], |cradle| &cradle.places);
        let own = (0..)
            .zip(places)
            .find(|(_, place)| place.notes.first() == Some(&SCALE[seat]));
        let own = own.and_then(|(i, place): (usize, _)| Some((self.land.isles.get(i)?, place)));
        match own.filter(|_| turn.is_multiple_of(2)) {
            Some((isle, place)) => words::points(place, isle.cell.x > camp),
            None => words::MEMORIES[seat].into(),
        }
    }

    fn kitten_line(&mut self) -> String {
        let turn = self.next_turn(Host::Kitten) as usize;
        let Some(cradle) = &self.cradle else {
            return String::new();
        };
        if let Some(site) = cradle.shown() {
            return words::drawn(site, turn);
        } else if self.echo.song.promise == Promise::Given && turn.is_multiple_of(2) {
            return night::REMINDS.into();
        } else if cradle.is_dark() {
            return night::KITTEN[turn % night::KITTEN.len()].into();
        }
        let waits = cradle.places.iter().any(Site::is_nameless);
        let (homes, is_odd) = (cradle.homes.built(), !turn.is_multiple_of(2));
        // Пока вечера не было, он просит о нём через раз, а между просьбами радуется соседям.
        let asks = cradle.longs_for_evening() && !waits;
        if asks && is_odd {
            return night::ASKS.into();
        } else if asks || homes > 0 && !waits && is_odd {
            return crate::cradle::homes::kitten(homes, turn / 2).into();
        }
        let lines = if waits {
            &words::NAMELESS[..]
        } else if cradle.own.len() < DRAWINGS {
            &words::COMPLETE[..]
        } else {
            &words::BUILT[..]
        };
        lines[turn % lines.len()].into()
    }

    /// Который раз с ним говорят, считая от нуля.
    fn next_turn(&mut self, who: Host) -> u32 {
        let asked = self
            .cradle
            .as_mut()
            .and_then(|cradle| cradle.asked.get_mut(who.number()));
        asked.map_or(0, |asked| core::mem::replace(asked, *asked + 1))
    }

    // ------------------------------------------------------------------ КУБИКИ

    /// Котик наступил на поющий кубик — и тот спел. Пока с него не сошли, молчит.
    pub(super) fn step_on_cube(&mut self) {
        if self.cradle.is_none() {
            return;
        }
        let sole = hero::SIZE.y() * 0.5 + 2.0;
        let (x, y) = cell_of(self.hero.position.offset(0.0, sole));
        let cell = Cell { x, y };
        let color = voice(Tile(self.cells.tile(x, y)))
            .filter(|_| self.hero.on_ground && !self.hero.is_dead());
        let under = color.map(|_| cell);
        if under != self.singer.cube {
            self.singer.cube = under;
            if let Some(color) = color {
                self.ring_cube(cell, color);
            }
        }
    }

    /// Поставленный кубик поёт сразу. О первом блоке, который не кончился, говорит лента.
    pub(super) fn note_cubes(&mut self) {
        if self.cradle.is_none() {
            return;
        }
        let used = self.paws.events.iter().filter_map(|event| match event {
            &Event::Used { cell: (x, y), .. } => Some(Cell { x, y }),
            _ => None,
        });
        for cell in used.collect::<Vec<Cell>>() {
            if let Some(color) = voice(Tile(self.cells.tile(cell.x, cell.y))) {
                self.ring_cube(cell, color);
            }
            let is_told = self
                .cradle
                .as_mut()
                .map(|cradle| core::mem::replace(&mut cradle.is_told, true));
            if is_told == Some(false) {
                self.recite_all(words::ENDLESS);
            }
        }
    }

    fn ring_cube(&mut self, cell: Cell, color: u8) {
        self.hear_at(cell, Sound::KnockDing, -9.0, pitch(color));
        if let Some(cradle) = &mut self.cradle {
            let age = 0.0;
            cradle.rings.push(Ring { cell, color, age });
        }
    }

    // ------------------------------------------------------------------ ИМЕНА

    /// Шаг нового мира: песенки, имена на камнях и место, которое растёт.
    pub(super) fn tend_cradle(&mut self) {
        if self.on_paper {
            return;
        }
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let (source, sung) = (cradle.chant.source, cradle.next_sung());
        if let Some(voice) = cradle.breathe() {
            // Чьё имя звучит, те кубики и отзываются.
            let slot = sung.and_then(|(i, n)| self.land.isles.get(i)?.slots().get(n).copied());
            cradle.rings.extend(slot.map(|cell| Ring {
                cell,
                color: voice,
                age: 0.0,
            }));
            self.hear_from(source, Sound::KnockDing, -6.0, pitch(voice));
        }
        self.read_plates();
        self.grow_place();
        self.tend_homes();
        self.tend_evening();
        self.tend_bedtime();
        self.tend_twin();
    }

    /// Что стоит на камне островка, слева направо.
    pub(super) fn plate(&self, isle: &Isle) -> Vec<u8> {
        let slots = isle.slots();
        let sung = slots
            .iter()
            .map_while(|slot| voice(Tile(self.cells.tile(slot.x, slot.y))));
        sung.collect()
    }

    /// Прочитать имя, которое сложили на камне: два или три кубика, и их больше не трогают.
    fn read_plates(&mut self) {
        let Some(cradle) = self
            .cradle
            .as_ref()
            .filter(|cradle| cradle.growth.is_none())
        else {
            return;
        };
        let isles = self.land.isles.iter().zip(&cradle.places).enumerate();
        let mut nameless = isles.filter(|(_, (_, place))| place.is_nameless());
        let found = nameless.find_map(|(i, (isle, _))| {
            let sung = self.plate(isle);
            (sung.len() > 1).then_some((i, sung))
        });
        let Some((i, sung)) = found else {
            if let Some(cradle) = &mut self.cradle {
                cradle.reading = None;
            }
            return;
        };
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let held = match cradle.reading.take() {
            Some((at, notes, held)) if at == i && notes == sung => held + STEP,
            _ => 0.0,
        };
        let is_due = held >= READS && held - STEP < READS;
        cradle.reading = Some((i, sung.clone(), held));
        if is_due {
            self.name_isle(i, &sung);
        }
    }

    fn name_isle(&mut self, i: usize, sung: &[u8]) {
        if self.is_twin_name(sung) {
            return self.answer_for_twin();
        }
        let (Some(notes), Some(cradle)) = (read_name(sung), &mut self.cradle) else {
            return;
        };
        if let Some(other) = cradle.namesake(sung) {
            return self.answer_from(other, i, sung.len());
        }
        let isle = self.land.isles[i].clone();
        let place = &mut cradle.places[i];
        place.notes.clone_from(&notes);
        let place = place.clone();
        if let Model::Known(shape) = place.model {
            self.echo.song.finish(shape, &notes);
        }
        cradle.reading = None;
        cradle.chant = Chant::new(
            notes.clone(),
            place.model.shape(),
            center((isle.cell.x, isle.cell.y)),
            false,
        );
        cradle.growth = Some(Growth {
            isle: i,
            row: isle
                .bricks()
                .map(|(cell, _)| cell.y)
                .max()
                .unwrap_or(isle.cell.y),
            wait: GROWS * 3.0,
            late: Vec::new(),
        });
        // Имена «ми-на», «ра-на» и «ви-на» котёнок допевает сам.
        for (slot, &color) in isle.slots().iter().zip(&notes) {
            self.set_tile(slot.x, slot.y, cube(color).0);
        }
        self.land.protect_name(&isle, true);
        self.recite_all(&words::grows(&place));
        self.jot_all(Memo::Story(StoryStep::CradleName));
    }

    /// Имя, которое сложили на островке `i`, уже носит `other`. Он и отзывается — со своей стороны. Котёнок далеко, на
    /// поляне, и облачка его отсюда не видно: словами скажет лента.
    fn answer_from(&mut self, other: usize, i: usize, laid: usize) {
        let [here, there] = [i, other].map(|isle| self.land.isles[isle].cell);
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let place = cradle.places[other].clone();
        let aside = if there.x > here.x { CALLS } else { -CALLS };
        let source = center((here.x, here.y)).offset(aside, 0.0);
        let words = words::taken(&place, laid);
        cradle.chant = Chant::new(place.notes, place.model.shape(), source, false);
        self.recite_all(&words);
    }

    /// Выросло последнее место без имени: поёт весь новый мир. Если это рисунок котёнка, он тут же и радуется.
    fn sing_names(&mut self, isle: &Isle) {
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        if isle.model.is_own() {
            cradle.proud = cradle
                .places
                .iter()
                .position(|site| site.model == isle.model);
        }
        if cradle.places.iter().any(Site::is_nameless) {
            return;
        }
        let at = center((isle.cell.x, isle.cell.y));
        cradle.chant = Chant::new(cradle.whole_song(), Shape::Grove, at, false);
        let words = match cradle.own.len() {
            0 => words::WHOLE,
            1 => words::FIRST_OWN,
            DRAWINGS => words::LAST_OWN,
            _ => words::NEXT_OWN,
        };
        // Радуется котёнок сразу, а не с того места, где кончился прошлый разговор.
        if let Some(site) = cradle.shown().cloned() {
            cradle.asked[Host::Kitten.number()] = 1;
            cradle.say(Host::Kitten, words::drawn(&site, 0));
        }
        self.recite_all(words);
    }

    /// Следующий ряд места, у которого появилось имя. Где стоит котик, там подождём, пока он отойдёт.
    fn grow_place(&mut self) {
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let Some(growth) = &mut cradle.growth else {
            return;
        };
        growth.wait -= STEP;
        if growth.wait > 0.0 {
            return;
        }
        let Growth { isle, row, .. } = *growth;
        let notes = cradle.places[isle].notes.clone();
        let late = core::mem::take(&mut growth.late);
        let isle = self.land.isles[isle].clone();
        let bricks = isle
            .bricks()
            .filter(|(cell, _)| cell.y == row || late.contains(cell));
        let mut left = Vec::new();
        for (cell, brick) in bricks {
            if !self.lay_brick(cell, brick, &notes) {
                left.push(cell);
            }
        }
        let is_over = !isle.bricks().any(|(cell, _)| cell.y < row) && left.is_empty();
        if left.len() < isle.bricks().filter(|(cell, _)| cell.y == row).count() {
            let rise = f64::from(isle.cell.y - row);
            self.hear_at(
                Cell {
                    x: isle.yard().x,
                    y: row,
                },
                Sound::Place,
                -8.0,
                0.8 + 0.04 * rise,
            );
        }
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        cradle.growth = (!is_over).then_some(Growth {
            isle: cradle.growth.as_ref().map_or(0, |growth| growth.isle),
            row: row - 1,
            wait: GROWS,
            late: left,
        });
        if is_over {
            self.sing_names(&isle);
        }
    }

    /// Поставить клетку рисунка. `false` — в ней стоит котик. Что построили здесь раньше, остаётся.
    fn lay_brick(&mut self, cell: Cell, brick: Brick, notes: &[u8]) -> bool {
        let Cell { x, y } = cell;
        let Some(tile) = brick.tile(notes) else {
            self.backs[y as usize * WIDTH + x as usize] = PLANK_BACK;
            return true;
        };
        let is_ground = self
            .land
            .isles
            .iter()
            .any(|isle| y > isle.cell.y && isle.area().contains(x, y));
        let is_bare = Tile(self.cells.tile(x, y)) == Tile::AIR && self.building_at(cell).is_none();
        if !is_ground && !is_bare {
            return true;
        }
        let corner = Vec2::new(f64::from(x) * TILE, f64::from(y) * TILE);
        let is_solid = self.catalog.tile(tile).solid;
        if is_solid && self.cats().any(|hero| hero.touches(corner, TILE as f32)) {
            return false;
        }
        if tile == Tile::WATER {
            self.set_tile(x, y, Tile::AIR.0);
            self.cells.pour(x, y, crate::cells::WATER_FULL.into());
        } else {
            self.set_tile(x, y, tile.0);
        }
        true
    }
}
