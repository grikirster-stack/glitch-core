//! Рисунок домика: сам он — фон за клетками мира, а очаг, вещи у стены и котики стоят перед ним. Что нарисовать в своём краю,
//! знает [`Scene`] каждого края, а котики у всех общие. Домик по другую сторону котолёта рисуют в зеркале.

use super::{
    far::{beacon_lamp, draw_beacon_bulbs, guest, has_garland},
    Act, FarMail, Pair, Site, Voice, WIDE,
};
use crate::{
    body::TILE,
    campaign::{scenery, sketch::Pen},
    canvas::{Canvas, Rect},
    cat::{self, Gesture, Look, Mood, Outfit, Pose, Stance},
    catalog::Rgba,
    math::{cos, round, sin, Vec2},
    reactions::{draw_face, Face},
    worker,
};
use core::f64::consts::PI;

/// Сваи под полом, который раскопали.
const PILE: Rgba = Rgba::opaque(0x4A3A35);
/// Что занимает домик вокруг своего левого нижнего угла, вместе со свесом крыши, трубами и дымом.
pub(super) const AROUND: Rect = Rect::new(-14.0, -200.0, WIDE as f32 * 16.0 + 28.0, 210.0);
/// Что занимает маяк вокруг своего подножия вместе с лучами: они кружат во все стороны.
const BEACON: Rect = Rect::new(-430.0, -590.0, 860.0, 860.0);
/// Котик повернётся к гостю, который подошёл так близко.
const NOTICE: f64 = 72.0;
/// На столько точек вперёд тянется лапка, которая занята делом. Удар ложкой по трубе идёт столько секунд.
const REACH: f64 = 11.0;
const TAP: f64 = 0.25;
/// Раз в сколько секунд хозяин берётся за своё дело и сколько занят. И раз в сколько вздрагивает тот, кому холодно.
const CHORE: (f64, f64) = (6.5, 2.6);
const SHIVER: (f64, f64) = (4.1, 0.7);

/// Рисунок одного домика: дверь слева, очаг справа. Начало координат — его левый нижний угол на земле.
pub(super) struct Scene {
    /// Стены и крыша за клетками мира.
    pub house: fn(&mut Pen, &Air),
    /// Окна для слоя, который темнота не гасит. Последнее число — как темно вокруг, 0..=1.
    pub windows: fn(&mut Pen, &Air, f64),
    /// Очаг и вещи вокруг него.
    pub porch: fn(&mut Pen, &Air),
    /// Огонь и фонарики перед домиком: их темнота тоже не гасит.
    pub fire: fn(&mut Pen, &Air),
    pub craft: Craft,
    /// Как выглядит первый из двоих, а как второй. `true` — дело хозяев уже доделано. Гостей одевает их собственный край.
    pub dress: fn(Voice, bool) -> (Look, Outfit),
    /// Кому из двоих всё время холодно.
    pub is_cold: Option<Voice>,
}

/// Чем занят один из двоих, пока молчат. Стоит он при этом спиной к двери.
pub(super) struct Craft {
    pub who: Voice,
    /// Вещь в его лапке.
    pub tool: fn(&mut Pen, (f64, f64)),
    /// Занят сам, время от времени. А Тиша стучит ложкой, только когда отвечает.
    pub is_steady: bool,
}

/// Что рисунку домика нужно знать о мире.
pub(super) struct Air {
    /// Часы дыма и огня. С «Меньше глитча» они почти стоят.
    pub age: f64,
    /// Сколько марок висит на почте и какие флажки — под её крышей. И сидят ли на ней гости.
    pub stamps: usize,
    pub far: FarMail,
    pub is_evening: bool,
    /// Сколько дней к хозяевам заглядывали: столько раз прибавилось то, что у них растёт. И всё ли уже готово.
    pub grown: usize,
    pub is_done: bool,
    /// По трубе только что стукнули.
    pub rings: bool,
    /// «Меньше глитча»: огоньки не мигают.
    pub calm: bool,
}

/// Что видно в этом кадре.
#[derive(Clone, Copy)]
pub struct Show {
    pub pair: &'static Pair,
    pub site: Site,
    /// Часы рисунка, секунды: котики дышат, из труб идёт дым.
    pub time: f64,
    /// Чья сейчас реплика, что при ней делают и сколько секунд она уже висит.
    pub line: Option<(Voice, Act, f64)>,
    /// Где котик игрока.
    pub guest: Option<Vec2>,
    /// У очага ли хозяева. Место застроили — они греются внутри.
    pub is_out: bool,
    /// Сколько секунд назад Тиша ударил ложкой по трубе.
    pub rings: Option<f64>,
    /// Сколько марок висит на дощечке почты и какие флажки — под её крышей.
    pub stamps: u8,
    pub far: FarMail,
    /// Вечер друзей: на крыше почты сидят гости из всех краёв.
    pub is_evening: bool,
    /// Где стоит маяк почты: середина его подножия.
    pub beacon: Option<Vec2>,
    /// Сколько дней к хозяевам заглядывали и доделано ли их дело: сварен ли суп, горит ли звезда.
    pub days: u8,
    pub is_done: bool,
    /// «Меньше глитча»: ничего не мелькает и не скачет.
    pub calm: bool,
}

/// Идёт ли сейчас то, что случается раз в `every` секунд и длится `long`.
fn is_time(time: f64, (every, long): (f64, f64)) -> bool {
    time % every < long
}

/// Нарисовать как есть, если `way` — вправо, а если влево — в зеркале.
fn turned(canvas: &mut Canvas, way: i32, draw: impl FnOnce(&mut Canvas)) {
    if way < 0 {
        canvas.mirrored(draw);
    } else {
        draw(canvas);
    }
}

/// Верхняя половина эллипса: шляпка гриба, свод, полог. Первое число — середина основания, а точки идут слева направо.
pub(super) fn dome((x, y): (f64, f64), half: f64, tall: f64) -> [(f64, f64); 17] {
    core::array::from_fn(|i| {
        let angle = PI * i as f64 / 16.0;
        (x - half * cos(angle), y - tall * sin(angle))
    })
}

impl Show {
    fn air(&self) -> Air {
        Air {
            age: self.time * if self.calm { 0.3 } else { 1.0 },
            stamps: self.stamps.into(),
            far: self.far,
            is_evening: self.is_evening,
            grown: self.days.into(),
            is_done: self.is_done,
            rings: self.rings.is_some(),
            calm: self.calm,
        }
    }

    /// Рисовать от двери домика, а если он смотрит в другую сторону — в зеркале.
    fn at_root(&self, canvas: &mut Canvas, draw: impl FnOnce(&mut Pen)) {
        canvas.aside(self.site.root(), |canvas| {
            turned(canvas, self.site.way(), |canvas| draw(&mut Pen(canvas)));
        });
    }

    /// Сам домик. `depths` — на сколько клеток вниз от пола в каждом столбце нет земли: там стоят сваи.
    pub fn draw_house(&self, canvas: &mut Canvas, depths: &[i32]) {
        self.at_root(canvas, |pen| {
            for (column, &depth) in (0..).zip(depths).filter(|(_, depth)| **depth > 0) {
                let x = f64::from(column) * TILE + 5.0;
                pen.rect((x, 0.0, 6.0, f64::from(depth) * TILE), PILE);
            }
            (self.pair.scene.house)(pen, &self.air());
        });
    }

    /// Виден ли в кадре маяк или хотя бы его луч.
    pub fn has_beacon(&self, frame: Rect) -> bool {
        self.beacon
            .is_some_and(|at| BEACON.moved(at).intersects(frame))
    }

    /// Маяк: он стоит за клетками мира, рядом с почтой.
    pub fn draw_beacon(&self, canvas: &mut Canvas) {
        if let Some(at) = self.beacon {
            canvas.aside(at, scenery::draw_beacon);
        }
    }

    /// Его лампа, лучи и гирлянда для слоя, который темнота не гасит.
    pub fn draw_beacon_light(&self, canvas: &mut Canvas, dark: f64) {
        let Some(at) = self.beacon else { return };
        let (age, has_garland) = (self.air().age, has_garland(self.far));
        let lamp = beacon_lamp(has_garland, age, self.calm);
        canvas.aside(at, |canvas| {
            scenery::draw_beacon_light(canvas, age, lamp, dark);
            if has_garland {
                draw_beacon_bulbs(&mut Pen(canvas), age);
            }
        });
    }

    /// Его окна для слоя, который темнота не гасит. `dark` — как темно вокруг, 0..=1.
    pub fn draw_windows(&self, canvas: &mut Canvas, dark: f64) {
        self.at_root(canvas, |pen| {
            (self.pair.scene.windows)(pen, &self.air(), dark)
        });
    }

    /// Огонь в очаге и фонарики, тоже для него.
    pub fn draw_fire(&self, canvas: &mut Canvas) {
        self.at_root(canvas, |pen| (self.pair.scene.fire)(pen, &self.air()));
    }

    /// Гости на крыше, в вечер друзей. Там светло, как на сцене: темнота их не гасит.
    pub fn draw_guests(&self, canvas: &mut Canvas) {
        if self.is_evening {
            Voice::guests().for_each(|who| self.guest(canvas, who));
        }
    }

    /// Очаг, вещи вокруг и оба котика.
    pub fn draw(&self, canvas: &mut Canvas) {
        self.at_root(canvas, |pen| (self.pair.scene.porch)(pen, &self.air()));
        if self.is_out {
            for who in Voice::BOTH {
                self.cat(canvas, who);
            }
        }
    }

    /// Сколько идёт удар ложкой. `None` — ложка в лапке.
    fn tap(&self) -> Option<f64> {
        self.rings.filter(|&age| age < TAP)
    }

    /// Занят ли этот котик своим делом. Реплику он говорит, отложив его.
    fn is_busy(&self, who: Voice, act: Option<Act>) -> bool {
        let craft = &self.pair.scene.craft;
        let works = act == Some(Act::Works);
        let itself = if craft.is_steady {
            act.is_none() && is_time(self.time, CHORE)
        } else {
            self.tap().is_some()
        };
        craft.who == who && (works || itself)
    }

    /// Докуда от середины тела тянется занятая лапка: ложкой бьют коротко, а мешают и красят по чуть-чуть.
    fn paw(&self, torso: f64) -> Vec2 {
        if !self.pair.scene.craft.is_steady {
            let back = if self.tap().is_some() { 0.0 } else { 3.0 };
            return Vec2::new(REACH - back, torso - 1.0);
        }
        let turn = if self.calm { 0.0 } else { self.time * 5.0 };
        let (x, y) = (round(1.6 * cos(turn)), round(1.2 * sin(turn)));
        Vec2::new(REACH - 2.0 + f64::from(x), torso + f64::from(y))
    }

    /// Гость на крыше сидит и слушает того, кто говорит. Молчат все — смотрит на звёзды в свою сторону.
    fn guest(&self, canvas: &mut Canvas, who: Voice) {
        let Voice::Guest(number) = who else { return };
        let Some((home, voice)) = guest(number) else {
            return;
        };
        let role = self.line.filter(|(speaker, ..)| *speaker == who);
        let (act, age) = role.map_or((Act::Talks, 0.0), |(_, act, age)| (act, age));
        let (is_role, phase) = (role.is_some(), f64::from(number) * 1.7);
        let seat = self.site.seat(who);
        let speaker = self.line.filter(|_| !is_role);
        let sees = speaker.map(|(speaker, ..)| self.site.seat(speaker).x);
        let facing = match sees {
            Some(x) if x > seat.x => 1,
            Some(_) => -1,
            None if number % 2 == 0 => 1,
            None => -1,
        };
        let hop = match act {
            Act::Cheers if is_role && !self.calm && age < 1.1 => 3.0 * sin(PI * age / 0.36).abs(),
            _ => 0.0,
        };
        let pose = Pose {
            facing,
            walk: 0.0,
            breath: if self.calm { 0.0 } else { self.time + phase },
            speed: 0.0,
            air: false,
            work: false,
            crouch: false,
            stance: Stance::Sit,
        };
        let gesture = match act {
            Act::Cheers if is_role && age < 1.6 => {
                Gesture::Cheer(if hop > 1.5 { 1.0 } else { 0.0 })
            }
            Act::Gasps if is_role && age < 1.4 => Gesture::Gasp,
            _ => Gesture::None,
        };
        let face = self.face(role, phase);
        let (look, outfit) = (home.scene.dress)(voice, false);
        canvas.aside(seat.offset(0.0, -f64::from(round(hop))), |canvas| {
            let mood = Mood::default();
            cat::draw_clothed(canvas, look, &pose, &mood, &outfit, (None, None), gesture);
            if let Some(face) = face {
                draw_face(canvas, face, &pose, look.fur(), false);
            }
        });
    }

    /// Мордочка того, чья сейчас реплика, а кто молчит, тот моргает.
    fn face(&self, role: Option<(Voice, Act, f64)>, phase: f64) -> Option<Face> {
        let speaks = |age: f64| !self.calm && age < 2.2 && (age * 6.0) as i32 % 2 == 0;
        let blinks = !self.calm && (self.time + phase) % 4.3 < 0.12;
        match role {
            Some((_, Act::Cheers, _)) => Some(Face::Shine),
            Some((_, Act::Gasps, _)) => Some(Face::Wow),
            Some((.., age)) if speaks(age) => Some(Face::Sing),
            _ => blinks.then_some(Face::Blink),
        }
    }

    fn cat(&self, canvas: &mut Canvas, who: Voice) {
        let role = self.line.filter(|(voice, ..)| *voice == who);
        let (act, age) = role.map_or((Act::Talks, 0.0), |(_, act, age)| (act, age));
        let (is_role, is_second) = (role.is_some(), who == Voice::Second);
        let phase = if is_second { 2.1 } else { 0.0 };
        let seat = self.site.seat(who);
        // Стоят лицом друг к другу и к очагу, а гостю кивают. Занятый смотрит на своё дело.
        let way = self.site.way();
        let home = if is_second { -way } else { way };
        let guest = self.guest.filter(|guest| guest.distance_to(seat) < NOTICE);
        let guest = guest.filter(|_| self.line.is_none() || is_role);
        let works = self.is_busy(who, role.map(|_| act));
        let facing = match guest {
            _ if works => way,
            Some(guest) if guest.x > seat.x => 1,
            Some(_) => -1,
            None => home,
        };
        let hop = match act {
            _ if !is_role || self.calm => 0.0,
            Act::Cheers if age < 1.1 => 3.0 * sin(PI * age / 0.36).abs(),
            Act::Gasps if age < 0.2 => 4.0 * sin(PI * age / 0.2),
            _ => 0.0,
        };
        let is_cold = self.pair.scene.is_cold == Some(who) && !self.is_done;
        let is_chilly = is_cold && role.is_none() && is_time(self.time, SHIVER);
        let shivers = !self.calm && (is_chilly || is_role && act == Act::Shivers && age < 1.4);
        let shake = f64::from((self.time * 18.0) as i32 % 2) * f64::from(u8::from(shivers));
        let pose = Pose {
            facing,
            walk: 0.0,
            breath: if self.calm { 0.0 } else { self.time + phase },
            speed: 0.0,
            air: false,
            work: false,
            crouch: false,
            stance: Stance::Free,
        };
        let torso = f64::from(cat::tops(&pose).1);
        let paw = self.paw(torso);
        let gesture = match act {
            _ if works => Gesture::Reach {
                from: Vec2::new(3.0, torso + 1.0),
                to: paw,
            },
            Act::Cheers if is_role && age < 1.6 => {
                Gesture::Cheer(if hop > 1.5 { 1.0 } else { 0.0 })
            }
            Act::Gasps | Act::Shivers if is_role && age < 1.4 => Gesture::Gasp,
            _ => Gesture::None,
        };
        let face = self.face(role, phase);
        let (look, outfit) = (self.pair.scene.dress)(who, self.is_done);
        canvas.aside(seat.offset(shake, 0.0), |canvas| {
            worker::shadow(canvas);
            canvas.aside(Vec2::new(0.0, -f64::from(round(hop))), |canvas| {
                let mood = Mood::default();
                cat::draw_clothed(canvas, look, &pose, &mood, &outfit, (None, None), gesture);
                if let Some(face) = face {
                    draw_face(canvas, face, &pose, look.fur(), false);
                }
                if works {
                    turned(canvas, way, |canvas| {
                        (self.pair.scene.craft.tool)(&mut Pen(canvas), (paw.x(), paw.y()));
                    });
                }
            });
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        lodge::{pair, GROWS, MAIL, WALLS},
        terrain::Biome,
        worldgen::Cell,
    };

    fn show(land: Biome, line: Option<(Voice, Act, f64)>) -> Show {
        Show {
            pair: pair(land).expect("здесь живут"),
            site: Site {
                corner: Cell { x: 40, y: 20 },
                flips: false,
            },
            time: 3.0,
            line,
            guest: None,
            is_out: true,
            rings: None,
            stamps: MAIL.len() as u8,
            far: FarMail::default(),
            is_evening: false,
            beacon: None,
            days: GROWS,
            is_done: false,
            calm: false,
        }
    }

    fn lands() -> impl Iterator<Item = Biome> {
        Biome::ALL.into_iter().filter(|&land| pair(land).is_some())
    }

    fn drawn(show: &Show) -> usize {
        let mut canvas = Canvas::default();
        show.draw(&mut canvas);
        canvas.list.len()
    }

    /// Застроили место у очага — котиков не видно, а он горит. Котик занят — видно, чем.
    #[test]
    fn the_porch_shows_who_is_there() {
        for land in lands() {
            let calm = Show {
                time: 4.0,
                ..show(land, None)
            };
            let inside = Show {
                is_out: false,
                ..calm
            };
            let busy = Show {
                line: Some((calm.pair.scene.craft.who, Act::Works, 3.0)),
                ..calm
            };
            assert!(
                drawn(&inside) > 5 && drawn(&inside) < drawn(&calm),
                "{land:?}"
            );
            assert!(drawn(&busy) > drawn(&calm), "{land:?}");
        }
    }

    /// День за днём у домика прибавляется то, что растёт, а на почте — марки. А когда дело доделано, это видно.
    #[test]
    fn something_grows_every_day() {
        let all = |show: &Show| {
            let mut canvas = Canvas::default();
            show.draw_house(&mut canvas, &[0; WIDE as usize]);
            show.draw_windows(&mut canvas, 1.0);
            show.draw(&mut canvas);
            show.draw_fire(&mut canvas);
            canvas.list
        };
        for land in lands() {
            let (now, is_post) = (show(land, None), land == Biome::Snow);
            let most = if is_post { now.stamps } else { GROWS };
            let after = |count: u8| {
                let show = if is_post {
                    Show {
                        stamps: count,
                        ..now
                    }
                } else {
                    Show { days: count, ..now }
                };
                all(&show).len()
            };
            for count in 0..most {
                assert!(after(count + 1) > after(count), "{land:?}: {count}");
            }
            let done = Show {
                is_done: true,
                ..now
            };
            assert_eq!(all(&done) == all(&now), is_post, "{land:?}");
        }
    }

    #[test]
    fn a_dome_goes_from_left_to_right() {
        let arch = dome((10.0, 0.0), 5.0, 3.0);
        assert!(arch.windows(2).all(|pair| pair[0].0 < pair[1].0));
        assert!((arch[0].0 - 5.0).abs() < 1e-9 && (arch[8].1 + 3.0).abs() < 1e-9);
    }

    /// В вечер друзей над крышей видно всех гостей, а тот, кто говорит, поднимает лапки.
    #[test]
    fn the_guests_sit_on_the_roof() {
        let quiet = show(Biome::Snow, None);
        let evening = Show {
            is_evening: true,
            ..quiet
        };
        let cheers = Show {
            line: Some((Voice::Guest(7), Act::Cheers, 0.1)),
            ..evening
        };
        let drawn = |show: &Show| {
            let mut canvas = Canvas::default();
            show.draw_guests(&mut canvas);
            canvas.list
        };
        assert!(drawn(&quiet).is_empty());
        assert!(drawn(&evening).len() > 12 * 5);
        assert!(drawn(&cheers) != drawn(&evening));
        let eaves = evening.site.root().y - 72.0;
        let mut guests = drawn(&evening).into_iter();
        assert!(guests.all(|draw| draw.bounds().y < eaves), "все на крыше");
    }

    /// Маяк светит и днём, и ночью, а с гирляндой меняет цвет. И весь он, с лучами, в своей рамке.
    #[test]
    fn the_beacon_wears_the_garland() {
        let at = Vec2::new(900.0, 400.0);
        let usual = Show {
            beacon: Some(at),
            ..show(Biome::Snow, None)
        };
        let lit = |show: &Show| {
            let mut canvas = Canvas::default();
            show.draw_beacon(&mut canvas);
            show.draw_beacon_light(&mut canvas, 1.0);
            canvas.list
        };
        let festive = Show {
            far: FarMail::read(-1),
            ..usual
        };
        assert!(lit(&festive).len() > lit(&usual).len() + 30);
        let lamp = |time: f64, calm: bool| {
            let show = Show {
                time,
                calm,
                ..festive
            };
            beacon_lamp(has_garland(show.far), show.air().age, calm)
        };
        assert!(lamp(0.5, false) != lamp(2.5, false) && lamp(2.5, false) != lamp(4.5, false));
        assert!(lamp(0.5, true) == lamp(9.5, true), "«Меньше глитча»");
        for time in 0..12 {
            let show = Show {
                time: f64::from(time),
                ..festive
            };
            let frame = BEACON.moved(at);
            for draw in &lit(&show) {
                assert!(frame.encloses(draw.bounds()), "{draw:?}");
            }
        }
        let none = show(Biome::Forest, None);
        assert!(lit(&none).is_empty() && !none.has_beacon(BEACON.moved(at)));
    }

    /// Домик помещается в свою рамку: по ней решают, виден ли он.
    #[test]
    fn the_house_fits_its_frame() {
        for land in lands() {
            for (time, flips) in [
                (0.0, false),
                (1.1, true),
                (2.3, false),
                (3.0, true),
                (4.9, false),
            ] {
                let corner = Cell { x: 40, y: 20 };
                let show = Show {
                    time,
                    site: Site { corner, flips },
                    is_done: time > 2.0,
                    far: FarMail::read(-1),
                    is_evening: land == Biome::Snow,
                    ..show(land, Some((Voice::First, Act::Cheers, 0.5)))
                };
                let mut canvas = Canvas::default();
                show.draw_house(&mut canvas, &[0; WIDE as usize]);
                show.draw_windows(&mut canvas, 1.0);
                show.draw(&mut canvas);
                show.draw_fire(&mut canvas);
                show.draw_guests(&mut canvas);
                let frame = show.site.frame();
                for draw in &canvas.list {
                    assert!(frame.encloses(draw.bounds()), "{land:?}: {draw:?}");
                }
            }
        }
        assert!(f64::from(WALLS) * TILE > 72.0);
    }
}
