//! Окно станции главы: слова, прибор и его кнопки (scripts/campaign/flight_desk.gd). Прибор рисует
//! engine/src/campaign/picture.rs, а что выйдет из нажатия, решает engine/src/world/mission.rs. Разговор и прибор с одной
//! кнопкой — это полоса внизу кадра: мир над ней видно, а кнопку нажимает та же E.
#[cfg(test)]
mod tests;

use super::{
    draw::{CELL, DIM, EDGE, PAPER, TEXT, TITLE},
    press,
    steer::nearest,
    Area, Scene,
};
use crate::{
    render::Canvas,
    scene::{
        folk::pose,
        light::{Light, Material},
    },
    screen::{Device as Hand, STAGE},
    text::{self, wrap},
    title::{self, MINT, PLAY_FILL},
};
use mur_glitch_core::{
    campaign::{
        chart::{self, Walk},
        picture::{Label, Picture},
        poke, Device, Dial, Hands,
    },
    canvas,
    cat::{self, Mood, Outfit},
    catalog::{Item, Rgba},
    math::Vec2,
    world::{look_of, name_of, Command, Mission, Stop, STEP},
};
use std::collections::VecDeque;

/// Отойти от станции можно на столько пикселей, дальше окно закрывается.
const AWAY: f64 = 64.;
/// Ответ прибора не длиннее стольких строк.
const ANSWER: usize = 2;
/// Строки ставят не ближе стольких точек к рисунку, а кнопки — друг к другу.
const GAP: i32 = 4;
/// Во сколько раз котик на портрете крупнее себя и на сколько своих точек его середина ниже верха рамки.
const FACE: (f64, f64) = (5., 24.);
/// Столько секунд после открытия полосы E и пробел молчат: их ещё не отпустили, а слов никто не прочёл.
const LISTEN: f64 = 0.4;
/// Кружок по карте шагает раз в столько секунд, чтобы дорогу было видно. Не ответил прибор за столько — дальше не идём.
const PACE: f64 = 0.07;
const PATIENCE: f64 = 1.0;

/// Показания прибора и его ответ.
const READOUT: u32 = 0x99e3d8;
const NOTE: u32 = title::GOLD;
/// Кнопка и главная кнопка: бумага и рамка.
const BUTTON: (u32, u32) = (CELL, EDGE);
const MAIN: (u32, u32) = (PLAY_FILL, MINT);

/// Раскладка в обычном кадре: слева рисунок, справа кнопки, над ними слова.
#[derive(Clone, Copy)]
struct Sheet {
    /// Во сколько раз крупнее буквы.
    big: i32,
    frame: Area,
    /// У разговора его нет: что котик сказал, то услышано, как его ни закончи.
    close: Option<Area>,
    head: (i32, i32),
    /// Левый верхний угол слов и их ширина.
    text: (i32, i32, i32),
    /// Левый край и ширина.
    picture: (i32, i32),
    /// Верх рисунка, если он в полосе: там он стоит рядом со словами, а не под ними.
    beside: Option<i32>,
    buttons: (i32, i32),
    /// Низ у обоих общий, а кнопка не выше стольких точек.
    low: i32,
    tall: i32,
}

/// Окно на весь экран телефона.
const THUMBS: Sheet = Sheet {
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    close: Some(Area(542, 4, 90, 34)),
    head: (10, 14),
    text: (10, 46, 620),
    picture: (8, 304),
    beside: None,
    buttons: (320, 312),
    low: 354,
    tall: 50,
};

/// Окно под мышь.
const DESK: Sheet = Sheet {
    big: 2,
    frame: Area(20, 8, 600, 344),
    close: Some(Area(599, 10, 17, 17)),
    head: (30, 18),
    text: (30, 40, 580),
    picture: (30, 264),
    beside: None,
    buttons: (302, 308),
    low: 332,
    tall: 36,
};

/// Окно, пока оно открыто.
pub(in crate::scene) struct Station {
    stop: Stop,
    sheet: Sheet,
    /// Сколько секунд сюда смотрят.
    age: f64,
    /// Столько строк отдано словам. Пока окно открыто, их не становится меньше или больше: кнопки не
    /// прыгают под пальцем.
    rows: usize,
    sketch: canvas::Canvas,
    labels: Vec<Label>,
    road: Road,
}

/// Кнопки, которые осталось нажать, чтобы вышло то, что тронули на рисунке.
#[derive(Default)]
struct Road {
    buttons: VecDeque<usize>,
    /// Сколько секунд назад нажали прошлую и каким по счёту нажатием прибор тогда менялся.
    age: f64,
    version: Option<u32>,
}

/// Кнопка пульта, рисунок и слова на своих местах.
struct Places {
    picture: Area,
    buttons: Vec<(usize, Area)>,
}

/// Прибор, который водят стрелками: четыре первые кнопки — влево, вверх, вниз и вправо.
fn is_map(device: Device) -> bool {
    matches!(
        device,
        Device::Bearing | Device::Trail | Device::Stow | Device::Scope
    )
}

/// Тёмный ход: по нему ходят только взад и вперёд.
fn is_tunnel(device: Device) -> bool {
    matches!(device, Device::Tunnel | Device::TunnelFar)
}

impl Sheet {
    /// Полоса, где словам отдано столько строк: слева рисунок, справа слова, а под ними кнопка. В разговоре рисунок —
    /// портрет, и имя стоит над словами.
    fn strip(is_talk: bool, rows: usize, phone: bool) -> Self {
        // Пальцу нужны кнопки крупнее, чем мыши. «Закрыть» на телефоне — словом, как в больших окнах.
        let (button, close) = if phone {
            (42, (90, 28))
        } else {
            (28, (17, 17))
        };
        let (big, words, low) = (2, 32, STAGE.size.1 - 12);
        let top = low - (words + rows as i32 * Self::row(big) + GAP + button);
        let (left, wide) = if is_talk { (152, 456) } else { (284, 324) };
        Self {
            big,
            frame: Area(20, top, 600, low + 8 - top),
            close: (!is_talk).then_some(Area(616 - close.0, top + 2, close.0, close.1)),
            head: (if is_talk { left } else { 28 }, top + 10),
            text: (left, top + words, wide),
            picture: (28, if is_talk { 108 } else { 240 }),
            beside: Some(top + if is_talk { 8 } else { words }),
            buttons: if is_talk { (412, 200) } else { (left, wide) },
            low,
            tall: button,
        }
    }

    /// Высота строки таких букв.
    fn row(big: i32) -> i32 {
        7 * big + 4
    }

    fn letters(&self) -> usize {
        text::fit(self.text.2 / self.big)
    }

    fn line(&self) -> i32 {
        Self::row(self.big)
    }

    /// Сколько строк займут эти слова.
    fn count(&self, words: &str) -> usize {
        wrap(words, self.letters()).len()
    }

    /// Куда встают рисунок и `count` кнопок под словами в столько строк.
    fn places(&self, device: Device, rows: usize, count: usize) -> Places {
        let top = self.text.1 + rows as i32 * self.line() + GAP;
        let (left, wide) = self.buttons;
        let room = self.low - top;
        let high = |rows: i32| ((room - GAP * (rows - 1)) / rows).min(self.tall);
        let mut buttons = Vec::new();
        if is_map(device) {
            // Стрелки — как на клавиатуре: «вверх» над тремя остальными. Под ними прочие кнопки.
            let others = count - 4;
            let below = (others as i32 + 1) / 2;
            let (tall, across) = (high(2 + below), (wide - 2 * GAP) / 3);
            let place = |column: i32, row: i32| {
                Area(
                    left + column * (across + GAP),
                    top + row * (tall + GAP),
                    across,
                    tall,
                )
            };
            let arrows = [place(0, 1), place(1, 0), place(1, 1), place(2, 1)];
            buttons.extend(arrows.into_iter().enumerate());
            for i in 0..others as i32 {
                let is_alone = i + 1 == others as i32 && i % 2 == 0;
                let half = (wide - GAP) / 2;
                let x = left + i % 2 * (half + GAP);
                let y = top + (2 + i / 2) * (tall + GAP);
                let wide = if is_alone { wide } else { half };
                buttons.push((4 + i as usize, Area(x, y, wide, tall)));
            }
        } else {
            let tall = high(count as i32);
            let place = |i: usize| Area(left, top + i as i32 * (tall + GAP), wide, tall);
            buttons.extend((0..count).map(|i| (i, place(i))));
        }
        let ((left, wide), over) = (self.picture, self.beside.unwrap_or(top));
        Places {
            picture: Area(left, over, wide, self.low - over),
            buttons,
        }
    }
}

impl Scene {
    /// Раскладка окна у такого прибора, когда словам отдано столько строк.
    fn bench(&self, device: Device, rows: usize) -> Sheet {
        match device.options().len() {
            1 => Sheet::strip(device == Device::Cat, rows, self.phone),
            _ if self.phone => THUMBS,
            _ => DESK,
        }
    }

    fn mission(&self) -> Option<&Mission> {
        self.world.mission.as_ref()
    }

    /// Прибор станции, у которой открыто окно, и что на нём стоит.
    fn dial(&self) -> Option<(Stop, Device, Dial)> {
        let stop = self.station.as_ref()?.stop;
        let mission = self.mission()?;
        let dial = mission.dial(stop).cloned().unwrap_or_default();
        Some((stop, mission.device(stop), dial))
    }

    /// С какой точки кадра вниз его закрыла полоса станции. `None` — её нет.
    pub fn strip_top(&self) -> Option<i32> {
        let sheet = &self.station.as_ref()?.sheet;
        sheet.beside.map(|_| self.shape.stage().1 + sheet.frame.1)
    }

    /// Нажать единственную кнопку полосы: та же E её и открыла.
    pub fn press_strip(&mut self) {
        let is_read = |open: &Station| open.age >= LISTEN;
        if self.station.as_ref().is_some_and(is_read) {
            self.operate(0);
        }
        self.muted = true;
    }

    /// Что котик сказал, то услышано, как бы разговор ни закончили.
    pub(super) fn heed_talk(&mut self) {
        let dial = self.dial();
        if dial.is_some_and(|(_, device, _)| device == Device::Cat) {
            self.operate(0);
        }
    }

    pub(in crate::scene) fn open_station(&mut self, stop: Stop) {
        self.end_touch();
        let Some(mission) = self.mission() else {
            return;
        };
        let device = mission.device(stop);
        let rows = self.station_rows(stop);
        self.station = Some(Station {
            stop,
            sheet: self.bench(device, rows),
            age: 0.,
            rows,
            sketch: canvas::Canvas::default(),
            labels: Vec::new(),
            road: Road::default(),
        });
        self.chirp(1.1);
        if self.device == Hand::Gamepad {
            self.lead_station();
        }
    }

    /// Прошёл шаг мира: котика унесло от станции или друг всё сделал раньше.
    pub(in crate::scene) fn step_station(&mut self) {
        let Some(Station { stop, .. }) = self.station else {
            return;
        };
        let here = self.world.hero.position;
        let place = self.world.stop_place(stop);
        let is_near = place.is_some_and(|at| at.distance_to(here) < AWAY);
        let mission = self.mission().filter(|mission| mission.is_running());
        let is_open = mission.is_some_and(|mission| match stop {
            Stop::Station(station) => mission.is_open(station),
            Stop::Crate => self.world.can_swap_crate(),
            Stop::Sled => true,
        });
        if !is_near || !is_open || self.world.hero.is_dead() {
            self.station = None;
        } else if let Some(station) = &mut self.station {
            station.age += STEP;
            station.road.age += STEP;
            self.follow_road();
        }
    }

    /// Следующая кнопка дороги по рисунку. По сети ответ на прошлую идёт дольше, и её дожидаются.
    fn follow_road(&mut self) {
        let Some(stop) = self.station.as_ref().map(|open| open.stop) else {
            return;
        };
        let version = self.mission().map(|mission| mission.version(stop));
        let Some(Station { road, .. }) = &mut self.station else {
            return;
        };
        if road.version == version {
            if road.age >= PATIENCE {
                road.buttons.clear();
            }
        } else if road.age >= PACE {
            if let Some(button) = road.buttons.pop_front() {
                (road.age, road.version) = (0., version);
                self.press_dial(button);
            }
        }
    }

    /// Слова станции, что видно на приборе и что он ответил.
    fn station_words(&self, stop: Stop, dial: &Dial) -> [String; 3] {
        let Some(mission) = self.mission() else {
            return Default::default();
        };
        let device = mission.device(stop);
        let lang = self.lang;
        let readout = device.readout(&dial.hands);
        // Показания прибор собирает по шаблону: «Питание: горит · Луч «туда»: ?».
        let readout = self.translated(&readout).unwrap_or(readout);
        let note = self
            .translated(&dial.note)
            .unwrap_or_else(|| dial.note.clone());
        let text = mission.text(stop);
        let text = match self.translated(&text) {
            Some(shown) => self.labels().line_in(lang, &text, &shown),
            None => self.labels().line(&text),
        };
        [text, readout, note]
    }

    /// Открытая станция для чтения вслух: какая она и сколько раз её прибор уже менялся.
    pub(in crate::scene) fn station_place(&self) -> Option<(Stop, u32)> {
        let stop = self.station.as_ref()?.stop;
        Some((stop, self.mission()?.version(stop)))
    }

    /// Что на ней сказано и что прибор ответил последним.
    pub(in crate::scene) fn station_told(&self) -> Option<[String; 2]> {
        let (stop, _, dial) = self.dial()?;
        let [text, _, note] = self.station_words(stop, &dial);
        Some([text, note])
    }

    /// Сколько строк отдать словам: столько, чтобы и самый длинный рассказ прибора, и ответ на нажатие
    /// легли, не сдвинув кнопок. Рассказ меняется от первого же нажатия, а на карте — ещё и у флажков.
    fn station_rows(&self, stop: Stop) -> usize {
        let Some(mission) = self.mission() else {
            return 0;
        };
        let device = mission.device(stop);
        let sheet = self.bench(device, 0);
        let dial = mission.dial(stop).cloned().unwrap_or_default();
        let count = |words: &str| match words {
            "" => 0,
            words => sheet.count(words),
        };
        let looked = |flags| Dial {
            hands: Hands::Walk(Walk {
                flags,
                ..chart::initial(device)
            }),
            ..Dial::default()
        };
        let pressed = |button: usize| {
            let mut dial = Dial::default();
            dial.press(device, button);
            dial
        };
        let is_survey = matches!(device, Device::Bearing | Device::Trail);
        let looks = (0..4).filter(|_| is_survey).map(looked);
        let options = device.options().len();
        let dials = [dial.clone()].into_iter().chain((0..options).map(pressed));
        let told = dials
            .chain(looks)
            .map(|dial| count(&self.station_words(stop, &dial)[1]));
        let longest = told.max().unwrap_or(0);
        let answers = options > 1 || matches!(device, Device::Load | Device::Trial);
        let answered = if answers { longest + ANSWER } else { 0 };
        // В полосе рядом со словами стоит рисунок, а он ниже не станет.
        let least = match (sheet.beside, device) {
            (None, _) => 0,
            (_, Device::Cat) => 3,
            _ => 4,
        };
        let said = count(&self.station_words(stop, &dial)[0]) + longest;
        said.max(answered).max(least)
    }

    fn station_places(&self, station: &Station) -> Option<Places> {
        let mission = self.mission()?;
        let count = mission.buttons(station.stop).len();
        let device = mission.device(station.stop);
        Some(station.sheet.places(device, station.rows, count))
    }

    /// Нажать кнопку пульта. Что начали по рисунку, на этом кончилось.
    fn operate(&mut self, button: usize) {
        if let Some(station) = &mut self.station {
            station.road = Road::default();
        }
        self.press_dial(button);
    }

    fn press_dial(&mut self, button: usize) {
        let (Some(station), Some(mission)) = (&self.station, self.mission()) else {
            return;
        };
        let stop = station.stop;
        let (version, stage) = (mission.version(stop), mission.stage);
        if button < mission.buttons(stop).len() {
            self.ask(Command::Operate {
                stop,
                button,
                version,
                stage,
            });
        }
    }

    /// Прибор отозвался. `is_done` — дело сделано, и окно больше не нужно.
    pub(in crate::scene) fn tell_station(&mut self, stop: Stop, is_done: bool) {
        let is_ours = self.station.as_ref().is_some_and(|open| open.stop == stop);
        if is_done {
            self.touched = true;
            self.chirp_at(-8., 1.35);
            self.station.take_if(|_| is_ours);
        } else if is_ours {
            let dial = self.dial();
            let is_refused = dial.is_some_and(|(_, _, dial)| !dial.note.is_empty());
            self.chirp_at(-14., if is_refused { 0.8 } else { 1.15 });
            // Ящик на дороге подвинул друг.
            if let Some(station) = self.station.as_mut().filter(|_| is_refused) {
                station.road.buttons.clear();
            }
        }
    }

    pub(super) fn station_under(&self) -> Option<press::Button> {
        let places = self.station_places(self.station.as_ref()?)?;
        press::button_at(self.cursor(), places.buttons)
    }

    pub(super) fn press_station(&mut self) {
        let at = self.cursor();
        let close = self.station.as_ref().and_then(|open| open.sheet.close);
        if close.is_some_and(|close| close.holds(at)) {
            self.station = None;
            return;
        }
        let places = self
            .station
            .as_ref()
            .and_then(|open| self.station_places(open));
        let Some(Places { picture, buttons }) = places else {
            return;
        };
        let button = buttons.into_iter().find(|(_, area)| area.holds(at));
        if let Some((button, _)) = button {
            self.operate(button);
        } else if picture.holds(at) {
            self.poke_picture(picture, at);
        }
    }

    /// Тронули сам рисунок: он нажмёт кнопки за палец. Полосу, которую открыл тот же палец, сначала читают.
    fn poke_picture(&mut self, Area(x, y, wide, tall): Area, at: (i32, i32)) {
        let is_read = |open: &Station| open.sheet.beside.is_none() || open.age >= LISTEN;
        let is_read = self.station.as_ref().is_some_and(is_read);
        let Some((_, device, dial)) = self.dial().filter(|_| is_read) else {
            return;
        };
        let size = Vec2::new(wide.into(), tall.into());
        let at = Vec2::new((at.0 - x).into(), (at.1 - y).into());
        let buttons = poke::presses(device, &dial.hands, size, at);
        if let Some(station) = self.station.as_mut().filter(|_| !buttons.is_empty()) {
            station.road = Road {
                buttons: buttons.into(),
                age: PACE,
                version: None,
            };
        }
    }

    /// Поставить рамку на первую кнопку. У карты рамки нет: крестовина ведёт по ней самой.
    fn lead_station(&mut self) {
        let Some((_, device, _)) = self.dial() else {
            return;
        };
        let places = self
            .station
            .as_ref()
            .and_then(|open| self.station_places(open));
        let first = if is_tunnel(device) { 2 } else { 0 };
        let button = places.and_then(|places| places.buttons.get(first).copied());
        if let Some((_, area)) = button.filter(|_| !is_map(device)) {
            self.point_to(area);
        }
    }

    /// Стрелки и крестовина: по карте, телескопу и тёмному ходу они ходят сами, а на других пультах
    /// ведут рамку.
    pub(super) fn steer_station(&mut self, way: (i32, i32)) {
        let Some((_, device, _)) = self.dial() else {
            return;
        };
        let arrow = match way {
            (-1, _) => 0,
            (_, -1) => 1,
            (_, 1) => 2,
            _ => 3,
        };
        if is_map(device) {
            return self.operate(arrow);
        }
        if is_tunnel(device) && way.0 != 0 {
            return self.operate(usize::from(way.0 > 0));
        }
        let places = self
            .station
            .as_ref()
            .and_then(|open| self.station_places(open));
        let mut buttons = places.map_or(Vec::new(), |places| places.buttons);
        if is_tunnel(device) {
            buttons.drain(..2); // Их нажимают стрелки.
        }
        let at = self.cursor();
        let now = buttons.iter().find(|(_, area)| area.holds(at)).copied();
        match now.filter(|_| self.window.steered) {
            None => self.lead_station(),
            Some((_, from)) => {
                if let Some((_, area)) = nearest(from, way, buttons) {
                    self.point_to(area);
                }
            }
        }
    }

    /// Нажали Enter или кнопку геймпада. По карте ходят стрелки, а прочие её кнопки нажимают без рамки:
    /// A — главную, X и Y — остальные.
    pub(super) fn press_station_steered(&mut self, second: bool, quick: bool) {
        let Some((_, device, _)) = self.dial() else {
            return;
        };
        let is_only = device.options().len() == 1;
        if is_map(device) {
            let last = device.options().len() - 1;
            self.operate(match (second, quick) {
                (true, _) if last > 5 => 4,
                (_, true) if last > 5 => 5,
                _ => last,
            });
        } else if self.window.steered {
            self.light(Self::press_station);
            self.let_go();
        } else if is_only {
            self.operate(0);
        } else {
            self.lead_station();
            // По тёмному ходу ходят стрелки, рамки при этом нет, и первый же Enter ставит фонарь.
            if is_tunnel(device) {
                self.operate(2);
            }
        }
    }

    /// Значат ли X и Y геймпада своё: у телескопа на них «другой край» и «ближе».
    pub(super) fn is_at_scope(&self) -> bool {
        let dial = self.station.as_ref().and_then(|_| self.dial());
        dial.is_some_and(|(_, device, _)| device == Device::Scope)
    }

    // ---------------------------------------------------------------- РИСУНОК

    /// Готовит рисунок прибора к кадру.
    pub(in crate::scene) fn settle_station(&mut self) {
        let Some((stop, device, dial)) = self.dial() else {
            return;
        };
        let Some(mut station) = self.station.take() else {
            return;
        };
        let places = self.station_places(&station);
        if let (Some(places), Some(mission)) = (places, self.mission()) {
            let Area(_, _, wide, tall) = places.picture;
            let picture = Picture {
                device,
                station: match stop {
                    Stop::Station(station) => Some(station),
                    Stop::Crate | Stop::Sled => None,
                },
                hands: &dial.hands,
                age: station.age,
                braked: mission.braked,
                found: &mission.found,
            };
            let sketch = &mut station.sketch;
            sketch.clear();
            let size = Vec2::new(wide.into(), tall.into());
            let mut guests = picture.draw(sketch, size);
            if device == Device::Cat {
                // Мордочка во всю рамку, а лапки — сколько поместится.
                let (scale, down) = FACE;
                for cat in &mut guests.cats {
                    (cat.at, cat.scale) = (Vec2::new(size.x() * 0.5, down * scale), scale);
                }
            }
            let outfit = Outfit::of(self.world.land.biome);
            for guest in &guests.cats {
                let Some(look) = look_of(guest.station) else {
                    continue;
                };
                let pose = pose(1, 0., station.age);
                sketch.aside(guest.at, |sketch| {
                    sketch.enlarged(guest.scale as f32, |sketch| {
                        cat::draw(sketch, look, &pose, &Mood::default(), &outfit);
                    });
                });
            }
            if guests.is_blank {
                let icon = self.gallery.album.icon(Item::LAMP);
                let whole = canvas::Rect::new(0., 0., icon.width as f32, icon.height as f32);
                let side = size.y().min(48.);
                let at = size * 0.5 - Vec2::new(side, side) * 0.5;
                let to = canvas::Rect::new(at.x, at.y, side as f32, side as f32);
                sketch.region(icon, to, whole, Rgba::WHITE);
            }
            station.labels = guests.labels;
        }
        self.station = Some(station);
    }

    /// Надпись на кнопке. Стрелкам хватит самой стрелки, а у геймпада кнопки подписаны.
    fn station_label(&self, device: Device, button: usize, words: &str) -> String {
        const ARROWS: [&str; 4] = ["←", "↑", "↓", "→"];
        if is_map(device) && button < 4 {
            return ARROWS[button].into();
        }
        if device.options().len() == 1 && self.device != Hand::Touch {
            let words = format!("E - {}", self.lang.text(words));
            return self.labels().line_in(self.lang, "E", &words);
        }
        let last = device.options().len() - 1;
        let pad = match button {
            _ if self.device != Hand::Gamepad || !is_map(device) => "",
            _ if button == last => "A - ",
            4 => "X - ",
            5 => "Y - ",
            _ => "",
        };
        let words = self.lang.text(words).split_whitespace();
        let words = words.collect::<Vec<_>>().join(" ");
        format!("{pad}{words}")
    }

    pub(super) fn draw_station(&self, canvas: &mut Canvas, light: &mut Light, station: &Station) {
        let (Some((stop, device, dial)), Some(mission)) = (self.dial(), self.mission()) else {
            return;
        };
        let Some(places) = self.station_places(station) else {
            return;
        };
        let sheet = station.sheet;
        let (big, line) = (sheet.big, sheet.line());
        let Area(x, y, wide, tall) = sheet.frame;
        title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        let name = match stop {
            Stop::Station(station) if device == Device::Cat => name_of(station),
            _ => None,
        };
        let head = self.lang.text(name.unwrap_or(mission.label(stop)));
        canvas.label(sheet.head.0, sheet.head.1, 2, head, TITLE);
        if let Some(close) = sheet.close {
            let words = self.lang.text(if self.phone { "Закрыть" } else { "×" });
            self.draw_push(canvas, (close, big), words, BUTTON, true);
        }

        let words = self.station_words(stop, &dial);
        let rows = words.each_ref().map(|words| match words.as_str() {
            "" => Vec::new(),
            words => wrap(words, sheet.letters()),
        });
        // Ответ важнее слов станции: их уже прочли.
        let count: usize = rows.iter().map(Vec::len).sum();
        let is_full = count > station.rows && !rows[2].is_empty();
        let (left, mut top, _) = sheet.text;
        for (part, ink) in [(0, TEXT), (1, READOUT), (2, NOTE)] {
            if part == 0 && is_full {
                continue;
            }
            canvas.rows((left, top), big, &rows[part], ink);
            top += rows[part].len() as i32 * line;
        }

        let Area(x, y, wide, tall) = places.picture;
        let mut screen = canvas.part((x, y), (wide, tall));
        screen.play(&station.sketch.list, (0, 0), light, Material::Lit);
        for label in &station.labels {
            let size = (label.tall / 7.).floor().max(1.) as i32;
            let (u, v) = (label.at.x().round() as i32, label.at.y().round() as i32);
            let ink = label.ink;
            let ink = [ink.r, ink.g, ink.b].map(|part| (part * 255.).round() as u32);
            let ink = ink[0] << 16 | ink[1] << 8 | ink[2];
            let words = self.lang.text(label.words);
            let left = u - (text::width(words, size) - size) / 2;
            screen.label(left, v - 7 * size / 2, size, words, ink);
        }
        canvas.border(x - 1, y - 1, wide + 2, tall + 2, EDGE);

        let options = mission.buttons(stop);
        for (button, area) in places.buttons {
            let words = self.station_label(device, button, options[button]);
            // «Начать заново» у ящиков зелёной не бывает: её нажимали, чтобы пойти дальше, а всё вставало как было.
            let is_answer = is_map(device) && device != Device::Stow;
            let is_main = options.len() == 1 || is_answer && button + 1 == options.len();
            let colors = if is_main { MAIN } else { BUTTON };
            let is_arrow = is_map(device) && button < 4;
            let most = if is_arrow { 3 } else { big };
            let fits = |big: &i32| text::width(&words, *big) <= area.2 - 4;
            let size = (1..=most).rev().find(fits);
            let rows = wrap(&words, text::fit((area.2 - 4) / big));
            if size == Some(most) || rows.len() * line as usize > area.3 as usize {
                self.draw_push(canvas, (area, size.unwrap_or(1)), &words, colors, true);
                continue;
            }
            // Длинная надпись крупно встаёт в два ряда.
            self.draw_push(canvas, (area, big), "", colors, true);
            let Area(x, y, wide, tall) = area;
            let top = y + (tall - rows.len() as i32 * line + 4) / 2;
            for (row, words) in (0..).zip(&rows) {
                let place = Area(x, top + row * line, wide, 7 * big);
                canvas.centred(place, big, words, TEXT);
            }
        }
        if !self.phone && sheet.beside.is_none() {
            let way = match self.device {
                Hand::Gamepad if is_map(device) => "Крестовина - идти. B - закрыть",
                Hand::Gamepad => "Крестовина - выбрать. A - нажать. B - закрыть",
                _ => "E или Esc - закрыть",
            };
            let shown = self.lang.text(way);
            let mut way = match self.device {
                Hand::Gamepad => shown.into(),
                _ => self.labels().line_in(self.lang, way, shown),
            };
            if self.device == Hand::Keys && (is_map(device) || is_tunnel(device)) {
                way += self.lang.text(" · Можно стрелками на клавиатуре");
            }
            let Area(x, y, _, tall) = sheet.frame;
            canvas.label(x + 12, y + tall - 13, 1, &way, DIM);
        }
    }
}
