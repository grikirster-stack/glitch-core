//! Друг со звезды в гостях (docs/adr/0039-answer-me.md, глава 6). Он слетает с неба на падающей звезде, до сумерек
//! ходит за котиком по двору и удивляется всему, что тут построили: показать другу, где живёшь, — это и есть дело.
//! В сумерках зажигается его звезда, и он прыгает домой.
//!
//! Идёт он по земле, а отстал или упёрся в стену — догоняет на падающей звезде. В шахту, в дом и в воду не ходит: ждёт
//! у входа. Обидеть его нельзя, потеряться он не может, и клавишу E он ни у кого не отбирает. Кто приглашает — в
//! [`super::horn`], слова — в [`crate::afar::guest`].

use super::super::{GameWorld, Memo, Speech, StoryStep, STEP};
use crate::{
    afar::{
        guest::{chat, goodbye, hello, Sight},
        Name, Temper,
    },
    body::{cell_of, center, TILE},
    catalog::Tile,
    echo::song::pitch,
    hero::Hero,
    knock::{Chime, Hit},
    math::Vec2,
    sound::Sound,
    state::State,
    worldgen::{Cell, PlantKind},
    yard,
};
use alloc::{format, string::String, vec, vec::Vec};
use core::mem::take;

/// Ближе этого он стоит рядом с котиком, дальше этого — идёт следом, а убежал котик далеко — бежит. Пиксели и
/// пиксели в секунду.
const BESIDE: f64 = 28.0;
const STARTS: f64 = 50.0;
const HURRIES: f64 = 92.0;
const WALK: f64 = 96.0;
const RUN: f64 = 220.0;
/// Отстал дальше этого или стоит под котиком, а достать не может — и через столько секунд прилетает к нему.
const LOST: f64 = 240.0;
const BELOW: f64 = 62.0;
const WAITS: f64 = 1.5;
/// Где встать рядом с котиком: столько клеток в сторону, куда он смотрит.
const ASIDE: [i32; 7] = [2, 3, -2, -3, 1, -1, 0];
/// Домой он прыгает столько секунд.
const LEAP: f64 = 0.6;
/// До него достаёт клавиша E, а реплику, которую только что начали, она не проглатывает.
const TALK: f64 = 40.0;
const SKIP: f64 = 0.4;
/// Помолчал столько секунд — и смотрит, нет ли рядом чего-то нового, раз в столько.
const QUIET: f64 = 5.0;
const LOOK: f64 = 0.4;
/// С такого расстояния он вещь замечает.
const NOTICES: f64 = 42.0;
/// Прощается вслух, если котик ближе этого.
const SEEN: f64 = 300.0;
/// То, чего ещё не было, было очень давно.
const LONG_AGO: f64 = 1e6;

/// Друг, который сегодня в гостях.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Guest {
    /// Имя его звезды. Оно же и его.
    pub name: Name,
    pub temper: Temper,
    /// Точка под лапками, пиксели мира, и куда он смотрит: 1 — вправо, −1 — влево.
    pub at: Vec2,
    pub facing: i32,
    pub walks: bool,
    /// Часы рисунка, сколько секунд назад он слетел на землю и сколько назад радовался.
    pub time: f64,
    pub landed: f64,
    pub cheer: f64,
    /// Сколько секунд он уже прыгает домой. `None` — ещё гостит.
    pub leaps: Option<f64>,
    is_parting: bool,
    /// Сколько секунд он не может подойти к котику.
    behind: f64,
    look: f64,
    quiet: f64,
    /// Облачка, которые он ещё скажет. Первое уже висит, и висит столько секунд.
    lines: Vec<String>,
    age: f64,
    asked: usize,
}

impl Guest {
    fn new(name: Name, temper: Temper, at: Vec2) -> Self {
        Self {
            name,
            temper,
            at,
            facing: 1,
            walks: false,
            time: 0.0,
            landed: 0.0,
            cheer: LONG_AGO,
            leaps: None,
            is_parting: false,
            behind: 0.0,
            look: 0.0,
            quiet: 0.0,
            lines: Vec::new(),
            age: 0.0,
            asked: 0,
        }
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

    /// Середина его тела.
    pub fn body(&self) -> Vec2 {
        self.at.offset(0.0, -8.0)
    }

    fn say(&mut self, lines: Vec<String>) {
        (self.lines, self.age) = (lines, 0.0);
    }

    fn turn_page(&mut self) {
        if !self.lines.is_empty() {
            self.lines.remove(0);
        }
        self.age = 0.0;
    }

    fn breathe(&mut self) {
        self.time += STEP;
        self.landed += STEP;
        self.cheer += STEP;
        self.age += STEP;
        self.quiet = if self.lines.is_empty() {
            self.quiet + STEP
        } else {
            0.0
        };
        let is_read = |line: &String| self.age >= lasts(line);
        if self.lines.first().is_some_and(is_read) {
            self.turn_page();
        }
    }

    fn face(&mut self, x: f64) {
        if (x - self.at.x()).abs() > 4.0 {
            self.facing = if x > self.at.x() { 1 } else { -1 };
        }
    }

    /// Слетел с неба в эту точку.
    fn land(&mut self, at: Vec2) {
        (self.at, self.landed) = (at, 0.0);
        (self.walks, self.behind) = (false, 0.0);
    }
}

/// Сколько секунд висит облачко: чтобы ребёнок успел прочитать.
fn lasts(line: &str) -> f64 {
    2.0 + 0.06 * line.chars().count() as f64
}

impl GameWorld {
    /// Гостит ли сегодня друг: утром ему ответили, а сумерки ещё не настали. В театр он приходит вместе со всеми.
    fn is_guest_day(&self) -> bool {
        let horn = &self.afar.horn;
        horn.visits > 0
            && horn.day == self.clock.day
            && !horn.is_on()
            && !self.is_awake_below()
            && self.hears_stars()
            && self.theater_round().is_none()
    }

    pub(in crate::world) fn tend_guest(&mut self) {
        if self.on_paper {
            return;
        }
        let stays = self.is_guest_day();
        let Some(guest) = &mut self.afar.horn.guest else {
            if stays {
                self.welcome_guest();
            }
            return;
        };
        guest.breathe();
        if let Some(leaps) = &mut guest.leaps {
            *leaps += STEP;
            if *leaps >= LEAP {
                self.see_off();
            }
        } else if !stays && !guest.is_parting {
            self.part_with_guest();
        } else if guest.is_parting {
            if guest.lines.is_empty() {
                let at = guest.at;
                guest.leaps = Some(0.0);
                self.ring_name(at, 2.4);
            }
        } else {
            self.follow_cat();
            self.notice_yard();
        }
    }

    /// Он звенит первым слогом своего имени.
    fn ring_name(&mut self, at: Vec2, high: f64) {
        if let Some(guest) = &self.afar.horn.guest {
            let voice = high * pitch(guest.name.notes()[0]);
            self.hear_from(at, Sound::KnockDing, -9.0, voice);
        }
    }

    // ------------------------------------------------------------------ ПРИЛЕТЕЛ И УЛЕТЕЛ

    /// За кем он ходит: ближний к этой точке котик под открытым небом.
    fn host_by(&self, at: Vec2) -> Option<&Hero> {
        let fits = |hero: &Hero| {
            !hero.is_dead() && !hero.indoors && hero.ride.is_none() && !self.is_far_below(hero)
        };
        self.cat_near(at, fits).map(|who| self.cat(who))
    }

    /// Свободная земля рядом с этим котиком: сперва перед ним, потом за спиной.
    fn grass_by(&self, place: Vec2, facing: i32) -> Option<Vec2> {
        let (x, y) = cell_of(place);
        ASIDE.into_iter().find_map(|right| {
            let column = x + right * facing;
            let floor = self.pal_floor(column, y + 1)?;
            let middle = center((column, floor));
            Some(Vec2 {
                y: (f64::from(floor) * TILE) as f32,
                ..middle
            })
        })
    }

    /// Слетает он к котику, а если все в шахте или по домам — к антенне. Котик в воздухе — подождёт.
    fn welcome_guest(&mut self) {
        let (Some(name), Some(site)) = (self.afar.horn.last, self.aerial.site) else {
            return;
        };
        let root = site.root().offset(0.0, -8.0);
        let host = self.host_by(root);
        let host = host.map(|hero| (hero.position, hero.facing, hero.on_ground));
        let (place, facing, _) = match host {
            Some((.., false)) => return,
            Some(host) => host,
            None => (root.offset(48.0, 0.0), 1, true),
        };
        let Some(at) = self.grass_by(place, facing) else {
            return;
        };
        let mut guest = Guest::new(name, self.temper_of(name), at);
        guest.face(place.x());
        let horn = &mut self.afar.horn;
        let is_new = take(&mut horn.is_expected);
        if is_new {
            let visit = (horn.visits - 1).max(0) as usize;
            guest.say(vec![hello(visit).into(), name.quirk().wonder().into()]);
            guest.cheer = 0.0;
        }
        horn.guest = Some(guest);
        self.ring_name(at, 2.0);
        if is_new {
            self.hear_from(at, Sound::CatMeow, -10.0, 1.5..=1.7);
            self.recite_all(&format!(
                "«{}» у тебя в гостях до сумерек! Покажи ему двор: он пойдёт за тобой.",
                name.title()
            ));
        }
    }

    /// Стемнело. Котик рядом — он прощается, а нет никого — уходит тихо. Мир сменился — его просто нет.
    fn part_with_guest(&mut self) {
        let is_dusk = self.clock.is_dusk() && self.hears_stars();
        let visit = self.afar.horn.visits as usize;
        let Some(guest) = &self.afar.horn.guest else {
            return;
        };
        let at = guest.at;
        let is_seen = self
            .cats()
            .any(|hero| !hero.indoors && hero.position.distance_to(at) < SEEN);
        if !is_dusk {
            self.afar.horn.guest = None;
            return;
        } else if !is_seen {
            return self.see_off();
        }
        if let Some(guest) = &mut self.afar.horn.guest {
            guest.say(vec![goodbye(visit).into()]);
            (guest.is_parting, guest.walks) = (true, false);
        }
        self.hear_from(at, Sound::CatMeow, -11.0, 1.3..=1.45);
    }

    /// Он уже дома: звезда мигнула.
    fn see_off(&mut self) {
        let Some(guest) = self.afar.horn.guest.take() else {
            return;
        };
        self.recite_all(&format!(
            "Гость уже дома: звезда «{}» мигнула тебе с неба.",
            guest.name.title()
        ));
        if !self.knock.is_ringing() {
            let score = guest.temper.score(Some(guest.name.notes()), 0.0);
            let score = score.map(|hit| Hit {
                shines: true,
                ..hit
            });
            self.start_chime(Chime::of(score.to_vec(), true));
        }
    }

    // ------------------------------------------------------------------ ХВОСТИКОМ

    fn follow_cat(&mut self) {
        let Some(guest) = &self.afar.horn.guest else {
            return;
        };
        let (at, walks) = (guest.at, guest.walks);
        let host = self.host_by(guest.body());
        let host = host.map(|hero| (hero.position, hero.facing, hero.on_ground));
        let Some((cat, facing, stands)) = host else {
            let at = self.paws_down(at);
            if let Some(guest) = &mut self.afar.horn.guest {
                (guest.at, guest.walks, guest.behind) = (at, false, 0.0);
            }
            return;
        };
        let way = cat.x() - at.x();
        let away = cat.distance_to(at.offset(0.0, -8.0));
        let is_far = way.abs() > if walks { BESIDE } else { STARTS };
        let pace = if way.abs() > HURRIES { RUN } else { WALK };
        let side = if way >= 0.0 { 1 } else { -1 };
        let step = is_far.then(|| self.pal_step(at, side, pace * STEP));
        let step = step.flatten();
        let is_stuck = away > LOST || step.is_none() && away > BELOW;
        let next = step.unwrap_or_else(|| self.paws_down(at));
        let Some(guest) = &mut self.afar.horn.guest else {
            return;
        };
        (guest.at, guest.walks) = (next, step.is_some());
        guest.face(cat.x());
        guest.behind = if is_stuck { guest.behind + STEP } else { 0.0 };
        if guest.behind < WAITS || !stands {
            return;
        }
        // Котику и самому тесно — подождёт, пока тот отойдёт.
        if let Some(grass) = self.grass_by(cat, facing) {
            if let Some(guest) = &mut self.afar.horn.guest {
                guest.land(grass);
                guest.face(cat.x());
            }
            self.ring_name(grass, 2.0);
        }
    }

    // ------------------------------------------------------------------ УДИВЛЯЕТСЯ

    /// Рядом что-то, о чём он ещё не говорил. Пока говорят радисты или звенит колокольчик, он слушает.
    fn notice_yard(&mut self) {
        let is_quiet = !self.aerial.talks() && !self.knock.is_ringing();
        let horn = &mut self.afar.horn;
        let told = horn.told[0] | horn.told[1];
        let Some(guest) = &mut horn.guest else {
            return;
        };
        guest.look -= STEP;
        if guest.look > 0.0 || guest.quiet < QUIET || !is_quiet {
            return;
        }
        guest.look = LOOK;
        let (at, name) = (guest.body(), guest.name);
        let Some(sight) = self.sight_beside(at, name, told) else {
            return;
        };
        let words = sight.words().replace("{name}", &name.title());
        let horn = &mut self.afar.horn;
        horn.told[0] |= sight.bit();
        if let Some(guest) = &mut horn.guest {
            guest.say(vec![words]);
        }
        self.hear_from(at, Sound::CatMeow, -13.0, 1.4..=1.6);
        self.each_cat(|world| {
            if world.hero.position.distance_to(at) < SEEN {
                world.jot(Memo::Story(StoryStep::GuestSees));
            }
        });
    }

    /// Ближайшая к нему вещь, которой не было ни в этот раз, ни в прошлый: `told` — о чём уже сказано.
    fn sight_beside(&self, at: Vec2, name: Name, told: u32) -> Option<Sight> {
        let mut best: Option<(f64, Sight)> = None;
        let mut see = |sight: Sight, place: Vec2| {
            let away = place.distance_to(at);
            let is_new = sight.bit() & told == 0 && away < NOTICES;
            if is_new && best.is_none_or(|(near, _)| away < near) {
                best = Some((away, sight));
            }
        };
        let middle = |Cell { x, y }: Cell| center((x, y));
        for building in &self.buildings {
            if let Some(sight) = Sight::of(building.kind) {
                see(sight, middle(building.cell));
            }
        }
        for plant in self.plants.iter().filter(|plant| plant.alive) {
            let sight = match plant.kind {
                PlantKind::Wheat => Sight::Crops,
                PlantKind::Apple if plant.fruit > 0 => Sight::Apples,
                PlantKind::Cow => Sight::Cow,
                _ => continue,
            };
            see(sight, plant.root.offset(0.0, -8.0));
        }
        let (column, row) = cell_of(at);
        for (x, y) in
            (row - 4..=row + 3).flat_map(|y| (column - 3..=column + 3).map(move |x| (x, y)))
        {
            let sight = match Tile(self.cells.tile(x, y)) {
                Tile::WATER => Sight::Water,
                Tile::GARLAND => Sight::Garland,
                Tile::DOOR | Tile::DOOR_OPEN => Sight::Door,
                _ => continue,
            };
            see(sight, center((x, y)));
        }
        for lot in &self.land.houses {
            see(Sight::Door, lot.door());
        }
        for sign in &self.land.signs {
            see(Sight::Sign, middle(sign.cell));
        }
        let rocket = self.voyage.rocket.as_ref();
        if let Some(rocket) = rocket.filter(|rocket| rocket.build >= 1.0) {
            see(Sight::Rocket, rocket.hatch());
        }
        if let Some(pool) = self.fountain() {
            see(Sight::Fountain, pool);
        }
        for villager in self.villagers.iter().filter(|cat| !cat.is_gone) {
            see(Sight::Folk, villager.body.at);
        }
        // Колокольчики и крыльцо висят высоко: замечает он их снизу, задрав голову.
        let mut look_up = |sight: Sight, place: Vec2, high: f64| {
            if (0.0..high).contains(&(at.y() - place.y())) {
                see(sight, Vec2 { y: at.y, ..place });
            }
        };
        let own = self.star_bells().into_iter();
        let own = own.filter(|bell| bell.name == name && !bell.is_ghost);
        for bell in own {
            look_up(Sight::Bells, bell.at, 150.0);
        }
        for (rope, names) in self.star_wreaths() {
            if names.contains(&name) {
                look_up(Sight::Bells, rope.offset(1.5 * TILE, 0.0), 260.0);
            }
        }
        if yard::visible(self) {
            look_up(Sight::Porch, self.neighbour.pos, 220.0);
        }
        best.map(|(_, sight)| sight)
    }

    // ------------------------------------------------------------------ КЛАВИША E

    /// До него достаёт клавиша E: середина его тела. Она достаётся ему, только если рядом нет других дел, а пока он
    /// бежит следом, не достаёт.
    pub fn guest_at_hand(&self) -> Option<Vec2> {
        let guest = self.afar.horn.guest.as_ref()?;
        let at = guest.body();
        let is_near = !self.hero.indoors && self.hero.position.distance_to(at) < TALK;
        (is_near && !guest.walks && guest.leaps.is_none()).then_some(at)
    }

    /// E у гостя: дослушать или поболтать.
    pub(in crate::world) fn ask_guest(&mut self) {
        let is_housed = |name| self.afar.number_of(name) < self.echo.song.homes.into();
        let is_housed = self
            .afar
            .horn
            .guest
            .as_ref()
            .map(|guest| is_housed(guest.name));
        let (Some(guest), Some(is_housed)) = (&mut self.afar.horn.guest, is_housed) else {
            return;
        };
        if !guest.lines.is_empty() {
            if guest.age >= SKIP {
                guest.turn_page();
            }
            return;
        }
        let at = guest.at;
        guest.say(vec![chat(guest.temper, is_housed, guest.asked).into()]);
        guest.asked += 1;
        self.hear_from(at, Sound::CatMeow, -12.0, 1.35..=1.5);
    }

    /// Молчит ли гость: сценки не начинают поверх его слов.
    pub(in crate::world) fn is_guest_silent(&self) -> bool {
        let guest = self.afar.horn.guest.as_ref();
        guest.is_none_or(|guest| guest.lines.is_empty()) && !self.afar.horn.is_expected
    }
}
