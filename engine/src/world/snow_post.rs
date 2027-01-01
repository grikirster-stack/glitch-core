//! Почта Снега в свободной игре: где она встаёт, когда Ива с Тишей начинают сценку и чем Тиша отвечает на стук снизу. Сами
//! сценки и рисунок — в [`crate::snow_post`].
//!
//! Клеток почта не занимает, как и антенна радистов: дом — фон, и строить перед ним можно. Застроили место у печки — Ива с
//! Тишей греются внутри, пока его не освободят. На Godot её нет, и сверки с ним включают [`GameWorld::bell_only`].

use super::{
    knock::Stage,
    memo::{Memo, StoryStep},
    GameWorld, Speech, STEP,
};
use crate::{
    body::cell_of,
    campaign::Chapter,
    catalog::{Item, Tile},
    godot::Variant,
    inventory::Stack,
    knock::CALL,
    light::{Light, LightId, RADIUS, RADIUS_PER_POWER},
    math::Vec2,
    snow_post::{skit, Act, Line, Site, Skit, Voice, MAIL, WALLS, WIDE},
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

/// Почта стоит на настиле лагеря, где и в кампании: правее его середины. Сел там котолёт или живёт игрок — на ровном месте
/// неподалёку.
const YARD: i32 = 4;
const NEAR: Range<i32> = 20..80;
/// Котолёту нужны свои три клетки и дверца.
const PAD: i32 = 3;
/// Глубже стольких клеток под полом сваи не тянутся.
const PILES: i32 = 8;
/// Как часто смотрят, свободно ли место, и как часто ищут новое, если его нет.
const TICK: f64 = 0.5;
const SEARCH: f64 = 5.0;

/// С такого расстояния до печки почту видно, ближе сценку начинают сами — ещё у заборчика, — а дальше бросают. И до котика
/// достаёт клавиша E.
const SEEN: f64 = 230.0;
const MEETS: f64 = 120.0;
const LEAVES: f64 = 250.0;
const TALK: f64 = 46.0;
const BOX_REACH: f64 = 30.0;
/// Реплику, которую только что начали, E не проглатывает.
const SKIP: f64 = 0.4;
/// Между сценками столько секунд тишины.
const REST: f64 = 3.0;
/// О ночном стуке говорят не чаще раза в столько дней.
const NIGHT_EVERY: i64 = 3;
/// Печка светит и ночью.
const STOVE: f64 = 0.6;
/// Снизу отстучали — через столько секунд отвечает Тиша. И сколько секунд по трубе бегут дужки.
const ANSWER: f64 = 0.7;
const RING: f64 = 0.45;
/// Стемнело — через столько секунд он постучит ложкой сам, а потом будет стучать раз в столько.
const DUSK: f64 = 12.0;
const NIGHTLY: f64 = 40.0;
/// Карта Ивы: на столько клеток в каждую сторону от лагеря и на столько вокруг земли.
const MAP: i32 = 80;
const MAP_STEP: usize = 6;
const MAP_SIGHT: i32 = 8;

/// Письмо взяли или отдали — столько секунд карточка ведёт к адресату, а потом обратно, за маркой. Дальше она о своём.
const LEADS: f64 = 240.0;
/// Почтальону Снега — салют, каждому котику столько ракет.
const ROCKETS: u32 = 3;

const NEWS: &str = "Да это же почта Снега! У печки греются Ива и Тиша. Подойди к ним!";
const GIFT: &str = "Ива дала тебе карту: всё вокруг почты теперь видно!";
const TAKEN: &str = "Письмо у тебя! Отдай его тому, над кем прыгает голубой конверт.";
const GIVEN: &str = "Письмо доставлено! На почте тебя ждёт марка.";
const POSTMAN: &str = "Ты теперь почтальон Снега! Ива дала тебе фейерверки: запусти их в небо.";

/// Почта одного мира.
#[derive(Clone, Debug, Default, State)]
pub struct SnowPost {
    /// Где она стоит. `None` — здесь её нет, или встать негде.
    pub site: Option<Site>,
    /// Часы рисунка.
    pub time: f64,
    /// У печки ли Ива с Тишей.
    pub is_out: bool,
    wait: f64,
    lamp: Option<LightId>,
    /// О почте уже сказали.
    is_known: bool,
    /// Познакомились ли.
    has_met: bool,
    /// В какой день сценку в последний раз начали сами и в какой — говорили о ночном стуке.
    day: i64,
    night: i64,
    /// Какой Новый год уже отметили.
    year: i64,
    /// О каких новостях рассказали: бит — место в [`Skit::NEWS`].
    told: u32,
    /// Сколько раз болтали просто так.
    chats: i64,
    /// Сколько писем отнесли и сколько марок за них уже висит на дощечке.
    brought: u8,
    pub stamps: u8,
    /// Письмо под номером `brought` взяли и ещё не отдали. И напомнили ли уже о нём.
    is_carried: bool,
    is_reminded: bool,
    /// Сколько секунд карточка ещё ведёт по почтовым делам.
    lead: f64,
    play: Option<Play>,
    /// Сколько секунд ещё помолчать, прежде чем начать самим.
    rest: f64,
    /// Удары, которые Тиша услышал снизу, и те, которыми он сейчас отвечает: когда и длинный ли.
    heard: Vec<(f64, bool)>,
    taps: Vec<(f64, bool)>,
    /// Когда он в последний раз ударил по трубе и через сколько секунд постучит сам.
    tapped: Option<f64>,
    calls: f64,
}

/// Сценка, которую сейчас играют.
#[derive(Clone, Copy, Debug, State)]
struct Play {
    skit: Skit,
    line: usize,
    /// Сколько секунд висит реплика.
    age: f64,
}

impl Play {
    fn line(&self) -> &'static Line {
        &skit(self.skit)[self.line]
    }

    fn is_last(&self) -> bool {
        self.line + 1 == skit(self.skit).len()
    }
}

impl SnowPost {
    pub(super) fn read(game: &Variant) -> Self {
        let Some(file) = game.get("snow_post") else {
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
        let count = |key, most| number(key).clamp(0, most) as u8;
        let brought = count("brought", MAIL.len() as i64);
        let stamps = count("stamps", brought.into());
        let is_carried = file.flag("carried", false) && usize::from(brought) < MAIL.len();
        Self {
            site: is_inside.then_some(Site { corner }),
            is_known: true,
            has_met: file.flag("met", false),
            brought,
            stamps,
            is_carried,
            // Вернулись в игру с письмом — карточка напомнит, чьё оно.
            lead: if is_carried || brought > stamps {
                LEADS
            } else {
                0.0
            },
            day: number("day"),
            night: number("night"),
            year: number("year"),
            told: number("told").clamp(0, i64::from(u32::MAX)) as u32,
            chats: number("chats").max(0),
            ..Self::default()
        }
    }

    pub(super) fn save(&self, game: &mut Variant) {
        let Some(Site { corner }) = self.site else {
            return game.set_or_drop("snow_post", None::<Variant>);
        };
        let mut file = Variant::Nil;
        file.set("x", corner.x);
        file.set("y", corner.y);
        file.set("met", self.has_met);
        file.set("day", self.day);
        file.set("night", self.night);
        file.set("year", self.year);
        file.set("told", i64::from(self.told));
        file.set("chats", self.chats);
        file.set("brought", i64::from(self.brought));
        file.set("stamps", i64::from(self.stamps));
        file.set("carried", self.is_carried);
        game.set("snow_post", file);
    }

    /// Реплика, которая сейчас звучит, и её облачко.
    pub fn line(&self) -> Option<(&'static Line, Speech)> {
        let play = self.play.as_ref()?;
        let line = play.line();
        let speech = Speech {
            text: line.words.into(),
            age: play.age,
            left: line.lasts() - play.age,
        };
        Some((line, speech))
    }

    /// Сколько секунд назад Тиша ударил по трубе, пока она ещё звенит.
    pub fn rings(&self) -> Option<f64> {
        let age = self.time - self.tapped?;
        (age < RING).then_some(age)
    }
}

impl GameWorld {
    /// Есть ли в этом мире почта: в Снегу, где идёт обычная игра.
    fn has_post(&self) -> bool {
        self.land.biome == Biome::Snow && !self.bell_only && self.has_saga()
    }

    pub(super) fn tend_post(&mut self) {
        // Пока мир живёт без котика, печка горит, а сценок никто не слышит.
        if self.on_paper {
            return;
        }
        self.post.wait -= STEP;
        if self.post.wait <= 0.0 {
            self.post.wait = TICK;
            self.settle_post();
        }
        let Some(site) = self.post.site else { return };
        self.post.time += STEP;
        self.post.lead = (self.post.lead - STEP).max(0.0);
        self.answer_with_spoon(site);
        let Some((gap, who)) = self.post_guest(site).filter(|_| self.post.is_out) else {
            self.post.play = None;
            return;
        };
        if gap < SEEN && !replace(&mut self.post.is_known, true) {
            self.recite_all(NEWS);
        }
        self.play_post(site, gap, who);
    }

    /// Ближайший к печке котик: далеко ли он и чей он.
    fn post_guest(&self, site: Site) -> Option<(f64, usize)> {
        let at = site.stove();
        let guests = (0..self.players()).filter(|&who| {
            let hero = self.cat(who);
            !hero.is_dead() && !hero.indoors
        });
        let guests = guests.map(|who| (self.cat(who).position.distance_to(at), who));
        guests.min_by(|(a, _), (b, _)| a.total_cmp(b))
    }

    // ------------------------------------------------------------------ МЕСТО

    /// Однажды почта встала — там и стоит. А у печки смотрят, не застроили ли её.
    fn settle_post(&mut self) {
        let has_post = self.has_post();
        let old = self.post.site.filter(|_| has_post);
        let site = old.or_else(|| has_post.then(|| self.find_post())?);
        if has_post && site.is_none() {
            self.post.wait = SEARCH;
        }
        self.post.is_out = site.is_some_and(|site| self.is_porch_free(site));
        if site == self.post.site && self.post.lamp.is_some() == site.is_some() {
            return;
        }
        self.post.site = site;
        if let Some(lamp) = self.post.lamp.take() {
            self.lights.remove(lamp);
        }
        self.post.lamp = site.map(|site| {
            let Vec2 { x, y } = site.stove();
            self.lights.add(Light {
                x,
                y,
                radius: RADIUS + RADIUS_PER_POWER * STOVE,
                power: STOVE,
            })
        });
    }

    fn find_post(&self) -> Option<Site> {
        let Cell { x, y } = self.land.camp;
        // Заборчики и фонари лагеря стоят перед домом, а стены и сундуки — это уже чья-то база.
        let yard = Site {
            corner: Cell { x: x + YARD, y },
        };
        let yard = Some(yard).filter(|&site| self.is_lot_good(site));
        yard.or_else(|| {
            let lots = NEAR.flat_map(|away| [x + away, x - away - WIDE]);
            let lots = lots.filter(|x| (1..WIDTH as i32 - WIDE).contains(x));
            let mut sites = lots.map(|x| {
                let y = self.land.grass(x) - 1;
                Site {
                    corner: Cell { x, y },
                }
            });
            sites.find(|&site| {
                let Cell { x, y } = site.corner;
                self.is_lot_good(site) && self.is_lot_empty(x..=x + WIDE - 1, y - WALLS..=y + 1)
            })
        })
    }

    /// Ровный ли под домом пол, не живёт ли здесь кто-нибудь, не сел ли котолёт и есть ли место у печки.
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

    fn is_built_up(&self, columns: Range<i32>, rows: RangeInclusive<i32>) -> bool {
        let mut buildings = self.buildings.iter().map(|building| building.cell);
        buildings.any(|cell| columns.contains(&cell.x) && rows.contains(&cell.y))
    }

    /// Есть ли где стоять у печки: под лапами твердь, а на уровне глаз пусто.
    fn is_porch_free(&self, site: Site) -> bool {
        let y = site.corner.y;
        let is_solid = |x: i32, y: i32| self.cells.solid(self.cells.tile(x, y));
        let is_good = |x| is_solid(x, y + 1) && !is_solid(x, y) && !is_solid(x, y - 1);
        site.porch().all(is_good) && !self.is_built_up(site.porch(), y - 1..=y)
    }

    /// На сколько клеток вниз под каждым столбцом дома нет земли: пол раскопали, и дом стоит на сваях.
    pub fn post_depths(&self) -> Vec<i32> {
        let Some(site) = self.post.site else {
            return Vec::new();
        };
        let floor = site.corner.y + 1;
        let depth = |x: i32| {
            let is_empty = |y: &i32| !self.cells.solid(self.cells.tile(x, *y));
            let last = (floor + PILES).min(HEIGHT as i32);
            (floor..last).take_while(is_empty).count() as i32
        };
        site.columns().map(depth).collect()
    }

    // ------------------------------------------------------------------ СЦЕНКИ

    fn play_post(&mut self, site: Site, gap: f64, who: usize) {
        let Some(play) = &mut self.post.play else {
            let is_quiet = !self.knock.is_ringing() && self.post.taps.is_empty();
            self.post.rest = (self.post.rest - STEP).max(0.0);
            let owes = self.owes_hint() || self.post.brought > self.post.stamps;
            let is_time = self.post.day != self.clock.day || owes;
            if gap < MEETS && is_quiet && self.post.rest == 0.0 && is_time {
                self.start_post_skit(site, who, false);
            }
            return;
        };
        play.age += STEP;
        if gap > LEAVES {
            self.post.play = None;
        } else if play.age >= play.line().lasts() {
            self.next_post_line(site);
        }
    }

    /// `asked` — их спросили сами. Письмо дают только тогда: нести его или нет, решает котик.
    fn start_post_skit(&mut self, site: Site, who: usize, asked: bool) {
        self.post.day = self.clock.day;
        let skit = self.next_post_skit(who, asked);
        self.say_post_line(
            site,
            Play {
                skit,
                line: 0,
                age: 0.0,
            },
        );
    }

    /// Что сказать этому гостю: встреча, марка, письмо, праздник, новости, ночной стук и болтовня.
    fn next_post_skit(&mut self, who: usize, asked: bool) -> Skit {
        let passed = [Chapter::Snow, Chapter::Mine];
        let [has_saved, has_dug] =
            self.as_cat(who, |world| passed.map(|chapter| world.has_passed(chapter)));
        let is_dark = self.is_awake_below();
        let (day, year) = (self.clock.day, self.new_year.due);
        if !self.post.has_met {
            return if has_saved {
                Skit::Reunion
            } else {
                Skit::Hello
            };
        }
        if self.post.brought > self.post.stamps {
            return Skit::Stamp(self.post.stamps);
        }
        if asked && self.post_has_mail() {
            return Skit::Errand(self.post.brought);
        }
        if asked && self.post.is_carried && !replace(&mut self.post.is_reminded, true) {
            return Skit::Waits;
        }
        if year > self.post.year {
            self.post.year = year;
            return Skit::NewYear;
        }
        if let Some(number) = self.post_news(has_dug) {
            self.post.told |= 1 << number;
            return Skit::NEWS[number];
        }
        if is_dark && (self.post.night == 0 || day >= self.post.night + NIGHT_EVERY) {
            self.post.night = day;
            return Skit::Night;
        }
        self.post.chats += 1;
        Skit::chat(self.post.chats - 1)
    }

    /// О чём ещё не рассказывали, а уже пора.
    fn post_news(&self, has_dug: bool) -> Option<usize> {
        let letter = self.letter_land().map(|land| self.diary.is_whole(land));
        let is_time = |news: &Skit| match news {
            Skit::Shaft => has_dug,
            Skit::Whole => letter == Some(true),
            Skit::Letter => letter == Some(false),
            _ => self.knock.stage >= Stage::Answered,
        };
        let mut news = Skit::NEWS.iter().enumerate();
        let fresh = news.find(|(i, news)| self.post.told >> i & 1 == 0 && is_time(news));
        fresh.map(|(number, _)| number)
    }

    /// Познакомились, а про письмо фонарщика ещё не сказали: это до завтра не ждёт.
    fn owes_hint(&self) -> bool {
        let is_letter = |news: &Skit| *news == Skit::Letter;
        let hint = Skit::NEWS.iter().position(is_letter);
        self.post.has_met && hint.is_some() && self.post_news(false) == hint
    }

    fn next_post_line(&mut self, site: Site) {
        let Some(play) = self.post.play.take() else {
            return;
        };
        self.post.rest = REST;
        if !play.is_last() {
            self.say_post_line(
                site,
                Play {
                    line: play.line + 1,
                    age: 0.0,
                    ..play
                },
            );
        }
    }

    fn say_post_line(&mut self, site: Site, play: Play) {
        let Line { who, act, .. } = *play.line();
        self.post.play = Some(play);
        let pitch = match who {
            Voice::Iva => 1.02..=1.16,
            Voice::Tisha => 1.34..=1.52,
        };
        self.hear_from(site.seat(who), Sound::CatMeow, -13.0, pitch);
        if act == Act::Taps {
            self.take_spoon();
        }
        if !play.is_last() {
            return;
        }
        match play.skit {
            Skit::Reunion | Skit::Hello => {
                self.post.has_met = true;
                self.unroll_map();
                self.jot_all(Memo::Story(StoryStep::PostMet));
            }
            Skit::Errand(_) => self.take_mail(site),
            Skit::Stamp(_) => self.hang_stamp(site),
            _ => {}
        }
    }

    /// Карта Ивы: земля вокруг почты без тумана.
    fn unroll_map(&mut self) {
        let camp = self.land.camp.x;
        let columns = (camp - MAP).max(1)..(camp + MAP).min(WIDTH as i32 - 1);
        self.each_cat(|world| {
            for x in columns.clone().step_by(MAP_STEP) {
                let y = world.land.grass(x) - 2;
                world.reveal_around(x, y, MAP_SIGHT);
            }
        });
        self.recite_all(GIFT);
    }

    // ------------------------------------------------------------------ ПИСЬМА

    /// Есть ли у Ивы письмо, которое некому отнести: тогда над ней прыгает конверт. Ночью почту не носят, а в мире, где
    /// жителя описал автор, письма к нему нет.
    pub fn post_has_mail(&self) -> bool {
        let SnowPost {
            is_out,
            has_met,
            is_carried,
            brought,
            stamps,
            ..
        } = self.post;
        let mail = MAIL.get(usize::from(brought));
        let is_free = is_out && has_met && !is_carried && brought == stamps;
        is_free
            && !self.clock.is_night()
            && !self.owes_hint()
            && mail.is_some_and(|mail| self.lives_here(mail.to))
    }

    fn lives_here(&self, npc: usize) -> bool {
        let villager = self.villagers.get(npc).filter(|it| !it.is_gone);
        villager.is_some() && !self.tale.locals[npc].is_own
    }

    /// Кому письмо, которое сейчас несут: над этим жителем прыгает конверт.
    pub fn mail_to(&self) -> Option<usize> {
        let mail = MAIL.get(usize::from(self.post.brought));
        let mail = mail.filter(|_| self.post.is_carried)?;
        self.lives_here(mail.to).then_some(mail.to)
    }

    /// Куда по почтовым делам ведёт карточка: к жителю или, если его нет, к печке. `None` — никуда.
    pub(super) fn mail_lead(&self) -> Option<(Option<usize>, Vec2)> {
        let site = self.post.site.filter(|_| self.post.lead > 0.0)?;
        if let Some(npc) = self.mail_to() {
            let villager = &self.villagers[npc];
            let at = if villager.receives() {
                villager.home
            } else {
                villager.body.at
            };
            return Some((Some(npc), at));
        }
        let waits = self.post.brought > self.post.stamps;
        waits.then(|| (None, site.seat(Voice::Iva)))
    }

    fn take_mail(&mut self, site: Site) {
        (self.post.is_carried, self.post.is_reminded) = (true, false);
        self.post.lead = LEADS;
        self.hear_from(site.seat(Voice::Iva), Sound::Pickup, -6.0, 0.9..=1.0);
        self.recite_all(TAKEN);
        self.jot_all(Memo::Story(StoryStep::LetterTaken));
    }

    /// Житель, с которым заговорили, получает своё письмо и читает его вслух. `None` — письма для него нет.
    pub(super) fn hand_letter(&mut self, npc: usize) -> Option<&'static str> {
        self.mail_to().filter(|&to| to == npc)?;
        let mail = &MAIL[usize::from(self.post.brought)];
        self.post.brought += 1;
        (self.post.is_carried, self.post.lead) = (false, LEADS);
        self.pay_mail(self.post.brought.into());
        self.hear(Sound::Coin, -6.0, 1.1);
        self.recite_all(GIVEN);
        self.jot(Memo::Story(StoryStep::LetterGiven));
        Some(mail.words)
    }

    fn hang_stamp(&mut self, site: Site) {
        self.post.stamps += 1;
        self.post.lead = 0.0;
        self.hear_from(site.seat(Voice::Tisha), Sound::Place, -6.0, 1.3);
        if usize::from(self.post.stamps) == MAIL.len() {
            self.hear_from(site.stove(), Sound::Fanfare, -6.0, 1.0);
            self.each_cat(|world| {
                world.hand_over(Stack::new(Item::FIREWORK, ROCKETS));
            });
            self.recite_all(POSTMAN);
            self.jot_all(Memo::Story(StoryStep::Postman));
        }
    }

    // ------------------------------------------------------------------ ЛОЖКА

    /// Два раза коротко, один длинно — как стучат снизу.
    fn take_spoon(&mut self) {
        let from = self.post.time + ANSWER;
        let knocks = CALL.iter().map(|hit| (from + hit.at, hit.is_long));
        self.post.taps = knocks.collect();
    }

    /// Снизу постучали — Тиша дослушает и повторит ложкой по трубе, с теми же промежутками. А ночью он стучит и сам: вдруг
    /// там не спят.
    fn answer_with_spoon(&mut self, site: Site) {
        let now = self.post.time;
        let strikes = self.knock.strikes.iter().filter(|hit| hit.knocks);
        let strikes = strikes.map(|hit| (now, hit.is_long));
        self.post.heard.extend(strikes);
        if !self.knock.is_ringing() && !self.post.heard.is_empty() {
            let heard = take(&mut self.post.heard);
            let first = heard[0].0;
            if self.post.is_out && self.post.play.is_none() {
                let echo = heard.into_iter();
                let echo = echo.map(|(at, is_long)| (now + ANSWER + at - first, is_long));
                self.post.taps = echo.collect();
            }
        }
        if !self.post.is_out {
            self.post.taps.clear();
        }
        if !self.is_awake_below() {
            self.post.calls = DUSK;
        } else if self.post.is_out && self.post.play.is_none() && !self.knock.is_ringing() {
            self.post.calls -= STEP;
            if self.post.calls <= 0.0 && self.post.taps.is_empty() {
                self.post.calls = NIGHTLY;
                self.take_spoon();
            }
        }
        while let Some(&(_, is_long)) = self.post.taps.first().filter(|(at, _)| *at <= now) {
            self.post.taps.remove(0);
            self.post.tapped = Some(now);
            let (sound, pitch) = if is_long {
                (Sound::KnockDong, 1.5)
            } else {
                (Sound::KnockDing, 1.7)
            };
            self.hear_from(site.pipe(), sound, -15.0, pitch);
        }
    }

    // ------------------------------------------------------------------ КЛАВИША E

    /// С кем из двоих заговорит клавиша E: середина его тела.
    pub fn post_at_hand(&self) -> Option<Vec2> {
        let site = self
            .post
            .site
            .filter(|_| self.post.is_out && !self.hero.indoors)?;
        let seats = [Voice::Iva, Voice::Tisha].map(|who| site.seat(who));
        let gaps = seats.map(|at| (self.hero.position.distance_to(at), at));
        let near = gaps.into_iter().min_by(|(a, _), (b, _)| a.total_cmp(b));
        near.filter(|(gap, _)| *gap < TALK).map(|(_, at)| at)
    }

    /// Почтовый ящик, до которого достаёт клавиша E: середина его клетки. Клетку застроили — ящика не видно.
    pub fn postbox_at_hand(&self) -> Option<Vec2> {
        let at = self.post.site.filter(|_| !self.hero.indoors)?.postbox();
        let (x, y) = cell_of(at);
        let is_free = self.cells.tile(x, y) == Tile::AIR.0;
        let is_free = is_free && self.building_at(Cell { x, y }).is_none();
        let near = self.hero.position.distance_to(at) < BOX_REACH;
        (is_free && near).then_some(at)
    }

    /// E у почты: дальше по сценке, а если молчат — следующая.
    pub(super) fn ask_post(&mut self) {
        let Some(site) = self.post.site else { return };
        match &self.post.play {
            Some(play) if play.age < SKIP => {}
            Some(_) => self.next_post_line(site),
            None => {
                let who = self.seated();
                self.start_post_skit(site, who, true);
            }
        }
    }

    /// Стоит ли в этом столбце печка или тот, кто у неё греется.
    pub(super) fn is_by_post(&self, Cell { x, .. }: Cell) -> bool {
        let site = self.post.site.filter(|_| self.post.is_out);
        site.is_some_and(|site| site.porch().contains(&x))
    }
}
