//! Сверка истории «Кто позвал первым?» со свежей выгрузкой tools/paw_reference.gd: те же дела у озера в том же мире —
//! и звёздочка падает тогда же, лапа ждёт на том же берегу, поёт те же имена и рисуется так же.
#[allow(dead_code)]
#[path = "common/mod.rs"]
mod common;
#[allow(dead_code)]
#[path = "verify_knock.rs"]
mod knock;

use common::Recording;
use knock::{
    now::{self, act, cell, place},
    Chapter, Heard, Knock,
};
use mur_glitch_core::{
    body::center,
    canvas::Canvas,
    echo::{song::Shape, Art},
    godot::Variant,
    math::Vec2,
    sound::Sound,
    terrain::WIDTH,
    world::{Deed, GameWorld, Work},
    worldgen::Cell,
};
use std::{collections::BTreeMap, rc::Rc};

/// С чего начинаются слова игры у озера и что бывает у них в середине: сначала там стоит новое имя.
const LINES: [&str; 9] = [
    "Из озера тянется лапа",
    "На ладони — след лепестка",
    "Выбери второй голос",
    "За озером уже так поют",
    "В рюкзаке новый лепесток",
    "Пусть удочка поймает рыбку",
    "Лапа ",
    "Мудрец: ",
    "Гость во сне: ",
];
const NAMES: [&str; 2] = ["за озером выросла роща", "Голосов теперь"];
const NOWHERE: Cell = Cell { x: -1, y: -1 };

#[derive(Default)]
struct Paw {
    art: Art,
    /// Рисунки этого мира по порядку вопросов.
    pictures: Option<Recording>,
    drawn: usize,
    /// Сколько раз что было видно и слышно.
    seen: BTreeMap<&'static str, u32>,
}

impl Paw {
    fn note(&mut self, what: &'static str, is_seen: bool) {
        *self.seen.entry(what).or_insert(0) += u32::from(is_seen);
    }

    /// Несколько нажатий E у лапы. Между ними мир живёт дальше.
    fn sing(&mut self, world: &mut GameWorld, deed: &[Variant], heard: &mut Heard) {
        world.hero.position = place(&deed[1]);
        for press in deed[2].as_array().unwrap() {
            let [slot, aim, is_paw, frames] = press.as_array().unwrap() else {
                panic!("{press:?}");
            };
            world.bag.selected = slot.as_int().unwrap() as usize;
            let aim = cell(aim);
            let target = world.target(aim);
            let is_reached = target.is_some_and(|target| target.deed == Deed::Paw);
            let is_paw = *is_paw == Variant::Bool(true);
            assert_eq!(
                is_reached, is_paw,
                "E досталась не тому: {target:?} у {aim:?}"
            );
            if is_paw {
                press_key(world, aim);
            }
            self.note("нажатий у лапы", is_paw);
            listen(world, heard, frames);
        }
    }

    fn play(&mut self, world: &mut GameWorld, deed: &[Variant], heard: &mut Heard) {
        let piano = cell(&deed[1]);
        world.hero.position = place(&deed[2]);
        world.bag.selected = deed[3].as_int().unwrap() as usize;
        for key in deed[4].as_array().unwrap() {
            let [note, frames] = key.as_array().unwrap() else {
                panic!("{key:?}");
            };
            let i = piano.y as usize * WIDTH + piano.x as usize;
            world.beams.at_mut(i).unwrap().dir = note.as_int().unwrap() as u8;
            press_key(world, piano);
            self.note("нот на пианино", true);
            listen(world, heard, frames);
        }
    }
}

/// Нажать и отпустить E.
fn press_key(world: &mut GameWorld, aim: Cell) {
    for held in [false, true, false] {
        world.touch(aim, held);
    }
}

fn listen(world: &mut GameWorld, heard: &mut Heard, frames: &Variant) {
    heard.listen(world);
    for _ in 0..frames.as_int().unwrap() {
        heard.step(world);
    }
}

impl Chapter for Paw {
    const SOUNDS: &'static [(Sound, &'static str)] = &[
        (Sound::KnockDing, "knock_ding"),
        (Sound::KnockDong, "knock_dong"),
        (Sound::KnockDeep, "knock_deep"),
        (Sound::KnockPurr, "knock_purr"),
        (Sound::CatMeow, "cat_meow"),
        (Sound::BirdSplash, "bird_splash"),
    ];

    fn is_own(line: &str) -> bool {
        LINES.iter().any(|&start| line.starts_with(start))
            || NAMES.iter().any(|&name| line.contains(name))
            || Knock::is_own(line)
    }

    fn open(&mut self, case: &Variant) {
        let pictures = case.get("lake").and_then(Variant::as_bytes).unwrap();
        let mut pictures = Recording::read(pictures.to_vec());
        pictures.slack = 0.02;
        // `Color.TRANSPARENT` — прозрачный белый: у миниатюры над лапой такая вся пустота.
        for image in &mut pictures.images {
            for dot in &mut Rc::make_mut(image).pixels {
                if dot[3] == 0 {
                    *dot = [0; 4];
                }
            }
        }
        self.pictures = Some(pictures);
    }

    fn live(&mut self, world: &mut GameWorld, case: &Variant, deed: &[Variant], heard: &mut Heard) {
        match deed[0].as_str().unwrap() {
            "listen" => now::leave(world),
            "worked" => {
                now::leave(world);
                let shape = Shape::ALL[deed[1].as_int().unwrap() as usize];
                world.echo.song.remember(shape);
            }
            "sing" => {
                now::leave(world);
                self.sing(world, deed, heard);
            }
            "play" => {
                now::leave(world);
                self.play(world, deed, heard);
            }
            "sprout" => {
                act(world, case, deed[1].as_array().unwrap());
                let i = world.building_at(cell(&deed[2])).unwrap();
                let Work::Bud(bud) = &mut world.buildings[i].work else {
                    panic!("здесь не росток");
                };
                bud.grow = 0.9999;
                world.buildings[i].progress = 0.9999;
            }
            _ => return knock::live(world, case, deed, heard),
        }
        heard.listen(world);
    }

    fn compare(&mut self, world: &GameWorld, extra: &[Variant], when: &str) -> Vec<String> {
        let [lake] = extra else {
            panic!("{extra:?}");
        };
        let [song, bank, palm, is_near, at, hint, paw, piano, shape, pulse] =
            lake.as_array().unwrap()
        else {
            panic!("{lake:?}");
        };
        let mut gaps = Vec::new();
        let mut expect = |what: &str, godot: &Variant, rust: Variant| {
            if *godot != rust {
                gaps.push(format!("{what}\n  Godot {godot:?}\n  Rust  {rust:?}"));
            }
        };
        let echo = &world.echo;
        expect("песни", song, whole(world, song));
        if echo.song.awake {
            let shore = echo.shore;
            let [rust_bank, rust_palm] =
                shore.map_or([NOWHERE; 2], |shore| [shore.bank, shore.palm]);
            expect("берег", bank, rust_bank.into());
            expect("ладонь", palm, rust_palm.into());
        }
        let is_reached = world.reaches_paw();
        expect("рядом", is_near, is_reached.into());
        let words = if is_reached {
            world.paw_hint(place(at))
        } else {
            String::new()
        };
        expect("плашка", hint, words.as_str().into());
        let (voice, echo_pulse) = world.singer.echo();
        expect("отклик", pulse, echo_pulse.into());
        if echo_pulse > 0.0 {
            expect("чей отклик", shape, (voice as u8).into());
        }
        if !gaps.is_empty() {
            return gaps;
        }
        let from = |place: Vec2| Vec2::new(-place.x(), -place.y());
        let mut canvas = Canvas::default();
        canvas.aside(from(place(paw)), |canvas| {
            world.draw_echo(canvas, &self.art)
        });
        let mut pictures = self.pictures.take().unwrap();
        self.drawn += pictures.check(&canvas, format!("{when}, озеро"));
        self.note("вопросов у лапы на виду", !canvas.list.is_empty());
        let piano = cell(piano);
        let mut canvas = Canvas::default();
        let keys = from(center((piano.x, piano.y)));
        canvas.aside(keys, |canvas| world.draw_piano_song(canvas, &self.art));
        self.drawn += pictures.check(&canvas, format!("{when}, песенка над пианино"));
        self.note("вопросов у звучащего пианино", !canvas.list.is_empty());
        self.pictures = Some(pictures);
        Vec::new()
    }
}

/// Запись о песнях, как её пишет игра. Пустую файл мира не хранит, и ядро её опускает.
fn whole(world: &GameWorld, godot: &Variant) -> Variant {
    let file = world.save();
    let song = file.get("game").and_then(|game| game.get("star_echo"));
    let song = song.cloned().unwrap_or_else(|| {
        let mut empty = Variant::Dictionary(Default::default());
        if godot.get("awake").is_some() {
            empty.set("fallen", false);
            empty.set("awake", world.echo.song.awake);
            empty.set("color", 0);
            empty.set("beats", 0);
        }
        empty
    });
    song
}

fn main() {
    let dump = now::dump("paw");
    let mut paw = Paw::default();
    let mut report = knock::check(&dump, &mut paw);
    report.drawn += paw.drawn;
    report.finish("История «Кто позвал первым?»");
    println!("Сколько было: {:?}", paw.seen);
}
