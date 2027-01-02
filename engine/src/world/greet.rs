//! Привет от соседа (docs/adr/0039-answer-me.md, шестьдесят восьмой проход). Соседи «Наших миров» живут каждый в своём мире и друг
//! друга не видят: связать их может только котик. Мир ответил гостю — и сосед просит передать привет. В следующем мире гостя этим
//! и [встречают](super::keeper), и привет летит дальше, уже от двоих. Обошёл он все миры — они поют свои имена друг за другом, а над
//! каждым именем взлетает салют.
//!
//! Что котик везёт и кто привет уже получил, помнит его паспорт: между собой миры об этом не говорят. Своего текста в привете нет:
//! из профиля приходит только имя мира, а как зовут его соседа, сервер знает из [карточек](super::Sister) созвездия.

use super::{GameWorld, Sister, WorldId, STEP};
use crate::{
    knock::{name_song, Caller, Chime, Hit},
    math::Vec2,
    state::State,
    terrain::Biome,
};
use alloc::{
    format,
    string::{String, ToString},
    vec::Vec,
};

/// Больше миров в паспорте приветов не помнят: стольких соседей не знает и сервер.
const MOST: usize = 16;
/// Пауза между именами миров в общей песне и сколько секунд после последнего она ещё светится.
const GAP: f64 = 1.1;
const FADES: f64 = 4.0;
/// Салют миров встаёт веером над табличкой: крайние — на столько точек от неё, а взлетают с такой высоты.
const SPREAD: f64 = 70.0;
const LIFT: f64 = 24.0;
/// Звёзд миров помещается в небе.
const SEATS: usize = 6;

/// Привет, который котик везёт, и кто такой уже получил. Живёт в профиле, в паспорте.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Greets {
    /// Из какого мира привет. `None` — котик ничего не везёт.
    pub from: Option<WorldId>,
    /// В каких мирах соседи свой привет получили.
    pub given: Vec<WorldId>,
    /// Привет обошёл все миры, и они об этом спели.
    pub is_sung: bool,
    /// Гостинец соседу: с ним котик [прилетел из дома](GameWorld::visits_worlds) и ещё не отдал. В паспорт он не ложится.
    pub has_treat: bool,
}

impl Greets {
    /// Каким его принёс гость: лишнего не берём.
    pub(super) fn trimmed(mut self) -> Self {
        self.given.truncate(MOST);
        self
    }

    fn has(&self, world: WorldId) -> bool {
        self.given.contains(&world)
    }

    /// Сосед этого мира привет получил, и дальше котик везёт уже его собственный.
    fn give(&mut self, here: WorldId) -> bool {
        self.from = Some(here);
        let is_new = !self.has(here) && self.given.len() < MOST;
        if is_new {
            self.given.push(here);
        }
        is_new
    }
}

/// Мир, в котором живёт сосед: такие привет и облетает.
struct Stop<'a> {
    id: WorldId,
    name: &'a str,
    biome: Biome,
    /// Сколько котиков там сейчас играет. Про свой мир это видно и так.
    players: u16,
    is_here: bool,
}

/// Миры поют друг за другом: у чьей таблички и чьё имя на какой секунде.
#[derive(Clone, Debug, PartialEq, State)]
pub(super) struct Parade {
    pub at: Vec2,
    time: f64,
    songs: Vec<(WorldId, f64)>,
}

impl Parade {
    fn lasts(&self) -> f64 {
        self.songs.last().map_or(0.0, |(_, at)| at + FADES)
    }

    /// Насколько сейчас видна звезда этого мира и как она вспыхнула: пока поют её имя, она ярче всех.
    fn light(&self, world: WorldId) -> Option<(f64, f64)> {
        let (_, at) = self.songs.iter().find(|(id, _)| *id == world)?;
        let since = Some(self.time - at).filter(|&since| since >= 0.0)?;
        let share = (self.lasts() - self.time).clamp(0.0, 1.0);
        Some((share, (1.0 - since / GAP).max(0.0)))
    }
}

/// Звезда одного из «Наших миров» в небе котика.
#[derive(Clone, Debug, PartialEq)]
pub struct WorldStar {
    /// Которая она по счёту.
    pub seat: usize,
    pub name: String,
    pub biome: Biome,
    /// Сколько котиков там сейчас играет.
    pub players: u16,
    /// Сосед того мира привет получил.
    pub is_lit: bool,
    /// Миры поют: насколько она видна даже днём и как ярко вспыхнула.
    pub shown: f64,
    pub light: f64,
}

impl GameWorld {
    fn own_id(&self) -> Option<WorldId> {
        WorldId::named(self.pack_id()?)
    }

    /// Все миры созвездия, где живёт сосед, и этот среди них, всегда в одном порядке. Пусто — приветы возить некуда.
    fn stops(&self) -> Vec<Stop<'_>> {
        let Some((id, name)) = self.own_id().zip(self.host_title()) else {
            return Vec::new();
        };
        if !self.sings_name() || !self.flies_out() {
            return Vec::new();
        }
        let own = Stop {
            id,
            name,
            biome: self.land.biome,
            players: 0,
            is_here: true,
        };
        let sisters = self.sisters.iter().filter(|sister| has_keeper(sister));
        let sisters = sisters.map(|sister| Stop {
            id: sister.id,
            name: &sister.name,
            biome: sister.biome,
            players: sister.players,
            is_here: false,
        });
        let mut stops: Vec<Stop> = sisters.chain([own]).collect();
        stops.sort_by(|one, other| one.id.as_str().cmp(other.id.as_str()));
        stops
    }

    /// Что везёт котик, чей ход. Это и ложится в его паспорт.
    pub fn greets(&self) -> &Greets {
        &self.greets
    }

    fn greets_of(&self, who: usize) -> &Greets {
        if who == self.seated() {
            &self.greets
        } else {
            &self.mates[who].greets
        }
    }

    fn greets_mut(&mut self, who: usize) -> &mut Greets {
        if who == self.seated() {
            &mut self.greets
        } else {
            &mut self.mates[who].greets
        }
    }

    /// Мир, из которого этот котик привёз здешнему соседу привет.
    pub(super) fn greeting_of(&self, who: usize) -> Option<&Sister> {
        let from = self.greets_of(who).from?;
        let sister = self.sister(from).filter(|sister| has_keeper(sister))?;
        (self.sings_name() && self.own_id().is_some()).then_some(sister)
    }

    /// Обошёл ли привет этого котика все миры, если считать и тот, что он сейчас отдаст.
    fn is_round(&self, who: usize, gives: bool) -> bool {
        let stops = self.stops();
        let greets = self.greets_of(who);
        let mut done = stops.iter();
        stops.len() > 1 && done.all(|stop| greets.has(stop.id) || gives && stop.is_here)
    }

    /// Привет обошёл все миры, а они об этом ещё не спели.
    pub(super) fn is_round_done(&self, who: usize, gives: bool) -> bool {
        !self.greets_of(who).is_sung && self.is_round(who, gives)
    }

    /// Пора ли соседу попросить этого котика передать привет: мир его уже знает, везти ему нечего, а ждут ещё не все. Прежний мир
    /// из созвездия пропал — привет оттуда уже никто не узнает.
    pub(super) fn can_carry(&self, who: usize) -> bool {
        let from = self.greets_of(who).from;
        let is_free =
            from.is_none_or(|from| Some(from) != self.own_id()) && self.greeting_of(who).is_none();
        is_free && self.heard_name(self.uid_of(who)) && self.has_far_stops(who)
    }

    /// Остались ли другие миры, где привета ещё ждут.
    pub(super) fn has_far_stops(&self, who: usize) -> bool {
        let greets = self.greets_of(who);
        let mut stops = self.stops().into_iter();
        stops.any(|stop| !stop.is_here && !greets.has(stop.id))
    }

    /// Ждёт ли сосед этого мира привета от котика, чей ход: об этом напомнит доска котолёта.
    pub fn waits_for_greeting(&self, world: WorldId) -> bool {
        let is_kept = self.sister(world).is_some_and(has_keeper);
        is_kept && self.greets.from.is_some() && !self.greets.has(world)
    }

    /// Названия миров, где ещё ждут привета от этого котика: «Космосклон», «Резиновый лес».
    pub(super) fn greeting_ways(&self, who: usize) -> String {
        let greets = self.greets_of(who);
        let stops = self.stops().into_iter();
        let waits = stops.filter(|stop| !stop.is_here && !greets.has(stop.id));
        let names = waits.map(|stop| format!("«{}»", stop.name));
        names.collect::<Vec<_>>().join(", ")
    }

    /// Сосед попросил передать привет.
    pub(super) fn take_greeting(&mut self, who: usize) {
        let Some(here) = self.own_id().filter(|_| self.has_far_stops(who)) else {
            return;
        };
        self.greets_mut(who).from = Some(here);
        let words = format!(
            "Ты везёшь привет! Его ждут в мирах: {}.",
            self.greeting_ways(who)
        );
        self.recite_one(self.uid_of(who), &words);
    }

    pub(super) fn has_treat(&self, who: usize) -> bool {
        self.greets_of(who).has_treat
    }

    /// Гостинец теперь у соседа.
    pub(super) fn give_treat(&mut self, who: usize) {
        self.greets_mut(who).has_treat = false;
    }

    /// Сосед получил привет из мира с этим названием. Кто привёз его не впервые, о том хроника молчит.
    pub(super) fn give_greeting(&mut self, who: usize, title: &str) {
        let is_his = self.greeting_of(who).is_some_and(|from| from.name == title);
        let Some(here) = self.own_id().filter(|_| is_his) else {
            return;
        };
        if self.greets_mut(who).give(here) {
            let nick = self.nick_of(who).to_string();
            self.note_thing(["greet", &nick, title], 1);
        }
    }

    /// Привет обошёл все миры, и они поют свои имена друг за другом. Тени и ниндзя рядом [слушают](GameWorld::song_at).
    pub(super) fn start_parade(&mut self, at: Vec2) {
        for who in 0..self.players() {
            if self.is_round_done(who, false) {
                self.greets_mut(who).is_sung = true;
                let nick = self.nick_of(who).to_string();
                self.note("circle", &nick, 1);
            }
        }
        let (mut score, mut songs, mut from): (Vec<Hit>, Vec<_>, f64) = Default::default();
        for stop in self.stops() {
            songs.push((stop.id, from));
            let song = name_song(stop.name);
            let hits = song.into_iter().map(|hit| Hit {
                at: from + hit.at,
                ..hit
            });
            score.extend(hits);
            from = score.last().map_or(from, |hit| hit.at + GAP);
        }
        let mut song = Chime::of(score, false);
        song.caller = Caller::Ground;
        self.start_chime(song);
        self.parade = Some(Parade {
            at,
            time: 0.0,
            songs,
        });
    }

    pub(super) fn parade_at(&self) -> Option<Vec2> {
        self.parade.as_ref().map(|parade| parade.at)
    }

    /// Шаг общей песни: запели имя — над табличкой взлетает салют.
    pub(super) fn tend_parade(&mut self) {
        let Some(parade) = &mut self.parade else {
            return;
        };
        let before = parade.time;
        parade.time += STEP;
        let now = parade.time;
        let mut songs = parade.songs.iter();
        let fresh = songs.position(|(_, at)| (before..now).contains(at));
        if let Some(seat) = fresh {
            let side = 2.0 * seat as f64 / (parade.songs.len().max(2) - 1) as f64 - 1.0;
            let at = parade.at.offset(side * SPREAD, -LIFT);
            let look = self.land.seed + 37 * seat as i64;
            self.firework(at, look, 0.9 + 0.08 * seat as f64);
        } else if now >= parade.lasts() {
            self.parade = None;
            self.lull_shadows();
        }
    }

    /// Звёзды «Наших миров», какими их видит котик, чей ход. Чей сосед получил его привет, та горит и зовётся по имени.
    pub fn world_stars(&self) -> Vec<WorldStar> {
        let stops = self.stops();
        if stops.len() < 2 {
            return Vec::new();
        }
        let star = |(seat, stop): (usize, Stop)| {
            let parade = self.parade.as_ref();
            let (shown, light) = parade
                .and_then(|parade| parade.light(stop.id))
                .unwrap_or_default();
            WorldStar {
                seat,
                name: stop.name.into(),
                biome: stop.biome,
                players: stop.players,
                is_lit: self.greets.has(stop.id),
                shown,
                light,
            }
        };
        stops
            .into_iter()
            .take(SEATS)
            .enumerate()
            .map(star)
            .collect()
    }
}

/// Живёт ли в том мире сосед.
fn has_keeper(sister: &Sister) -> bool {
    !sister.trade.keeper.is_empty()
}
