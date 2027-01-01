//! Двойник без имени (docs/adr/0039-answer-me.md, глава 5, «Имя для двойника»). В письме Первой семёрки он дописал: «А имени у меня
//! нет. Придумаешь?» — и до сих пор ждал ответа. Он самый старый сон котёнка, поэтому на поляну выходит, когда тот уснул под
//! сказку. Побежишь к нему — спрячется. Отвернёшься — подойдёт сам. Имя ему складывают из двух поющих кубиков, и с ним он остаётся
//! тут жить: рядом с тем из семёрки, чей карандаш таскал.
//!
//! Дома он после этого не кусается, а приходит по ночам в гости: [`crate::world::twin`]. Слова — в [`crate::cradle::twin`].

use super::*;
use crate::{cradle::twin as words, echo::song::title};
use core::mem::take;

/// Котёнок спит столько секунд — и сон выходит на поляну.
const DREAMS: f64 = 2.5;
/// Выходит он между теми, кто стоит на поляне: на столько клеток от её середины. До котика оттуда примерно столько клеток: ближе
/// он бы испугался, а дальше его не видно. За край поляны он не ходит.
const LAIRS: [f64; 6] = [-16.5, -12.5, 7.25, 10.75, 14.25, 18.0];
const AWAY: f64 = 14.0;
const EDGE: f64 = 19.0;
/// Вышел — и столько секунд просто стоит: пусть его заметят.
const STANDS: f64 = 7.0;
/// А кто уже просил имя, ждёт следующего вечера рядом с грядкой.
const WAITS: f64 = -2.4;
/// Крадётся с такой скоростью, а хвостиком и к своему месту идёт с такой, пиксели в секунду.
const SNEAKS: f64 = 76.0;
const WALKS: f64 = 110.0;
/// К нему бегут и смотрят в упор ближе этого — испугался. Не смотрят, а он уже ближе этого — осмелел.
const SHY: f64 = 64.0;
const MEETS: f64 = 24.0;
/// Быстрее этого котик к нему бежит, а не стоит.
const RUNS: f64 = 30.0;
/// Хвостиком идёт, когда котик отошёл дальше первого, и встаёт ближе второго.
const TAIL: (f64, f64) = (84.0, 40.0);
/// Столько секунд он выходит из темноты и тает в ней.
const FADES: f64 = 0.6;
/// С именем живёт на столько клеток правее того, чей карандаш таскал.
const BESIDE: f64 = 1.75;
/// Кто выше или ниже поляны дальше этого, до того ему не дойти.
const LEVEL: f64 = 6.0 * TILE;
/// Рот он открывает, пока облачко новое. Середина тела выше лапок.
const SPEAKS: f64 = 1.6;
const MIDDLE: f64 = 11.0;

/// Чем он занят.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
enum Mood {
    /// Его тут нет: котёнок не спит, или уже утро.
    #[default]
    Away,
    /// Крадётся к котику, пока тот не смотрит.
    Sneaks,
    /// Испугался и тает, чтобы выйти с другой стороны.
    Hides,
    /// Подошёл и ждёт имени.
    Asks,
    /// Имя есть. Идёт туда, где будет жить.
    Settles,
    Lives,
}

/// Двойник на поляне.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Twin {
    mood: Mood,
    /// Где его лапки: поляна ровная, и знать нужно только, насколько он вправо.
    x: f64,
    facing: i32,
    /// На него смотрят, и он замер.
    is_frozen: bool,
    walks: bool,
    /// Насколько его видно: от нуля до единицы.
    share: f64,
    /// Сколько секунд котёнок уже спит, а вышел двойник — сколько он стоит. И сколько раз его спугнули.
    wait: f64,
    scared: u32,
    /// Имени он уже просил: прятаться больше не станет.
    is_met: bool,
    /// Голоса кубиков, которые ему уже дали.
    given: Vec<u8>,
    /// Имя прозвучало, а котёнок во сне ему ещё не порадовался.
    is_news: bool,
}

impl Twin {
    pub fn read(file: &Variant) -> Self {
        let given = file.list("twin_given").iter().filter_map(Variant::as_int);
        let given = given.filter_map(|note| u8::try_from(note).ok());
        Self {
            is_met: file.flag("twin_met", false),
            scared: file.flag("twin_shy", false).into(),
            given: given.filter(|note| SCALE.contains(note)).take(1).collect(),
            ..Self::default()
        }
    }

    pub fn save(&self, file: &mut Variant) {
        for (key, is_set) in [("twin_met", self.is_met), ("twin_shy", self.scared > 0)] {
            if is_set {
                file.set(key, true);
            }
        }
        if !self.given.is_empty() {
            let given = self.given.iter().map(|&note| Variant::Int(note.into()));
            file.set("twin_given", given.collect::<Variant>());
        }
    }

    /// Он уже подходил и просил имя.
    pub fn has_asked(&self) -> bool {
        self.is_met
    }

    /// С ним можно поговорить: он не прячется.
    fn is_open(&self) -> bool {
        self.share >= 1.0 && matches!(self.mood, Mood::Asks | Mood::Settles | Mood::Lives)
    }

    /// Растаять. `true` — его уже не видно.
    fn melt(&mut self) -> bool {
        self.walks = false;
        self.share = (self.share - STEP / FADES).max(0.0);
        self.share == 0.0
    }

    /// Шаг к этой точке с такой скоростью. `true` — дошёл.
    fn walk_to(&mut self, x: f64, pace: f64) -> bool {
        let gap = x - self.x;
        let stride = pace * STEP;
        self.walks = gap.abs() > stride;
        if self.walks {
            self.facing = side(gap);
            self.x += gap.signum() * stride;
        } else {
            self.x = x;
        }
        !self.walks
    }
}

/// Как его рисовать: и тут, и ночью дома.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TwinShow {
    /// Точка под лапками.
    pub at: Vec2,
    pub facing: i32,
    pub is_frozen: bool,
    pub walks: bool,
    /// Часы рисунка.
    pub time: f64,
    /// Насколько его видно.
    pub share: f64,
    pub speaks: bool,
}

/// Котик на поляне: где он стоит, куда бежит и смотрит ли на двойника.
struct Guest {
    x: f64,
    speed: f64,
    looks: bool,
}

impl Guest {
    /// Бежит ли он к двойнику, который стоит в `x`, глядя в упор.
    fn chases(&self, x: f64) -> bool {
        let gap = x - self.x;
        self.looks && gap.abs() < SHY && self.speed * gap.signum() > RUNS
    }
}

fn side(gap: f64) -> i32 {
    if gap < 0.0 {
        -1
    } else {
        1
    }
}

/// Откуда ему выйти, если котик стоит в `guest` точках от середины поляны: с этой стороны от него, а нет там места — с любой.
fn lair(guest: f64, way: Option<i32>) -> f64 {
    let places = LAIRS.map(|lair| lair * TILE).into_iter();
    let odds = |at: &f64| ((at - guest).abs() - AWAY * TILE).abs();
    let is_there = |at: &f64| way.is_none_or(|way| side(at - guest) == way);
    let near = |a: &f64, b: &f64| {
        let ranks = [a, b].map(|at| (!is_there(at), odds(at)));
        ranks[0]
            .0
            .cmp(&ranks[1].0)
            .then(ranks[0].1.total_cmp(&ranks[1].1))
    };
    places.min_by(near).unwrap_or(0.0)
}

impl Cradle {
    /// Двойник, если он сейчас на поляне. `at` — точка под его лапками.
    pub(in crate::world) fn twin(&self, at: Vec2) -> Option<TwinShow> {
        let twin = &self.twin;
        let speaks = matches!(self.speech, Some((Host::Twin, _))) && self.age < SPEAKS;
        (twin.mood != Mood::Away).then_some(TwinShow {
            at,
            facing: twin.facing,
            is_frozen: twin.is_frozen,
            walks: twin.walks,
            time: self.time,
            share: twin.share,
            speaks,
        })
    }

    /// Прячется ли он ещё: имени не просил, а на поляне уже виден.
    pub fn twin_hides(&self) -> bool {
        matches!(self.twin.mood, Mood::Sneaks | Mood::Hides)
    }

    /// Его уже спугнули: пора подсказать, как быть.
    pub fn twin_is_shy(&self) -> bool {
        self.twin_hides() && self.twin.scared > 0
    }

    /// Ждёт имени, и столько слогов ему уже дали.
    pub fn twin_asks(&self) -> Option<usize> {
        (self.twin.mood == Mood::Asks).then_some(self.twin.given.len())
    }

    /// До него достаёт клавиша E.
    pub(super) fn is_twin_open(&self) -> bool {
        self.twin.is_open()
    }

    pub(super) fn twin_x(&self) -> Option<f64> {
        (self.twin.mood != Mood::Away).then_some(self.twin.x)
    }

    /// Он рядом и ждёт имени: говорят сперва с ним, а цветок и соседи подождут.
    pub(super) fn is_twin_first(&self) -> bool {
        self.twin.is_open() && self.twin.mood == Mood::Asks
    }

    /// Что бормочет котёнок, пока ему снится двойник. Имя дали — порадуется один раз, а дальше его можно и разбудить.
    fn mumbles(&mut self) -> Option<&'static str> {
        if !self.is_kitten_asleep() {
            return None;
        }
        let [hides, asks, named] = words::MUMBLES;
        match self.twin.mood {
            Mood::Away => None,
            Mood::Sneaks | Mood::Hides => Some(hides),
            Mood::Asks => Some(asks),
            Mood::Settles | Mood::Lives => take(&mut self.twin.is_news).then_some(named),
        }
    }
}

impl GameWorld {
    /// Середина поляны, пиксели.
    fn glade_x(&self) -> f64 {
        center((self.land.camp.x, 0)).x()
    }

    /// Ближайшая к этой точка поляны: дальше её края земля неровная, и двойник туда не ходит.
    fn on_glade(&self, x: f64) -> f64 {
        let middle = self.glade_x();
        x.clamp(middle - EDGE * TILE, middle + EDGE * TILE)
    }

    /// Чей карандаш он таскал: место на поляне.
    fn twin_friend(&self) -> u8 {
        self.twin_seat().unwrap_or(0)
    }

    /// Где он живёт с именем.
    fn twin_home(&self) -> f64 {
        let seat = usize::from(self.twin_friend());
        self.glade_x() + (SEATS[seat] + BESIDE) * TILE
    }

    /// Кто из котиков сейчас на поляне, от ближних к двойнику до дальних. `x` — где он сам.
    fn twin_guests(&self, x: f64) -> Vec<Guest> {
        let body = Vec2::new(x, self.host_place(Host::Flower).y() - MIDDLE);
        let guest = |who: usize| {
            let hero = self.cat(who);
            let is_level = (body.y() - hero.position.y()).abs() < LEVEL;
            let is_here = !hero.is_dead() && !hero.indoors && is_level;
            is_here.then(|| Guest {
                x: hero.position.x(),
                speed: hero.velocity.x(),
                looks: self.looks_at(who, body),
            })
        };
        let mut guests: Vec<Guest> = (0..self.players()).filter_map(guest).collect();
        guests.sort_by(|a, b| (a.x - x).abs().total_cmp(&(b.x - x).abs()));
        guests
    }

    fn twin_guest(&self, x: f64) -> Option<f64> {
        self.twin_guests(x).first().map(|guest| guest.x)
    }

    /// Шаг двойника.
    pub(super) fn tend_twin(&mut self) {
        let Some(cradle) = &self.cradle else {
            return;
        };
        let is_named = !self.echo.song.twin.is_empty();
        let is_dark = cradle.is_evening();
        let dreams = is_dark && (cradle.is_kitten_asleep() || cradle.twin.is_met);
        match cradle.twin.mood {
            // С именем он живёт тут и утром.
            Mood::Away if is_named => self.house_twin(),
            Mood::Away => self.dream_of_twin(dreams),
            Mood::Sneaks | Mood::Hides | Mood::Asks if !is_dark => {
                if let Some(cradle) = &mut self.cradle {
                    if cradle.twin.melt() {
                        // Чему котик научился, то и осталось: следующим вечером подсказывать уже не надо.
                        cradle.twin = Twin {
                            is_met: cradle.twin.is_met,
                            scared: cradle.twin.scared,
                            given: take(&mut cradle.twin.given),
                            ..Twin::default()
                        };
                    }
                }
            }
            Mood::Hides => self.hide_twin(),
            Mood::Sneaks => self.sneak_twin(),
            Mood::Asks => self.trail_twin(),
            Mood::Settles => self.settle_twin(),
            Mood::Lives => {}
        }
    }

    fn house_twin(&mut self) {
        let x = self.twin_home();
        if let Some(cradle) = &mut self.cradle {
            cradle.twin = Twin {
                mood: Mood::Lives,
                x,
                facing: -1,
                share: 1.0,
                ..Twin::default()
            };
        }
    }

    /// Котёнок уснул — и сон выходит на поляну, если там есть кому его увидеть.
    fn dream_of_twin(&mut self, dreams: bool) {
        let middle = self.glade_x();
        let guest = self.twin_guest(middle);
        let guest = guest.filter(|x| dreams && (x - middle).abs() < (EDGE + 4.0) * TILE);
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let twin = &mut cradle.twin;
        let Some(x) = guest else {
            twin.wait = 0.0;
            return;
        };
        twin.wait += STEP;
        if twin.wait < DREAMS || cradle.speech.is_some() {
            return;
        }
        let (mood, at) = if twin.is_met {
            (Mood::Asks, middle + WAITS * TILE)
        } else {
            (Mood::Sneaks, lair(x - middle, None) + middle)
        };
        (twin.mood, twin.x, twin.facing) = (mood, at, side(x - at));
        (twin.wait, twin.share) = (0.0, 0.0);
        if mood == Mood::Sneaks {
            cradle.say(Host::Kitten, words::MUMBLES[0].into());
            self.whisper_twin();
        }
    }

    fn whisper_twin(&mut self) {
        let at = self.host_place(Host::Twin).offset(0.0, -MIDDLE);
        self.hear_from(at, Sound::DoppelWhisper, -14.0, 1.0..=1.1);
    }

    /// Он испугался: растаял тут — выйдет с другой стороны от котика.
    fn hide_twin(&mut self) {
        let Some(x) = self.twin_x() else {
            return;
        };
        let (middle, guest) = (self.glade_x(), self.twin_guest(x));
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let twin = &mut cradle.twin;
        if let (true, Some(guest)) = (twin.melt(), guest) {
            let at = middle + lair(guest - middle, Some(side(guest - x)));
            (twin.mood, twin.x, twin.facing) = (Mood::Sneaks, at, side(guest - at));
        }
    }

    fn twin_x(&self) -> Option<f64> {
        self.cradle.as_ref()?.twin_x()
    }

    /// Крадётся к ближнему из тех, кто не смотрит. Смотрят все — замер, бегут к нему — спрятался.
    fn sneak_twin(&mut self) {
        let Some(x) = self.twin_x() else {
            return;
        };
        let guests = self.twin_guests(x);
        let Some(near) = guests.first() else {
            return;
        };
        let is_chased = guests.iter().any(|guest| guest.chases(x));
        let blind = guests.iter().find(|guest| !guest.looks);
        let gap = blind.unwrap_or(near).x - x;
        let is_watched = blind.is_none();
        let goal = self.on_glade(x + gap);
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let twin = &mut cradle.twin;
        twin.share = (twin.share + STEP / FADES).min(1.0);
        twin.wait += STEP;
        let is_still = twin.scared == 0 && twin.wait < STANDS;
        let is_caught = is_watched && !twin.is_frozen;
        twin.is_frozen = is_watched;
        if is_chased {
            twin.mood = Mood::Hides;
            twin.scared += 1;
            let is_first = twin.scared == 1;
            self.whisper_twin();
            if is_first {
                self.recite_all(words::SCARED);
            }
        } else if is_watched {
            twin.walks = false;
            if is_caught {
                self.whisper_twin();
            }
        } else if gap.abs() > MEETS {
            if !is_still {
                twin.walk_to(goal, SNEAKS);
            }
        } else {
            self.meet_twin(side(gap));
        }
    }

    /// Дошёл и осмелел.
    fn meet_twin(&mut self, facing: i32) {
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let twin = &mut cradle.twin;
        (twin.mood, twin.facing) = (Mood::Asks, facing);
        (twin.is_met, twin.walks) = (true, false);
        cradle.say(Host::Twin, words::HELLO.into());
        let at = self.host_place(Host::Twin);
        self.hear_from(at, Sound::CatMeow, -12.0, 0.85..=0.95);
    }

    /// Имени ещё нет: он ходит за котиком хвостиком, но за край поляны не выходит.
    fn trail_twin(&mut self) {
        let Some(x) = self.twin_x() else {
            return;
        };
        let guest = self
            .twin_guest(x)
            .map(|guest| (guest, self.on_glade(guest)));
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let twin = &mut cradle.twin;
        twin.share = (twin.share + STEP / FADES).min(1.0);
        let Some((guest, goal)) = guest else {
            twin.walks = false;
            return;
        };
        let gap = (guest - twin.x).abs();
        let goes = gap > if twin.walks { TAIL.1 } else { TAIL.0 };
        if !goes || twin.walk_to(goal, WALKS) {
            twin.walks = false;
            twin.facing = side(guest - twin.x);
        }
    }

    /// Имя прозвучало, слова договорены — пора домой: возвращать карандаш.
    fn settle_twin(&mut self) {
        let (home, friend) = (self.twin_home(), self.twin_friend());
        let name = self.echo.song.twin_title().unwrap_or_default();
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        // Говорят — он остановится и дослушает.
        if cradle.speech.is_some() || !cradle.chant.is_silent() {
            cradle.twin.walks = false;
        } else if cradle.twin.walk_to(home, WALKS) {
            (cradle.twin.mood, cradle.twin.facing) = (Mood::Lives, -1);
            cradle.say(Host::Seat(friend), words::pencil(&name));
            let at = self.host_place(Host::Seat(friend));
            self.hear_from(at, Sound::CatMeow, -12.0, 0.95..=1.15);
        }
    }

    /// E у котёнка, пока ему снится двойник: он бормочет и не просыпается.
    pub(super) fn mumble(&mut self) -> Option<String> {
        self.cradle.as_mut()?.mumbles().map(String::from)
    }

    // ------------------------------------------------------------------ ИМЯ

    /// Так ли зовут двойника, если прочитать эти кубики.
    pub(in crate::world) fn is_twin_name(&self, sung: &[u8]) -> bool {
        read_name(sung).is_some_and(|notes| notes == self.echo.song.twin)
    }

    /// На островке сложили его имя. Он и отзывается — с поляны.
    pub(super) fn answer_for_twin(&mut self) {
        let name = self.echo.song.twin_title().unwrap_or_default();
        let (notes, at) = (self.echo.song.twin.clone(), self.hero.position);
        let aside = if self.twin_home() > at.x() {
            CALLS
        } else {
            -CALLS
        };
        if let Some(cradle) = &mut self.cradle {
            cradle.chant = Chant::new(notes, Shape::Grove, at.offset(aside, 0.0), false);
        }
        self.recite_all(&words::mine(&name));
    }

    /// Голос кубика, который котик держит в лапе.
    pub fn held_voice(&self) -> Option<u8> {
        let held = self.bag.selected_stack().item;
        let seat = (0..SCALE.len()).find(|&seat| toy(seat) == held);
        seat.map(|seat| SCALE[seat])
    }

    /// E у двойника: дать ему слог или поговорить.
    pub(super) fn twin_line(&mut self) -> String {
        let turn = self.next_turn(Host::Twin) as usize;
        if let Some(name) = self.echo.song.twin_title() {
            return match turn % (words::TALK.len() + 1) {
                0 => words::glad(&name),
                n => words::TALK[n - 1].into(),
            };
        }
        match self.held_voice() {
            Some(color) => self.give_syllable(color),
            None => words::ASKS[turn % words::ASKS.len()].into(),
        }
    }

    fn give_syllable(&mut self, color: u8) -> String {
        let at = self.host_place(Host::Twin);
        let Some(cradle) = &mut self.cradle else {
            return String::new();
        };
        let given = &mut cradle.twin.given;
        given.push(color);
        let &[first, second] = &given[..] else {
            cradle.chant = Chant::new([color].into(), Shape::Grove, at, false);
            return words::first(&title(&[color]));
        };
        given.clear();
        let notes = compose(first, second, 2);
        cradle.chant = Chant::new(notes.clone(), Shape::Grove, at, false);
        let name = title(&notes);
        let is_taken = cradle.places.iter().any(|place| place.notes == notes)
            || self.star_names().any(|star| star.notes()[..] == notes[..]);
        if is_taken || !self.echo.song.name_twin(&notes) {
            return words::taken(&name);
        }
        if let Some(cradle) = &mut self.cradle {
            (cradle.twin.mood, cradle.twin.is_news) = (Mood::Settles, true);
            // Разговор начинается заново: теперь у него есть что сказать.
            cradle.asked[Host::Twin.number()] = 0;
        }
        self.recite_all(&words::told(&name));
        self.jot_all(Memo::Story(StoryStep::TwinName));
        words::named(&name)
    }
}
