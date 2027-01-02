//! Театр в конце сказки (docs/adr/0039-answer-me.md, глава 6): на Большом дереве зазвенел седьмой колокольчик, и Тим с
//! Киром накрывают антенну балаганчиком. Котик подошёл — на траву слетают семеро котят, каждый говорит свою строчку,
//! а куклы её показывают. Досмотрели — и Мурра мурлычет во сне.
//!
//! Новая сказка ждёт, пока её не досмотрят, хоть год. После неё до утра можно смотреть ещё, а раз в неделю театр
//! приходит сам с одной из старых. Свою сказку показывают, когда попросит тот, кто её сочинил: рассказывает он сам. Куклы
//! и балаганчик — в [`crate::theater`], место ему держит антенна: [`super::Aerial`].

use super::{GameWorld, Memo, Speech, StoryStep, STEP};
use crate::{
    aerial::{Site, Voice},
    afar::{tales::tale, Name, ROUND},
    body::{cell_of, TILE},
    echo::song::pitch,
    godot::Variant,
    hero::{Hero, SIZE},
    knock::Chime,
    math::Vec2,
    sound::Sound,
    state::State,
    theater::{Act, OwnTale, Show, INNER, MIDDLE, SEAT, SEATS},
};
use alloc::{borrow::ToOwned, string::ToString, vec::Vec};

/// Ближе этого театр начинает сам, а дальше — замолкает.
const MEETS: f64 = 96.0;
const LEAVES: f64 = 250.0;
/// Ближе этого котик садится смотреть.
const SITS: f64 = 130.0;
/// Реплику, которую только что начали, E не проглатывает.
const SKIP: f64 = 0.4;
/// Гости слетают по одному раз в столько секунд, и потом ещё немного рассаживаются.
const ARRIVES: f64 = 0.3;
const SETTLE: f64 = 0.8;
/// Раз в столько дней театр приходит со старой сказкой.
const WEEK: i64 = 7;
/// О сказке попросили, а досмотрели — балаганчик складывают, когда рядом нет никого и его уже не видно.
const PACKS: f64 = 480.0;
/// Шаги представления: гости собираются, Тим объявляет сказку, семь строчек, «ещё!» и конец.
const OPENS: usize = 1;
const FIRST: usize = 2;
const MORE: usize = FIRST + ROUND;
const END: usize = MORE + 1;

const ENCORE: &str = "Ура! А ещё раз расскажете?";
const THE_END: &str = "Конец! А в небе ещё много звёзд, и каждая стучит по-своему.";
/// То же о сказке, которую сочинил игрок.
const OWN_ENCORE: &str = "Ура! Вот это сказка! Расскажешь ещё?";
const OWN_END: &str = "Конец! Такой сказки не знает ни одна звезда.";
/// Первую сказку звёзд досмотрели: теперь очередь игрока.
const INVITES: &str = "Кир просит сказку и у тебя! Загляни на доску улик: «Сочини свою».";
/// О ней уже просили. Поле раздела игры.
const INVITED: &str = "tale_invite";
const PURRS: &str = "Земля тихонько мурлычет: сказка понравилась и Мурре. Она улыбается во сне!";
/// Почему старую сказку сейчас не покажут.
const IS_ON: &str = "Сказка уже идёт! Садись и смотри.";
const NEW_FIRST: &str = "Тим и Кир приготовили новую сказку. Сперва посмотри её!";
const CALL_FIRST: &str = "Гудит рупор: звонит друг со звезды! Сперва ответь ему.";
const GUEST_FIRST: &str = "У тебя гость! Погуляй с ним до сумерек, а сказку покажут потом.";
pub const REPLAY_HITCHES: [&str; 4] = [IS_ON, NEW_FIRST, CALL_FIRST, GUEST_FIRST];

/// Театр одной игры. Летит с котиком вместе со звёздами.
#[derive(Clone, Debug, Default, State)]
pub struct Theater {
    /// Сколько сказок досмотрели до конца и в какой день — последнюю.
    seen: i64,
    day: i64,
    play: Option<Play>,
    /// Какую сказку показывают и чьи это гости: номер хоровода.
    round: usize,
    /// Точки под лапками гостей. Пусто — ещё не слетелись.
    seats: Vec<Vec2>,
    /// Сколько секунд гости здесь и сколько назад они хлопали.
    age: f64,
    cheer: f64,
    /// В какой день старую сказку попросили у доски улик. Весь день она не занимает: ушли котики — и на месте снова
    /// антенна.
    asked: Option<i64>,
    /// Вместо сказки звёзд идёт сочинённая, и номер профиля того, кто её рассказывает.
    own: Option<(OwnTale, i64)>,
    /// Какую сочинённую показали последней: о новой Мурра мурлычет.
    told: Option<i64>,
}

/// Представление, которое сейчас идёт.
#[derive(Clone, Copy, Debug, State)]
struct Play {
    step: usize,
    /// Сколько секунд идёт этот шаг.
    age: f64,
}

/// Кто говорит в театре.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Speaker {
    Radist(Voice),
    /// Гость с этим местом.
    Guest(usize),
    /// Котик рассказывает сказку, которую сочинил.
    Author,
}

/// Котёнок-друг в гостях у театра.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Spectator {
    pub name: Name,
    /// Точка под лапками и куда он смотрит.
    pub at: Vec2,
    pub facing: i32,
    /// Сколько секунд он здесь и сколько назад хлопал.
    pub age: f64,
    pub cheer: f64,
    pub speaks: bool,
}

/// Что показывают в этом кадре.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Playbill {
    pub show: Show,
    pub act: Act,
    pub age: f64,
}

impl Theater {
    /// Из раздела звёзд. Представление и гости в файл не ложатся: они слетятся снова.
    pub(super) fn read(file: &Variant) -> Self {
        let number = |key| file.int(key, 0).max(0);
        Self {
            seen: number("tales"),
            day: number("tale_day"),
            told: file.get("own_tale").and_then(Variant::as_int),
            ..Self::default()
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        if self.seen > 0 {
            file.set("tales", self.seen);
            file.set("tale_day", self.day);
        }
        if let Some(told) = self.told {
            file.set("own_tale", told);
        }
    }

    /// Досмотрели ли хоть одну сказку звёзд.
    pub(super) fn has_shown(&self) -> bool {
        self.seen > 0
    }

    /// Сказка, которую сочинил котик и показали последней.
    pub(super) fn own_told(&self) -> Option<OwnTale> {
        self.told.map(OwnTale::numbered)
    }

    /// Гости разлетелись, занавес закрыт. Недосмотренная сказка начнётся сначала.
    pub(super) fn leave(&mut self) {
        self.play = None;
        self.seats.clear();
    }

    /// Балаганчик сложили: на его месте антенна.
    pub(super) fn pack(&mut self) {
        self.leave();
        (self.asked, self.own) = (None, None);
    }

    /// Что показывают: своя сказка — вместо сказки звёзд.
    fn show(&self, round: usize) -> Show {
        self.own
            .map_or(Show::Stars(round), |(tale, _)| Show::Own(tale))
    }

    fn words(&self, step: usize) -> Option<(Speaker, &'static str)> {
        if let Some((tale, _)) = self.own {
            return Some(match step {
                OPENS => (Speaker::Radist(Voice::Tim), tale.title()),
                MORE => (Speaker::Radist(Voice::Kir), OWN_ENCORE),
                END => (Speaker::Radist(Voice::Tim), OWN_END),
                line => (Speaker::Author, tale.line(line.checked_sub(FIRST)?)),
            });
        }
        let tale = tale(self.round);
        Some(match step {
            OPENS => (Speaker::Radist(Voice::Tim), tale.title),
            MORE => (Speaker::Radist(Voice::Kir), ENCORE),
            END => (Speaker::Radist(Voice::Tim), THE_END),
            line => {
                let line = line.checked_sub(FIRST)?;
                (Speaker::Guest(line), tale.lines.get(line)?)
            }
        })
    }

    /// Сколько секунд идёт шаг: успевает и тот, кто только учится читать.
    fn lasts(&self, step: usize) -> f64 {
        match self.words(step) {
            Some((_, words)) => (2.0 + 0.06 * words.chars().count() as f64).clamp(2.8, 8.0),
            None => ARRIVES * ROUND as f64 + SETTLE,
        }
    }

    /// Кто сейчас говорит и что.
    pub fn speech(&self) -> Option<(Speaker, Speech)> {
        let play = self.play?;
        let (who, words) = self.words(play.step)?;
        let speech = Speech {
            text: words.into(),
            age: play.age,
            left: self.lasts(play.step) - play.age,
        };
        Some((who, speech))
    }

    /// Сколько сказок досмотрели. Первая — о клубке, который укатился с доски Кира.
    pub(super) fn shown(&self) -> i64 {
        self.seen
    }

    /// Идёт ли представление.
    pub fn is_on(&self) -> bool {
        self.play.is_some()
    }

    /// Где сидит гость с этим номером.
    pub fn seat(&self, guest: usize) -> Option<Vec2> {
        self.seats.get(guest).copied()
    }
}

impl GameWorld {
    /// Есть ли сказка, которую ещё не досмотрели.
    pub(super) fn has_premiere(&self) -> bool {
        self.afar.count() / ROUND > self.afar.theater.seen as usize
    }

    /// Какую сказку сегодня показывают. `None` — у Большого дерева обычная антенна.
    pub fn theater_round(&self) -> Option<usize> {
        self.aerial.site?;
        let (theater, told) = (&self.afar.theater, self.afar.count() / ROUND);
        if told == 0 || !self.hears_stars() {
            return None;
        } else if theater.is_on() {
            return Some(theater.round);
        } else if self.has_premiere() {
            return Some(theater.seen as usize);
        }
        let today = self.clock.day;
        if theater.asked == Some(today) || theater.day == today {
            return Some(theater.round);
        }
        (today % WEEK == 0).then(|| (today / WEEK) as usize % told)
    }

    /// Что мешает показать ещё раз сказку, которую уже видели. `None` — можно просить.
    pub fn replay_hitch(&self) -> Option<&'static str> {
        if self.afar.theater.is_on() {
            Some(IS_ON)
        } else if self.has_premiere() {
            Some(NEW_FIRST)
        } else if self.horn_calls() {
            Some(CALL_FIRST)
        } else {
            self.afar.horn.is_busy().then_some(GUEST_FIRST)
        }
    }

    /// Попросили с доски улик показать эту сказку ещё раз: антенну накрывают балаганчиком, и слетаются те самые семеро.
    pub(super) fn replay_tale(&mut self, round: usize) -> bool {
        let is_seen = (round as i64) < self.afar.theater.seen;
        let is_free = is_seen && self.hears_stars() && self.replay_hitch().is_none();
        let Some(site) = self.aerial.site.filter(|_| is_free) else {
            return false;
        };
        self.afar.theater.own = None;
        self.open_theater(site, round);
        self.afar.theater.asked = Some(self.clock.day);
        true
    }

    /// Можно ли сочинять: первую сказку звёзд уже досмотрели, и как это бывает, игрок видел.
    pub fn has_storybook(&self) -> bool {
        self.afar.theater.seen > 0 && self.hears_stars()
    }

    /// Котик принёс сказку, которую сочинил: её играют сразу, а слетаются на неё гости последней сказки звёзд.
    pub(super) fn tell_own(&mut self, tale: OwnTale) -> bool {
        let is_free = self.has_storybook() && self.replay_hitch().is_none();
        let Some(site) = self.aerial.site.filter(|_| is_free) else {
            return false;
        };
        let author = self.uid_of(self.seated());
        self.afar.theater.own = Some((tale, author));
        let guests = self.afar.theater.seen as usize - 1;
        self.open_theater(site, guests);
        self.afar.theater.asked = Some(self.clock.day);
        true
    }

    /// Где стоит рассказчик: точка под его лапками. `None` — сказка не его, или он уже ушёл.
    pub fn storyteller(&self) -> Option<Vec2> {
        let (_, author) = self.afar.theater.own?;
        let hero = self.cat(self.seat_of(author)?);
        Some(hero.position.offset(0.0, 0.5 * SIZE.y()))
    }

    /// Что на сцене. `None` — театра сегодня нет.
    pub fn playbill(&self) -> Option<Playbill> {
        let round = self.theater_round()?;
        let theater = &self.afar.theater;
        let (step, age) = theater
            .play
            .map_or((0, theater.age), |play| (play.step, play.age));
        let act = match step {
            0 => Act::Closed,
            OPENS => Act::Opens,
            MORE | END => Act::Picture,
            line => Act::Line(line - FIRST),
        };
        let show = theater.show(round);
        Some(Playbill { show, act, age })
    }

    /// Кто сидит на траве.
    pub fn theater_guests(&self) -> impl Iterator<Item = Spectator> + '_ {
        let theater = &self.afar.theater;
        let speaker = theater.speech().filter(|(_, speech)| speech.age < 1.6);
        let names = self.afar.round_of(theater.round);
        let seats = theater.seats.iter().zip(names).enumerate();
        seats.map(move |(i, (&at, &name))| Spectator {
            name,
            at,
            facing: if SEATS[i] < MIDDLE { 1 } else { -1 },
            age: theater.age - ARRIVES * i as f64,
            cheer: theater.cheer,
            speaks: speaker
                .as_ref()
                .is_some_and(|(who, _)| *who == Speaker::Guest(i)),
        })
    }

    // ------------------------------------------------------------------ ПРЕДСТАВЛЕНИЕ

    /// Котик смотрит сказку: она идёт рядом, а на дворе ещё не ночь. Карточка «Сейчас» и стрелки в это время молчат:
    /// облачкам актёров нужно место, а дела подождут.
    pub fn watches_show(&self) -> bool {
        let is_near = |site: Site| site.root().distance_to(self.hero.position) < LEAVES;
        let is_quiet = self.afar.theater.is_on() && !self.clock.is_night();
        is_quiet && self.aerial.site.is_some_and(is_near)
    }

    /// Котик присел посмотреть сказку вместе с котятами, чтобы не закрывать сцену, или сидит с друзьями на крыше почты.
    /// Ответ — куда он смотрит, а `None` — он на ногах.
    pub fn sits_at_show(&self, hero: &Hero) -> Option<i32> {
        if hero.is_perched() {
            return Some(hero.facing);
        }
        let site = self.aerial.site.filter(|_| self.afar.theater.is_on())?;
        let rests = hero.on_ground && hero.velocity.x().abs() < 1.0 && hero.gear.is_none();
        let sits = rests && site.root().distance_to(hero.position) < SITS;
        let is_left = hero.position.x() < site.root().x() + MIDDLE;
        sits.then_some(if is_left { 1 } else { -1 })
    }

    /// Свободное место на траве, с краю от гостей: туда ведёт карточка. Ровной земли там обещать нельзя: в каждом пятом
    /// мире рамка стояла бы внутри холма или над обрывом.
    pub fn show_seat(&self, site: Site) -> Vec2 {
        let is_open = |seat: &Vec2| {
            let (x, y) = cell_of(seat.offset(0.0, -0.5 * TILE));
            let solid = |y: i32| self.cells.solid(self.cells.tile(x, y));
            solid(y + 1) && !solid(y) && !solid(y - 1)
        };
        let aside = Some(self.seat_near(site, SEAT)).filter(is_open);
        let seat = aside.unwrap_or_else(|| self.seat_near(site, INNER));
        seat.offset(0.0, -0.5 * TILE)
    }

    /// Шаг театра. `gap` — далеко ли до него ближайшему котику.
    pub(super) fn tend_theater(&mut self, site: Site, round: usize, gap: f64) {
        let theater = &mut self.afar.theater;
        let was = theater.age;
        theater.age += STEP;
        theater.cheer += STEP;
        let Some(play) = &mut theater.play else {
            let today = self.clock.day;
            theater.asked = theater.asked.filter(|&day| day == today && gap < PACKS);
            let is_first = theater.day != today && theater.asked.is_none();
            // Пока звонит колокольчик или поёт семёрка, слушают и они.
            let is_quiet = !self.knock.is_ringing() && self.rainbow.concert.is_none();
            let calls = is_first || self.has_premiere();
            if gap < MEETS && is_quiet && calls {
                self.afar.theater.own = None;
                self.open_theater(site, round);
            }
            return;
        };
        play.age += STEP;
        let Play { step, age } = *play;
        if gap > LEAVES {
            self.afar.theater.leave();
        } else if age >= self.afar.theater.lasts(step) {
            self.next_act(site);
        } else if step == 0 && (was / ARRIVES) as usize != ((was + STEP) / ARRIVES) as usize {
            self.greet_guest(((was + STEP) / ARRIVES) as usize);
        }
    }

    /// Гость слетел на траву: звенит первым слогом своего имени.
    fn greet_guest(&mut self, guest: usize) {
        let theater = &self.afar.theater;
        let name = self.afar.round_of(theater.round).get(guest);
        if let Some((name, at)) = name.copied().zip(theater.seat(guest)) {
            self.hear_from(at, Sound::KnockDing, -14.0, 2.0 * pitch(name.notes()[0]));
        }
    }

    fn open_theater(&mut self, site: Site, round: usize) {
        let theater = &self.afar.theater;
        // Сели — и сидят: второй раз собираться не надо.
        let is_seated = !theater.seats.is_empty() && theater.round == round;
        let seats = SEATS.map(|right| self.seat_near(site, right));
        let theater = &mut self.afar.theater;
        theater.round = round;
        if is_seated {
            theater.play = Some(Play {
                step: OPENS,
                age: 0.0,
            });
            return self.say_act(site);
        }
        theater.seats = seats.to_vec();
        (theater.age, theater.cheer) = (0.0, 1e6);
        theater.play = Some(Play { step: 0, age: 0.0 });
        self.greet_guest(0);
    }

    /// Место на траве: земля под этой точкой, хоть на клетку выше или ниже, чем под мачтой.
    fn seat_near(&self, site: Site, right: f64) -> Vec2 {
        let at = site.root().offset(right, -0.5 * TILE);
        let (x, y) = cell_of(at);
        let is_floor = |y: &i32| self.cells.solid(self.cells.tile(x, *y));
        let floor = (y - 1..=y + 2).find(is_floor).unwrap_or(y + 1);
        Vec2 {
            y: (f64::from(floor) * TILE) as f32,
            ..at
        }
    }

    fn next_act(&mut self, site: Site) {
        let Some(play) = &mut self.afar.theater.play else {
            return;
        };
        (play.step, play.age) = (play.step + 1, 0.0);
        match play.step {
            MORE => self.applaud(site),
            step if step > END => {
                self.afar.theater.play = None;
                self.invite_storyteller();
            }
            _ => {}
        }
        self.say_act(site);
    }

    /// Досмотрели сказку звёзд — один раз зовут сочинить и свою.
    fn invite_storyteller(&mut self) {
        let is_time = self.afar.theater.own.is_none() && self.has_storybook();
        if is_time && self.tally(INVITED) == 0 {
            self.set_game(INVITED, 1.into());
            self.recite_all(INVITES);
        }
    }

    /// Тим мяукает пониже, Кир повыше, котята — совсем тоненько.
    fn say_act(&mut self, site: Site) {
        let Some((who, _)) = self.afar.theater.speech() else {
            return;
        };
        match who {
            Speaker::Radist(Voice::Tim) => {
                let at = site.seat(Voice::Tim);
                self.hear_from(at, Sound::CatMeow, -13.0, 0.82..=0.94);
            }
            Speaker::Radist(who) => {
                self.hear_from(site.seat(who), Sound::CatMeow, -12.0, 1.22..=1.42);
            }
            Speaker::Guest(guest) => {
                let at = self.afar.theater.seat(guest).unwrap_or(site.root());
                self.hear_from(at, Sound::CatMeow, -13.0, 1.5..=1.8);
            }
            Speaker::Author => {
                let at = self.storyteller().unwrap_or(site.root());
                self.hear_from(at, Sound::CatMeow, -12.0, 1.0..=1.16);
            }
        }
    }

    /// Сказка кончилась: гости хлопают, колокольчики поют, а Мурра мурлычет во сне.
    fn applaud(&mut self, site: Site) {
        let is_new = self.has_premiere();
        let today = self.clock.day;
        let theater = &mut self.afar.theater;
        let round = theater.round;
        theater.cheer = 0.0;
        // О старой сказке просят когда угодно, и из-за неё друзья звонить не перестанут.
        if is_new || theater.asked.is_none() {
            theater.day = today;
            self.afar.horn.rest_after(today);
        }
        self.hear_from(site.root(), Sound::KnockPurr, -4.0, 0.8);
        let song = self.bell_song();
        if !song.is_empty() && !self.knock.is_ringing() {
            self.start_chime(Chime::of(Vec::new(), true).then_song(song, 0.0));
        }
        let own = self.afar.theater.own;
        let (event, number, step) = match own {
            None if is_new && round as i64 == self.afar.theater.seen => {
                self.afar.theater.seen += 1;
                ("tale", round as i64, StoryStep::AfarTale)
            }
            Some((tale, _)) if self.afar.theater.told != Some(tale.number()) => {
                self.afar.theater.told = Some(tale.number());
                ("own_tale", tale.number(), StoryStep::OwnTale)
            }
            _ => return,
        };
        let nick = match own.and_then(|(_, author)| self.seat_of(author)) {
            Some(who) => self.name_by(self.uid_of(who)).to_owned(),
            None => self.sower.nick.clone(),
        };
        self.note_thing([event, &nick, &number.to_string()], 1);
        self.recite_all(PURRS);
        self.each_cat(|world| {
            if world.hero.position.distance_to(site.root()) < LEAVES {
                world.jot(Memo::Story(step));
            }
        });
    }

    /// E у театра: дальше по сказке, а если занавес закрыт — сначала.
    pub(super) fn ask_theater(&mut self, site: Site, round: usize) {
        match &self.afar.theater.play {
            Some(play) if play.step == 0 || play.age < SKIP => {}
            Some(_) => self.next_act(site),
            None => self.open_theater(site, round),
        }
    }
}
