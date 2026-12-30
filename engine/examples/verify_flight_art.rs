//! Сверка рисунков кампании с Godot по записи tools/flight_art_reference.gd: картинки в окне станции, метки
//! в мире, стрелки над ними, здания глав и где стоят жители.
mod common;

use common::Recording;
use mur_glitch_core::{
    body::TILE,
    campaign::{
        picture::Picture,
        props::{self, Style},
        scenery, Cargo, Chapter, Device, Dial, Station,
    },
    canvas::Canvas,
    godot::Variant,
    math::Vec2,
    rocket::Hold,
    skills::Skills,
    world::{GameWorld, Player},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn main() {
    let mut recording = Recording::open();
    recording.slack = 0.02;
    let hold = Hold::default();
    let (mut pictures, mut commands) = (0, 0);
    let mut stage: Option<(Chapter, GameWorld)> = None;
    while !recording.is_over() {
        assert_eq!(recording.u8(), 1);
        let about = recording.variant();
        let mut canvas = Canvas::default();
        match about.text("what", "") {
            "window" => draw_window(&about, &mut canvas),
            "pin" => {
                let (tip, age) = (about.float("tip", 0.), about.float("age", 0.));
                props::pin(&mut canvas, point(about.get("at").unwrap()), tip, age);
            }
            what => {
                let chapter = chapter(about.text("id", ""));
                if stage.as_ref().is_none_or(|(open, _)| *open != chapter) {
                    let world = GameWorld::begin_chapter(chapter, PLAYER, Cargo::Bridge, false);
                    check_villagers(&world, &about);
                    stage = Some((chapter, world));
                }
                let world = &mut stage.as_mut().unwrap().1;
                set_stage(world, &about);
                let age = about.float("age", 0.);
                if what == "scenery" {
                    scenery::draw(&mut canvas, world, &hold, age);
                } else {
                    let cats = props::draw(&mut canvas, world, age, Style::Godot);
                    check_pins(world, &about);
                    commands += recording.check(&canvas, title(&about));
                    let theirs = recording.variant();
                    let theirs: Vec<_> = theirs.as_array().unwrap().iter().map(extra).collect();
                    let ours: Vec<_> = cats.iter().map(|cat| (cat.station, cat.at)).collect();
                    assert_eq!(theirs, ours, "{}: котики", title(&about));
                    pictures += 1;
                    continue;
                }
            }
        }
        commands += recording.check(&canvas, title(&about));
        pictures += 1;
    }
    recording.finish();
    println!("Рисунки кампании в Godot и Rust одинаковы: {pictures} рисунков, {commands} команд");
}

fn title(about: &Variant) -> String {
    let words = ["what", "id", "when", "key", "kind", "touch"].map(|key| about.text(key, ""));
    let (stage, age) = (about.int("stage", 0), about.float("age", 0.));
    format!("{} этап {stage}, {age} с", words.join(" "))
}

fn point(value: &Variant) -> Vec2 {
    match *value {
        Variant::Vector2([x, y]) => Vec2 { x, y },
        ref other => panic!("не точка: {other:?}"),
    }
}

fn chapter(id: &str) -> Chapter {
    let mut all = Chapter::ALL.into_iter();
    all.find(|chapter| chapter.id() == id).expect("глава")
}

fn station(name: &str) -> Station {
    Station::from_name(name).unwrap_or_else(|| panic!("нет станции {name}"))
}

fn stations(about: &Variant) -> Vec<Station> {
    let names = about.list("found").iter();
    names.map(|name| station(name.as_str().unwrap())).collect()
}

/// Котик у метки: чей он и где стоит.
fn extra(row: &Variant) -> (Station, Vec2) {
    let [name, at] = row.as_array().unwrap() else {
        panic!("котик из двух частей");
    };
    (station(name.as_str().unwrap()), point(at))
}

/// Прибор под именем из игры.
fn device(kind: &str) -> Device {
    match kind {
        "shutter" => Device::Shutter,
        "observe" => Device::Observe,
        "bearing" => Device::Bearing,
        "read" => Device::Read,
        "deck" => Device::Deck,
        "card" => Device::Card,
        "scope" => Device::Scope,
        "probe" => Device::Probe,
        "beam" => Device::Beam,
        "beam_short" => Device::BeamShort,
        "beam_return" => Device::BeamReturn,
        "glass" => Device::Glass,
        "signal" => Device::Signal,
        "fault" => Device::Fault,
        "order" => Device::Order,
        "sled" => Device::Sled,
        "load" => Device::Load,
        "kit" => Device::Kit,
        "trial" => Device::Trial,
        "trail" => Device::Trail,
        "guard" => Device::Guard,
        "stow" => Device::Stow,
        "deck_far" => Device::DeckFar,
        "gallery" => Device::Tunnel,
        "gallery_far" => Device::TunnelFar,
        kind => panic!("незнакомый прибор {kind}"),
    }
}

fn draw_window(about: &Variant, canvas: &mut Canvas) {
    let device = device(about.text("kind", ""));
    let mut dial = Dial::default();
    for button in about.text("touch", "").bytes() {
        dial.press(device, usize::from(button - b'0'));
    }
    let picture = Picture {
        device,
        station: Station::from_name(about.text("key", "")),
        hands: &dial.hands,
        age: about.float("age", 0.),
        braked: about.flag("brake", true),
        found: &stations(about),
    };
    let guests = picture.draw(canvas, point(about.get("size").unwrap()));
    assert!(!guests.is_blank, "{}: своего рисунка нет", title(about));
}

/// Глава на том же месте, что и в игре.
fn set_stage(world: &mut GameWorld, about: &Variant) {
    let mission = world.mission.as_mut().unwrap();
    mission.stage = about.int("stage", 0) as usize;
    mission.found = stations(about);
    mission.braked = about.flag("brake", true);
    mission.party = about.list("party").iter().map(point).collect();
    mission.took = (about.text("when", "") == "won").then_some(1.);
}

fn check_villagers(world: &GameWorld, about: &Variant) {
    let theirs = about.list("villagers").iter();
    let theirs: Vec<_> = theirs
        .map(|row| {
            let row = row.as_array().unwrap();
            (point(&row[0]), row[1] == Variant::Bool(true))
        })
        .collect();
    let ours = world.villagers.iter();
    let ours: Vec<_> = ours.map(|cat| (cat.home, !cat.is_gone)).collect();
    assert_eq!(theirs, ours, "{}: жители", title(about));
}

fn check_pins(world: &GameWorld, about: &Variant) {
    // Стрелка к ставне висит у окна кузницы, а в Godot висела над Рыжиком.
    let window = world.mission.as_ref().unwrap().place(Station::Shutter);
    let smith = window.map(|at| at.offset(f64::from(props::WINDOW) * TILE, 0.));
    let theirs = about.list("pins").iter();
    let theirs: Vec<_> = theirs
        .map(|row| {
            let row = row.as_array().unwrap();
            let at = point(&row[0]);
            let at = if smith == Some(at) {
                window.unwrap()
            } else {
                at
            };
            (at, row[1].as_float().unwrap())
        })
        .collect();
    assert_eq!(theirs, props::pins(world), "{}: стрелки", title(about));
}
