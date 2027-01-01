//! Новый мир глазами игрока: кого видно на поляне, что на островках, буква E, облачко и дорога туда через линзу.
use super::*;
use crate::{
    scene::{pages::tests::poke, rocket::tests::PLAYER, Trip},
    screen::Device,
    tr::Lang,
    worlds, Action,
};
use mur_glitch_core::{
    body::center,
    canvas::Draw,
    cradle::{
        drawing::{Corner, Drawing, NIGHTS},
        words, Model, Site,
    },
    echo::song::{Shape, Song, SCALE},
    godot::Variant,
    legacy_save::LegacySave,
    lore::{Page, PARTS},
    paws::Hands,
    terrain::Biome,
    world::{GameWorld, Guide, Hitch, Input, KnockStage, Player, Port, SightSpot, VoyageEvent},
    worldgen::Cell,
};

mod bedtime;
pub(in crate::scene) mod evening;
pub(in crate::scene) mod homes;
mod twin;

const EVERYWHERE: Rect = Rect::new(-1e5, -1e5, 2e5, 2e5);
const HOME: i64 = 31337;

/// Песня котёнка рассказана, и семечко посажено. Без имени остались базар и маяк.
pub(in crate::scene) fn whole_song() -> Song {
    let mut song = Song::default();
    (song.color, song.beats) = (SCALE[0], 2);
    (song.awake, song.fallen) = (true, true);
    let shapes = [
        Shape::Lake,
        Shape::Cottage,
        Shape::Mountain,
        Shape::Bridge,
        Shape::Gate,
        Shape::Mill,
    ];
    for (i, (shape, color)) in shapes.into_iter().zip(&SCALE[1..]).enumerate() {
        song.remember(shape);
        let (second, size) = (SCALE[i % 2 * i], if i % 2 == 0 { 3 } else { 2 });
        let notes = mur_glitch_core::echo::song::compose(*color, second, size);
        assert!(song.learn(shape, *color, &notes));
    }
    assert!(song.plant(SCALE[2]));
    song
}

/// Уголок двора: домик с окном и дверью.
fn corner() -> Corner {
    let rows = [
        "......BBB........",
        ".....BBBBB.......",
        "....AAAAAAA......",
        "....Ap%p%pA......",
        "....Appppp.......",
        "....Appppp.......",
    ];
    let from = Cell { x: 300, y: 60 };
    Corner::read(from, rows.map(String::from).into()).unwrap()
}

/// Дом, откуда уже есть дорога в новый мир. `rocket` — у лагеря стоит котолёт, загруженный для полёта туда.
fn home(player: Player, rocket: bool) -> GameWorld {
    let mut world = GameWorld::new(HOME, Biome::Meadow, player);
    world.knock.stage = KnockStage::Done;
    world.echo.song = whole_song();
    let Cell { x, y } = world.land.camp;
    let pad = x + 30;
    for x in pad - 2..=pad + 2 {
        (0..=y).for_each(|y| world.set_tile(x, y, Tile::AIR.0));
        world.set_tile(x, y + 1, Tile::STONE.0);
    }
    let mut data: Variant = world.save();
    // Все письма прочитаны, и на сигнал ответили все семеро: поэтому новый мир и виден в линзе.
    let pages = (0..7).flat_map(|land| (0..PARTS).map(move |part| Page::Letter { land, part }));
    let tech = data.get_mut("tech").unwrap();
    tech.set("read_chapters", Variant::from_iter(pages.map(Page::number)));
    if rocket {
        load(&mut data, Cell { x: pad, y });
    }
    let mut world = GameWorld::open(LegacySave { data }, player).unwrap();
    (world.rainbow.sends, world.rainbow.heard) = (1, u8::MAX);
    world
}

/// Котолёт стоит на этой клетке, готовый лететь в новый мир.
fn load(data: &mut Variant, pad: Cell) {
    let voyage = data.get_mut("voyage").unwrap();
    voyage.set("rocket_cell", pad);
    voyage.set("rocket_build", 1.);
    voyage.set("fuel", 1.);
    voyage.set("loaded_for", "cradle");
    voyage.set("target", "cradle");
}

/// Новый мир, где котолёт только что сел.
pub(in crate::scene) fn landed(player: Player) -> GameWorld {
    let mut world = home(player, true);
    take_off(&mut world);
    assert!(world.is_cradle(), "котолёт сел");
    world
}

/// Имена тут есть у всего, а котик слетал домой, что-то там построил и вернулся: котёнок ждёт у своего рисунка.
fn returned(player: Player, build: impl Fn(&mut GameWorld)) -> GameWorld {
    let mut world = landed(player);
    for (isle, second) in [(2, SCALE[1]), (3, SCALE[2])] {
        lay(&mut world, isle, &[SCALE[0], second]);
        (0..400).for_each(|_| world.play(Input::default()));
    }
    take_off(&mut world);
    build(&mut world);
    let pad = world.voyage.rocket.as_ref().unwrap().cell;
    let mut data = world.save();
    load(&mut data, pad);
    let mut world = GameWorld::open(LegacySave { data }, player).unwrap();
    take_off(&mut world);
    assert!(world.is_cradle() && world.land.isles.len() == 10);
    world
}

/// Домик на траве слева от лагеря: дощатые стены, крыша, окна и дверь.
fn build_house(world: &mut GameWorld) {
    let rows = [
        "...***.......",
        "..*****......",
        ".=======.....",
        ".=%.%.%=.=.=.",
        ".=.....|.=.=.",
        ".=.....|=====",
    ];
    let left = world.land.camp.x - 70;
    let grass = (left..left + 13).map(|x| world.land.surface[x as usize]);
    let floor = i32::from(grass.min().unwrap()) - 1;
    for (y, row) in (floor - 5..).zip(rows) {
        for (x, sign) in (left..).zip(row.bytes()) {
            let tile = match sign {
                b'*' => Tile::ROOF,
                b'=' => Tile::PLANKS,
                b'%' => Tile::GLASS,
                b'|' => Tile::DOOR,
                _ => Tile::AIR,
            };
            world.set_tile(x, y, tile.0);
        }
    }
}

/// Сесть в котолёт, нажать красную кнопку и долететь.
fn take_off(world: &mut GameWorld) {
    let hatch = world.voyage.rocket.as_ref().unwrap().cell;
    let press = |world: &mut GameWorld, at: Vec2| {
        world.hero.teleport(at);
        let hands = Hands {
            at,
            ..Hands::default()
        };
        world.play(Input {
            hands,
            touch: true,
            ..Input::default()
        });
        world.play(Input::default());
    };
    press(world, center((hatch.x, hatch.y)));
    let corner = world.room().expect("котик в кабине").corner;
    press(world, corner.offset(168., -11.));
    assert!(world.voyage.countdown.is_some(), "красная кнопка нажата");
    for _ in 0..990 {
        world.play(Input::default());
    }
    world.said.clear();
    world.voyage.events.clear();
    world.ear.cues.clear();
}

/// Котик стоит рядом с одним из тех, кто ждёт на поляне.
fn visit(name: &str, device: Device, code: &str, who: Host) -> Trip {
    let mut trip = Trip::new(name, device);
    trip.app.profile.language = code.into();
    let player = worlds::player(&trip.app.profile, device);
    let mut world = landed(player);
    let at = world.host_place(who);
    world.hero.teleport(at.offset(-12., -11.));
    trip.app.start_world(world, None);
    trip.live(0.3);
    trip
}

/// Котик дома, в кабине у карты, и линза уже смотрит на новый мир: курс туда. `time` — доля суток.
fn by_the_lens(name: &str, device: Device, time: f64) -> Trip {
    let mut trip = Trip::new(name, device);
    let player = worlds::player(&trip.app.profile, device);
    let mut world = home(player, true);
    world.clock.time = time;
    let hatch = world.voyage.rocket.as_ref().unwrap().cell;
    trip.app.start_world(world, None);
    trip.scene().world.hero.teleport(center((hatch.x, hatch.y)));
    trip.press(Action::Use);
    trip.live(0.6);
    let corner = trip.scene().world.room().expect("котик в кабине").corner;
    trip.scene().world.hero.position.x = corner.x + 8.5 * 16.;
    trip.live(0.1);
    trip.press(Action::Use);
    trip.live(0.5);
    assert!(trip.scene().has_window(), "линза открыта");
    trip
}

/// Поставить на камень эти кубики.
fn lay(world: &mut GameWorld, i: usize, colors: &[u8]) {
    let slots = world.land.isles[i].slots();
    for (slot, &color) in slots.into_iter().zip(colors) {
        world.set_tile(slot.x, slot.y, mur_glitch_core::cradle::cube(color).0);
    }
}

fn drawn(draw: impl Fn(&mut Canvas)) -> Vec<Draw> {
    let mut sketch = Canvas::default();
    draw(&mut sketch);
    sketch.list
}

#[test]
fn the_key_brings_a_cube_and_a_word() {
    for device in [Device::Keys, Device::Touch] {
        let who = Host::Seat(4);
        let mut trip = visit(&format!("cradle-{device:?}"), device, "ru", who);
        let scene = trip.scene();
        let (words, is_button) = scene.plate_words().expect("он рядом");
        assert_eq!(words, ["E - познакомиться"]);
        assert!(is_button);
        assert_eq!(scene.marked().unwrap().0.deed, Deed::Host);
        trip.press(Action::Use);
        trip.live(0.1);
        let scene = trip.scene();
        assert_eq!(scene.world.bag.count_of(toy(4)), 1);
        assert_eq!(scene.plate_words().unwrap().0, ["E - поговорить"]);
        let (speaker, speech) = scene.world.cradle.as_ref().unwrap().speech().unwrap();
        assert_eq!((speaker, speech.text), (who, words::gift(4)));
        let at = scene.world.host_place(who);
        let bubble = drawn(|sketch| scene.draw_cradle_speech(sketch, EVERYWHERE));
        let [Draw::Rect(edge, _), ..] = bubble[..] else {
            panic!("облачко есть");
        };
        assert!(edge.x < at.x && at.x < edge.right() && edge.bottom() < at.y - 40.);
        // Палец по облачку — тоже E: он рассказывает дальше.
        if device == Device::Touch {
            trip.live(0.5);
            poke(&mut trip);
            let cradle = trip.scene().world.cradle.as_ref().unwrap();
            assert_ne!(cradle.speech().unwrap().1.text, words::gift(4));
        }
    }
}

#[test]
fn nothing_of_it_is_seen_at_home_or_from_the_cabin() {
    let mut trip = visit("cradle-seen", Device::Keys, "ru", Host::Kitten);
    let scene = trip.scene();
    let count = |scene: &Scene| {
        let glade = drawn(|sketch| scene.draw_cradle(sketch, EVERYWHERE));
        let isles = drawn(|sketch| scene.draw_isles(sketch, EVERYWHERE));
        (glade.len(), isles.len())
    };
    let (glade, isles) = count(scene);
    assert!(glade > 0 && isles > 0);
    scene.world.hero.indoors = true;
    assert_eq!(count(scene), (0, 0));
}

/// Новый мир есть среди всего, на что смотрит линза, и кнопка под рассказом выбирает к нему курс.
#[test]
fn the_lens_shows_the_new_world_and_sets_the_course() {
    let mut world = home(PLAYER, false);
    assert!(world.sights().contains(&SightSpot::Cradle));
    let sighting = world.sighting(SightSpot::Cradle);
    assert_eq!(sighting.name, "Новый мир");
    assert!(sighting.offer.is_some());
    let view = world.view(SightSpot::Cradle, 0., None);
    let cradle = view.cradle.unwrap();
    assert!(cradle.is_chosen && !cradle.is_here && !cradle.is_target);
    world.set_course(Port::Cradle);
    let view = world.view(SightSpot::Cradle, 0., None);
    assert!(view.cradle.unwrap().is_target);
    assert_eq!(world.sighting(SightSpot::Cradle).offer, None);
}

/// Имя на камне сложили, а его уже носит роща: над камнем написано, чьё оно и в какой стороне.
#[test]
fn a_taken_name_shows_whose_it_is() {
    let mut trip = visit("cradle-taken", Device::Touch, "ru", Host::Kitten);
    let titles = |trip: &mut Trip| {
        let scene = trip.scene();
        let isles = drawn(|sketch| scene.draw_isles(sketch, EVERYWHERE));
        let back = folk::DARK.alpha(0.6);
        let is_back = |draw: &&Draw| matches!(draw, Draw::Rect(_, color) if *color == back);
        isles.iter().filter(is_back).count()
    };
    let named = titles(&mut trip);
    assert_eq!(named, 7);
    lay(&mut trip.scene().world, 2, &[SCALE[0], SCALE[0]]);
    trip.live(0.5);
    assert_eq!(titles(&mut trip), named, "котёнок ещё читает");
    trip.live(1.);
    let cradle = trip.scene().world.cradle.as_ref().unwrap();
    assert_eq!(cradle.refused(), Some((2, 0)));
    assert_eq!(titles(&mut trip), named + 1);
}

/// Котёнок рисует сам: вместо поляны он ждёт у пунктира на новом островке, а с именем домик вырастает.
#[test]
fn the_kitten_waits_beside_his_own_drawing() {
    let mut trip = Trip::new("cradle-own", Device::Touch);
    let player = worlds::player(&trip.app.profile, Device::Touch);
    trip.app.start_world(returned(player, build_house), None);
    let scene = trip.scene();
    let kitten = scene.world.host_place(Host::Kitten);
    let isle = scene.world.land.isles[9].clone();
    assert!(isle.frame().contains(kitten.x, kitten.y - 8.));
    // Клетка пунктира чуть подсвечена.
    let dashes = |scene: &Scene| {
        let isles = drawn(|sketch| scene.draw_isles(sketch, isle.frame()));
        let is_cell = |draw: &&Draw| matches!(draw, Draw::Rect(area, _) if area.w == 16.);
        isles.iter().filter(is_cell).count()
    };
    assert_eq!(dashes(scene), isle.bricks().count());
    // Рядом с котёнком — буква E, и он говорит, чей это двор.
    scene.world.hero.teleport(kitten.offset(-12., -11.));
    trip.live(0.3);
    let scene = trip.scene();
    assert_eq!(scene.plate_words().unwrap().0, ["E - поговорить"]);
    let near = scene.hosts_in(isle.frame(), AROUND);
    assert_eq!(near.map(|(who, _)| who).collect::<Vec<_>>(), [Host::Kitten]);
    trip.press(Action::Use);
    trip.live(0.1);
    let speech = trip.scene().world.cradle.as_ref().unwrap().speech();
    let (who, speech) = speech.unwrap();
    assert!(who == Host::Kitten && speech.text.starts_with("Узнаёшь?"));

    lay(&mut trip.scene().world, 9, &[SCALE[6], SCALE[3]]);
    trip.live(8.);
    assert!(trip.said("Котёнок построил это сам — впервые!"));
    assert_eq!(dashes(trip.scene()), 0, "пунктира больше нет");
    let world = &trip.scene().world;
    let title = world.cradle.as_ref().unwrap().places()[9].title();
    assert_eq!(title, "Уголок «Ви-ра»");
}

/// Имена есть у всего: лента говорит, что поёт весь новый мир, и на камне перед котиком отзываются кубики.
#[test]
fn the_whole_world_sings_when_everything_has_a_name() {
    let mut trip = visit("cradle-whole", Device::Touch, "ru", Host::Kitten);
    for (isle, second) in [(2, SCALE[1]), (3, SCALE[2])] {
        assert!(!trip.said("Слышишь?"));
        lay(&mut trip.scene().world, isle, &[SCALE[0], second]);
        trip.live(5.);
    }
    assert!(trip.said("Слышишь? Это поёт весь новый мир"));
}

/// Всё, что говорят в новом мире, и всё, что о нём говорит игра.
fn chapter_lines() -> Vec<String> {
    let mut lines: Vec<String> = Vec::new();
    let known = Shape::ALL.into_iter().map(Model::Known);
    let dreams = (0..NIGHTS as u8).map(Drawing::Dream);
    let drawings = [Drawing::Corner(corner())].into_iter().chain(dreams);
    for model in known.chain(drawings.map(Model::Own)) {
        let site = |notes| Site {
            model: model.clone(),
            notes,
        };
        let place = site(vec![6, 7, 6]);
        lines.extend([true, false].map(|side| words::points(&place, side)));
        lines.extend([2, 3].map(|laid| words::taken(&place, laid)));
        lines.extend([words::grows(&place), place.title()]);
        if model.is_own() {
            let both = [place, site(vec![])];
            lines.extend(
                both.iter()
                    .flat_map(|site| [0, 1].map(|turn| words::drawn(site, turn))),
            );
        }
    }
    lines.extend((0..7).flat_map(|seat| [words::gift(seat), words::thanks(seat)]));
    let plain = [
        words::LANDED,
        words::BACK,
        words::BACK_TO_DRAWING,
        words::BUILDER,
        words::ENDLESS,
        words::INVITES,
        words::NO_ROOM,
        words::WHOLE,
        words::FIRST_OWN,
        words::NEXT_OWN,
        words::LAST_OWN,
    ];
    let plain = plain.into_iter().chain(words::MEMORIES);
    let plain = plain.chain(words::NAMELESS).chain(words::COMPLETE);
    lines.extend(plain.chain(words::BUILT).map(Into::into));

    // Дома: линза, доска склада и страница истории.
    let mut world = home(PLAYER, false);
    let mut look = |world: &GameWorld| {
        let sighting = world.sighting(SightSpot::Cradle);
        lines.extend([sighting.name, sighting.story, sighting.cargo]);
        for guide in [Guide::Computer, Guide::Stargazer] {
            lines.push(world.guide_words(guide, SightSpot::Cradle));
        }
        lines.extend(world.course_words());
        for act in world.story_page() {
            lines.push(act.title.into());
            lines.extend(
                act.todos
                    .into_iter()
                    .flat_map(|todo| [todo.text, todo.detail]),
            );
        }
    };
    look(&world);
    let answer = world.set_course(Port::Cradle);
    look(&world);
    let told = answer.words(&world);
    let events = [
        VoyageEvent::Loaded(Port::Cradle),
        VoyageEvent::Count(Port::Cradle),
        VoyageEvent::SendOff,
    ];
    let events: Vec<String> = events.map(|event| event.words(&world)).into();
    world.echo.song.visited = true;
    look(&world);
    lines.push(told);
    lines.extend(events);
    lines.push(Hitch::Empty(Port::Cradle).words(&world));
    lines.push(world.flight_words());

    // Там: карточка на каждом шаге и блоки в рюкзаке.
    let mut world = landed(PLAYER);
    let mut cards = |world: &mut GameWorld| {
        world.play(Input::default());
        if let Some(card) = world.now(false) {
            lines.extend([card.text, card.title, card.detail, card.counter.into()]);
        }
        for act in world.story_page() {
            lines.push(act.title.into());
            lines.extend(
                act.todos
                    .into_iter()
                    .flat_map(|todo| [todo.text, todo.detail]),
            );
        }
    };
    cards(&mut world);
    for seat in 0..7 {
        let left = world.bag.add(
            &world.catalog,
            mur_glitch_core::inventory::Stack::new(toy(seat), 1),
        );
        assert!(left.is_empty());
        cards(&mut world);
    }
    // «Лу-лу» зовут рощу, «На-лу-на» — озеро: карточка просит третий кубик, а потом сломать крайний.
    let [lu, na] = [SCALE[0], SCALE[1]];
    for taken in [&[lu, lu][..], &[na, lu, na]] {
        lay(&mut world, 2, taken);
        cards(&mut world);
    }
    let sighting = world.sighting(SightSpot::Cradle);
    lines.extend([sighting.name, sighting.story, sighting.cargo]);
    lines.extend((0..7).map(|seat| world.catalog.item_name(toy(seat)).to_owned()));
    lines.extend(
        [
            "Котёнок подхватил тебя у самой земли! В новом мире не пропадают",
            "Mura летит в новый мир.",
            "Mura прилетает из нового мира!",
            "Туда пока нельзя: в новый мир летают из Мурграда.",
            "Котолёт → «Новый мир»",
            "[E] — красная кнопка: летим в новый мир!",
            "Летим в новый мир…",
            "Рейс в новый мир! Кто в кабине — летит. 10… 9… 8…",
            "Котолёт полетит в новый мир, если собрать груз. Поставь доску склада и сундуки рядом!",
            "Это пусть останется: копай чуть в стороне!",
            "всегда утро",
            "E - послушать",
            "Он на карте полётов: выбери его в котолёте",
            "Строй что хочешь",
            "Блоки тут не кончаются, а котолёт готов домой в любую минуту",
        ]
        .map(Into::into),
    );
    lines.retain(|line| !line.is_empty());
    lines.sort();
    lines.dedup();
    lines
}

/// Новый мир переведён на все языки, и в переводах не осталось русских букв.
#[test]
fn the_new_world_speaks_every_language() {
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    let mut left = Vec::new();
    for line in chapter_lines() {
        for code in ["en", "es", "pt", "id", "tr"] {
            let shown = Lang::from_code(code).shown(&line).into_owned();
            if is_russian(&shown) {
                left.push(format!("{code}: {line} → {shown}"));
            }
        }
    }
    assert!(left.is_empty(), "{}", left.join("\n"));
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test cradle_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn cradle_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    let shots = std::env::var("MUR_SHOTS").unwrap_or_default();
    let is_wanted = |name: &str| shots.is_empty() || shots.split(',').any(|shot| shot == name);
    for (device, code) in [(Device::Keys, "ru"), (Device::Touch, "ru")] {
        let save = |name: &str, trip: &mut Trip| {
            let (wide, tall) = trip.app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{name}-{device:?}-{code}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        for (name, who) in [
            ("glade", Host::Kitten),
            ("seat", Host::Seat(1)),
            ("last", Host::Seat(6)),
        ] {
            if !is_wanted(name) {
                continue;
            }
            let mut trip = visit(&format!("cradle-{name}-{device:?}"), device, code, who);
            if name == "seat" {
                trip.press(Action::Use);
                trip.live(0.5);
            }
            save(name, &mut trip);
        }
        for (name, time) in [("lens-day", 0.4), ("lens-night", 0.9)] {
            if is_wanted(name) {
                let mut trip = by_the_lens(&format!("cradle-{name}-{device:?}"), device, time);
                save(name, &mut trip);
            }
        }
        if is_wanted("grows") {
            let mut trip = visit(
                &format!("cradle-grows-{device:?}"),
                device,
                code,
                Host::Kitten,
            );
            let world = &mut trip.scene().world;
            let isle = world.land.isles[2].clone();
            let at = center((isle.slots()[2].x + 2, isle.cell.y));
            world.hero.teleport(at.offset(0., -3.));
            for seat in 0..7 {
                let stack = mur_glitch_core::inventory::Stack::new(toy(seat), 1);
                world.bag.add(&world.catalog, stack);
            }
            trip.live(0.5);
            lay(&mut trip.scene().world, 2, &[SCALE[4]]);
            trip.live(0.3);
            save("grows-1", &mut trip);
            lay(&mut trip.scene().world, 2, &[SCALE[4], SCALE[5]]);
            for n in 2..7 {
                trip.live(0.9);
                save(&format!("grows-{n}"), &mut trip);
            }
        }
        if is_wanted("song") {
            let mut trip = visit(
                &format!("cradle-song-{device:?}"),
                device,
                code,
                Host::Flower,
            );
            trip.live(7.);
            trip.press(Action::Use);
            trip.live(1.);
            save("song", &mut trip);
        }
        if is_wanted("own-home") {
            let mut trip = Trip::new(&format!("cradle-own-home-{device:?}"), device);
            let player = worlds::player(&trip.app.profile, device);
            let mut world = home(player, false);
            build_house(&mut world);
            let x = world.land.camp.x - 55;
            let y = i32::from(world.land.surface[x as usize]) - 2;
            world.hero.teleport(center((x, y)));
            trip.app.start_world(world, None);
            trip.live(1.);
            save("own-home", &mut trip);
        }
        for night in 0..=NIGHTS {
            let name = format!("own{night}");
            if !is_wanted(&name) {
                continue;
            }
            let mut trip = Trip::new(&format!("cradle-{name}-{device:?}"), device);
            let player = worlds::player(&trip.app.profile, device);
            let world = returned(player, |world| {
                // Нулевой — домик, а дальше сны по порядку.
                if night == 0 {
                    return build_house(world);
                }
                let nights = (0..night - 1).map(|night| Cell {
                    x: -1,
                    y: night as i32,
                });
                world.echo.song.drawn.extend(nights);
            });
            trip.app.start_world(world, None);
            let world = &mut trip.scene().world;
            for seat in [3, 5, 6] {
                let stack = mur_glitch_core::inventory::Stack::new(toy(seat), 1);
                world.bag.add(&world.catalog, stack);
            }
            let isle = world.land.isles[9].clone();
            let kitten = world.host_place(Host::Kitten);
            world.hero.teleport(kitten.offset(-14., -11.));
            trip.live(0.4);
            trip.press(Action::Use);
            trip.live(1.);
            save(&format!("{name}-1"), &mut trip);
            lay(
                &mut trip.scene().world,
                9,
                &[SCALE[night % 7], SCALE[(night + 3) % 7]],
            );
            trip.live(2.6);
            save(&format!("{name}-2"), &mut trip);
            trip.live(5.);
            let at = center((isle.yard().x, isle.cell.y));
            trip.scene().world.hero.teleport(at.offset(110., -3.));
            trip.live(0.5);
            save(&format!("{name}-3"), &mut trip);
        }
        for i in 0..9 {
            let name = format!("isle{i}");
            if !is_wanted(&name) {
                continue;
            }
            let mut trip = visit(
                &format!("cradle-{name}-{device:?}"),
                device,
                code,
                Host::Kitten,
            );
            let scene = trip.scene();
            let isle = scene.world.land.isles[i].clone();
            let at = center((isle.yard().x, isle.cell.y));
            scene.world.hero.teleport(at.offset(-70., -3.));
            trip.live(1.);
            save(&name, &mut trip);
        }
    }
}
