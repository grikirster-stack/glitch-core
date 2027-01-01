//! Карточка зовёт к ядру, и сигнал действительно запускается тем способом, который она показала.
use super::*;
use crate::{scene::Trip, screen::Device, worlds, Action, Button, Gamepad};
use mur_glitch_core::{
    body::center,
    catalog::Machine,
    echo::song::{Shape, SCALE},
    godot::Variant,
    legacy_save::LegacySave,
    lore::{Page, PARTS},
    night::Shadow,
    terrain::Biome,
    world::{
        recap::{Marks, Report},
        GameWorld, STEP,
    },
    worldgen::Cell,
};

/// Настоящий двор из файла: все письма сложены, имена даны, ядро ждёт нового сигнала.
pub(in crate::scene) fn at_the_core(device: Device) -> Trip {
    let mut trip = Trip::new(&format!("seven-{device:?}"), device);
    let player = worlds::player(&trip.app.profile, device);
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    let x0 = world.land.camp.x;
    let core = (12..64)
        .map(|dx| x0 + dx)
        .find_map(|x| {
            let ground = world.land.surface[x as usize];
            if world.land.surface[(x - 1) as usize] != ground {
                return None;
            }
            let at = Cell {
                x,
                y: i32::from(ground) - 1,
            };
            world.build(Machine::RainbowCore, at).ok().map(|_| at)
        })
        .unwrap();
    world.rainbow.arcs = 0x3f;
    world.clock.time = 0.39;
    world
        .hero
        .teleport(center((core.x - 1, core.y)).offset(0., -3.));
    let song = &mut world.echo.song;
    (song.awake, song.color, song.beats) = (true, 2, 3);
    for (&shape, voice) in Shape::ALL[1..]
        .iter()
        .zip(SCALE.into_iter().filter(|&n| n != 2))
    {
        song.remember(shape);
        assert!(song.learn(shape, voice, &[voice, 2, voice]));
    }
    let mut tree = world.save();
    let mut tech = Variant::Nil;
    let pages =
        (0..7).flat_map(|land| (0..PARTS).map(move |part| Page::Letter { land, part }.number()));
    tech.set("read_chapters", Variant::from_iter(pages));
    tree.set("tech", tech);
    let mut world = GameWorld::open(LegacySave { data: tree }, player).unwrap();
    world.sower.nick = "Кнопа".into();
    trip.app.profile.nick = Some("Кнопа".into());
    trip.app.start_world(world, None);
    trip.live(0.5);
    trip.scene().world.clock.seconds += 61.;
    trip.live(0.5);
    trip
}

fn core_on_screen(trip: &mut Trip) -> (i32, i32) {
    let scene = trip.scene();
    let cell = scene.world.rainbow.cell.unwrap();
    let (left, top) = scene.corner();
    (16 * cell.x + 8 - left, 16 * cell.y + 8 - top)
}

/// Необязательные кадры для документации — из штатного рендера. Без явного каталога тест не пишет файлы.
fn frame(trip: &mut Trip, label: &str) {
    let Some(folder) = std::env::var_os("MUR_SEVEN_SHOTS") else {
        return;
    };
    trip.scene().settle();
    let (w, h) = trip.app.frame.size;
    let mut dots = vec![0; (w * h) as usize];
    trip.app.render(&mut dots);
    let mut data = Vec::with_capacity(dots.len() * 3 + 8);
    data.extend((w as u32).to_le_bytes());
    data.extend((h as u32).to_le_bytes());
    for dot in dots {
        data.extend_from_slice(&dot.to_be_bytes()[1..]);
    }
    std::fs::write(
        std::path::Path::new(&folder).join(format!("{label}.rgb")),
        data,
    )
    .unwrap();
}

#[test]
fn a_hold_on_each_device_starts_the_promised_concert() {
    for device in [Device::Keys, Device::Touch, Device::Gamepad] {
        let mut trip = at_the_core(device);
        let label = format!("seven-{device:?}");
        let (x, y) = core_on_screen(&mut trip);
        let how = trip.scene().advice().expect("карточка у ядра");
        let expected = match device {
            Device::Keys => "Держи E у Радужного ядра",
            Device::Touch => "Держи палец на ядре",
            Device::Gamepad => "Держи X у Радужного ядра",
        };
        assert!(how.contains(expected), "{device:?}: {how}");
        if device == Device::Touch {
            let (_, lines) = trip.scene().plate().expect("плашка под пальцем");
            let label = lines.join(" ");
            assert!(label.contains("Держи палец на ядре 3 с") && !label.contains("E -"));
        }
        frame(&mut trip, &format!("{label}-ready"));
        match device {
            Device::Keys => {
                trip.app.hover(x, y);
                trip.app.key(Action::Use, true);
            }
            Device::Touch => trip.app.pointer(0, x, y, true),
            Device::Gamepad => trip.app.gamepad(Gamepad {
                buttons: Button::X.bit(),
                ..Gamepad::default()
            }),
        }
        trip.live(1.);
        assert!(
            trip.scene().world.rainbow.hold.is_none(),
            "короткое удержание"
        );
        assert!(
            trip.scene().world.key.progress() > 0.,
            "{device:?}: держим именно ядро"
        );
        trip.live(2.2);
        assert!(
            trip.scene().world.rainbow.hold.is_some(),
            "{device:?}: отсчёт пошёл"
        );
        match device {
            Device::Keys => trip.app.key(Action::Use, false),
            Device::Touch => trip.app.pointer(0, x, y, false),
            Device::Gamepad => trip.app.gamepad(Gamepad::default()),
        }
        // Тени уже подошли, но под песню стоят и слушают.
        let world = &mut trip.scene().world;
        let core = world.rainbow.cell.unwrap();
        for (right, kind) in [
            (-6, Shadow::Swarm),
            (-4, Shadow::Echo),
            (4, Shadow::Shade),
            (7, Shadow::Burrower),
        ] {
            let x = core.x + right;
            let y = i32::from(world.land.surface[x as usize]) - 1;
            world.beckon(Cell { x, y }, kind);
        }
        trip.live(2.1);
        trip.scene().world.rainbow.hold = Some(STEP * 0.5);
        trip.live(8.4);
        let scene = trip.scene();
        assert!(scene.listeners().count() > 3 && !scene.world.hero.is_dead());
        let show = scene.world.rainbow.concert.as_ref().unwrap();
        assert_eq!(show.voices, 127);
        assert!(show.speech().is_some());
        // Звать сейчас не к чему: ни клавиши над ядром, ни карточки, а итоги рассвета ждут конца песни.
        let scene = trip.scene();
        assert!(scene.marked().is_none() && scene.now.card.is_none());
        let report = Report {
            day: 12,
            bonus: 3,
            counts: Marks::default(),
        };
        scene.recap.begin(report, 0);
        scene.age_recap(60.);
        assert!(scene.recap_area().is_none());
        if device == Device::Touch {
            // Пока семёрка отвечает, плашка просит слушать, а не держать ядро снова.
            let (_, lines) = trip.scene().plate().expect("плашка под пальцем");
            assert_eq!(lines, ["Тс-с… слушай!"]);
        }
        frame(&mut trip, &format!("{label}-ring"));
        trip.live(9.5);
        frame(&mut trip, &format!("{label}-song"));
        trip.live(8.2);
        frame(&mut trip, &format!("{label}-eighth"));
        trip.live(6.);
        let scene = trip.scene();
        assert!(scene.world.rainbow.concert.is_none() && scene.world.phantoms.is_empty());
        assert!(scene.now.card.is_some() && scene.recap_area().is_some());
    }
}

#[test]
fn translated_call_signs_and_notes_are_not_player_names_or_gamepad_buttons() {
    let mut trip = at_the_core(Device::Gamepad);
    let scene = trip.scene();
    scene.lang = Lang::from_code("en");
    assert_eq!(scene.seven_bubble("На-на-на!"), "Na-na-na!");
    assert_eq!(
        scene.seven_bubble("Я — Искра!"),
        scene
            .lang
            .fill(HAIL_KEY, &[("name", scene.lang.text("Искра"))])
    );
    scene.world.sower.nick = "E".into();
    assert!(scene.seven_bubble("Мур, E!").ends_with(" E!"));
    scene.say("«А кто восьмой?» — спрашивает семёрка. E!");
    assert!(scene
        .notes
        .notes()
        .iter()
        .any(|note| note.text.ends_with(" E!")));
    assert!(scene
        .seven_advice("Держи E у Радужного ядра — новых голосов будет 2!")
        .contains("Hold X"));
    let invitation = scene.seven_news("Мы ждём тебя у рощи «На-на-на»! Ночью загляни в телескоп, коснись наших огоньков и лети.").unwrap();
    assert!(invitation.contains("telescope") && invitation.contains("fly"));
    scene.device = Device::Touch;
    assert!(scene
        .seven_advice("Держи E у Радужного ядра — новых голосов будет 2!")
        .starts_with("Touch and hold"));
}

const HAIL_KEY: &str = "Я — {name}!";
