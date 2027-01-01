//! Звезда, которая стучит (docs/adr/0039-answer-me.md, глава 6). История котёнка Мурры рассказана — и колокольчик
//! двора звонит сам в чужом ритме: снизу тихо, зато в небе мигает звезда. Ответил — она повторяет, и её видно в
//! телескоп. Дал ей имя — на карте полётов есть куда лететь. Подружился с её котёнком — на Большом дереве звенит
//! ещё один колокольчик, а следующим вечером стучит новая звезда.
//!
//! Имя, мир по нему, нравы и сказки — в [`crate::afar`], как это звучит — в [`crate::knock`]. Правил здесь три:
//! звезда ждёт сколько угодно вечеров, наград за неё нет, и конца у этой истории тоже нет. На Godot её нет вовсе,
//! поэтому сверки с ней включают [`GameWorld::bell_only`]. Сервер с одним краем никуда не летает, и звёзды там молчат, а
//! во вселенной стучат: одна на всех, как и у друзей.

mod guest;
mod horn;
pub(super) mod pal;

pub use guest::Guest;
pub use horn::Horn;
pub use pal::{Pal, LOUDEST};

use super::{knock::Stage, GameWorld, Memo, Port, StoryStep, Theater};
use crate::{
    afar::{tales::tale, temper, Name, Quirk, Temper, ROUND},
    body::{cell_of, center, TILE},
    godot::Variant,
    hero::Traits,
    knock::{Caller, Chime, Hit, Listener},
    math::Vec2,
    room::Fixture,
    sound::Sound,
    state::State,
    street::chimes::StarBell,
    worldgen::Cell,
    yard,
};
use alloc::{
    format,
    string::{String, ToString},
    vec::Vec,
};
use core::{cmp::Reverse, mem::take};

/// Столько вечеров звезда зовёт словами.
const CALLS: i64 = 3;
/// Сколько секунд между песенками двух колокольчиков и между последней и стуком звезды.
const NEXT_BELL: f64 = 0.9;
const NEXT_STAR: f64 = 1.3;
/// Где под кроной висят колокольчики хоровода: правее середины лагеря и выше настила, пиксели.
const BELLS: [(f64, f64); ROUND] = [
    (62.0, 98.0),
    (78.0, 76.0),
    (94.0, 106.0),
    (110.0, 82.0),
    (126.0, 102.0),
    (142.0, 74.0),
    (158.0, 94.0),
];
/// Крона не выше стольких клеток над лагерем: дальше нитку привязать не к чему.
const CROWN: i32 = 22;
/// Венок первой сказки — на стольких клетках над лагерем, следующие выше, и столько их помещается на стволе.
const WREATHS: (i32, usize) = (7, 6);

const FIRST: &str =
    "Колокольчик звенит сам, а под лапами тихо. Подними голову: в небе мигает звезда!";
const AGAIN: &str = "Звезда опять стучит. Ответь ей — позвони в колокольчик у Большого дерева!";
const REPLIED: &str = "Звезда повторила твой стук! Теперь её видно в телескоп.";
const NEIGHBOUR_CALLS: &str = "Это не снизу! Гляди, звезда мигает в такт. Она тоже стучит!";
const NEIGHBOUR_HEARS: &str =
    "Она тебя слышит! А имени у неё нет. Загляни ночью в телескоп и придумай!";
/// То же самое тому, кто от Пушка далеко.
const NAMELESS: &str = "А имени у этой звезды нет. Загляни ночью в телескоп и придумай!";
/// Слова того, кто живёт далеко от двора, — место, где отвечают лапой.
pub(super) const INVITES: &str =
    "До колокольчика далеко? Постучи лапой там, где светится земля: звезда увидит!";

/// Докуда дошло знакомство со звездой, которая стучит.
#[derive(Clone, Copy, Debug, Default, Eq, Ord, PartialEq, PartialOrd, State)]
pub enum Phase {
    /// Новая звезда ещё не стучала.
    #[default]
    Quiet,
    /// Стучит и ждёт ответа.
    Calls,
    /// Ей ответили, и она ждёт имени.
    Hears,
    /// Имя есть: туда можно лететь.
    Named,
    /// С её котёнком подружились, а его колокольчик ещё не на дереве.
    Found,
}

const PHASES: [Phase; 5] = [
    Phase::Quiet,
    Phase::Calls,
    Phase::Hears,
    Phase::Named,
    Phase::Found,
];

/// Звёзды этой игры. Летят с котиком из края в край.
#[derive(Clone, Debug, Default, State)]
pub struct Afar {
    pub phase: Phase,
    /// Имя звезды, с которой сейчас знакомятся. Его дают в телескопе.
    pub(super) name: Option<Name>,
    /// Чьи колокольчики уже висят на Большом дереве, по порядку.
    friends: Vec<Name>,
    /// Сколько вечеров эта звезда звала словами, в какой день — в последний раз и когда ей ответили.
    calls: i64,
    pub(super) said: i64,
    pub(super) answered: i64,
    /// Мир подняли из файла, а звезде ещё не ответили: первый вечер снова зовёт словами.
    is_new_visit: bool,
    /// Звезда отвечает в первый раз: пока не отзвучало, карточка не торопит дальше.
    is_replying: bool,
    /// Театр, где показывают рассказанные сказки.
    pub theater: Theater,
    /// Рупор, в который звонят старые друзья, и тот из них, кто сегодня в гостях.
    pub horn: Horn,
}

impl Afar {
    pub(super) fn read(game: &Variant) -> Self {
        let Some(file) = game.get("afar") else {
            return Self::default();
        };
        let number = |key| file.int(key, 0).max(0);
        let name = Name::numbered(file.int("name", -1));
        let phase = PHASES[number("phase").min(PHASES.len() as i64 - 1) as usize];
        let friends = file.list("friends").iter();
        Self {
            // Без имени лететь некуда: его дадут ещё раз.
            phase: if name.is_none() {
                phase.min(Phase::Hears)
            } else {
                phase
            },
            name: name.filter(|_| phase >= Phase::Named),
            friends: friends
                .filter_map(|name| Name::numbered(name.as_int()?))
                .collect(),
            calls: number("calls"),
            said: number("said"),
            answered: number("answered"),
            is_new_visit: phase == Phase::Calls,
            is_replying: false,
            theater: Theater::read(file),
            horn: Horn::read(file),
        }
    }

    pub(super) fn save(&self, game: &mut Variant) {
        if self.phase == Phase::Quiet && self.friends.is_empty() {
            return game.set_or_drop("afar", None::<Variant>);
        }
        let mut file = Variant::Nil;
        file.set("phase", self.phase as i64);
        file.set("name", self.name.map_or(-1, Name::number));
        file.set(
            "friends",
            self.friends
                .iter()
                .map(|name| name.number())
                .collect::<Variant>(),
        );
        file.set("calls", self.calls);
        file.set("said", self.said);
        file.set("answered", self.answered);
        self.theater.save(&mut file);
        self.horn.save(&mut file);
        game.set("afar", file);
    }

    /// Имя звезды, с которой знакомятся. `None` — его ещё не дали или никто не стучит.
    pub fn name(&self) -> Option<Name> {
        self.name
    }

    /// Со сколькими звёздами уже подружились. Это же — номер следующей.
    pub fn count(&self) -> usize {
        self.friends.len()
    }

    /// Чьи колокольчики висят на Большом дереве: всех хороводов, по порядку.
    pub(super) fn friends(&self) -> &[Name] {
        &self.friends
    }

    /// Какой по счёту хоровод сейчас на небе. Полный виден, пока не подружились со следующей звездой.
    fn shown_round(&self) -> usize {
        self.friends.len().saturating_sub(1) / ROUND
    }

    /// Звёзды этого хоровода, с которыми подружились: их колокольчики звенят вечером.
    pub fn round(&self) -> &[Name] {
        &self.friends[self.shown_round() * ROUND..]
    }

    /// Семеро друзей этого хоровода по порядку. Пусто — он ещё не полон.
    pub(super) fn round_of(&self, round: usize) -> &[Name] {
        let from = round * ROUND;
        self.friends.get(from..from + ROUND).unwrap_or_default()
    }

    /// Кто из этого хоровода уже подружился с котиком: все семеро, трое или пока никто.
    pub(super) fn friends_of(&self, round: usize) -> &[Name] {
        let from = (round * ROUND).min(self.friends.len());
        let to = (from + ROUND).min(self.friends.len());
        &self.friends[from..to]
    }

    /// Висит ли его колокольчик на Большом дереве.
    pub(super) fn knows(&self, name: Name) -> bool {
        self.friends.contains(&name)
    }

    /// Прежние хороводы: их сказки уже рассказаны.
    fn told_rounds(&self) -> impl Iterator<Item = &[Name]> {
        self.friends[..self.shown_round() * ROUND].chunks(ROUND)
    }

    /// Какую сказку рисуют звёзды на небе и сколько их уже горит ровно. С первым стуком нового хоровода
    /// начинается новая картинка.
    pub fn sky(&self) -> (usize, &[Name]) {
        let round = if self.phase == Phase::Quiet {
            self.shown_round()
        } else {
            self.friends.len() / ROUND
        };
        (round, &self.friends[round * ROUND..])
    }

    /// Стучала ли уже хоть одна звезда.
    pub(super) fn is_met(&self) -> bool {
        self.phase != Phase::Quiet || !self.friends.is_empty()
    }

    /// О чём радистам есть что сказать: номер разговора в [`crate::aerial::STAR_TALKS`].
    pub(super) fn talk(&self) -> Option<usize> {
        Some(match (self.friends.len(), self.phase) {
            (0, Phase::Hears) => 0,
            (0, Phase::Named | Phase::Found) => 1,
            (1, _) => 2,
            (3, _) => 3,
            (5, _) => 4,
            (ROUND, _) => 5,
            _ => return None,
        })
    }

    /// Подружились ли с котёнком этой звезды.
    pub fn is_friend(&self, name: Name) -> bool {
        self.friends.contains(&name) || self.phase == Phase::Found && self.name == Some(name)
    }

    /// Какая она по счёту, от нуля. Та, с которой знакомятся, — следующая за друзьями.
    pub(super) fn number_of(&self, name: Name) -> usize {
        let known = self.friends.iter().position(|&friend| friend == name);
        known.unwrap_or(self.friends.len())
    }

    /// Строчка общей сказки, которую рассказывает котёнок этой звезды.
    pub(super) fn line_of(&self, name: Name) -> &'static str {
        let number = self.number_of(name);
        tale(number / ROUND).lines[number % ROUND]
    }

    /// Так уже зовут другую звезду. Когда все имена разобраны, они идут по второму кругу.
    pub fn is_taken(&self, name: Name) -> bool {
        self.friends.len() < Name::COUNT as usize && self.friends.contains(&name)
    }
}

/// Что о звёздах знают все края вселенной: с кем уже подружились и докуда дошло знакомство с той, что стучит. Театр и
/// рупор живут только дома.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Stars {
    friends: Vec<Name>,
    phase: Phase,
    name: Option<Name>,
    calls: i64,
    said: i64,
    answered: i64,
}

impl Stars {
    /// Кто дальше: у кого друзей больше, а поровну — кто зашёл дальше с новой звездой. Двое в разных краях назвали её
    /// в одну секунду — верным станет одно имя, у всех одно и то же.
    fn rank(&self) -> (usize, Phase, Reverse<i64>) {
        let name = self.name.map_or(-1, Name::number);
        (self.friends.len(), self.phase, Reverse(name))
    }

    /// Узнать то, что знает другой край, если он зашёл дальше.
    pub(super) fn absorb(&mut self, other: &Self) {
        if other.rank() > self.rank() {
            self.clone_from(other);
        }
    }
}

impl Quirk {
    /// Где стоит солнце там, где оно не двигается.
    fn sun(self) -> Option<f64> {
        const NOON: f64 = 0.36;
        const MIDNIGHT: f64 = 0.94;
        match self {
            Self::Sunny => Some(NOON),
            Self::Starry => Some(MIDNIGHT),
            _ => None,
        }
    }

    /// Каким котик становится на такой звезде. Падать на ней не больно, если прыгают там высоко.
    fn change(self, traits: Traits) -> Traits {
        let soft = Traits {
            world_fall_damage: 0.0,
            ..traits
        };
        match self {
            Self::Light => Traits {
                world_gravity: 0.45,
                ..soft
            },
            Self::Springy => Traits {
                world_jump: 1.45,
                ..soft
            },
            Self::Soft => soft,
            Self::Swift => Traits {
                speed: 1.35 * traits.speed,
                ..traits
            },
            Self::Rich | Self::Sunny | Self::Starry => traits,
        }
    }
}

impl GameWorld {
    // ------------------------------------------------------------------ ГДЕ МЫ

    /// Этот мир — звезда, а не край Мурры.
    pub fn is_star(&self) -> bool {
        self.pal.is_some()
    }

    /// Как её зовут. `None` — мы в краю Мурры.
    pub fn star_name(&self) -> Option<Name> {
        self.pal.as_ref().map(|pal| pal.name)
    }

    /// Где мы сейчас.
    pub fn harbour(&self) -> Port {
        if self.is_cradle() {
            return Port::Cradle;
        }
        let land = Port::Land(self.land.biome);
        self.star_name().map_or(land, Port::Star)
    }

    /// Звёзды с именами: та, с которой знакомятся, и друзья, новые первыми. Когда имена пошли по второму
    /// кругу, тёзка на карте одна.
    pub(super) fn star_names(&self) -> impl Iterator<Item = Name> {
        let known = self
            .afar
            .name
            .into_iter()
            .chain(self.afar.friends.iter().rev().copied());
        let mut names: Vec<Name> = Vec::new();
        for name in known {
            if !names.contains(&name) {
                names.push(name);
            }
        }
        names.into_iter()
    }

    /// Долетит ли котолёт отсюда до звезды. На сервере с одним краем он облетает планету и садится там же.
    pub(super) fn reaches_stars(&self) -> bool {
        !self.is_served() || self.is_universe
    }

    /// Есть ли отсюда дорога к этой звезде: летают к ним из Мурграда.
    pub(super) fn knows_way(&self, name: Name) -> bool {
        self.has_prologue() && self.reaches_stars() && self.star_names().any(|known| known == name)
    }

    /// Что из этого уже знают все. Колокольчик, который котёнок подарил на звезде, домой ещё везут ([`Self::carried_bell`]).
    pub(super) fn known_stars(&self) -> Stars {
        let afar = &self.afar;
        let phase = if self.is_star() {
            afar.phase.min(Phase::Named)
        } else {
            afar.phase
        };
        Stars {
            friends: afar.friends.clone(),
            phase,
            name: afar.name,
            calls: afar.calls,
            said: afar.said,
            answered: afar.answered,
        }
    }

    /// В другом краю вселенной о звёздах узнали новое.
    pub(super) fn follow_stars(&mut self, stars: &Stars) {
        let mine = Stars {
            phase: self.afar.phase,
            ..self.known_stars()
        };
        if stars.rank() > mine.rank() {
            let stars = stars.clone();
            let afar = &mut self.afar;
            (afar.friends, afar.phase, afar.name) = (stars.friends, stars.phase, stars.name);
            (afar.calls, afar.said, afar.answered) = (stars.calls, stars.said, stars.answered);
        }
    }

    /// Кто из друзей гостил последним, помнит только дом. Прилетишь к нему — он вспомнит, как гостил.
    pub(super) fn recall_guest(&mut self, home: &Self) {
        self.afar.horn.last = home.afar.horn.last.or(self.afar.horn.last);
    }

    /// Колокольчик, который подарил котёнок этой звезды. Кто отсюда улетает, тот его и везёт.
    pub(super) fn carried_bell(&self) -> Option<Name> {
        let bell = self
            .star_name()
            .filter(|_| self.afar.phase == Phase::Found)?;
        self.afar.name.filter(|&name| name == bell)
    }

    /// Колокольчик привезли домой. Привёз его кто-то раньше — второй такой же ни к чему.
    pub(super) fn bring_bell(&mut self, name: Name) {
        if self.afar.name == Some(name) && self.afar.phase == Phase::Named {
            self.befriend_star(name);
        }
    }

    /// Нрав котёнка этой звезды.
    pub(super) fn temper_of(&self, name: Name) -> Temper {
        temper(self.home, self.afar.number_of(name))
    }

    /// Что говорят после посадки. Причуду звезды замечают сразу, а что её задало имя, игра не объясняет.
    pub(super) fn star_greeting(&self) -> String {
        self.star_name().map_or_else(String::new, |name| {
            let (title, quirk) = (name.title(), name.quirk().words());
            format!("Посадка! Это звезда «{title}». {quirk}")
        })
    }

    /// Причуда звезды и утро нового мира: солнце стоит, а котик меняется. Дома всё как обычно.
    pub(super) fn settle_quirk(&mut self) {
        let quirk = self.star_name().map(Name::quirk);
        self.clock.held = quirk.and_then(Quirk::sun).or(self.cradle_sun());
        self.each_cat(Self::settle_in);
    }

    /// Навыки и подарки вместе с правилами мира и причудой звезды.
    pub(super) fn quirky(&self, traits: Traits) -> Traits {
        let traits = self.cradle_traits(self.rules().change(traits));
        let name = self.star_name();
        name.map_or(traits, |name| name.quirk().change(traits))
    }

    // ------------------------------------------------------------------ КТО СТУЧИТ

    /// Слышно ли здесь звёзды: дома, когда в новом мире уже растёт семечко.
    pub(super) fn hears_stars(&self) -> bool {
        self.echo.song.gift != 0
            && self.knock.stage > Stage::Called
            && !self.bell_only
            && self.reaches_stars()
            && self.has_prologue()
    }

    /// Нрав звезды, с которой знакомятся сейчас.
    pub fn star_temper(&self) -> Temper {
        temper(self.home, self.afar.count())
    }

    /// Как мигает и стучит звезда, на которую смотрят в телескоп.
    pub fn star_knock(&self, name: Option<Name>) -> Chime {
        let temper = name.map_or_else(|| self.star_temper(), |name| self.temper_of(name));
        let score = temper.score(name.map(Name::notes), 0.0);
        let shines = score.map(|hit| Hit {
            shines: true,
            ..hit
        });
        Chime::of(shines.to_vec(), false)
    }

    /// Её стук, а если имя уже есть — по его нотам.
    fn star_score(&self) -> Vec<Hit> {
        let notes = self.afar.name.map(Name::notes);
        self.star_temper().score(notes, 0.0).to_vec()
    }

    /// Песенка колокольчиков: ритм каждому дала звезда, а ноты — тот, кто выбирал слоги.
    pub(super) fn bell_song(&self) -> Vec<Hit> {
        let round = self.afar.round();
        let first = self.afar.count() - round.len();
        let mut song: Vec<Hit> = Vec::new();
        for (i, name) in round.iter().enumerate() {
            let from = song.last().map_or(0.0, |hit| hit.at + NEXT_BELL);
            let tune = temper(self.home, first + i).score(Some(name.notes()), from);
            song.extend(tune.map(|hit| Hit {
                rings: true,
                bell: i as u8 + 1,
                ..hit
            }));
        }
        song
    }

    // ------------------------------------------------------------------ ВЕЧЕР

    /// Сумерки: стучит звезда, а за ней звенят колокольчики на дереве. Отвечают ей, не дослушав песню: семь колокольчиков
    /// поют двадцать секунд. Пока не ответили, она зовёт и словами, но не больше [`CALLS`] вечеров — и ещё один после
    /// каждой загрузки.
    pub(super) fn ring_from_afar(&mut self) {
        if self.afar.phase == Phase::Quiet {
            (self.afar.phase, self.afar.calls) = (Phase::Calls, 0);
        }
        // Колокольчик этой звезды уже у котика: стучать ей больше незачем.
        let knock = if self.afar.phase == Phase::Found {
            Vec::new()
        } else {
            self.star_score()
        };
        let knock = knock.into_iter().map(|hit| Hit {
            rings: true,
            shines: true,
            ..hit
        });
        let calls = self.afar.phase == Phase::Calls;
        let day = self.clock.day;
        let afar = &mut self.afar;
        let is_spoken = calls && (take(&mut afar.is_new_visit) || afar.calls < CALLS);
        if is_spoken {
            afar.calls = (afar.calls + 1).min(CALLS);
            afar.said = day;
        }
        let song = self.bell_song();
        if self.afar.phase != Phase::Found || !song.is_empty() {
            self.start_chime(Chime::of(knock.collect(), !calls).then_song(song, NEXT_STAR));
        }
        if !is_spoken {
            return;
        }
        if self.afar.calls == 1 {
            self.jot_all(Memo::Story(StoryStep::AfarCall));
        }
        match (self.afar.count(), self.afar.calls) {
            (0, 1) => {
                self.recite_all(FIRST);
                self.quote_neighbour(NEIGHBOUR_CALLS, "");
            }
            (_, 1) => {
                let sound = self.star_temper().sound();
                self.recite_all(&format!(
                    "Стучит новая звезда: «{sound}». Ответь — позвони в колокольчик у Большого дерева!"
                ));
            }
            _ => self.recite_all(AGAIN),
        }
    }

    /// Звезда стучит и ждёт ответа.
    pub(super) fn star_calls(&self) -> bool {
        self.afar.phase == Phase::Calls && self.hears_stars()
    }

    /// Ей ответили сегодня.
    pub(super) fn star_answered(&self) -> bool {
        self.afar.phase > Phase::Calls && self.afar.answered == self.clock.day && self.hears_stars()
    }

    /// Кто повторит звон котика: котёнок снизу, а пока знакомятся со звездой — и она.
    pub(super) fn knock_listener(&self) -> Listener {
        let is_met = matches!(self.afar.phase, Phase::Hears | Phase::Named);
        if is_met && self.hears_stars() {
            Listener::Both
        } else {
            Listener::Below
        }
    }

    /// Первый ответ звезде. Снизу в это время молчат — слушают и они.
    pub(super) fn answer_star(&mut self, caller: Caller) {
        (self.afar.phase, self.afar.answered) = (Phase::Hears, self.clock.day);
        self.jot(Memo::Story(StoryStep::AfarAnswer));
        self.afar.is_replying = true;
        let mut phrase = Chime::phrase_for(Listener::Star, self.star_score());
        phrase.caller = caller;
        self.start_chime(phrase);
    }

    /// Отзвучало. На первый ответ звезды Пушок посылает к телескопу.
    pub(super) fn finish_star(&mut self) {
        if take(&mut self.afar.is_replying) {
            self.recite_all(REPLIED);
            self.quote_neighbour(NEIGHBOUR_HEARS, NAMELESS);
        }
    }

    /// Видно ли на небе хоровод: ту звезду, что стучит, и тех, с кем подружились.
    pub fn sees_round(&self) -> bool {
        self.afar.is_met() && self.has_saga() && self.reaches_stars()
    }

    /// Как ярко звезда мигает сейчас: от нуля до единицы.
    pub fn star_light(&self) -> f64 {
        self.knock.star()
    }

    /// Звезда отвечает в первый раз: дослушаем.
    pub(super) fn is_star_replying(&self) -> bool {
        self.afar.is_replying && self.knock.is_ringing()
    }

    // ------------------------------------------------------------------ ИМЯ

    /// Видно ли звезду в телескоп и на карте кабины: с первого ответа, в любом краю этой игры.
    pub fn sees_star(&self) -> bool {
        let is_away = self.is_star() || self.has_seven();
        self.afar.phase >= Phase::Hears && is_away && self.reaches_stars()
    }

    /// Ждёт ли она имени.
    pub fn can_name_star(&self) -> bool {
        self.afar.phase == Phase::Hears && self.sees_star()
    }

    /// Дать ей имя. Имя у каждой звезды своё, а придумать его можно только у телескопа или карты.
    pub(super) fn name_star(&mut self, name: Name) -> bool {
        let lens = self.room().is_some_and(|room| {
            let mut things = room.things.iter();
            things.any(|thing| matches!(thing.kind, Fixture::Telescope | Fixture::Map))
        });
        if !lens || !self.can_name_star() || self.afar.is_taken(name) {
            return false;
        }
        (self.afar.name, self.afar.phase) = (Some(name), Phase::Named);
        self.jot(Memo::Story(StoryStep::AfarName));
        let nick = self.sower.nick.clone();
        self.note_thing(["star", &nick, &name.number().to_string()], 1);
        let title = name.title();
        self.said
            .push(format!("Звезда «{title}» загорелась на карте полётов!"));
        let who = self.shown_nick();
        self.recite_friends(&format!("{who} даёт звезде имя: «{title}»!"));
        true
    }

    // ------------------------------------------------------------------ КОЛОКОЛЬЧИК НА ДЕРЕВЕ

    /// С котёнком этой звезды подружились, и он подарил свой колокольчик.
    pub fn befriend_star(&mut self, name: Name) {
        (self.afar.name, self.afar.phase) = (Some(name), Phase::Found);
    }

    /// Повесить колокольчик, который подарил котёнок звезды: он звенит первым, а за ним все остальные.
    pub(super) fn hang_bell(&mut self) {
        let Some(name) = self.afar.name.filter(|_| self.star_bell_waits()) else {
            return;
        };
        self.afar.name = None;
        self.afar.friends.push(name);
        self.afar.phase = Phase::Quiet;
        // Сегодня говорит колокольчик, а друзья позвонят завтра.
        self.afar.horn.rest_until(self.clock.day + 1);
        self.jot(Memo::Story(StoryStep::AfarBell));
        let nick = self.sower.nick.clone();
        self.note_thing(["bell", &nick, &name.number().to_string()], 1);
        let song = self.bell_song();
        let own = song.len() - 3;
        // Новый колокольчик звенит сам, а потом поют все по порядку.
        let from = song[own].at;
        let score = song[own..].iter().map(|hit| Hit {
            at: hit.at - from,
            ..*hit
        });
        let score = Chime::of(score.collect(), false);
        let song = if own > 0 { song } else { Vec::new() };
        self.start_chime(score.then_song(song, NEXT_STAR));
        self.hear(Sound::Pickup, -6.0, 1.3);
        self.recite_all(&format!(
            "Колокольчик «{}» висит на Большом дереве. Теперь он звенит каждый вечер!",
            name.title()
        ));
        if self.afar.count() % ROUND == 0 {
            let told = tale(self.afar.shown_round());
            self.recite_all(&format!(
                "Сказка «{}» сложилась! Тим и Кир ставят у дерева кукольный театр: пойдём смотреть!",
                told.title
            ));
        }
    }

    /// Колокольчики на Большом дереве. Тот, что ещё в лапах, — последний: на ветке видно только место для него.
    /// Дерева нет — пусто.
    pub fn star_bells(&self) -> Vec<StarBell> {
        if !yard::visible(self) || !self.has_prologue() {
            return Vec::new();
        }
        let hung = self.afar.round();
        let held = self.afar.name.filter(|_| self.star_bell_waits());
        let names = hung.iter().copied().chain(held);
        names
            .zip(BELLS)
            .enumerate()
            .map(|(i, (name, place))| {
                let at = self.bell_place(place);
                StarBell {
                    name,
                    at,
                    hook: self.bell_hook(at),
                    is_ghost: i >= hung.len(),
                }
            })
            .collect()
    }

    /// Откуда звенит колокольчик с таким номером, считая с единицы. Ноль — это колокольчик двора.
    pub(super) fn star_bell_at(&self, bell: u8) -> Option<Vec2> {
        let place = BELLS.get(usize::from(bell).checked_sub(1)?)?;
        Some(self.bell_place(*place))
    }

    fn bell_place(&self, (right, up): (f64, f64)) -> Vec2 {
        let Cell { x, y } = self.land.camp;
        center((x, y)).offset(right, 0.5 * TILE - up)
    }

    /// Нитка спускается от ближней ветки над колокольчиком. Ветку срезали — висит, будто она цела.
    fn bell_hook(&self, at: Vec2) -> Vec2 {
        let (x, y) = cell_of(at);
        let top = self.land.camp.y - CROWN;
        let is_solid = |y: &i32| self.cells.solid(self.cells.tile(x, *y));
        let branch = (top..y).rev().find(is_solid).unwrap_or(top);
        Vec2 {
            y: (f64::from(branch + 1) * TILE) as f32,
            ..at
        }
    }

    /// Рассказанные сказки: венки на стволе, новые выше. `Vec2` — левый край верёвки.
    pub fn star_wreaths(&self) -> Vec<(Vec2, &[Name])> {
        if !yard::visible(self) || !self.has_prologue() {
            return Vec::new();
        }
        let (first, most) = WREATHS;
        let told: Vec<&[Name]> = self.afar.told_rounds().collect();
        let shown = &told[told.len().saturating_sub(most)..];
        let Cell { x, y } = self.land.camp;
        let place = |i: usize| center((x - 2, y - first - i as i32)).offset(-0.5 * TILE, -4.0);
        shown
            .iter()
            .enumerate()
            .map(|(i, names)| (place(i), *names))
            .collect()
    }

    /// Колокольчик уже у котика, а висеть ему на Большом дереве.
    pub(super) fn star_bell_waits(&self) -> bool {
        self.afar.phase == Phase::Found && self.hears_stars()
    }
}
