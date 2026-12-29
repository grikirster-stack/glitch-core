//! Сверка истории «Кто стучит?» со свежей выгрузкой tools/knock_reference.gd: те же дела в том же мире — и снизу
//! стучат так же, карточка ведёт туда же, а слова, звуки и свет те же.
#[allow(dead_code)]
#[path = "verify_now.rs"]
pub mod now;

use mur_glitch_core::{
    canvas::{Canvas, Draw, Rect},
    godot::Variant,
    math::Vec2,
    profile::DEFAULT_NICK,
    sound::Sound,
    street,
    world::{GameWorld, Reply, Work, STEP},
    worldgen::Cell,
    yard,
};
use now::{act, cell, place, shown};
use std::collections::BTreeMap;

/// С чего начинаются слова игры об этой истории.
const LINES: [&str; 7] = [
    "Колокольчик у Большого дерева",
    "Снизу ",
    "Пушок-сосед: ",
    "Под колокольчиком",
    "Подарок снизу",
    "Лампа мигнула",
    "Кто стучит? Версий",
];
const ALL_TOLD: &str = "Шесть котиков — шесть ответов";

/// Глава истории: что в ней слышно, что котик делает сверх обычного и что ещё сверяют.
pub trait Chapter {
    const SOUNDS: &'static [(Sound, &'static str)];

    /// Эти слова игры — о ней.
    fn is_own(line: &str) -> bool;

    fn open(&mut self, _case: &Variant) {}

    fn live(&mut self, world: &mut GameWorld, case: &Variant, deed: &[Variant], heard: &mut Heard) {
        live(world, case, deed, heard);
    }

    /// `extra` — что инструмент записал после истории. Возвращает расхождения.
    fn compare(&mut self, _world: &GameWorld, _extra: &[Variant], _when: &str) -> Vec<String> {
        Vec::new()
    }
}

pub struct Knock;

impl Chapter for Knock {
    const SOUNDS: &'static [(Sound, &'static str)] = &[
        (Sound::KnockDing, "knock_ding"),
        (Sound::KnockDong, "knock_dong"),
        (Sound::KnockDeep, "knock_deep"),
        (Sound::KnockPurr, "knock_purr"),
    ];

    fn is_own(line: &str) -> bool {
        let mut starts = LINES.iter().chain([&ALL_TOLD]);
        starts.any(|&start| line.starts_with(start))
    }
}

/// Что сказала игра и какие удары прозвучали с прошлого вопроса.
pub struct Heard {
    sounds: &'static [(Sound, &'static str)],
    lines: Vec<Variant>,
    knocks: Vec<Variant>,
}

impl Heard {
    pub fn listen(&mut self, world: &mut GameWorld) {
        self.lines.extend(world.said.drain(..).map(Variant::String));
        for cue in world.ear.cues.drain(..) {
            let mut sounds = self.sounds.iter();
            let Some((_, name)) = sounds.find(|(sound, _)| *sound == cue.sound) else {
                continue;
            };
            let at = cue.at.unwrap_or(Vec2::new(-1., -1.));
            let (volume, pitch) = (f64::from(cue.volume), f64::from(cue.pitch.low));
            let knock: [Variant; 4] = [(*name).into(), at.into(), volume.into(), pitch.into()];
            self.knocks.push(knock.into_iter().collect());
        }
    }

    pub fn step(&mut self, world: &mut GameWorld) {
        world.step();
        self.listen(world);
    }

    /// История по порядку `_story` в инструменте. Рисунок сверяется отдельно: он последний.
    fn story<C: Chapter>(&mut self, world: &GameWorld, is_calm: &Variant) -> Vec<Variant> {
        let file = world.save();
        let known = file.get("game").and_then(|game| game.get("knock"));
        let known = known
            .cloned()
            .unwrap_or(Variant::Dictionary(Default::default()));
        let diary = world.diary_terminal().unwrap_or(Cell { x: -1, y: -1 });
        let neighbour = &world.neighbour;
        let said = if neighbour.say_t > 0. {
            neighbour.say.as_str()
        } else {
            ""
        };
        let story = vec![
            known,
            own::<C>(&core::mem::take(&mut self.lines)),
            core::mem::take(&mut self.knocks).into_iter().collect(),
            world.bell_hint().unwrap_or("").into(),
            world.has_knock_gift().into(),
            diary.into(),
            world.diary_goes_on().into(),
            said.into(),
            is_calm.clone(),
        ];
        story
    }
}

fn main() {
    let dump = now::dump("knock");
    let mut report = check(&dump, &mut Knock);
    for gift in dump.list("gifts") {
        let [time, light] = gift.as_array().unwrap() else {
            panic!("{gift:?}");
        };
        let mut canvas = Canvas::default();
        street::gift(&mut canvas, time.as_float().unwrap());
        report.drawn += canvas.list.len();
        if let Some(words) = differs(light, &canvas) {
            eprintln!("Подарок на секунде {time:?}: {words}");
            report.failures += 1;
        }
    }
    report.finish("История «Кто стучит?»");
}

/// Сколько чего сверили.
#[derive(Default)]
pub struct Report {
    failures: usize,
    asked: usize,
    pub drawn: usize,
    told: BTreeMap<String, u32>,
}

impl Report {
    pub fn finish(self, title: &str) {
        let Self { asked, drawn, .. } = self;
        assert_eq!(self.failures, 0, "Количество расхождений");
        println!("{title} совпала: вопросов {asked}, команд рисования {drawn}, дел:");
        for (words, count) in self.told {
            println!("  {words} — {count}");
        }
    }
}

/// Столько граф у карточки. За ней — история, а дальше — своё у каждой главы.
const CARD: usize = 16;

pub fn check<C: Chapter>(dump: &Variant, chapter: &mut C) -> Report {
    let Report {
        mut failures,
        mut asked,
        mut drawn,
        mut told,
    } = Report::default();
    for (number, case) in dump.list("worlds").iter().enumerate() {
        let mut world = now::open(case);
        world.sower.nick = DEFAULT_NICK.into();
        chapter.open(case);
        let title = format!("Мир {number}, {}", world.land.biome.id());
        let before = failures;
        let mut heard = Heard {
            sounds: C::SOUNDS,
            lines: Vec::new(),
            knocks: Vec::new(),
        };
        for (count, step) in case.list("deeds").iter().enumerate() {
            let [deed, wait, touch, card] = step.as_array().unwrap() else {
                panic!("{step:?}");
            };
            let deed = deed.as_array().unwrap();
            let fish = world.purse.fish;
            chapter.live(&mut world, case, deed, &mut heard);
            let is_purse = deed[0].as_str() == Some("purse");
            let fish = world.purse.fish.filter(|_| is_purse).or(fish);
            for _ in 0..wait.as_int().unwrap() {
                heard.step(&mut world);
            }
            world.purse.fish = fish;
            let (godot, story) = card.as_array().unwrap().split_at(CARD);
            let (story, extra) = story.split_first().unwrap();
            let rust = world.now(*touch == Variant::Bool(true));
            let rust = rust.map(|card| shown(&world, card, godot.last().unwrap()));
            asked += 1;
            let when = || {
                let at = world.hero.position;
                format!("{title}, вопрос {count} после {deed:?} и {wait:?} кадров, котик {at:?}")
            };
            if rust.as_deref() != Some(godot) {
                eprintln!("{}\n  Godot {godot:?}\n  Rust  {rust:?}", when());
                failures += 1;
            }
            let (light, godot) = story.as_array().unwrap().split_last().unwrap();
            let is_calm = godot.last().unwrap();
            let mut godot = godot.to_vec();
            godot[1] = own::<C>(godot[1].as_array().unwrap());
            godot[2] = heard_in_f32(&godot[2]);
            let rust = heard.story::<C>(&world, is_calm);
            for (godot, rust) in godot
                .iter()
                .zip(&rust)
                .filter(|(godot, rust)| godot != rust)
            {
                eprintln!("{}\n  Godot {godot:?}\n  Rust  {rust:?}", when());
                failures += 1;
            }
            let mut canvas = Canvas::default();
            world.draw_knock(&mut canvas, *is_calm == Variant::Bool(true));
            drawn += canvas.list.len();
            if let Some(words) = differs(light, &canvas) {
                eprintln!("{}, свет: {words}", when());
                failures += 1;
            }
            for words in chapter.compare(&world, extra, &when()) {
                eprintln!("{}\n  {words}", when());
                failures += 1;
            }
            if failures > before {
                break;
            }
            let words = godot_words(card);
            *told.entry(words).or_insert(0) += 1;
        }
        if failures == before {
            failures += now::close(&title, case, &mut world);
        }
    }
    Report {
        failures,
        asked,
        drawn,
        told,
    }
}

/// Слова игры об этой истории. Об остальном она говорит своим чередом.
fn own<C: Chapter>(lines: &[Variant]) -> Variant {
    let is_own = |line: &&Variant| C::is_own(line.as_str().unwrap());
    lines.iter().filter(is_own).cloned().collect()
}

/// Громкость и высота звуков в ядре — числа покороче, чем в игре.
fn heard_in_f32(knocks: &Variant) -> Variant {
    let short = |part: &Variant| match *part {
        Variant::Float(x) => f64::from(x as f32).into(),
        ref part => part.clone(),
    };
    let short =
        |knock: &Variant| -> Variant { knock.as_array().unwrap().iter().map(short).collect() };
    knocks.as_array().unwrap().iter().map(short).collect()
}

fn godot_words(card: &Variant) -> String {
    let words = card.as_array().unwrap()[0].as_str().unwrap();
    words.split(" · ").next().unwrap().to_owned()
}

/// Дела этой истории. Остальные те же, что в `verify_now`.
pub fn live(world: &mut GameWorld, case: &Variant, deed: &[Variant], heard: &mut Heard) {
    let building = |world: &GameWorld, i: usize| world.building_at(cell(&deed[i])).unwrap();
    match deed[0].as_str().unwrap() {
        "ring" => {
            now::leave(world);
            world.hero.position = place(&deed[1]);
            let lying = world.drops.list.len();
            let at = yard::bell_center(world.land.camp);
            let bell = world.aim_cell(at);
            for held in [false, true, false] {
                // Обычный звон будит Пушка, и отвечает он тому, кто звонил.
                if world.touch(bell, held) == Some(Reply::Rang(true)) {
                    world.said.push(yard::note(yard::BELL_WAKE));
                }
            }
            settle(world, lying, &deed[2]);
        }
        "talk" => {
            let npc = deed[1].as_int().unwrap() as usize;
            world.villagers[npc].body.speech = None;
            world.talk_to(npc);
            let speech = world.villagers[npc].body.speech.take().unwrap();
            assert_eq!(Some(speech.text.as_str()), deed[2].as_str());
            // Инструмент спрашивает деревню сам, а мяукает в игре котик, который заговорил.
            world.ear.cues.clear();
        }
        "study" => {
            world.hero.position = place(&deed[2]);
            let lying = world.drops.list.len();
            let desk = cell(&deed[1]);
            let read = (0..200).find_map(|_| world.touch(desk, true));
            assert!(read.is_some(), "терминал не прочитан");
            world.touch(desk, false);
            settle(world, lying, &deed[3]);
        }
        "morning" => {
            world.clock.day = deed[1].as_int().unwrap();
            world.clock.time = deed[2].as_float().unwrap();
        }
        "blink" => {
            act(world, case, deed[4].as_array().unwrap());
            world.hero.position = place(&deed[3]);
            for frames in deed[2].as_array().unwrap() {
                let lever = building(world, 1);
                world.flip(lever);
                for _ in 0..frames.as_int().unwrap() {
                    heard.step(world);
                }
            }
        }
        "hurt" => {
            let i = building(world, 1);
            world.buildings[i].broken = true;
        }
        "grow" => {
            let i = building(world, 1);
            let Work::Bud(bud) = &mut world.buildings[i].work else {
                panic!("здесь не росток");
            };
            bud.grow = deed[2].as_float().unwrap();
            world.buildings[i].progress = bud.grow;
        }
        "shift" => {
            let i = building(world, 1);
            let lying = world.drops.list.len();
            if let Work::Burner(burner) = &mut world.buildings[i].work {
                burner.fuel.clear();
            }
            world.pick_up(i).expect("горелку забирают");
            settle(world, lying, &deed[2]);
        }
        _ => act(world, case, deed),
    }
    heard.listen(world);
}

/// Из полного рюкзака вещи выпадают и подпрыгивают случайно: повторяем, как вышло в игре.
fn settle(world: &mut GameWorld, lying: usize, tosses: &Variant) {
    let Variant::PackedFloat64Array(tosses) = tosses else {
        panic!("куда подпрыгнуло, не записано");
    };
    let mut tosses = tosses.as_chunks().0.iter();
    let fresh = world.drops.list[lying..].iter_mut();
    fresh.for_each(|drop| now::look::settle(drop, tosses.next()));
    assert_eq!(tosses.count(), 0, "в игре выпало больше вещей");
}

/// Первое расхождение рисунков: ореолы и точки по порядку.
fn differs(godot: &Variant, canvas: &Canvas) -> Option<String> {
    let godot = godot.as_array().unwrap();
    if godot.len() != canvas.list.len() {
        let (godot, rust) = (godot.len(), canvas.list.len());
        return Some(format!("команд {godot} и {rust}"));
    }
    let point = |saved: &Variant| match *saved {
        Variant::Vector2([x, y]) => (x, y),
        ref other => panic!("{other:?}"),
    };
    godot.iter().zip(&canvas.list).find_map(|(godot, rust)| {
        let [is_glow, at, size, color] = godot.as_array().unwrap() else {
            panic!("{godot:?}");
        };
        let ((x, y), (w, h)) = (point(at), point(size));
        let (kind, rect, ink) = match rust {
            Draw::Glow(rect, ink) => (true, rect, ink),
            Draw::Rect(rect, ink) => (false, rect, ink),
            other => return Some(format!("{other:?}")),
        };
        let close = |a: f32, b: f32| (a - b).abs() < 1e-3;
        let Rect {
            x: left,
            y: top,
            w: wide,
            h: tall,
        } = *rect;
        let same = [(x, left), (y, top), (w, wide), (h, tall)].map(|(a, b)| close(a, b));
        let Variant::Color(paint) = *color else {
            panic!("{color:?}");
        };
        let inks = [ink.r, ink.g, ink.b, ink.a];
        let painted = paint.iter().zip(inks).all(|(&a, b)| (a - b).abs() < 1e-5);
        let is_same = *is_glow == Variant::Bool(kind) && same == [true; 4] && painted;
        (!is_same).then(|| format!("{godot:?}\n  Rust  {rust:?}"))
    })
}

/// Шаг мира здесь тот же, что и в инструменте.
const _: () = assert!(STEP == 1. / 60.);
