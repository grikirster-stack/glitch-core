//! Сны котика (docs/adr/0039-answer-me.md, семьдесят девятый проход): пока он отдыхает, рядом плывёт облако, а в нём картинка.
//! Что снится, решает мир: [`Dream`]. Слов во сне нет, и на игру он ничем не влияет.
use super::super::{now::Area, Scene};
use crate::render::Canvas;
use mur_glitch_core::{
    campaign::comic::{self, Comic, Note, SIZE, STILL},
    canvas::{self, Rect},
    catalog::Rgba,
    math::Vec2,
    sound::Cue,
    theater::{snapshot, Show, SNAPSHOT},
    world::{Dream, STEP},
};

/// Через столько секунд после того, как котик уснул, ему что-то снится, и сколько длится один сон.
const SETTLES: f64 = 0.5;
const LASTS: f64 = 4.4;
/// За столько секунд облако проявляется и тает.
const GROWS: f64 = 0.35;
/// Во сне всё звучит тише на столько децибел.
const HUSH: f32 = 7.;
/// Облако вокруг картинки шире её на столько точек с каждой стороны, и сколько места ему нужно целиком.
const PUFF: i32 = 14;
const CLOUD: (i32, i32) = (SIZE.0 + 2 * PUFF, SIZE.1 + 2 * PUFF);
/// Клубы: середина каждого от угла картинки и радиус. Картинка ложится поверх, и видно только их края.
const PUFFS: [(f64, f64, f64); 18] = [
    (4., 5., 13.),
    (32., 9., 20.),
    (70., 7., 16.),
    (106., 10., 22.),
    (142., 7., 17.),
    (172., 9., 20.),
    (191., 4., 12.),
    (5., 40., 17.),
    (4., 76., 16.),
    (189., 38., 16.),
    (190., 75., 16.),
    (5., 109., 14.),
    (36., 106., 19.),
    (72., 108., 16.),
    (104., 105., 20.),
    (140., 107., 18.),
    (170., 105., 19.),
    (190., 110., 13.),
];
/// От середины котика до облака и сколько облака выше него: сверху под ним карточка «Сейчас».
const ASIDE: i32 = 30;
const ABOVE: i32 = 92;
/// От середины лежащего котика до клубов и слов над ним.
const CAT: i32 = 14;
const FLUFF: Rgba = Rgba::opaque(0xE9E6FF);
const SHADE: Rgba = Rgba::opaque(0xB9B3E6);
/// Строчка сказки — сцена балаганчика. Она вчетверо крупнее и стоит посередине картинки.
const LARGER: f32 = 4.;

/// Который по счёту сон, что снится и сколько секунд. Меньше нуля — котик только уснул, и облака ещё нет.
#[derive(Default)]
pub(in crate::scene) struct Slumber {
    count: usize,
    dream: Option<Dream>,
    age: f64,
    sleeps: bool,
}

/// Что во сне слышно.
fn notes(dream: Dream) -> &'static [Note] {
    match dream {
        Dream::Page(page) => match comic::page_notes(page) {
            [] => comic::page(0),
            notes => notes,
        },
        Dream::Knock(frame) => comic::notes(Comic::Knock, frame),
        Dream::Tale(..) | Dream::Ahead(_) => comic::page(0),
    }
}

/// Клубы облака: сперва их тень, потом сами. `sway` — насколько они сейчас раздулись.
fn draw_fluff(sketch: &mut canvas::Canvas, sway: f64) {
    for (ink, more) in [(SHADE, 1.5), (FLUFF, 0.)] {
        for (x, y, round) in PUFFS {
            let middle = Vec2::new(x + f64::from(PUFF), y + f64::from(PUFF));
            sketch.disk(middle, round + more + sway, ink);
        }
    }
    let inside = Rect::new(PUFF as f32, PUFF as f32, SIZE.0 as f32, SIZE.1 as f32);
    sketch.rect(inside.grow(3.), FLUFF);
}

/// Скругляет углы картинки: облако мягкое.
fn soften(sketch: &mut canvas::Canvas) {
    let (wide, tall) = (SIZE.0 as f32, SIZE.1 as f32);
    for (long, high) in [(7., 1.), (5., 2.), (3., 3.), (2., 5.), (1., 7.)] {
        for (x, y) in [
            (0., 0.),
            (wide - long, 0.),
            (0., tall - high),
            (wide - long, tall - high),
        ] {
            sketch.rect(Rect::new(x, y, long, high), FLUFF);
        }
    }
}

impl Scene {
    /// Уснул — и скоро что-то приснится. Сны сменяют друг друга, а увидел один и проснулся — в следующий раз приснится
    /// другой.
    pub(super) fn step_dream(&mut self) {
        let hero = &self.world.hero;
        let sleeps = hero.nap.is_some() && !hero.is_dead();
        let fell_asleep = sleeps && !self.slumber.sleeps;
        self.slumber.sleeps = sleeps;
        let Slumber {
            count, dream, age, ..
        } = &mut self.slumber;
        if !sleeps {
            *count += usize::from(dream.take().is_some() && *age > 0.);
            return;
        } else if fell_asleep {
            (*dream, *age) = (self.world.dream(*count), -SETTLES);
        }
        let before = *age;
        *age += STEP;
        if *age >= LASTS {
            *count += 1;
            (*dream, *age) = (self.world.dream(*count), 0.);
        } else if let Some(dream) = *dream {
            let due = notes(dream).iter();
            let due = due.filter(|(at, ..)| (before..*age).contains(at));
            let cues = due.map(|&(_, sound, volume, pitch)| Cue {
                sound,
                at: None,
                volume: volume - HUSH,
                pitch: pitch.into(),
            });
            self.cues.extend(cues);
        }
    }

    /// Где котик в кадре.
    fn sleeper(&self) -> (i32, i32) {
        let at = self.world.hero.position.rounded();
        self.onto((at.x as i32, at.y as i32))
    }

    /// Облако встаёт слева от котика, а не хватило там места — справа. Клубы его за край кадра не выходят.
    fn cloud_area(&self, (wide, tall): (i32, i32)) -> Area {
        let (x, y) = self.sleeper();
        let [west, north, east, south] = self.shape.insets;
        let left = x - ASIDE - CLOUD.0;
        let left = if left > west { left } else { x + ASIDE };
        let fit = |at: i32, low: i32, high: i32| at.min(high).max(low);
        [
            fit(left, west, wide - east - CLOUD.0),
            fit(y - ABOVE, north, tall - south - CLOUD.1),
            CLOUD.0,
            CLOUD.1,
        ]
    }

    /// Угол строк размером `words`. Рядом с облаком они стоят по другую сторону от него, над котиком: внизу лента. А без
    /// снов — посередине, как и раньше.
    pub(super) fn beside_dream(&self, size: (i32, i32), words: (i32, i32)) -> (i32, i32) {
        let usual = ((size.0 - words.0) / 2, size.1 * 36 / 100 - 14);
        if self.slumber.dream.is_none() {
            return usual;
        }
        let (x, y) = self.sleeper();
        let [left, top, wide, tall] = self.cloud_area(size);
        let [west, _, east, _] = self.shape.insets;
        let aside = if left < x {
            left + wide + ASIDE / 4
        } else {
            left - ASIDE / 4 - words.0
        };
        let high = (y - words.1 - CAT - 2).min(top + ABOVE / 3).max(2);
        if aside >= west && aside + words.0 <= size.0 - east {
            (aside, high)
        } else {
            (usual.0, (top + tall + 6).min(size.1 - words.1))
        }
    }

    pub(super) fn draw_cloud(&self, canvas: &mut Canvas) {
        let Slumber { dream, age, .. } = self.slumber;
        let Some(dream) = dream.filter(|_| age > 0.) else {
            return;
        };
        let share = (age / GROWS).min((LASTS - age) / GROWS).clamp(0., 1.);
        let share = (share * 256.) as i32;
        let time = if self.less_glitch { STILL } else { age };
        let [left, top, ..] = self.cloud_area(canvas.size);
        // Клубы поднимаются от головы котика и тянутся к облаку.
        let (x, y) = self.sleeper();
        let head = x + 9 * self.world.hero.facing.signum();
        let edge = if left < x { x - 20 } else { x + 20 };
        for (way, round) in [(0, 2), (1, 3), (2, 4)] {
            let middle = (head + (edge - head) * way / 2, y - CAT - 2 * way);
            let (wide, corner) = (2 * round + 2, (middle.0 - round - 1, middle.1 - round - 1));
            let fits = |at: i32, size: i32| (0..=size - wide).contains(&at);
            if !fits(corner.0, canvas.size.0) || !fits(corner.1, canvas.size.1) {
                continue;
            }
            canvas.faded(corner, (wide, wide), share, |canvas| {
                let mut sketch = canvas::Canvas::default();
                let middle = Vec2::new((round + 1).into(), (round + 1).into());
                sketch.disk(middle, f64::from(round) + 0.8, SHADE);
                sketch.disk(middle, f64::from(round), FLUFF);
                canvas.sketch(&sketch.list);
            });
        }
        canvas.faded((left, top), CLOUD, share, |canvas| {
            let mut sketch = canvas::Canvas::default();
            let sway = if self.less_glitch {
                0.
            } else {
                0.5 * (age * 2.2).sin()
            };
            draw_fluff(&mut sketch, sway);
            canvas.sketch(&sketch.list);
            let mut vision = canvas.part((PUFF, PUFF), SIZE);
            self.draw_vision(&mut vision, dream, time);
            let mut sketch = canvas::Canvas::default();
            soften(&mut sketch);
            vision.sketch(&sketch.list);
        });
    }

    /// Сама картинка сна.
    fn draw_vision(&self, canvas: &mut Canvas, dream: Dream, time: f64) {
        let sewn = self.own_sewn();
        let you = (self.look, Some(sewn.embroidery()));
        let mut sketch = canvas::Canvas::default();
        match dream {
            Dream::Page(page) => {
                comic::draw_large_page(&mut sketch, page, self.world.home, you, time);
            }
            Dream::Knock(frame) => comic::draw(&mut sketch, Comic::Knock, frame, you, time),
            Dream::Tale(round, line) => {
                let (wide, tall) = (SIZE.0 as f32, SIZE.1 as f32);
                sketch.rect(Rect::new(0., 0., wide, tall), FLUFF);
                let left = ((wide - SNAPSHOT.0 * LARGER) / 2.).floor();
                let top = ((tall - SNAPSHOT.1 * LARGER) / 2.).floor();
                sketch.aside(Vec2::new(left.into(), top.into()), |sketch| {
                    let line = (Show::Stars(round), line);
                    snapshot(sketch, line, LARGER, time, self.look.fur());
                });
            }
            Dream::Ahead(token) => {
                let (corner, side) = comic::draw_next(&mut sketch, time);
                canvas.sketch(&sketch.list);
                return self.draw_token(canvas, token, corner, side);
            }
        }
        canvas.sketch(&sketch.list);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::{
            now::{crosses, tests::screens},
            tests::live,
            Trip,
        },
        text,
        tr::Lang,
        worlds, Device,
    };
    use mur_glitch_core::{
        body::center,
        catalog::Machine,
        hero::{Nap, SIZE as CAT_SIZE},
        lore::Page,
        terrain::Biome,
        world::{GameWorld, Picto, Token},
        worldgen::Cell,
    };

    /// Котик, которому ещё долго спать.
    fn asleep(scene: &mut Scene) {
        scene.world.hero.fatigue = 100.;
        scene.world.hero.nap = Some(Nap::Bed);
    }

    /// Облако целиком в кадре, а слова не лежат ни на нём, ни на котике.
    #[test]
    fn a_dream_floats_beside_the_sleeper_and_under_no_words() {
        for mut scene in screens() {
            asleep(&mut scene);
            live(&mut scene, 0.4);
            assert!(scene.slumber.age < 0., "ещё только уснул");
            live(&mut scene, 1.);
            let dream = scene.slumber.dream.expect("что-то снится");
            assert_eq!(Some(dream), scene.world.dream(0));
            let size = scene.shape.size;
            let area = scene.cloud_area(size);
            let [x, y, wide, tall] = area;
            assert!(x >= 0 && y >= 0 && x + wide <= size.0 && y + tall <= size.1);
            let (u, v) = scene.sleeper();
            assert!(!crosses(area, [u - 8, v - 6, 16, 12]), "{area:?} {u} {v}");
            for code in ["ru", "en", "es", "pt", "id", "tr"] {
                scene.lang = Lang::from_code(code);
                let asleep = scene.lang.text("Zzz… котик спит");
                let words = (text::width(asleep, 2).max(190), 30);
                let (left, top) = scene.beside_dream(size, words);
                let lines = [left, top, words.0, words.1];
                assert!(left >= 0 && left + words.0 <= size.0, "{code}: {lines:?}");
                let cat = [u - 16, v - 12, 32, 24];
                let taken = [area, cat].into_iter().chain(scene.panels());
                let over = taken.filter(|&other| crosses(lines, other)).count();
                assert_eq!(over, 0, "{code} {lines:?} {:?}", scene.shape);
            }
            // Облако и правда видно.
            let with = scene.shot();
            scene.slumber.dream = None;
            let without = scene.shot();
            let changed = with.iter().zip(&without).filter(|(a, b)| a != b).count();
            assert!(changed > 20_000, "{changed}");
        }
    }

    /// Проснулся — в следующий раз приснится уже другое. А спит долго — сны сменяют друг друга.
    #[test]
    fn every_nap_brings_a_new_dream() {
        let mut scene = screens().remove(0);
        for number in 0..4 {
            asleep(&mut scene);
            live(&mut scene, 1.);
            assert_eq!(scene.slumber.count, number);
            assert_eq!(scene.slumber.dream, scene.world.dream(number));
            scene.world.hero.nap = None;
            live(&mut scene, 0.1);
            assert!(scene.slumber.dream.is_none());
        }
        asleep(&mut scene);
        live(&mut scene, 1.);
        scene.world.hero.fatigue = 100.;
        live(&mut scene, 4.4);
        assert_eq!(scene.slumber.count, 5);
    }

    /// Во сне слышно то же, что под этой картинкой в журнале, только тише. Ночью его не будит.
    #[test]
    fn dreams_sound_softly() {
        for dream in [
            Dream::Knock(2),
            Dream::Page(Page::Letter { land: 0, part: 0 }),
            Dream::Tale(0, 3),
            Dream::Ahead(Token::Picto(Picto::Bell)),
        ] {
            let mut scene = screens().remove(0);
            asleep(&mut scene);
            live(&mut scene, 0.3);
            scene.slumber.dream = Some(dream);
            scene.slumber.age = 0.;
            let loud = notes(dream);
            assert!(!loud.is_empty(), "{dream:?}");
            let mut heard = Vec::new();
            for _ in 0..200 {
                scene.cues.clear();
                scene.step_dream();
                heard.extend(scene.cues.iter().map(|cue| (cue.sound, cue.volume)));
            }
            let due = loud.iter().filter(|(at, ..)| *at < 200. * STEP);
            let due: Vec<_> = due.map(|note| (note.1, note.2 - HUSH)).collect();
            assert_eq!(heard, due, "{dream:?}");
        }
    }

    /// Сны для глаз человека: `MUR_FRAMES=папка cargo test frames_of_dreams -- --ignored`.
    #[test]
    #[ignore = "пишет кадры на диск для глаз человека"]
    fn frames_of_dreams() {
        let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
        std::fs::create_dir_all(&folder).unwrap();
        for home in [Device::Keys, Device::Touch] {
            let mut trip = Trip::new(&format!("dream-frames-{home:?}"), home);
            let player = worlds::player(&trip.app.profile, home);
            let mut world = GameWorld::new(31337, Biome::Meadow, player);
            world.clock.time = 0.35;
            world.explored.fill(1);
            let camp = world.land.camp;
            let bed = (camp.x + 2..camp.x + 60).find_map(|x| {
                let is_firm = |&y: &i32| world.cells.solid(world.cells.tile(x, y));
                let y = (1..200).find(is_firm)? - 1;
                let bed = Cell { x, y };
                world.build(Machine::CatBed, bed).is_ok().then_some(bed)
            });
            let bed = bed.expect("есть где поставить лежанку");
            let pillow = center((bed.x, bed.y)).offset(0., 7. - CAT_SIZE.y() * 0.5);
            world.hero.teleport(pillow);
            trip.app.start_world(world, None);
            trip.live(0.5);
            asleep(trip.scene());
            trip.live(0.2);
            for (name, dream) in [
                ("1-yard", Dream::Knock(1)),
                ("2-deep", Dream::Knock(2)),
                ("3-letter", Dream::Page(Page::Letter { land: 0, part: 1 })),
                ("4-diary", Dream::Page(Page::Chapter(1))),
                ("5-tale", Dream::Tale(0, 3)),
                ("6-ahead", Dream::Ahead(Token::Picto(Picto::Bell))),
            ] {
                let scene = trip.scene();
                asleep(scene);
                (scene.slumber.dream, scene.slumber.age) = (Some(dream), 1.6);
                let (wide, tall) = trip.app.frame.size;
                let mut pixels = vec![0u32; (wide * tall) as usize];
                trip.app.render(&mut pixels);
                let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("dream-{home:?}-{name}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            }
        }
    }
}
