//! Озеро с лапой: первое имя для рощи и голоса двора (scripts/world/star_echo.gd, docs/adr/0038-star-seed.md,
//! 0039-answer-me.md). Вечером второго дня в озеро падает звёздочка, а раскроется первый цветок света — из воды
//! тянется лапа. Покажи ей лепесток, и она споёт имя, а на горизонте вырастет роща. Дальше имя получает каждое
//! новое дело двора: [`deeds`].
//!
//! Что упало, проснулось и названо, у всех одно. А лапу, пробу имени, зайчика и Гостя каждый котик видит у себя:
//! это [`Singer`].

mod deeds;
mod draw;
mod dream;
mod lumin;

use super::{
    farm::flower::color_of, finds::how_to_grow, newyear, petal, rainbow::seven, GameWorld, Memo,
    RaidStage, StoryStep, STEP,
};
use crate::{
    body::{cell_of, center},
    canvas::Rect,
    catalog::{Item, Machine as Kind, Rgba, Tile},
    echo::{
        art::{bend, LIGHT},
        chant::Chant,
        choir::{self, Pick},
        glint::{Glint, Hunt, FAR},
        lumin::{words as feast, Circle, Lumin},
        song::{compose, grove_title, pitch, title, voice, Shape, Song, EXTRA, SCALE},
        tone,
    },
    godot::Variant,
    inventory::Inventory,
    knock::{Caller, Chime, Hit},
    light::LightId,
    math::Vec2,
    sound::Sound,
    state::State,
    worldgen::{Area, Cell},
    yard_sign,
};
use alloc::{format, string::String, vec::Vec};
use core::mem::take;
use dream::Guest;

/// Докуда достаёт лапа. Ближе второго круга к ней поют три слога, а не два.
const REACH: f64 = 86.0;
const CLOSE: f64 = 46.0;
/// Рамка лапы от воды под ладонью.
const HIT: Rect = Rect::new(-31.0, -73.0, 87.0, 77.0);
/// Дальше этого по ширине лапы не видно.
const SIGHT: f64 = 1100.0;
/// В озеро уже стольких клеток лапа не протиснется.
const NARROW: i32 = 3;
/// Сколько секунд летит звёздочка и откуда: выше котика и с другой стороны от озера.
const FLIGHT: f64 = 1.65;
const START: (f64, f64) = (165.0, -126.0);
/// Раскрывшийся цветок знакомого голоса поёт тому, кто ближе этого.
const BLOOM_NEAR: f64 = 280.0;
/// Охоту на зайчика слышно не дальше.
const HEARD: f64 = 420.0;

const CALLS: &str = "Из озера тянется лапа! Покажи ей лепесток света.";
const EMPTY: &str = "На ладони — след лепестка. Посвети лучом на росток и принеси сюда лепесток.";
const CHOOSE: &str =
    "Выбери второй голос сверху. Слева меняй форму. Нажми на лапу, чтобы спеть имя.";
const TAKEN: &str = "За озером уже так поют. Выбери другой лепесток или форму!";
/// Чего лапе не хватает для следующего имени: лепестка в лапке у котика или нового дела двора.
const TAKE_PETAL: &str = "В рюкзаке новый лепесток! Возьми его в лапку и покажи лапе.";
const NEED_FISH: &str =
    "Пусть удочка поймает рыбку. Покажи лапе новый лепесток — за рощей появится озеро.";
const NEED_WORK: &str =
    "Лапа ждёт новое дело двора! Подойдут выпечка, продажа, рейс червя, тележка или свет.";
const GLINT: &str = "Лапа ловит солнечного зайчика! Подвинь луч — и он поскачет дальше.";
/// С чего начинаются остальные слова у озера и что говорят о новом имени.
const STARTS: [&str; 2] = ["Мудрец: какой голос", "Гость во сне: "];
const NEWS: [&str; 2] = ["за озером выросла роща", "Голосов теперь"];

/// Где живёт лапа.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Shore {
    /// Клетка берега, у которой к ней подходят, и клетка воды под ладонью.
    pub bank: Cell,
    pub palm: Cell,
}

impl Shore {
    /// Поверхность воды под ладонью.
    pub fn at(self) -> Vec2 {
        center((self.palm.x, self.palm.y)).offset(0.0, -8.0)
    }

    /// На какой половине неба растёт роща: на стороне берега, чтобы сама лапа её не закрывала.
    pub fn is_right(self) -> bool {
        self.bank.x > self.palm.x
    }
}

/// Озеро и всё, что за ним. У мира они одни на всех.
#[derive(Clone, Debug, Default, State)]
pub struct Echo {
    pub song: Song,
    pub shore: Option<Shore>,
    /// Через сколько секунд снова поискать берег: чашу могла перенести воронка.
    search: f64,
    /// Дела двора, которые были до лапы, уже вспомнили.
    has_recalled: bool,
    /// Праздник света, пока он идёт, и свет на берегу.
    lumin: Option<Lumin>,
    glow: Option<LightId>,
}

impl Echo {
    pub(super) fn read(game: &Variant, bloomed: bool) -> Self {
        Self {
            song: Song::read(game.get("star_echo"), bloomed),
            ..Self::default()
        }
    }

    /// Роща летит с котиком из края в край, а озеро в каждом своё.
    pub(super) fn follow(&mut self, old: &mut Self, bloomed: bool) {
        *self = Self {
            song: take(&mut old.song),
            ..Self::default()
        };
        self.song.awake |= bloomed;
    }
}

/// Имя, которое примеряют у лапы.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Trial {
    /// Какой лепесток показали, что вырастет и чей голос второй.
    pub color: u8,
    pub shape: Shape,
    pub second: u8,
    /// Сколько в нём слогов: чем ближе к лапе, тем больше.
    size: usize,
}

impl Trial {
    fn notes(&self) -> Vec<u8> {
        if self.shape == Shape::Grove {
            let voice = voice(self.color);
            return compose(voice, voice, self.size);
        }
        compose(self.color, self.second, self.size)
    }
}

/// Что видит и слышит у озера один котик.
#[derive(Clone, Debug, Default, State)]
pub struct Singer {
    /// Видна ли ему лапа.
    is_shown: bool,
    /// Куда он показывает: головы над лапой стоят не по клеткам.
    pub(super) pointer: Vec2,
    trial: Option<Trial>,
    /// Слово, которое он ловит в кругу голосов.
    circle: Option<Circle>,
    chant: Chant,
    /// Пианино, на котором он играет песенку, и сколько нот уже сыграл.
    piano: Option<(Cell, usize)>,
    /// Звёздочка упала, а лапа проснулась, но он этого ещё не видел.
    is_due: bool,
    is_called: bool,
    /// Сколько секунд звёздочке ещё лететь и откуда.
    fall: f64,
    from: Vec2,
    glint: Glint,
    /// Этот хлопок по зайчику слышно.
    is_loud: bool,
    guest: Option<Guest>,
    /// После скольких имён Гость уже прилетал.
    pub(super) dream: i64,
    /// Поющий кубик нового мира, на котором он стоит.
    pub(super) cube: Option<Cell>,
}

impl Singer {
    /// В новый край с котиком летит только память о снах.
    pub(super) fn follow(old: &Self) -> Self {
        Self {
            dream: old.dream,
            ..Self::default()
        }
    }

    fn hush(&mut self) {
        self.piano = None;
        self.chant.hush();
    }

    fn sing(&mut self, notes: Vec<u8>, shape: Shape, source: Vec2, replies: bool) {
        self.piano = None;
        self.chant = Chant::new(notes, shape, source, replies);
    }

    /// Сколько имён уже было в последний визит Гостя.
    pub fn last_dream(&self) -> i64 {
        self.dream
    }

    fn awaits_star(&self) -> bool {
        self.is_due || self.fall > 0.0
    }

    /// Поют ли ему сейчас, примеряет ли он имя, прилетел ли Гость: музыка подождёт.
    pub(super) fn is_busy(&self) -> bool {
        let sings = !self.chant.is_silent() || self.chant.pulse > 0.0 || self.chant.echo > 0.0;
        let picks = self.trial.is_some() || self.circle.is_some();
        sings || picks || self.guest.is_some() || self.awaits_star()
    }

    /// Насколько сейчас звучит ответ рощи и чья это песенка.
    pub fn echo(&self) -> (Shape, f64) {
        (self.chant.shape, self.chant.echo)
    }
}

/// Лепесток в лапке. Радужный лапе показывают только для рощи.
fn held_petal(bag: &Inventory) -> u8 {
    match color_of(bag.selected_stack().item) {
        color @ 1..=7 => color,
        _ => 0,
    }
}

/// Чем петь роще: лепесток из лапки, а нет — первый из рюкзака. Ноль — их нет.
pub(super) fn any_petal(bag: &Inventory) -> u8 {
    let held = color_of(bag.selected_stack().item);
    if held != 0 {
        return held;
    }
    let mut colors = SCALE.into_iter().chain([super::RAINBOW]);
    colors
        .find(|&color| bag.count_of(petal(color)) > 0)
        .unwrap_or(0)
}

impl GameWorld {
    // ------------------------------------------------------------------ ОЗЕРО

    /// Идёт ли здесь история и спокоен ли мир: в налёт, у запущенного ядра и на старте котолёта лапа прячется.
    pub(super) fn is_peaceful(&self) -> bool {
        let voyage = &self.voyage;
        let flies = voyage.siege.fuels || voyage.countdown.is_some() || voyage.flight.is_some();
        self.raid.stage == RaidStage::Quiet && self.rainbow.hold.is_none() && !flies
    }

    /// Песни рощи, которая видна на горизонте. `None` — имени у неё ещё нет.
    pub fn far_grove(&self) -> Option<&Song> {
        let song = &self.echo.song;
        (song.color != 0 && self.has_saga()).then_some(song)
    }

    /// Голос у ядра — островок этого цвета на горизонте подмигивает каждому котику.
    pub(super) fn flash_island(&mut self, mask: u8) {
        let Some(shape) = self.far_grove().and_then(|song| song.shape_of(mask)) else {
            return;
        };
        for singer in self.singers_mut() {
            singer.chant.shape = shape;
            singer.chant.echo = 1.0;
        }
    }

    /// Лапа проснулась и тянется из озера.
    pub(super) fn has_paw(&self) -> bool {
        self.echo.song.awake && self.echo.shore.is_some() && self.has_saga()
    }

    /// Кадр озера: что случилось, решает мир, а видит и слышит каждый своё.
    pub(super) fn tend_echo(&mut self) {
        if !self.has_saga() {
            return;
        }
        // Быстрый садовник заката не ждёт, а в старом мире цветок уже был.
        self.echo.song.awake |= self.blooms > 0;
        let is_dark = self.clock.is_dusk() || self.clock.is_night();
        let song = &self.echo.song;
        let is_evening = !song.fallen && self.clock.day >= 2 && self.clock.is_dusk();
        let is_open = song.awake || is_evening;
        let mut is_busy = is_open;
        for singer in self.singers_mut() {
            singer.is_due &= is_dark;
            is_busy |= singer.awaits_star();
        }
        if !is_busy {
            return;
        }
        self.echo.search -= STEP;
        if self.echo.search <= 0.0 {
            self.echo.search = 1.0;
            self.find_shore();
        }
        if self.is_peaceful() {
            self.judge_song();
        }
        self.each_cat(|world| {
            if is_open || world.singer.awaits_star() {
                world.attend_paw();
            }
        });
    }

    /// Середина ближнего озера от указателя двора. Утекла его вода в подкоп или в воронку — лапа живёт
    /// там, где вода теперь.
    fn find_shore(&mut self) {
        let camp = self.land.camp;
        let home = if self.land.has_yard {
            cell_of(yard_sign::position(camp)).0
        } else {
            camp.x
        };
        let mut found: Option<(i32, Shore)> = None;
        for lake in (0..self.land.lakes.len()).filter(|&lake| !self.is_puddle(lake)) {
            let on_map = self.lake_place(lake);
            let shore = on_map.and_then(|place| self.shore_of(place, home));
            let shore = shore.or_else(|| self.shore_of(self.lake_surface(lake, NARROW)?, home));
            let is_near = |&(away, _): &(i32, Shore)| found.is_none_or(|(best, _)| away < best);
            found = shore.filter(is_near).or(found);
        }
        let shore = found.map(|(_, shore)| shore);
        if shore != self.echo.shore {
            self.echo.shore = shore;
            self.each_cat(|world| {
                world.singer.trial = None;
                world.singer.glint.clear();
            });
        }
    }

    /// Берег у этого ряда воды и далеко ли она от указателя двора. Занял удочкой ближний — лапа уходит
    /// на другой.
    fn shore_of(&self, Area { x, y, w, .. }: Area, home: i32) -> Option<(i32, Shore)> {
        if w < NARROW {
            return None;
        }
        let middle = x + w / 2;
        let first = if middle >= home { 1 } else { -1 };
        let shore = [first, -first].into_iter().find_map(|side| {
            let bank = Cell {
                x: if side == 1 { x - 1 } else { x + w },
                y: y - 1,
            };
            let palm = Cell {
                x: bank.x + 2 * side,
                y,
            };
            let tile = Tile(self.cells.tile(palm.x, palm.y));
            let is_taken = side == first && self.has_rod_near(bank);
            let fits = matches!(tile, Tile::WATER | Tile::ICE) && !is_taken;
            fits.then_some(Shore { bank, palm })
        })?;
        Some(((middle - home).abs(), shore))
    }

    fn has_rod_near(&self, bank: Cell) -> bool {
        self.buildings.iter().any(|building| {
            let Cell { x, y } = building.cell;
            let is_near = (x - bank.x).abs() <= 2 && (y - bank.y).abs() <= 1;
            building.kind == Kind::Rod && is_near
        })
    }

    /// Звёздочка падает, когда на улице есть кому её увидеть.
    fn judge_song(&mut self) {
        if self.echo.song.awake && !core::mem::replace(&mut self.echo.has_recalled, true) {
            self.recall_deeds();
        }
        let has_shore = self.echo.shore.is_some();
        let is_seen = self.cats().any(|hero| hero.is_outside());
        if !self.echo.song.fallen && has_shore && is_seen {
            self.echo.song.fallen = true;
            self.echo.search = 0.0;
            self.each_cat(|world| world.singer.is_due = true);
        }
    }

    /// Раскрылся цветок света. Первый будит лапу, а у цвета с именем поёт и цветок.
    pub(super) fn hear_bloom(&mut self, color: u8, at: Vec2) {
        if !self.has_saga() {
            return;
        }
        if !self.echo.song.awake {
            self.echo.song.awake = true;
            self.echo.search = 0.0;
            return self.each_cat(|world| world.singer.is_called = true);
        }
        let Some(shape) = self.echo.song.shape_of(color) else {
            return;
        };
        if self.is_peaceful() {
            self.each_cat(|world| {
                if world.hero.position.distance_to(at) < BLOOM_NEAR {
                    let tune = world.echo.song.tune(color);
                    world.singer.sing(tune, shape, at, true);
                }
            });
        }
    }

    // ------------------------------------------------------------------ КОТИК У ЛАПЫ

    /// Кадр одного котика.
    fn attend_paw(&mut self) {
        if !self.is_peaceful() || !self.hero.is_outside() {
            self.singer.hush();
            self.singer.glint.clear();
            (self.singer.trial, self.singer.guest) = (None, None);
            self.singer.circle = None;
            self.singer.is_shown = false;
            return;
        }
        self.step_chant();
        self.step_piano();
        self.step_guest();
        let is_dreaming = self.singer.guest.is_some();
        let Some(shore) = self.echo.shore else {
            self.singer.is_shown = is_dreaming;
            return;
        };
        let (paw, hero) = (shore.at(), self.hero.position);
        if take(&mut self.singer.is_due) {
            self.singer.fall = FLIGHT;
            let away = paw.x() - hero.x();
            let side = if away == 0.0 { 0.0 } else { away.signum() };
            self.singer.from = hero.offset(-side * START.0, START.1);
        }
        if take(&mut self.singer.is_called) {
            self.recite(CALLS);
        }
        self.singer.fall = (self.singer.fall - STEP).max(0.0);
        let is_paw_near = self.echo.song.awake && (hero.x() - paw.x()).abs() < SIGHT;
        self.singer.is_shown = self.singer.fall > 0.0 || is_dreaming || is_paw_near;
        if let Some(trial) = self.singer.trial {
            if !self.reaches_paw() || trial.color != self.shown_petal() {
                self.singer.trial = None;
                self.singer.hush();
            } else if trial.size != self.syllables() {
                self.try_name(trial);
            }
        }
        self.step_circle(shore);
        self.step_glint(shore);
    }

    /// Лепесток, который котик показывает лапе: роще годится любой, а остальным — только из лапки.
    fn shown_petal(&self) -> u8 {
        if self.echo.song.color == 0 {
            any_petal(&self.bag)
        } else {
            held_petal(&self.bag)
        }
    }

    fn syllables(&self) -> usize {
        let paw = self.echo.shore.map_or(0.0, |shore| shore.at().x());
        let is_close = (self.hero.position.x() - paw).abs() < CLOSE;
        if is_close {
            3
        } else {
            2
        }
    }

    /// Дотянется ли лапа до котика, чей ход.
    pub fn reaches_paw(&self) -> bool {
        let is_near = |shore: Shore| {
            let away = shore.at().distance_squared_to(self.hero.position);
            away <= REACH * REACH
        };
        self.singer.is_shown
            && self.echo.song.awake
            && self.echo.shore.is_some_and(is_near)
            && self.has_saga()
            && self.is_peaceful()
    }

    /// Голоса, которые поют над берегом: сначала роща, потом места по порядку, а последним — тот, который
    /// примеряют.
    fn voices(&self) -> Vec<u8> {
        let song = &self.echo.song;
        let trial = self.singer.trial.filter(|_| song.color != 0);
        let trial = trial.map(|trial| trial.color);
        song.voices().chain(trial).collect()
    }

    /// На какую голову или на рисунок места показывает точка мира.
    fn pick_voice(&self, at: Vec2) -> Option<Pick> {
        let shore = self.echo.shore?;
        choir::pick(at - shore.at(), &self.voices(), self.singer.trial.is_some())
    }

    /// Показали на саму лапу или на поющую голову.
    pub(super) fn points_at_paw(&self, at: Vec2) -> bool {
        let Some(shore) = self.echo.shore else {
            return false;
        };
        let spot = at - shore.at();
        let shift = bend(self.singer.glint.lean, spot.y());
        let is_ring = self.circle().is_some_and(|circle| circle.covers(spot));
        HIT.contains((spot.x() - shift) as f32, spot.y)
            || is_ring
            || self.pick_voice(at).is_some()
    }

    /// Докуда прицел геймпада достаёт над лапой, пока примеряют имя или ловят слово: с берега до дальней головы девять
    /// клеток. `None` — как обычно.
    pub fn stretched_aim(&self) -> Option<f64> {
        let picks = self.singer.trial.is_some() || self.singer.circle.is_some();
        picks.then_some(216.0)
    }

    /// E у лапы.
    pub(super) fn press_paw(&mut self) {
        let Some(shore) = self.echo.shore else {
            return;
        };
        if self.echo.song.color != 0 {
            self.jot(Memo::Story(StoryStep::PawReturn));
            if self.press_circle(shore) {
                return;
            }
            return self.press_choir(shore);
        }
        let color = any_petal(&self.bag);
        if color == 0 {
            return self.recite(EMPTY);
        }
        let trial = Trial {
            color,
            shape: Shape::Grove,
            second: 0,
            size: self.syllables(),
        };
        if self.singer.trial == Some(trial) {
            self.name_place(trial);
        } else {
            self.try_name(trial);
        }
    }

    /// Роща уже поёт: лапа зовёт её, даёт послушать любой голос и примеряет имя новому месту.
    fn press_choir(&mut self, shore: Shore) {
        let held = held_petal(&self.bag);
        if self.singer.trial.is_some_and(|trial| trial.color != held) {
            self.singer.trial = None;
        }
        // Без примерки над лапой только голоса, поэтому палец разбираем после неё.
        let pointed = self.pick_voice(self.singer.pointer);
        let fresh = self.petal_to_show();
        if pointed.is_none() && fresh != 0 {
            self.bag.grab(petal(fresh));
        }
        let held = held_petal(&self.bag);
        let song = &self.echo.song;
        let Some(mut trial) = self.singer.trial else {
            let color = match pointed {
                Some(Pick::Voice(voice)) => voice,
                _ if held != 0 => held,
                _ => song.color,
            };
            if let Some(shape) = song.shape_of(color) {
                let tune = song.tune(color);
                let has_more = song.words.len() < EXTRA;
                self.singer.sing(tune, shape, shore.at(), true);
                if shape == Shape::Grove && pointed.is_none() && has_more {
                    self.paw_clue()
                        .into_iter()
                        .for_each(|clue| self.recite(clue));
                }
                return;
            }
            let Some(shape) = song.next_shape(Shape::Grove) else {
                return self.recite(self.paw_wants());
            };
            let last = song.words.last().map(|word| word.color);
            self.try_name(Trial {
                color,
                shape,
                second: last.unwrap_or(song.color),
                size: 0,
            });
            return self.recite(CHOOSE);
        };
        match pointed {
            Some(Pick::Shape) => {
                trial.shape = song.next_shape(trial.shape).unwrap_or(trial.shape);
            }
            Some(Pick::Voice(voice)) => trial.second = voice,
            None if trial.size == self.syllables() => return self.name_place(trial),
            None => (),
        }
        self.try_name(trial);
    }

    /// Послушать, как имя прозвучит отсюда.
    fn try_name(&mut self, trial: Trial) {
        let Some(shore) = self.echo.shore else {
            return;
        };
        let trial = Trial {
            size: self.syllables(),
            ..trial
        };
        self.singer
            .sing(trial.notes(), trial.shape, shore.at(), false);
        self.singer.trial = Some(trial);
    }

    /// Имя спето. Лепесток остаётся у котика: лапа снимает отпечаток.
    fn name_place(&mut self, trial: Trial) {
        self.singer.trial = None;
        let song = &mut self.echo.song;
        let tune = trial.notes();
        let color = tune[0];
        if trial.shape == Shape::Grove {
            (song.color, song.beats) = (color, tune.len() as u8);
            let song = i64::from(color) * 10 + tune.len() as i64;
            self.note("grove", "", song);
        } else if !song.learn(trial.shape, color, &tune) {
            return self.recite(TAKEN);
        }
        self.jot(Memo::Story(match trial.shape {
            Shape::Grove => StoryStep::Grove,
            _ => StoryStep::StarWord,
        }));
        // Кто в это время примерял голос, начнёт заново: его мог занять друг.
        self.each_cat(|world| {
            let paw = world.echo.shore.map(Shore::at).unwrap_or_default();
            world.singer.trial = None;
            world.singer.sing(tune.clone(), trial.shape, paw, true);
        });
        let (name, place) = (title(&tune), trial.shape.name());
        let count = self.echo.song.words.len() + 1;
        self.recite(match trial.shape {
            Shape::Grove => {
                format!("«{name}!» Смотри, за озером выросла роща. Она поёт за тобой!")
            }
            _ => format!("{place} «{name}»! Голосов теперь {count} из 7."),
        });
        let nick = self.shown_nick();
        self.recite_friends(&format!(
            "{nick} даёт имя за озером: {place} «{name}»! Голосов теперь {count} из 7."
        ));
    }

    /// Лепесток цвета, который за озером ещё не поёт, — в рюкзаке. Ноль — таких нет. Радужный годится только
    /// роще. Какой из новых котик взял в лапку, такой он и выбрал. В Godot карточка просила первый по гамме.
    pub(super) fn new_petal(&self) -> u8 {
        let song = &self.echo.song;
        let held = Some(held_petal(&self.bag)).filter(|&color| color != 0 && !self.bell_only);
        let mut fresh = held
            .into_iter()
            .chain(SCALE)
            .filter(|&color| song.shape_of(color).is_none());
        fresh
            .find(|&color| self.bag.count_of(petal(color)) > 0)
            .unwrap_or(0)
    }

    /// Новый лепесток, который котик сам достанет из рюкзака: места за озером хватает, а в лапке не то. Ноль — доставать
    /// нечего. В Godot лапа только просила взять его, а в шести ячейках телефона его ещё надо найти.
    fn petal_to_show(&self) -> u8 {
        let song = &self.echo.song;
        let held = held_petal(&self.bag);
        let is_shown = self.singer.trial.is_some() || held != 0 && song.shape_of(held).is_none();
        if self.bell_only || is_shown || song.next_shape(Shape::Grove).is_none() {
            return 0;
        }
        self.new_petal()
    }

    /// Новый лепесток есть, а места для него нет: какое дело двора его откроет.
    pub(super) fn paw_wants(&self) -> &'static str {
        if self.echo.song.knows(Shape::Lake) {
            NEED_WORK
        } else {
            NEED_FISH
        }
    }

    /// Котик позвал рощу с пустыми лапками. Новый лепесток уже в рюкзаке — сказать, что с ним делать: загадка
    /// отправила бы растить его ещё раз.
    fn paw_clue(&self) -> Option<String> {
        let song = &self.echo.song;
        if self.new_petal() != 0 {
            let is_open = song.next_shape(Shape::Grove).is_some();
            let words = if is_open {
                TAKE_PETAL
            } else {
                self.paw_wants()
            };
            return Some(words.into());
        }
        let mut fresh = SCALE
            .into_iter()
            .filter(|&color| song.shape_of(color).is_none());
        let how = how_to_grow(fresh.next()?)?;
        Some(format!(
            "Мудрец: какой голос прячется в этом свете? Подсказка — {how}."
        ))
    }

    /// Каким цветом говорят эти слова: у озера — светом звёздочки, о новом имени и зайчике — их цветом, о
    /// перекличке у ядра — её цветом. `None` — они не о голосах котёнка и семёрки.
    pub fn paw_ink(&self, words: &str) -> Option<Rgba> {
        let ink = seven::ink(words).or_else(|| newyear::ink(words));
        if let Some(ink) = ink.or_else(|| feast::ink(words)) {
            return Some(ink);
        }
        let song = &self.echo.song;
        if NEWS.iter().any(|news| words.contains(news)) {
            let last = song.words.last().map(|word| word.color);
            return Some(tone(last.unwrap_or(song.color)));
        }
        if words == GLINT {
            return Some(tone(self.singer.glint.color));
        }
        let lines = [
            CALLS, EMPTY, CHOOSE, TAKEN, TAKE_PETAL, NEED_FISH, NEED_WORK,
        ];
        let is_ours = lines.contains(&words)
            || STARTS.iter().any(|start| words.starts_with(start));
        is_ours.then_some(LIGHT)
    }

    /// Какое место и имя сейчас примеряют в хоре. Звучание зависит от расстояния до воды.
    pub fn choir_choice(&self) -> Option<(Shape, String)> {
        let trial = self
            .singer
            .trial
            .filter(|trial| trial.shape != Shape::Grove)?;
        let notes = Trial {
            size: self.syllables(),
            ..trial
        };
        Some((trial.shape, title(&notes.notes())))
    }

    /// Что сделает E у лапы, если показывают в эту точку.
    pub fn paw_hint(&self, at: Vec2) -> String {
        let song = &self.echo.song;
        if song.color == 0 {
            return self.first_hint();
        } else if let Some(words) = self.circle_hint(at) {
            return words;
        }
        let pointed = self.pick_voice(at);
        if let Some((shape, name)) = self.choir_choice() {
            return match pointed {
                Some(Pick::Shape) => "[E] — выбрать другую форму".into(),
                Some(Pick::Voice(_)) => "[E] — выбрать второй голос".into(),
                None => format!("[E] {} «{name}» · выбери голос над лапой", shape.name()),
            };
        }
        let color = match (pointed, self.petal_to_show()) {
            (Some(Pick::Voice(voice)), _) => voice,
            (_, 0) => held_petal(&self.bag),
            (_, fresh) => fresh,
        };
        match (song.shape_of(color), song.next_shape(Shape::Grove)) {
            (Some(shape), _) if shape != Shape::Grove => {
                format!("[E] {} «{}»", shape.name(), title(&song.tune(color)))
            }
            (None, None) if color != 0 => "[E] — узнать, что построить во дворе".into(),
            (None, Some(shape)) if color != 0 => {
                format!("[E] Дать имя · {} · лепесток останется", shape.name())
            }
            _ => format!(
                "[E] — позвать рощу «{}»",
                grove_title(song.color, song.beats)
            ),
        }
    }

    fn first_hint(&self) -> String {
        let color = any_petal(&self.bag);
        if color == 0 {
            return "Лапа ждёт лепесток света".into();
        } else if self.singer.trial.is_none_or(|trial| trial.color != color) {
            return "[E] — показать лепесток. Он останется у тебя".into();
        }
        let size = self.syllables();
        let name = grove_title(voice(color), size as u8);
        if size == 2 {
            format!("[E] — спеть «{name}». Шаг ближе — три слога")
        } else {
            format!("[E] — спеть «{name}». Шаг назад — два слога")
        }
    }

    // ------------------------------------------------------------------ ПЕСЕНКИ

    fn step_chant(&mut self) {
        let Some((color, is_answer)) = self.singer.chant.step(STEP) else {
            return;
        };
        let volume = if is_answer { -11.0 } else { -5.0 };
        self.overhear(
            self.singer.chant.source,
            Sound::CatMeow,
            volume,
            pitch(color),
        );
    }

    /// Котик сыграл ноту сам. Секундомера у пианино нет: считаются только его нажатия, а схемы играют свои
    /// мелодии и бесконечного эха не заводят.
    pub(super) fn answer_piano(&mut self, i: usize) {
        let is_idle = !self.is_peaceful() || !self.hero.is_outside();
        if self.echo.song.color == 0 || !self.has_saga() || is_idle {
            return;
        }
        // Верхнее «до» — отдельная октава, и голоса у него нет.
        let color = self.piano_voice(i);
        let singer = &self.singer;
        let played = singer.piano.map_or(0, |(_, keys)| keys);
        let goes_on = played > 0 && singer.chant.notes.get(played) == Some(&color);
        let keys = if goes_on {
            played + 1
        } else {
            let Some(shape) = self.echo.song.shape_of(color) else {
                self.singer.piano = None;
                return;
            };
            self.singer.hush();
            self.singer.chant.shape = shape;
            self.singer.chant.notes = self.echo.song.tune(color);
            1
        };
        let cell = self.buildings[i].cell;
        let chant = &self.singer.chant;
        if keys == chant.notes.len() {
            // Свою партию котик уже исполнил. После паузы слышна только роща.
            let (notes, shape) = (chant.notes.clone(), chant.shape);
            self.singer.chant = Chant::reply(notes, shape, center((cell.x, cell.y)));
            self.jot(Memo::Story(match shape {
                Shape::Grove => StoryStep::GrovePiano,
                _ => StoryStep::WordPiano,
            }));
        }
        self.singer.piano = Some((cell, keys));
    }

    /// Голос, который стоит на этом пианино. Ноль — такого нет.
    fn piano_voice(&self, i: usize) -> u8 {
        let note = usize::from(self.beams.placed()[i].dir);
        SCALE.get(note).copied().unwrap_or(0)
    }

    fn step_piano(&mut self) {
        let Some((cell, keys)) = self.singer.piano else {
            return;
        };
        let piano = self.building_at(cell);
        let piano = piano.filter(|&i| self.buildings[i].kind == Kind::Piano);
        let chant = &self.singer.chant;
        let is_retuned =
            |i| chant.shape == Shape::Grove && self.piano_voice(i) != self.echo.song.color;
        let at = center((cell.x, cell.y));
        let is_far = self.hero.position.distance_squared_to(at) > REACH * REACH;
        let is_over = keys == chant.notes.len() && chant.is_silent() && chant.echo <= 0.0;
        if is_far || is_over || piano.is_none_or(is_retuned) {
            self.singer.piano = None;
        }
    }

    /// Песенка, которую это пианино подскажет: та, что уже играют, или та, что начинается с его ноты.
    pub fn piano_song(&self, i: usize) -> Option<Vec<u8>> {
        let song = &self.echo.song;
        if song.color == 0 || !self.has_saga() {
            return None;
        }
        let cell = self.buildings[i].cell;
        if self.singer.piano.is_some_and(|(piano, _)| piano == cell) {
            return Some(self.singer.chant.notes.clone());
        }
        let color = self.piano_voice(i);
        let color = song.shape_of(color).map_or(song.color, |_| color);
        Some(song.tune(color))
    }

    // ------------------------------------------------------------------ ЗАЙЧИК

    /// Лапа охотится сама, а хлопок и песенку слышит котик у озера. Примеряют имя, летит звёздочка или приплыл
    /// Гость — не до зайчика.
    fn step_glint(&mut self, shore: Shore) {
        if !self.singer.is_shown || !self.echo.song.awake {
            return self.singer.glint.clear();
        }
        let singer = &self.singer;
        let picks = singer.trial.is_some() || singer.circle.is_some() || self.echo.lumin.is_some();
        let is_free = !picks && singer.fall <= 0.0 && singer.guest.is_none();
        let clock = (self.clock.seconds, singer.chant.pulse);
        let mut glint = singer.glint.clone();
        let news = glint.step(STEP, clock, is_free, || self.find_glint(shore.palm));
        self.singer.glint = glint;
        match news {
            Some(Hunt::Up) => self.pounce(shore.at()),
            Some(Hunt::Top) if self.singer.is_loud => self.catch_glint(shore.at()),
            _ => (),
        }
    }

    /// Ближняя к ладони вода под лучом. Лёд луча не пускает, и зайчик скачет по нему сверху. Мимо воды, но по
    /// самой лапе — скачет по лапе.
    fn find_glint(&self, palm: Cell) -> Option<(u8, Vec2)> {
        let lit = |x: i32, y: i32| self.beams.color_at(super::index(Cell { x, y }));
        for away in 2..=FAR {
            for x in [away, -away] {
                let up = match Tile(self.cells.tile(palm.x + x, palm.y)) {
                    Tile::WATER => 0,
                    Tile::ICE => 1,
                    _ => continue,
                };
                let color = lit(palm.x + x, palm.y - up);
                if color != 0 {
                    return Some((color, Vec2::new(f64::from(x * 16), 0.0)));
                }
            }
        }
        for up in 0..5 {
            for x in [0, 1, -1] {
                let color = lit(palm.x + x, palm.y - up);
                if color != 0 {
                    let down = if up > 0 { 15 - up * 16 } else { 0 };
                    return Some((color, Vec2::new(f64::from(x * 16), down.into())));
                }
            }
        }
        None
    }

    fn pounce(&mut self, paw: Vec2) {
        let is_quiet = self.singer.chant.is_silent() && self.singer.piano.is_none();
        let is_near = self.hero.position.distance_to(paw) < HEARD;
        let is_heard = is_quiet && is_near && !self.knock.is_ringing();
        self.singer.is_loud = is_heard && !self.is_choral() && self.singer.glint.sings();
        if self.singer.is_loud {
            let at = paw.offset(self.singer.glint.spot.x(), 0.0);
            self.overhear(at, Sound::BirdSplash, -14.0, 1.3);
        }
    }

    /// Цвет с именем лапа зовёт по имени, а без имени — одной нотой. Роща на это не откликается.
    fn catch_glint(&mut self, paw: Vec2) {
        let (song, color) = (&self.echo.song, self.singer.glint.color);
        let shape = song.shape_of(color);
        let tune = shape.map_or([color].into(), |_| song.tune(color));
        self.singer
            .sing(tune, shape.unwrap_or_default(), paw, false);
        self.jot(Memo::Story(StoryStep::Glint));
        if !core::mem::replace(&mut self.lessons.glint, true) {
            self.recite(GLINT);
        }
    }

    /// Первый лепесток, который ждёт лапа: какого цвета ещё нет за озером.
    pub(super) fn fresh_petals(&self) -> Vec<Item> {
        let song = &self.echo.song;
        let fresh = SCALE
            .into_iter()
            .filter(|&color| song.shape_of(color).is_none());
        fresh.map(petal).collect()
    }
}
