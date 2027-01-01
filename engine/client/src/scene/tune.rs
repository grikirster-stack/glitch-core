//! Музыка имён на экране (docs/adr/0039-answer-me.md, сороковой проход): когда песне начаться и когда смолкнуть. Кого поют,
//! знает мир ([`mur_glitch_core::world::tune`]), ноты складывает [`mur_glitch_core::sound::tune`], а здесь — терпение: песня
//! звучит изредка, уступает всему важному, и пока поют чьё-то имя, оно светится. Песня у каждого экрана своя: мира она не
//! трогает и по сети не ходит.
#[cfg(test)]
pub(super) mod tests;

use super::Scene;
use crate::text;
use mur_glitch_core::{
    body::center,
    canvas::{Canvas, Rect},
    catalog::Rgba,
    cradle::art::draw_note,
    echo::{horizon::Lit, song::step_of, tone},
    math::Vec2,
    sound::{
        mixer::HEARING,
        tune::{motif, Beat, Note, Tune},
        Cue, Sound,
    },
    world::{
        tune::{Choir, Sung},
        GameWorld, Host, CUBE_RING,
    },
};
use std::collections::VecDeque;

/// Тишина, секунды: пришёл в мир — сперва слышно его самого, между песнями — долго, а новое имя поют почти сразу.
const HELLO: f64 = 22.;
const REST: f64 = 140.;
const NEWS: f64 = 5.;
/// Песню прервали: столько тишины после того, как важное кончилось.
const AFTER: f64 = 35.;
/// В новом мире музыка живёт: звучит она скорее и чаще.
const CRADLE: (f64, f64) = (9., 50.);
/// После трёх нот заглавия песня начнётся не раньше, чем через столько.
const KNOCKED: f64 = 15.;
/// Огонёк того из семёрки, кто стоит на поляне, — на столько точек выше его лапок.
const CROWN: f64 = -38.;
/// Как часто смотрим, не прибавилось ли имён.
const LOOK: f64 = 0.5;
/// За столько секунд гаснет место на горизонте, чьё имя спели, и тает его нотка.
const GLOWS: f64 = 1.5;
/// Ник того, кого поют без него самого, столько секунд поднимается у таблички соседа и на столько точек.
const FLOATS: f64 = 2.4;
const RISES: (f64, f64) = (-4., -24.);
const PLATE: f64 = 0.45;

/// Что сказать оркестру.
#[derive(Clone, Debug, PartialEq)]
pub(crate) enum Order {
    /// Начать песню. Без нот — смолкнуть.
    Sing(Vec<Note>),
    /// Отступить на столько секунд: звучит важное.
    Yield(f64),
}

/// Песня, которая звучит.
struct Song {
    /// Которая она из песен этого края.
    number: usize,
    /// Её попросили спеть: она не ждёт тишины и не смотрит, включена ли музыка.
    is_asked: bool,
    /// Слоги, которые ещё впереди.
    beats: VecDeque<Beat>,
    /// Кого в ней поют и голоса их имён.
    who: Vec<(Sung, Vec<u8>)>,
    time: f64,
    long: f64,
}

pub(super) struct Music {
    song: Option<Song>,
    /// Сколько секунд осталось до следующей.
    wait: f64,
    look: f64,
    /// Которую из песен края поют следующей и с какого имени она начнётся.
    next: usize,
    first: usize,
    /// Сколько имён было в каждой и было ли темно, когда смотрели в последний раз. `None` — ещё не смотрели.
    known: Option<Vec<usize>>,
    was_night: Option<bool>,
    orders: Vec<Order>,
    /// Началась новая часть истории: пора сыграть её три ноты.
    knocks: bool,
    /// Чьи места на горизонте светятся и насколько: последние слоги по порядку.
    glow: Vec<Lit>,
    /// Круги в новом мире и в песне мира: где они, каким голосом поют и сколько секунд расходятся.
    rings: Vec<(Vec2, u8, f64)>,
    /// Кого поют, пока его самого в мире нет: ник, первый голос и сколько секунд он уже виден.
    absent: Option<(String, u8, f64)>,
    /// Чей слог спели последним, который он и насколько ещё звучит.
    last: Option<(Sung, usize, f64)>,
}

impl Music {
    pub fn new(world: &GameWorld) -> Self {
        Self {
            song: None,
            wait: if world.is_cradle() { CRADLE.0 } else { HELLO },
            look: 0.,
            next: 0,
            first: 0,
            known: None,
            was_night: None,
            // Песня прежнего мира смолкает.
            orders: vec![Order::Sing(Vec::new())],
            knocks: false,
            glow: Vec::new(),
            rings: Vec::new(),
            absent: None,
            last: None,
        }
    }

    /// Звучит ли сейчас эта песня края.
    pub fn sings_song(&self, number: usize) -> bool {
        self.song.as_ref().is_some_and(|song| song.number == number)
    }

    pub fn stop(&mut self) {
        self.hush();
    }

    /// Три ноты к заглавию истории.
    pub fn knock(&mut self) {
        self.knocks = true;
    }

    /// Чей слог звучит, который он и насколько громко: от единицы до нуля.
    pub fn syllable(&self) -> Option<(Sung, usize, f64)> {
        self.last
    }

    /// Музыку включили: песня скоро зазвучит, и понятно, какая она.
    pub fn greet(&mut self) {
        self.wait = self.wait.min(NEWS);
    }

    /// Каким голосом сейчас поют в новом мире и насколько громко: от единицы до нуля.
    pub fn voice(&self) -> (u8, f64) {
        let last = self.rings.last();
        last.map_or((0, 0.), |&(_, voice, age)| (voice, 1. - age / CUBE_RING))
    }

    /// Кого за озером поют: последние слоги и насколько каждый ещё звучит.
    pub fn glow(&self) -> &[Lit] {
        &self.glow
    }

    fn hush(&mut self) {
        if self.song.take().is_some() {
            self.orders.push(Order::Sing(Vec::new()));
            self.wait = self.wait.max(AFTER);
        }
    }

    /// Имён прибавилось: новое споют первым и почти сразу.
    fn notice(&mut self, book: &[Choir]) {
        let sizes: Vec<usize> = book.iter().map(Vec::len).collect();
        let Some(known) = self.known.replace(sizes.clone()) else {
            return;
        };
        let was = |song: usize| known.get(song).copied().unwrap_or(0);
        let grown = (0..sizes.len()).find(|&song| sizes[song] > was(song));
        if let Some(song) = grown {
            (self.next, self.first) = (song, sizes[song] - 1);
            self.wait = self.wait.min(NEWS);
        }
    }
}

/// Что делает песня, когда звучит это: `None` — ничего, ноль секунд — смолкает.
fn manners(cue: &Cue) -> Option<f64> {
    match cue.sound {
        // Тревога, бой и чужой шёпот: тут не до песен.
        Sound::Alarm
        | Sound::Siren
        | Sound::Swarm
        | Sound::DoppelWhisper
        | Sound::TrexRoar
        | Sound::Blast
        | Sound::AtomRumble => Some(0.),
        // Ноту пианино берут ровно, а кошка мяукает каждый раз по-своему.
        Sound::CatMeow if cue.pitch.low == cue.pitch.high => Some(0.),
        Sound::KnockDing | Sound::KnockDong | Sound::KnockDeep | Sound::KnockPurr => Some(2.5),
        Sound::Fanfare => Some(2.),
        Sound::GondolaBell => Some(1.5),
        _ => None,
    }
}

impl Scene {
    /// Кадр музыки: `dt` секунд с прошлого, `is_on` — включена ли она в настройках. Ответ — что сказать оркестру.
    pub(crate) fn step_music(&mut self, dt: f64, is_on: bool) -> Vec<Order> {
        self.heed_cues();
        let music = &mut self.music;
        music.glow.iter_mut().for_each(|lit| lit.left -= dt / GLOWS);
        music.glow.retain(|lit| lit.left > 0.);
        if let Some((.., left)) = &mut music.last {
            *left -= dt / GLOWS;
        }
        music.last.take_if(|(.., left)| *left <= 0.);
        music.rings.iter_mut().for_each(|(.., age)| *age += dt);
        music.rings.retain(|&(.., age)| age < CUBE_RING);
        if let Some((.., age)) = &mut music.absent {
            *age += dt;
        }
        music.absent.take_if(|(.., age)| *age >= FLOATS);
        // Песня уже звучит — заглавию хватит и её.
        if std::mem::take(&mut self.music.knocks) && is_on && self.music.song.is_none() {
            let notes = motif(self.world.tune_mood());
            self.music.wait = self.music.wait.max(KNOCKED);
            self.music.orders.push(Order::Sing(notes));
        }
        if self.music.song.as_ref().is_some_and(|song| song.is_asked) {
            self.sing(dt);
        } else if !is_on || !self.can_sing() {
            self.music.hush();
        } else if self.music.song.is_some() {
            self.sing(dt);
        } else {
            self.await_song(dt);
        }
        std::mem::take(&mut self.music.orders)
    }

    /// Песня уступает тому, что звучит рядом.
    fn heed_cues(&mut self) {
        if self.music.song.is_none() {
            return;
        }
        let ear = self.middle();
        let heard = self.cues.iter().filter(|cue| {
            let is_near = |at: Vec2| at.distance_to(ear) <= HEARING;
            cue.at.is_none_or(is_near)
        });
        let manners: Vec<f64> = heard.filter_map(manners).collect();
        if manners.contains(&0.) {
            self.music.hush();
        } else if let Some(seconds) = manners.into_iter().reduce(f64::max) {
            self.music.orders.push(Order::Yield(seconds));
        }
    }

    /// Ждёт ли игрок тишины: пауза, телескоп, где слушают звезду, и круг голосов. Остальное знает мир.
    fn can_sing(&self) -> bool {
        let listens = self.is_paused() || self.has_finale() || self.lookout.is_some();
        !listens && self.chant.is_none() && self.world.welcomes_music()
    }

    /// Песни этого края.
    pub(super) fn songs(&self) -> Vec<Choir> {
        let own = self.shows_own_grove().then_some(&self.own_grove);
        self.world.songbook(own)
    }

    fn await_song(&mut self, dt: f64) {
        let music = &mut self.music;
        (music.wait, music.look) = (music.wait - dt, music.look - dt);
        if music.look > 0. {
            return;
        }
        music.look = LOOK;
        let book = self.songs();
        self.music.notice(&book);
        let is_night = self.world.tune_mood().is_night;
        let was_night = self.music.was_night.replace(is_night);
        if self.world.is_cradle() && was_night.is_some_and(|was| was != is_night) {
            // В новом мире стемнело или рассвело: пора петь по-другому.
            self.music.greet();
        }
        if self.music.wait <= 0. && !book.is_empty() {
            let (number, first) = (self.music.next % book.len(), self.music.first);
            self.start_song(book, number, first, false);
        }
    }

    /// Спеть эту песню прямо сейчас: её попросили.
    pub(super) fn sing_now(&mut self, number: usize) {
        self.start_song(self.songs(), number, 0, true);
    }

    fn start_song(&mut self, mut book: Vec<Choir>, number: usize, first: usize, is_asked: bool) {
        if number >= book.len() {
            return;
        }
        let choir = book.swap_remove(number);
        let names: Vec<_> = choir.iter().map(|(_, name)| name.clone()).collect();
        let Some(tune) = Tune::of(&names, self.world.tune_mood(), first) else {
            return;
        };
        let rest = if self.world.is_cradle() {
            CRADLE.1
        } else {
            REST
        };
        let music = &mut self.music;
        (music.next, music.first, music.wait) = (number + 1, first + 1, rest);
        let voices = choir.into_iter().map(|(who, name)| (who, name.voices()));
        music.song = Some(Song {
            number,
            is_asked,
            beats: tune.beats.into(),
            who: voices.collect(),
            time: 0.,
            long: tune.long,
        });
        music.orders.push(Order::Sing(tune.notes));
    }

    /// Песня идёт: кого запели, тот и светится.
    fn sing(&mut self, dt: f64) {
        let Some(song) = &mut self.music.song else {
            return;
        };
        song.time += dt;
        let due = song.beats.iter().take_while(|beat| beat.at <= song.time);
        let due = due.count();
        let sung = song.beats.drain(..due).map(|beat| {
            let (who, voices) = &song.who[beat.name];
            (*who, beat.syllable, voices[beat.syllable])
        });
        let sung: Vec<_> = sung.collect();
        if song.time >= song.long {
            self.music.song = None;
        }
        for (who, syllable, voice) in sung {
            self.answer_song(who, syllable, voice);
        }
    }

    /// Кого поют, тот отзывается: место на горизонте светится, колокольчик качается, а в новом мире круги расходятся от кубика
    /// на островке и от того из семёрки, кто поёт этим голосом. В песне мира нотка светится над самим котиком, а ушёл он — у
    /// таблички соседа, и там же всплывает его ник.
    fn answer_song(&mut self, who: Sung, syllable: usize, voice: u8) {
        self.music.last = Some((who, syllable, 1.));
        match who {
            Sung::Far(shape) => self.music.glow.push(Lit {
                shape,
                syllable,
                left: 1.,
            }),
            Sung::Star(bell) => self.sights.street.chimes.strike(bell, voice),
            Sung::Isle(isle) => {
                let isle = self.world.land.isles.get(isle);
                let cube = isle.map(|isle| isle.slots()[syllable]);
                let cube = cube.map(|cell| center((cell.x, cell.y)));
                let seat = step_of(voice).map(|step| {
                    let host = self.world.host_place(Host::Seat(step as u8));
                    host.offset(0., CROWN)
                });
                let places = cube.into_iter().chain(seat);
                self.music.rings.extend(places.map(|at| (at, voice, 0.)));
            }
            Sung::World(_) | Sung::Keeper | Sung::Cat(_) => {
                let above = self.world.sung_above(who);
                self.music.rings.extend(above.map(|at| (at, voice, 0.)));
                if let Sung::Cat(uid) = who {
                    let is_absent = syllable == 0 && self.world.seat_of(uid).is_none();
                    let nick = self.sung_nick(uid).filter(|_| is_absent);
                    self.music.absent = nick.map(|nick| (nick, voice, 0.));
                }
            }
        }
    }

    /// Ник котика, которого поёт этот мир.
    pub(super) fn sung_nick(&self, uid: i64) -> Option<String> {
        let mut guests = self.world.sung_guests();
        guests.find_map(|(known, nick)| (known == uid).then(|| nick.to_owned()))
    }

    /// Круги от тех, кого поют в новом мире и в песне мира.
    pub(super) fn draw_sung(&self, sketch: &mut Canvas, frame: Rect) {
        for &(at, voice, age) in &self.music.rings {
            if frame.grow(40.).contains(at.x, at.y) {
                draw_note(sketch, at, voice, age);
            }
        }
        let Some((nick, voice, age)) = &self.music.absent else {
            return;
        };
        let Some(sign) = self.world.sung_above(Sung::World(0)) else {
            return;
        };
        if frame.grow(40.).contains(sign.x, sign.y) {
            let share = age / FLOATS;
            let light = 1. - share * share;
            // Слева стоит сам сосед со своим именем, поэтому ник растёт вправо.
            let top = (RISES.0 + (RISES.1 - RISES.0) * share).round() as i32;
            let (left, wide) = (-4, text::width(nick, 1));
            sketch.move_to(sign.rounded());
            let plate = Rect::new((left - 2) as f32, (top - 2) as f32, (wide + 3) as f32, 11.);
            sketch.rect(plate, Rgba::rgb(0., 0., 0.).alpha(PLATE * light));
            let ink = tone(*voice).lightened(0.5).alpha(light);
            text::write(sketch, (left, top), nick, ink);
            sketch.move_to(Vec2::default());
        }
    }
}
