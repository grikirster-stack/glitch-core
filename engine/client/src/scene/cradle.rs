//! Новый мир котёнка на экране: семеро и котёнок на поляне, цветок на грядке, имена островков, пунктир там, где имени ещё
//! нет, круги от кубиков, облачко и буква E. Рисунок — в [`mur_glitch_core::cradle::art`], правила — в мире, а дачи друзей
//! со звёзд — в [`homes`].
mod homes;
#[cfg(test)]
pub(super) mod tests;

use super::{
    folk::{self, Bubble},
    pages::Said,
    twin::LOW as TWIN_LOW,
    Scene,
};
use crate::text;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    catalog::{Rgba, Tile},
    cradle::{
        art::{self, Figure},
        toy, voice,
    },
    echo::song::{step_of, SYLLABLES},
    math::Vec2,
    world::{Cradle, CradleHour, Deed, Host, Speech},
};

/// Ближе стольких точек видно, как его зовут.
const NAMED: f64 = 64.;
/// Котик на поляне, грядка и облачко за эти рамки не выходят.
const AROUND: Rect = Rect::new(-40., -80., 80., 90.);
const REACH: Rect = Rect::new(-190., -170., 380., 280.);
/// Букв в строке облачка и его низ над лапками: у взрослых над головой ещё огонёк.
const COLUMNS: usize = 26;
const LOW: i32 = -52;
const KITTEN_LOW: i32 = -34;
const FRIEND_LOW: i32 = -36;
/// Слова звёзд висят под травой: на столько точек ниже её края, под именем соседа. А имя звезды — под её огоньком.
const UNDER_GRASS: i32 = 17;
const TALE_COLUMNS: usize = 34;
const UNDER_STAR: f64 = 40.;
/// Низ имени островка — на столько точек выше его камня, а рядом с котёнком — ещё выше.
const TITLE: i32 = -22;
const EARS: f64 = 14.;
/// Цвет имени, которое уже носит другое место.
const ELSEWHERE: Rgba = Rgba::opaque(0xffb48a);

/// Имя над камнем.
fn draw_title(sketch: &mut Canvas, at: Vec2, title: &str, ink: Rgba) {
    sketch.move_to(at);
    let wide = text::width(title, 1);
    let area = Rect::new(
        (-wide / 2 - 3) as f32,
        (TITLE - 2) as f32,
        (wide + 5) as f32,
        11.,
    );
    sketch.rect(area, folk::DARK.alpha(0.6));
    text::write(sketch, (-wide / 2, TITLE), title, ink);
    sketch.move_to(Vec2::default());
}

impl Scene {
    fn cradle(&self) -> Option<&Cradle> {
        let is_seen = !self.world.hero.indoors;
        self.world.cradle.as_ref().filter(|_| is_seen)
    }

    /// Кто стоит в кадре и где.
    fn hosts_in(&self, frame: Rect, around: Rect) -> impl Iterator<Item = (Host, Vec2)> + '_ {
        let hosts = Host::cats().map(|who| (who, self.world.host_place(who)));
        hosts.filter(move |(_, at)| around.moved(*at).intersects(frame))
    }

    /// Подарил ли он уже свой кубик этому котику.
    fn holds_gift(&self, seat: u8) -> bool {
        self.world.bag.count_of(toy(seat.into())) == 0
    }

    /// Как он сейчас стоит и сколько секунд говорит.
    fn host_figure(&self, cradle: &Cradle, who: Host, at: Vec2) -> (Figure, Option<f64>) {
        let speech = cradle.speech().filter(|(other, _)| *other == who);
        let age = speech.map(|(_, speech)| speech.age);
        // Котёнок подпевает музыке.
        let sings = who == Host::Kitten && !self.less_glitch && self.music.voice().1 > 0.5;
        let show = Figure {
            facing: if self.world.hero.position.x >= at.x {
                1
            } else {
                -1
            },
            speaks: sings || age.is_some_and(|age| age < 1.6),
            // Во сне он бормочет, не открывая глаз.
            sleeps: who == Host::Kitten
                && cradle.is_kitten_asleep()
                && (age.is_none() || self.world.twin().is_some()),
            time: cradle.time,
            is_calm: self.less_glitch,
        };
        (show, age)
    }

    /// Вечером цветок, котёнок, огоньки семёрки и дачи светятся: темнота их не гасит.
    pub(super) fn draw_cradle_lights(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(cradle) = self.cradle().filter(|cradle| cradle.is_dark()) else {
            return;
        };
        for (who, at) in self.hosts_in(frame, AROUND) {
            let (show, _) = self.host_figure(cradle, who, at);
            sketch.move_to(at);
            match who {
                Host::Seat(seat) if self.holds_gift(seat) => {}
                Host::Seat(seat) => art::draw_member_light(sketch, seat.into(), show),
                _ => {
                    art::draw_kitten(sketch, show);
                    if show.sleeps {
                        art::draw_snore(sketch, show.time, show.is_calm);
                    }
                }
            }
        }
        self.draw_flower(sketch, cradle, frame);
        self.draw_lit_homes(sketch, cradle, frame);
        sketch.move_to(Vec2::default());
        self.world.draw_tale(sketch, self.less_glitch);
    }

    /// Облачко звезды, которая рассказывает сказку на ночь: слева от слов — их сцена. А под огоньком — как её зовут.
    pub(super) fn draw_tale_speech(&self, sketch: &mut Canvas, frame: Rect) {
        let Some((at, bubble, room)) = self.tale_bubble(frame) else {
            return;
        };
        sketch.move_to(at);
        bubble.draw(sketch, at, room);
        if let Some(((_, star, _), name)) = self.world.tale_speech().zip(self.world.tale_teller()) {
            let name = name.title();
            let name = self.lang.song(&name).unwrap_or(name);
            sketch.move_to(star.offset(0., UNDER_STAR));
            folk::draw_name(sketch, &self.lang.shout(&name));
        }
        sketch.move_to(Vec2::default());
    }

    /// Звёзды занимают всё небо над поляной, поэтому слова их — под травой, где пусто.
    pub(super) fn tale_bubble(&self, frame: Rect) -> Option<Said> {
        let (.., speech) = self.world.tale_speech()?;
        let at = self.world.tale_foot();
        if !REACH.moved(at).intersects(frame) {
            return None;
        }
        Some((at, self.star_bubble(&speech), frame))
    }

    fn star_bubble(&self, speech: &Speech) -> Bubble {
        let mut bubble = self.line_bubble(speech, TALE_COLUMNS, UNDER_GRASS);
        bubble.hang();
        bubble
    }

    fn draw_flower(&self, sketch: &mut Canvas, cradle: &Cradle, frame: Rect) {
        let bed = self.world.host_place(Host::Flower);
        if AROUND.moved(bed).intersects(frame) {
            sketch.move_to(bed);
            art::draw_flower(sketch, self.world.echo.song.gift, self.cradle_sings(cradle));
        }
    }

    /// Поляна: она стоит перед блоками, как жители.
    pub(super) fn draw_cradle(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(cradle) = self.cradle() else {
            return;
        };
        let world = &self.world;
        let hero = world.hero.position;
        for (who, at) in self.hosts_in(frame, AROUND) {
            let (show, age) = self.host_figure(cradle, who, at);
            sketch.move_to(at);
            match who {
                Host::Seat(seat) => {
                    let holds = self.holds_gift(seat);
                    art::draw_member(sketch, world.home, seat.into(), holds, show);
                    let is_near = hero.distance_to(at) < NAMED;
                    if let Some(name) = self.host_name(seat).filter(|_| is_near && age.is_none()) {
                        // Огонёк над головой остаётся виден: имя — ниже лапок, а встала там буква E — ещё ниже.
                        let is_aimed = self
                            .world
                            .host_at_hand()
                            .is_some_and(|(near, _)| near == who);
                        sketch.move_to(at.offset(0., if is_aimed { 50. } else { 38. }));
                        folk::draw_name(sketch, &name);
                    }
                }
                _ => art::draw_kitten(sketch, show),
            }
        }
        self.draw_settlers(sketch, cradle, frame);
        self.draw_flower(sketch, cradle, frame);
        sketch.move_to(Vec2::default());
    }

    /// Каким голосом поёт поляна, а молчит она — каким поёт музыка.
    fn cradle_sings(&self, cradle: &Cradle) -> (u8, f64) {
        let own = cradle.sings();
        if own.1 > 0. {
            own
        } else {
            self.music.voice()
        }
    }

    /// Позывной того из семёрки, кто тут стоит.
    fn host_name(&self, seat: u8) -> Option<String> {
        let (_, name) = self.world.answer_author(seat.into())?;
        Some(self.lang.shout(self.lang.text(name)))
    }

    /// Островки: имя над камнем, а без имени — пунктир. Круги кубиков и искры — поверх.
    pub(super) fn draw_isles(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(cradle) = self.cradle() else {
            return;
        };
        let (world, is_calm) = (&self.world, self.less_glitch);
        let growing = cradle.growing();
        let isles = world.land.isles.iter().zip(cradle.places()).enumerate();
        for (i, (isle, place)) in isles {
            if !isle.frame().intersects(frame) {
                continue;
            }
            // У своего рисунка стоит котёнок: имя — выше его ушек.
            let above = if place.model.is_own() { -EARS } else { 0. };
            let plate = isle.plate_top().offset(0., above);
            if place.is_nameless() {
                art::draw_outline(sketch, isle, cradle.time, is_calm);
                let is_free = |cell: &mur_glitch_core::worldgen::Cell| {
                    voice(Tile(world.cells.tile(cell.x, cell.y))).is_none()
                };
                for (n, slot) in isle.slots().into_iter().enumerate() {
                    if is_free(&slot) {
                        art::draw_slot(sketch, slot, n < 2, cradle.time, is_calm);
                    }
                }
                // Такое имя уже есть: чьё оно и в какой стороне.
                let taken = cradle.refused().filter(|(isle, _)| *isle == i);
                if let Some((_, other)) = taken {
                    let is_right = world.land.isles[other].cell.x > isle.cell.x;
                    let name = cradle.places()[other].title();
                    let name = self.lang.shown(&name);
                    let title = if is_right {
                        format!("{name} →")
                    } else {
                        format!("← {name}")
                    };
                    draw_title(sketch, plate, &title, ELSEWHERE);
                }
                continue;
            }
            if let Some((_, row)) = growing.filter(|(other, _)| *other == i) {
                art::draw_growth(sketch, isle, row, &place.notes, cradle.time);
            }
            let title = self.lang.shown(&place.title()).into_owned();
            draw_title(sketch, plate, &title, folk::CREAM);
        }
        self.draw_homes(sketch, cradle, frame);
        for ring in &cradle.rings {
            art::draw_ring(sketch, ring);
        }
    }

    pub(super) fn draw_cradle_speech(&self, sketch: &mut Canvas, frame: Rect) {
        if let Some((at, bubble, room)) = self.host_bubble(frame) {
            sketch.move_to(at);
            bubble.draw(sketch, at, room);
            sketch.move_to(Vec2::default());
        }
    }

    pub(super) fn host_bubble(&self, frame: Rect) -> Option<Said> {
        let (who, speech) = self.cradle().and_then(Cradle::speech)?;
        let at = self.world.host_place(who);
        if !REACH.moved(at).intersects(frame) {
            return None;
        }
        let low = match who {
            Host::Kitten => KITTEN_LOW,
            Host::Friend(_) => FRIEND_LOW,
            Host::Twin => TWIN_LOW,
            _ => LOW,
        };
        let bubble = self.bubble(&speech, COLUMNS, low);
        let wide = bubble.place(at, frame).w;
        let aside = self.beside_dashes(who, frame);
        let room = aside.filter(|room| room.w >= wide).unwrap_or(frame);
        Some(self.unveiled((at, bubble, room)))
    }

    /// Буква E встаёт у него под лапками.
    pub(super) fn host_aimed(&self) -> Option<Vec2> {
        let is_his = self.target()?.deed == Deed::Host;
        let (_, at) = self.world.host_at_hand().filter(|_| is_his)?;
        Some(at)
    }

    /// Плашка: что сделает клавиша E.
    pub(super) fn host_words(&self) -> Option<String> {
        if self.target()?.deed != Deed::Host {
            return None;
        }
        let words = match self.world.host_at_hand()? {
            (Host::Flower, _) => match self.cradle().and_then(Cradle::next_hour) {
                Some(CradleHour::Evening) => "E - спеть на ночь",
                Some(CradleHour::Morning) => "E - позвать утро",
                None => "E - послушать",
            },
            (Host::Kitten, _) if self.cradle()?.tells_tale() => "E - дальше",
            (Host::Kitten, _) if self.cradle()?.offers_tale() => "E - попросить сказку",
            (Host::Twin, _) if self.cradle()?.twin_asks().is_some() => {
                // В лапе поющий кубик — его двойнику и отдадут.
                let Some(voice) = self.world.held_voice() else {
                    return Some("E - поговорить".into());
                };
                let syllable = self.lang.text(SYLLABLES[step_of(voice)?]);
                return Some(
                    self.lang
                        .fill("E - дать слог «{слог}»", &[("слог", syllable)]),
                );
            }
            _ if self.world.holds_gift() => "E - познакомиться",
            _ => "E - поговорить",
        };
        Some(words.into())
    }
}
