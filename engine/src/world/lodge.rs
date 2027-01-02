//! Домик у лагеря в свободной игре: где он встаёт и когда его хозяева начинают сценку. Сами сценки и рисунок — в
//! [`crate::lodge`]. В Снегу это почта, и к ней ещё прилагаются письма жителям ([`mail`]) и друзьям в другие края ([`far`]) и
//! ложка, которой Тиша отвечает на стук снизу ([`spoon`]).
//!
//! Клеток домик не занимает, как и антенна радистов: он — фон, и строить перед ним можно. Застроили место у очага — хозяева
//! греются внутри, пока его не освободят. На Godot домиков нет, и сверки с ним включают [`GameWorld::bell_only`].

mod far;
mod mail;
mod spoon;

pub use far::Evening;
pub use mail::Bag;
pub(super) use mail::Errand;
use spoon::Spoon;

use super::{
    knock::Stage,
    memo::{Memo, StoryStep},
    GameWorld, Speech, STEP,
};
use crate::{
    body::center,
    brew::potion,
    campaign::{scenery::BEACON_LAMP, Chapter},
    godot::Variant,
    hero::Hero,
    inventory::Stack,
    light::{Light, LightId, RADIUS, RADIUS_PER_POWER},
    lodge::{pair, Act, Line, Pair, Site, Skit, Voice, GROWS, WALLS, WIDE},
    math::Vec2,
    sound::Sound,
    state::State,
    terrain::{Biome, HEIGHT, WIDTH},
    worldgen::Cell,
};
use alloc::vec::Vec;
use core::{
    mem::{replace, take},
    ops::{Range, RangeInclusive},
};

/// Домик стоит на настиле лагеря, правее его середины: почта в кампании тоже там. На площади Города по эту сторону бывает
/// канатка, и тогда он стоит по другую. А сел там котолёт или живёт игрок — на ровном месте неподалёку.
const YARD: i32 = 4;
const NEAR: Range<i32> = 20..80;
/// Котолёту нужны свои три клетки и дверца.
const PAD: i32 = 3;
/// Глубже стольких клеток под полом сваи не тянутся.
const PILES: i32 = 8;
/// Как часто смотрят, свободно ли место, и как часто ищут новое, если его нет.
const TICK: f64 = 0.5;
const SEARCH: f64 = 5.0;

/// С такого расстояния до очага домик видно, а с площадки котолёта — с такого, по какую бы сторону он ни стоял. Ближе сценку
/// начинают сами — ещё у заборчика, — а дальше бросают. И до котика достаёт клавиша E.
const SEEN: f64 = 230.0;
const SEEN_FROM_PAD: f64 = 290.0;
const MEETS: f64 = 120.0;
const LEAVES: f64 = 250.0;
const TALK: f64 = 46.0;
/// Реплику, которую только что начали, E не проглатывает.
const SKIP: f64 = 0.4;
/// Между сценками столько секунд тишины.
const REST: f64 = 3.0;
/// О том, что бывает ночью, говорят не чаще раза в столько дней.
const NIGHT_EVERY: i64 = 3;
/// Очаг светит и ночью. А маяк Снега стоит правее почты на столько клеток, и его лампа светит вот так.
const HEARTH: f64 = 0.6;
const BEACON: i32 = 2;
const LAMP: f64 = 0.7;
/// Карта хозяев: на столько клеток в каждую сторону от лагеря и на столько вокруг земли.
const MAP: i32 = 80;
const MAP_STEP: usize = 6;
const MAP_SIGHT: i32 = 8;

/// Домик одного мира и его хозяева.
#[derive(Clone, Debug, Default, State)]
pub struct Lodge {
    /// Где он стоит. `None` — здесь его нет, или встать негде.
    pub site: Option<Site>,
    /// Часы рисунка.
    pub time: f64,
    /// У очага ли хозяева.
    pub is_out: bool,
    /// Сколько дней к ним заглядывали: столько раз прибавилось то, что у них растёт.
    pub days: u8,
    /// Письма и марки почты Снега и вечер друзей на её крыше.
    pub bag: Bag,
    pub evening: Evening,
    spoon: Spoon,
    wait: f64,
    lamps: Vec<LightId>,
    /// О домике уже сказали.
    is_known: bool,
    /// Познакомились ли.
    has_met: bool,
    /// В какой день сценку в последний раз начали сами и в какой — говорили о ночном.
    day: i64,
    night: i64,
    /// Какой Новый год уже отметили.
    year: i64,
    /// О каких новостях рассказали: бит — место в [`Skit::NEWS`].
    told: u32,
    /// Сколько раз болтали просто так.
    chats: i64,
    play: Option<Play>,
    /// Сколько секунд ещё помолчать, прежде чем начать самим.
    rest: f64,
}

/// Сценка, которую сейчас играют, и в каком она краю.
#[derive(Clone, Copy, Debug, State)]
struct Play {
    land: Biome,
    skit: Skit,
    line: usize,
    /// Сколько секунд висит реплика.
    age: f64,
}

impl Play {
    fn lines(&self) -> &'static [Line] {
        pair(self.land).map_or(&[], |pair| pair.lines(self.skit))
    }

    fn line(&self) -> Option<&'static Line> {
        self.lines().get(self.line)
    }

    fn is_last(&self) -> bool {
        self.line + 1 >= self.lines().len()
    }
}

impl Lodge {
    pub(super) fn read(game: &Variant) -> Self {
        // Пока жила только почта Снега, она лежала под своим именем.
        let Some(file) = game.get("lodge").or_else(|| game.get("snow_post")) else {
            return Self::default();
        };
        let number = |key| file.int(key, 0);
        let (x, y) = (number("x"), number("y"));
        let is_inside = (1..WIDTH as i64 - i64::from(WIDE)).contains(&x);
        let is_inside = is_inside && (i64::from(WALLS)..HEIGHT as i64 - 2).contains(&y);
        let corner = Cell {
            x: x as i32,
            y: y as i32,
        };
        Self {
            site: is_inside.then_some(Site {
                corner,
                flips: file.flag("flips", false),
            }),
            is_known: true,
            has_met: file.flag("met", false),
            days: number("days").clamp(0, GROWS.into()) as u8,
            bag: Bag::read(file),
            evening: Evening::read(file),
            day: number("day"),
            night: number("night"),
            year: number("year"),
            told: number("told").clamp(0, i64::from(u32::MAX)) as u32,
            chats: number("chats").max(0),
            ..Self::default()
        }
    }

    pub(super) fn save(&self, game: &mut Variant) {
        game.set_or_drop("snow_post", None::<Variant>);
        let Some(Site { corner, flips }) = self.site else {
            return game.set_or_drop("lodge", None::<Variant>);
        };
        let mut file = Variant::Nil;
        file.set("x", corner.x);
        file.set("y", corner.y);
        file.set("flips", flips);
        file.set("met", self.has_met);
        file.set("days", i64::from(self.days));
        file.set("day", self.day);
        file.set("night", self.night);
        file.set("year", self.year);
        file.set("told", i64::from(self.told));
        file.set("chats", self.chats);
        self.bag.save(&mut file);
        self.evening.save(&mut file);
        game.set("lodge", file);
    }

    /// Реплика, которая сейчас звучит, и её облачко.
    pub fn line(&self) -> Option<(&'static Line, Speech)> {
        let play = self.play.as_ref()?;
        let line = play.line()?;
        let speech = Speech {
            text: line.words.into(),
            age: play.age,
            left: line.lasts() - play.age,
        };
        Some((line, speech))
    }

    /// Сколько секунд назад Тиша ударил по трубе, пока она ещё звенит.
    pub fn rings(&self) -> Option<f64> {
        self.spoon.rings(self.time)
    }

    fn has_told(&self, news: Skit) -> bool {
        let number = Skit::NEWS.iter().position(|&kind| kind == news);
        number.is_some_and(|number| self.told >> number & 1 == 1)
    }

    /// Познакомились ли с хозяевами.
    pub fn has_met(&self) -> bool {
        self.has_met
    }

    /// Доделали ли хозяева своё дело: суп сварен, скелет собран.
    pub fn is_done(&self) -> bool {
        self.has_told(Skit::Ready)
    }
}

impl GameWorld {
    /// Кто живёт у лагеря этого мира. Дома их нет, как и там, где не идёт обычная игра.
    pub fn lodgers(&self) -> Option<&'static Pair> {
        pair(self.land.biome).filter(|_| !self.bell_only && self.has_saga())
    }

    pub(super) fn tend_lodge(&mut self) {
        // Пока мир живёт без котика, очаг горит, а сценок никто не слышит.
        if self.on_paper {
            return;
        }
        self.lodge.wait -= STEP;
        if self.lodge.wait <= 0.0 {
            self.lodge.wait = TICK;
            self.settle_lodge();
            self.follow_far_mail();
        }
        let (Some(site), Some(pair)) = (self.lodge.site, self.lodgers()) else {
            return;
        };
        self.lodge.time += STEP;
        self.lodge.bag.lead = (self.lodge.bag.lead - STEP).max(0.0);
        if self.land.biome == Biome::Snow {
            self.answer_with_spoon(site);
            self.gather_friends(site);
        }
        let Some((gap, who)) = self.lodge_guest(site).filter(|_| self.lodge.is_out) else {
            self.lodge.play = None;
            return;
        };
        let seen = if self.voyage.rocket.is_some() {
            SEEN_FROM_PAD
        } else {
            SEEN
        };
        if gap < seen && !replace(&mut self.lodge.is_known, true) {
            self.recite_all(pair.news);
        }
        self.play_lodge(site, gap, who);
    }

    /// Ближайший к очагу котик: далеко ли он и чей он.
    fn lodge_guest(&self, site: Site) -> Option<(f64, usize)> {
        let at = site.hearth();
        let guests = (0..self.players()).filter(|&who| {
            let hero = self.cat(who);
            !hero.is_dead() && !hero.indoors
        });
        // Кто сидит на крыше, тот слышит всё.
        let gap = |hero: &Hero| match hero.is_perched() {
            true => 0.0,
            false => hero.position.distance_to(at),
        };
        let guests = guests.map(|who| (gap(self.cat(who)), who));
        guests.min_by(|(a, _), (b, _)| a.total_cmp(b))
    }

    // ------------------------------------------------------------------ МЕСТО

    /// Однажды домик встал — там и стоит. А у очага смотрят, не застроили ли его.
    fn settle_lodge(&mut self) {
        let is_here = self.lodgers().is_some();
        let old = self.lodge.site.filter(|_| is_here);
        let site = old.or_else(|| is_here.then(|| self.find_lodge_lot())?);
        if is_here && site.is_none() {
            self.lodge.wait = SEARCH;
        }
        self.lodge.is_out = site.is_some_and(|site| self.is_porch_free(site));
        if site == self.lodge.site && self.lodge.lamps.is_empty() == site.is_none() {
            return;
        }
        self.lodge.site = site;
        for lamp in take(&mut self.lodge.lamps) {
            self.lights.remove(lamp);
        }
        let hearth = site.map(|site| (site.hearth(), HEARTH));
        let beacon = self.beacon().map(|at| (at.offset(0.0, BEACON_LAMP), LAMP));
        for (Vec2 { x, y }, power) in hearth.into_iter().chain(beacon) {
            let lamp = self.lights.add(Light {
                x,
                y,
                radius: RADIUS + RADIUS_PER_POWER * power,
                power,
            });
            self.lodge.lamps.push(lamp);
        }
    }

    /// Где стоит маяк Снега, который котик починил в пятой главе: середина его подножия. Он — фон, как и почта, и место под
    /// ним неровным не бывает: низ башни прячется в склон.
    pub fn beacon(&self) -> Option<Vec2> {
        let site = self.lodge.site.filter(|_| self.land.biome == Biome::Snow)?;
        let x = (site.columns().end + BEACON).min(WIDTH as i32 - 3);
        let ground = (x - 1..=x + 1).map(|x| self.land.grass(x)).max()?;
        Some(center((x, ground)).offset(0.0, -8.0))
    }

    fn find_lodge_lot(&self) -> Option<Site> {
        let Cell { x, y } = self.land.camp;
        // Заборчики и фонари лагеря стоят перед домиком, а стены и сундуки — это уже чья-то база.
        let lot = |x, flips| {
            let corner = Cell { x, y };
            Some(Site { corner, flips }).filter(|&site| self.is_lot_good(site))
        };
        let yard = lot(x + YARD, false);
        if self.land.city.is_some() {
            // На клетку дальше от середины: первый котик не заслоняет вентиляцию лагеря.
            return yard.or_else(|| lot(x - YARD - WIDE, true));
        }
        yard.or_else(|| {
            let lots = NEAR.flat_map(|away| [x + away, x - away - WIDE]);
            let lots = lots.filter(|x| (1..WIDTH as i32 - WIDE).contains(x));
            let mut sites = lots.map(|x| {
                let y = self.land.grass(x) - 1;
                let corner = Cell { x, y };
                let flips = false;
                Site { corner, flips }
            });
            sites.find(|&site| {
                let Cell { x, y } = site.corner;
                self.is_lot_good(site) && self.is_lot_empty(x..=x + WIDE - 1, y - WALLS..=y + 1)
            })
        })
    }

    /// Ровный ли под домиком пол, не живёт ли здесь кто-нибудь, не сел ли котолёт и есть ли место у очага.
    fn is_lot_good(&self, site: Site) -> bool {
        let y = site.corner.y;
        if y <= WALLS {
            return false;
        }
        let is_solid = |x: i32, y: i32| self.cells.solid(self.cells.tile(x, y));
        let is_good = |x| is_solid(x, y + 1) && (y - WALLS..y).all(|y| !is_solid(x, y));
        let rocket = self.voyage.rocket.as_ref().map(|rocket| rocket.cell.x);
        let Range { start, end } = site.columns();
        let is_pad = rocket.is_some_and(|x| (start - PAD..end + PAD).contains(&x));
        !is_pad
            && site.columns().all(is_good)
            && !self.is_built_up(site.columns(), y - WALLS..=y)
            && self.is_porch_free(site)
    }

    /// Построил ли здесь кто-нибудь. Сундук лагеря не в счёт: он, как и заборчики, стоит перед стеной.
    fn is_built_up(&self, columns: Range<i32>, rows: RangeInclusive<i32>) -> bool {
        let own = self.camp_chest();
        let buildings = self.buildings.iter().map(|building| building.cell);
        let mut buildings = buildings.filter(|&cell| Some(cell) != own);
        buildings.any(|cell| columns.contains(&cell.x) && rows.contains(&cell.y))
    }

    /// Есть ли где стоять у очага: под лапами твердь, а на уровне глаз пусто.
    fn is_porch_free(&self, site: Site) -> bool {
        let y = site.corner.y;
        let is_solid = |x: i32, y: i32| self.cells.solid(self.cells.tile(x, y));
        let is_good = |x| is_solid(x, y + 1) && !is_solid(x, y) && !is_solid(x, y - 1);
        site.porch().all(is_good) && !self.is_built_up(site.porch(), y - 1..=y)
    }

    /// На сколько клеток вниз под каждым столбцом домика, считая от двери, нет земли: пол раскопали, и он стоит на сваях.
    pub fn lodge_depths(&self) -> Vec<i32> {
        let Some(site) = self.lodge.site else {
            return Vec::new();
        };
        let floor = site.corner.y + 1;
        let depth = |x: i32| {
            let is_empty = |y: &i32| !self.cells.solid(self.cells.tile(x, *y));
            let last = (floor + PILES).min(HEIGHT as i32);
            (floor..last).take_while(is_empty).count() as i32
        };
        let depths = site.columns().map(depth);
        if site.flips {
            depths.rev().collect()
        } else {
            depths.collect()
        }
    }

    // ------------------------------------------------------------------ СЦЕНКИ

    fn play_lodge(&mut self, site: Site, gap: f64, who: usize) {
        let Some(play) = &mut self.lodge.play else {
            let is_quiet = !self.knock.is_ringing() && self.lodge.spoon.is_quiet();
            self.lodge.rest = (self.lodge.rest - STEP).max(0.0);
            let owes = self.owes_hint() || self.lodge.bag.owes_stamp() || self.owes_far();
            // Убежал, не дослушав, кто они такие, — здороваются заново в тот же день: карточка зовёт к ним снова.
            let is_time = self.lodge.day != self.clock.day || owes || !self.lodge.has_met;
            if gap < MEETS && is_quiet && self.lodge.rest == 0.0 && is_time {
                self.start_lodge_skit(site, who, false);
            }
            return;
        };
        play.age += STEP;
        let is_over = play.line().is_none_or(|line| play.age >= line.lasts());
        if gap > LEAVES {
            self.lodge.play = None;
        } else if is_over {
            self.next_lodge_line(site);
        }
    }

    /// `asked` — их спросили сами. Письмо дают только тогда: нести его или нет, решает котик.
    fn start_lodge_skit(&mut self, site: Site, who: usize, asked: bool) {
        if replace(&mut self.lodge.day, self.clock.day) != self.clock.day {
            self.lodge.days = (self.lodge.days + 1).min(GROWS);
        }
        let Some(skit) = self.next_lodge_skit(who, asked) else {
            return;
        };
        let play = Play {
            land: self.land.biome,
            skit,
            line: 0,
            age: 0.0,
        };
        self.say_lodge_line(site, play);
    }

    /// Что сказать этому гостю: встреча, марка, письмо, праздник, новости, ночные дела и болтовня.
    fn next_lodge_skit(&mut self, who: usize, asked: bool) -> Option<Skit> {
        let pair = self.lodgers()?;
        let passed = [Chapter::Snow, Chapter::Mine];
        let [has_saved, has_dug] =
            self.as_cat(who, |world| passed.map(|chapter| world.has_passed(chapter)));
        let plays = |skit: Skit| !pair.lines(skit).is_empty();
        if !self.lodge.has_met {
            let reunion = Some(Skit::Reunion).filter(|&skit| has_saved && plays(skit));
            return Some(reunion.unwrap_or(Skit::Hello));
        }
        if let Some(mail) = self.mail_skit(asked) {
            return Some(mail);
        }
        let (day, year) = (self.clock.day, self.new_year.due);
        if year > self.lodge.year {
            self.lodge.year = year;
            return Some(Skit::NewYear);
        }
        if let Some(news) = self.lodge_news(has_dug) {
            let number = Skit::NEWS.iter().position(|&kind| kind == news)?;
            self.lodge.told |= 1 << number;
            return Some(news);
        }
        let is_late = self.lodge.night == 0 || day >= self.lodge.night + NIGHT_EVERY;
        if self.is_awake_below() && is_late {
            self.lodge.night = day;
            return Some(Skit::Night);
        }
        self.lodge.chats += 1;
        Some(pair.chat(self.lodge.chats - 1))
    }

    /// О чём ещё не рассказывали, а уже пора.
    fn lodge_news(&self, has_dug: bool) -> Option<Skit> {
        let pair = self.lodgers()?;
        let letter = self.letter_land().map(|land| self.diary.is_whole(land));
        // Кто стучит, знают все, как только об этом расскажет последнее письмо. Тогда и гадать больше не о чем.
        let is_known = self.letter_news().is_cat;
        let is_time = |news: Skit| match news {
            Skit::Shaft => has_dug,
            Skit::Whole => letter == Some(true),
            Skit::Letter => letter == Some(false),
            Skit::Knock => self.knock.stage >= Stage::Answered && !is_known,
            Skit::Solved => is_known,
            Skit::Ready => self.lodge.days >= GROWS,
            _ => false,
        };
        let mut news = Skit::NEWS.into_iter();
        news.find(|&news| {
            is_time(news) && !self.lodge.has_told(news) && !pair.lines(news).is_empty()
        })
    }

    /// Познакомились, а про письмо этого края ещё не сказали: это до завтра не ждёт.
    fn owes_hint(&self) -> bool {
        self.lodge.has_met && self.lodge_news(false) == Some(Skit::Letter)
    }

    fn next_lodge_line(&mut self, site: Site) {
        let Some(play) = self.lodge.play.take() else {
            return;
        };
        self.lodge.rest = REST;
        if !play.is_last() {
            let play = Play {
                line: play.line + 1,
                age: 0.0,
                ..play
            };
            self.say_lodge_line(site, play);
        }
    }

    fn say_lodge_line(&mut self, site: Site, play: Play) {
        let (Some(pair), Some(&Line { who, act, .. })) = (self.lodgers(), play.line()) else {
            return;
        };
        self.lodge.play = Some(play);
        let pitch = pair.pitch(who);
        let voice = pitch * 0.94..=pitch * 1.06;
        self.hear_from(site.seat(who), Sound::CatMeow, -13.0, voice);
        if self.land.biome == Biome::Snow && act == Act::Works {
            self.take_spoon();
        }
        if !play.is_last() {
            return;
        }
        match play.skit {
            Skit::Reunion | Skit::Hello => {
                self.lodge.has_met = true;
                self.unroll_map(pair);
                self.jot_all(Memo::Story(StoryStep::LodgeMet));
            }
            Skit::Ready => self.treat_guests(site, pair),
            Skit::Errand(_) => self.take_mail(site),
            Skit::Stamp(_) => self.hang_stamp(site),
            skit => self.end_far_skit(site, skit),
        }
    }

    /// Карта хозяев: земля вокруг домика без тумана.
    fn unroll_map(&mut self, pair: &Pair) {
        let camp = self.land.camp.x;
        let columns = (camp - MAP).max(1)..(camp + MAP).min(WIDTH as i32 - 1);
        self.each_cat(|world| {
            for x in columns.clone().step_by(MAP_STEP) {
                let y = world.land.grass(x) - 2;
                world.reveal_around(x, y, MAP_SIGHT);
            }
        });
        self.recite_all(pair.gift);
    }

    /// Дело доделано, и каждому котику дарят зелье этого края: сварить его самому — ещё поискать рецепт.
    fn treat_guests(&mut self, site: Site, pair: &Pair) {
        let flask = potion(self.land.biome);
        self.hear_from(site.hearth(), Sound::Fanfare, -6.0, 1.0);
        self.each_cat(|world| {
            world.hand_over(Stack::new(flask, 1));
        });
        self.recite_all(pair.treat);
        self.jot_all(Memo::Story(StoryStep::LodgeTreat));
    }

    // ------------------------------------------------------------------ КЛАВИША E

    /// С кем из двоих заговорит клавиша E: середина его тела.
    pub fn lodger_at_hand(&self) -> Option<Vec2> {
        let site = self.lodge.site;
        let site = site.filter(|_| self.lodge.is_out && !self.hero.indoors)?;
        let seats = Voice::BOTH.map(|who| site.seat(who));
        let gaps = seats.map(|at| (self.hero.position.distance_to(at), at));
        let near = gaps.into_iter().min_by(|(a, _), (b, _)| a.total_cmp(b));
        near.filter(|(gap, _)| *gap < TALK).map(|(_, at)| at)
    }

    /// E у домика: дальше по сценке, а если молчат — следующая.
    pub(super) fn ask_lodgers(&mut self) {
        let Some(site) = self.lodge.site else { return };
        match &self.lodge.play {
            // В вечер друзей сперва поднимаются к ним на крышу, а сценка идёт своим чередом.
            _ if self.can_climb() => self.climb_to_friends(),
            Some(play) if play.age < SKIP => {}
            Some(_) => self.next_lodge_line(site),
            None => {
                let who = self.seated();
                self.start_lodge_skit(site, who, true);
            }
        }
    }

    /// Стоит ли в этом столбце очаг или тот, кто у него греется.
    pub(super) fn is_by_lodge(&self, Cell { x, .. }: Cell) -> bool {
        let site = self.lodge.site.filter(|_| self.lodge.is_out);
        site.is_some_and(|site| site.porch().contains(&x))
    }
}
