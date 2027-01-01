//! Рисунок почты: дом — фон за клетками мира, а печка, труба и котики стоят перед ним.

use super::{
    look,
    mail::{draw_board, draw_postbox},
    Act, Site, Voice, WIDE,
};
use crate::{
    campaign::{props, scenery},
    canvas::{Canvas, Rect},
    cat::{self, Gesture, Mood, Outfit, Pose, Stance},
    catalog::Rgba,
    math::{round, sin, Vec2},
    reactions::{draw_face, Face},
    terrain::Biome,
    worker,
};
use core::f64::consts::PI;

const C: f64 = 16.0;
/// Сваи под полом, который раскопали.
const PILE: Rgba = Rgba::opaque(0x4A3A35);
const SPOON: Rgba = Rgba::opaque(0xC8CED8);
/// Что занимает почта вокруг своего левого нижнего угла, вместе со свесом крыши, трубами и дымом.
pub const AROUND: Rect = Rect::new(-14.0, -180.0, WIDE as f32 * 16.0 + 28.0, 190.0);
/// Котик повернётся к гостю, который подошёл так близко.
const NOTICE: f64 = 72.0;
/// Тиша бьёт ложкой по трубе: на столько точек вправо тянется лапка и столько секунд идёт удар.
const REACH: f64 = 11.0;
const TAP: f64 = 0.25;

/// Что видно в этом кадре.
#[derive(Clone, Copy, Debug)]
pub struct Show {
    pub site: Site,
    /// Часы рисунка, секунды: котики дышат, из труб идёт дым.
    pub time: f64,
    /// Чья сейчас реплика, что при ней делают и сколько секунд она уже висит.
    pub line: Option<(Voice, Act, f64)>,
    /// Где котик игрока.
    pub guest: Option<Vec2>,
    /// У печки ли Ива с Тишей. Место застроили — они греются внутри.
    pub is_out: bool,
    /// Сколько секунд назад Тиша ударил ложкой по трубе.
    pub rings: Option<f64>,
    /// Сколько марок висит на дощечке.
    pub stamps: u8,
    /// «Меньше глитча»: ничего не мелькает и не скачет.
    pub calm: bool,
}

impl Show {
    /// Дом. `depths` — на сколько клеток вниз от пола в каждом столбце нет земли: там стоят сваи.
    pub fn draw_house(&self, canvas: &mut Canvas, depths: &[i32]) {
        canvas.aside(self.site.root(), |canvas| {
            for (column, &depth) in (0..).zip(depths).filter(|(_, depth)| **depth > 0) {
                let x = f64::from(column) * C + 5.0;
                let pile = Rect::new(x as f32, 0.0, 6.0, (f64::from(depth) * C) as f32);
                canvas.rect(pile, PILE);
            }
            scenery::draw_post(canvas, f64::from(WIDE) * C, self.drift());
            draw_board(canvas, self.stamps.into());
        });
    }

    /// Окна дома для слоя, который темнота не гасит. `dark` — как темно вокруг, 0..=1.
    pub fn draw_windows(&self, canvas: &mut Canvas, dark: f64) {
        canvas.aside(self.site.root(), |canvas| {
            scenery::draw_post_windows(canvas, f64::from(WIDE) * C, dark);
        });
    }

    /// Огонь в печке, тоже для него.
    pub fn draw_fire(&self, canvas: &mut Canvas) {
        canvas.aside(self.site.stove(), |canvas| {
            props::draw_fire(canvas, self.drift());
        });
    }

    /// Почтовый ящик, печка, труба и оба котика.
    pub fn draw(&self, canvas: &mut Canvas) {
        let rings = self.rings.is_some();
        canvas.aside(self.site.postbox(), draw_postbox);
        canvas.aside(self.site.pipe(), |canvas| props::draw_pipe(canvas, rings));
        canvas.aside(self.site.stove(), |canvas| {
            props::draw_stove(canvas, self.drift())
        });
        if self.is_out {
            self.cat(canvas, Voice::Iva);
            self.cat(canvas, Voice::Tisha);
        }
    }

    /// Часы дыма и огня. С «Меньше глитча» они почти стоят.
    fn drift(&self) -> f64 {
        self.time * if self.calm { 0.3 } else { 1.0 }
    }

    /// Сколько идёт удар ложкой. `None` — ложка в лапке.
    fn tap(&self) -> Option<f64> {
        self.rings.filter(|&age| age < TAP)
    }

    fn cat(&self, canvas: &mut Canvas, who: Voice) {
        let role = self.line.filter(|(voice, ..)| *voice == who);
        let (act, age) = role.map_or((Act::Talks, 0.0), |(_, act, age)| (act, age));
        let (is_role, is_tisha) = (role.is_some(), who == Voice::Tisha);
        let phase = if is_tisha { 2.1 } else { 0.0 };
        let seat = self.site.seat(who);
        // Стоят лицом друг к другу и к печке, а гостю кивают. Когда Тиша стучит, он смотрит на трубу.
        let home = if is_tisha { -1 } else { 1 };
        let guest = self.guest.filter(|guest| guest.distance_to(seat) < NOTICE);
        let guest = guest.filter(|_| self.line.is_none() || is_role);
        let taps = is_tisha && (self.tap().is_some() || is_role && act == Act::Taps);
        let facing = match guest {
            _ if taps => 1,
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
        let paw = Vec2::new(
            REACH - if self.tap().is_some() { 0.0 } else { 3.0 },
            torso - 1.0,
        );
        let gesture = match act {
            _ if taps => Gesture::Reach {
                from: Vec2::new(3.0, torso + 1.0),
                to: paw,
            },
            Act::Cheers if is_role && age < 1.6 => {
                Gesture::Cheer(if hop > 1.5 { 1.0 } else { 0.0 })
            }
            Act::Gasps if is_role && age < 1.4 => Gesture::Gasp,
            _ => Gesture::None,
        };
        let speaks = !self.calm && is_role && age < 2.2 && (age * 6.0) as i32 % 2 == 0;
        let blinks = !self.calm && (self.time + phase) % 4.3 < 0.12;
        let face = match act {
            Act::Cheers if is_role => Some(Face::Shine),
            Act::Gasps if is_role => Some(Face::Wow),
            _ if speaks => Some(Face::Sing),
            _ => blinks.then_some(Face::Blink),
        };
        let look = look(who);
        canvas.aside(seat, |canvas| {
            worker::shadow(canvas);
            canvas.aside(Vec2::new(0.0, -f64::from(round(hop))), |canvas| {
                let (mood, outfit) = (Mood::default(), Outfit::of(Biome::Snow));
                cat::draw_clothed(canvas, look, &pose, &mood, &outfit, (None, None), gesture);
                if let Some(face) = face {
                    draw_face(canvas, face, &pose, look.fur(), false);
                }
                if taps {
                    spoon(canvas, paw);
                }
            });
        });
    }
}

/// Ложка в вытянутой лапке.
fn spoon(canvas: &mut Canvas, paw: Vec2) {
    let (x, y) = (paw.x, paw.y);
    canvas.rect(Rect::new(x, y - 1.0, 5.0, 1.0), SPOON);
    canvas.rect(Rect::new(x + 5.0, y - 2.0, 3.0, 3.0), SPOON);
}

#[cfg(test)]
mod tests {
    use super::{super::WALLS, *};
    use crate::worldgen::Cell;

    fn show(line: Option<(Voice, Act, f64)>) -> Show {
        Show {
            site: Site {
                corner: Cell { x: 40, y: 20 },
            },
            time: 3.0,
            line,
            guest: None,
            is_out: true,
            rings: None,
            stamps: 6,
            calm: false,
        }
    }

    fn drawn(show: &Show) -> usize {
        let mut canvas = Canvas::default();
        show.draw(&mut canvas);
        canvas.list.len()
    }

    /// Застроили место у печки — котиков не видно, а печка горит. Стучит Тиша — видно ложку и дужки по трубе.
    #[test]
    fn the_porch_shows_who_is_there() {
        let calm = show(None);
        let inside = Show {
            is_out: false,
            ..calm
        };
        assert!(drawn(&inside) > 5 && drawn(&inside) < drawn(&calm));
        let taps = Show {
            rings: Some(0.1),
            ..calm
        };
        assert!(drawn(&taps) > drawn(&calm));
    }

    /// Дом помещается в свою рамку: по ней решают, виден ли он.
    #[test]
    fn the_house_fits_its_frame() {
        let show = show(Some((Voice::Iva, Act::Cheers, 0.5)));
        let mut canvas = Canvas::default();
        show.draw_house(&mut canvas, &[0; WIDE as usize]);
        show.draw_windows(&mut canvas, 1.0);
        show.draw(&mut canvas);
        show.draw_fire(&mut canvas);
        let frame = AROUND.moved(show.site.root());
        for draw in &canvas.list {
            let place = draw.bounds();
            let is_inside = frame.contains(place.x, place.y)
                && frame.contains(place.x + place.w, place.y + place.h);
            assert!(is_inside, "{draw:?}");
        }
        assert!(f64::from(WALLS) * C > 72.0);
    }
}
