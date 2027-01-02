//! Котёнок звезды глазами игрока: буква E и плашка, облачко, круги стука сквозь землю и глаза в темноте.
use super::*;
use crate::{
    scene::{now::crosses, pages::tests::poke, rocket::tests::PLAYER, Trip},
    screen::Device,
    tr::Lang,
    worlds, Action,
};
use mur_glitch_core::{
    afar::{
        pal::{chat, meeting, runaway, RUNS},
        tales::{line_of, tale, TALES},
        temper, Name, ROUND,
    },
    body::center,
    canvas::Draw,
    catalog::Tile,
    godot::Variant,
    hero::Keys,
    legacy_save::LegacySave,
    paws::Hands,
    terrain::Biome,
    world::{GameWorld, Guide, Input, KnockStage, Player, Port, SightSpot, Speech, StarPhase},
    worldgen::Cell,
};

const EVERYWHERE: Rect = Rect::new(-1e5, -1e5, 2e5, 2e5);
const HOME: i64 = 31337;

/// Мурград, где звезде с котёнком такого нрава уже дали имя, а у лагеря стоит заправленный котолёт с гостинцами.
pub(in crate::scene) fn pad(name: Name, wanted: Temper, player: Player) -> GameWorld {
    let mut world = GameWorld::new(HOME, Biome::Meadow, player);
    world.knock.stage = KnockStage::Done;
    let number = (0..ROUND).find(|&i| temper(HOME, i) == wanted).unwrap();
    world.befriend_star(name);
    let Cell { x, y } = world.land.camp;
    let pad = x + 30;
    for x in pad - 2..=pad + 2 {
        (0..=y).for_each(|y| world.set_tile(x, y, Tile::AIR.0));
        world.set_tile(x, y + 1, Tile::STONE.0);
    }
    let mut data = world.save();
    let afar = data.get_mut("game").unwrap().get_mut("afar").unwrap();
    afar.set("phase", 3);
    afar.set("friends", (0..number as i64).collect::<Variant>());
    let voyage = data.get_mut("voyage").unwrap();
    voyage.set("rocket_cell", Cell { x: pad, y });
    voyage.set("rocket_build", 1.);
    voyage.set("fuel", 1.);
    let port = format!("star/{}", name.number());
    voyage.set("loaded_for", port.as_str());
    voyage.set("target", port.as_str());
    GameWorld::open(LegacySave { data }, player).unwrap()
}

/// Звезда, на которую котолёт только что сел. Живёт на ней котёнок такого нрава.
pub(in crate::scene) fn landed(name: Name, wanted: Temper, player: Player) -> GameWorld {
    let mut world = pad(name, wanted, player);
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
    press(&mut world, center((hatch.x, hatch.y)));
    let corner = world.room().expect("котик в кабине").corner;
    press(&mut world, corner.offset(168., -11.));
    assert!(world.voyage.countdown.is_some(), "красная кнопка нажата");
    for _ in 0..990 {
        world.hero.hp = world.traits.max_hp;
        world.play(Input::default());
    }
    assert_eq!(world.star_name(), Some(name), "котолёт сел");
    // Всё, что говорили в пути, уже прочитали.
    world.said.clear();
    world.voyage.events.clear();
    world.ear.cues.clear();
    world
}

pub(in crate::scene) fn star() -> Name {
    Name::new([4, 3, 0]).unwrap()
}

/// Котик стоит рядом с котёнком звезды.
pub(in crate::scene) fn visit(name: &str, home: Device, code: &str, wanted: Temper) -> Trip {
    let mut trip = Trip::new(name, home);
    trip.app.profile.language = code.into();
    let player = worlds::player(&trip.app.profile, home);
    let mut world = landed(star(), wanted, player);
    let at = world.pal.as_ref().unwrap().at;
    world.hero.teleport(at.offset(-9., -13.));
    if wanted == Temper::Climber {
        // Падает сверху, и с зажатым «вверх» лапы цепляются за площадку когтеточки.
        world.hero.teleport(at.offset(-9., -40.));
        for i in 0..120 {
            let keys = Keys {
                up: i > 12 && world.hero.ledge.is_none(),
                ..Keys::default()
            };
            world.play(Input {
                keys,
                ..Input::default()
            });
        }
        assert!(world.hero.ledge.is_some(), "котик наверху");
    }
    trip.app.start_world(world, None);
    trip.live(0.4);
    trip
}

fn bubbles(scene: &Scene) -> Vec<Draw> {
    let mut sketch = Canvas::default();
    scene.draw_pal_speech(&mut sketch, EVERYWHERE);
    sketch.list
}

fn lights(scene: &Scene) -> usize {
    let mut shine = Canvas::default();
    scene.draw_pal_lights(&mut shine, EVERYWHERE);
    shine.list.len()
}

fn is_drawn(scene: &Scene) -> bool {
    let mut sketch = Canvas::default();
    scene.draw_pal(&mut sketch, EVERYWHERE);
    !sketch.list.is_empty()
}

#[test]
fn a_plate_says_what_the_key_does() {
    for (wanted, plate) in [
        (Temper::Digger, "E - познакомиться"),
        (Temper::Climber, "E - познакомиться"),
        (Temper::Sweet, "E - угостить"),
        (Temper::Homebody, "E - поговорить"),
        (Temper::Singer, "E - спеть имя"),
        (Temper::Silent, "E - поговорить"),
    ] {
        let mut trip = visit(&format!("pal-{wanted:?}"), Device::Keys, "ru", wanted);
        let scene = trip.scene();
        let (words, is_button) = scene.plate_words().expect("котёнок рядом");
        assert_eq!(words, [plate], "{wanted:?}");
        assert!(is_button, "на телефоне плашка — кнопка");
        assert_eq!(scene.marked().unwrap().0.deed, Deed::Pal);
    }
}

/// Котёнок зовёт с холма, а котик внизу: облачко не прячется ни за краем кадра, ни под полосками, картой и карточкой. Рядом
/// с котиком оно, как и прежде, висит над головой.
#[test]
fn his_words_are_never_hidden() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = visit(&format!("pal-words-{home:?}"), home, "ru", Temper::Sweet);
        let scene = trip.scene();
        let pal = scene.world.pal.as_ref().unwrap();
        let (at, speech) = (pal.at, pal.speech().expect("он зовёт"));
        let mut moved = 0;
        for down in (0..=170).step_by(10) {
            for right in (-240_i32..=240).step_by(20) {
                let beside = at.offset(right.into(), (down - 13).into());
                scene.world.hero.teleport(beside);
                scene.camera = scene.aim();
                let Some((feet, bubble, room)) = scene.pal_bubble(scene.frame()) else {
                    continue;
                };
                let place = bubble.place(feet, room);
                let (x, y) = scene.onto((place.x as i32, place.y as i32));
                let area = [x, y, place.w as i32, place.h as i32];
                let is_high = |panel: &[i32; 4]| panel[1] < 90;
                let mut panels = scene.panels().into_iter().filter(is_high);
                let is_clear = y >= 0 && panels.all(|panel| !crosses(area, panel));
                assert!(is_clear, "{home:?} {right} {down}: {area:?}");
                // Картинка делает облачко выше, а низ его над головой тот же.
                let natural = scene.bubble(&speech, COLUMNS, LOW).place(feet, room);
                let (low, usual) = (place.bottom(), natural.bottom());
                let is_near = down <= 30 && right.abs() <= 100;
                assert!(!is_near || low == usual, "{home:?} {right} {down}");
                moved += i32::from(low > usual);
            }
        }
        assert!(moved > 20, "{home:?}: {moved}");
    }
}

/// Нажали E — подружились, а облачко с первой радостью висит над ним и его не закрывает.
#[test]
fn the_key_makes_friends_and_he_speaks_above_his_head() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = visit(&format!("pal-{home:?}"), home, "ru", Temper::Digger);
        let scene = trip.scene();
        let speech = scene.world.pal.as_ref().unwrap().speech().unwrap();
        assert_eq!(speech.text, Temper::Digger.plea(), "услышал и позвал сам");
        trip.live(0.4);
        trip.press(Action::Use);
        trip.live(0.1);
        let scene = trip.scene();
        let pal = scene.world.pal.as_ref().unwrap();
        assert!(pal.is_friend);
        assert_eq!(pal.speech().unwrap().text, Temper::Digger.joy());
        let at = pal.at;
        let [Draw::Rect(edge, _), ..] = bubbles(scene)[..] else {
            panic!("облачко есть");
        };
        assert!(edge.x < at.x && at.x < edge.right() && edge.bottom() < at.y - 12.);
        assert!(is_drawn(scene));
        // Дальше E листает облачка, а на телефоне их листает и палец.
        trip.live(0.5);
        if home == Device::Touch {
            poke(&mut trip);
        } else {
            trip.press(Action::Use);
            trip.live(0.1);
        }
        let pal = trip.scene().world.pal.as_ref().unwrap();
        assert_ne!(pal.speech().unwrap().text, Temper::Digger.joy());
    }
}

/// Подружились — котёнок рассказывает, и над строчкой сказки стоит её сцена. У остальных его слов картинки нет.
fn befriended(name: &str, home: Device, wanted: Temper) -> (Trip, Speech) {
    let mut trip = visit(name, home, "ru", wanted);
    trip.press(Action::Use);
    for _ in 0..4 {
        trip.live(0.7);
        let speech = trip.scene().world.pal.as_ref().unwrap().speech().unwrap();
        if line_of(&speech.text).is_some() {
            return (trip, speech);
        }
        let (at, bubble, room) = trip.scene().pal_bubble(EVERYWHERE).unwrap();
        let plain = trip.scene().bubble(&speech, COLUMNS, LOW);
        assert_eq!(bubble.place(at, room), plain.place(at, room));
        trip.press(Action::Use);
    }
    panic!("{wanted:?}: строчки сказки нет");
}

#[test]
fn a_line_of_the_tale_comes_with_its_scene() {
    for (home, wanted) in [
        (Device::Keys, Temper::Digger),
        (Device::Touch, Temper::Digger),
        (Device::Touch, Temper::Climber),
    ] {
        let name = format!("pal-line-{home:?}-{wanted:?}");
        let (mut trip, speech) = befriended(&name, home, wanted);
        let scene = trip.scene();
        let (at, bubble, room) = scene.pal_bubble(scene.frame()).unwrap();
        let place = bubble.place(at, room);
        let plain = scene.bubble(&speech, COLUMNS, LOW).place(at, room);
        assert!(place.h > plain.h + 50., "{home:?}: {place:?}");
        let (_, top) = scene.onto((place.x as i32, place.y as i32));
        assert!(top >= 0, "{home:?} {wanted:?}: {top}");
    }
}

/// Чего котёнок ждёт, нарисовано в его облачке: у молчуна слов и вовсе нет. А с проказником играют — нести ему нечего.
#[test]
fn what_he_longs_for_is_drawn_in_his_bubble() {
    for wanted in Temper::ALL {
        let mut trip = visit(
            &format!("pal-longs-{wanted:?}"),
            Device::Touch,
            "ru",
            wanted,
        );
        let scene = trip.scene();
        let speech = scene.world.pal.as_ref().unwrap().speech().unwrap();
        if speech.text != wanted.plea() {
            assert_eq!(wanted, Temper::Rascal, "{}", speech.text);
            continue;
        }
        let (at, bubble, room) = scene.pal_bubble(EVERYWHERE).unwrap();
        let is_drawn = wanted != Temper::Rascal;
        assert_eq!(bubble.picture.is_some(), is_drawn, "{wanted:?}");
        let plain = scene.bubble(&speech, COLUMNS, LOW);
        let wider = bubble.place(at, room).w > plain.place(at, room).w + 30.;
        assert_eq!(wider, is_drawn, "{wanted:?}");
    }
}

/// В пещере туман закрывал бы облачку края: слова котёнка, которого видно, лежат поверх него.
#[test]
fn his_words_lie_above_the_fog() {
    let (mut trip, _) = befriended("pal-fog-words", Device::Touch, Temper::Digger);
    let scene = trip.scene();
    let mut sketch = Canvas::default();
    scene.draw_pal_speech(&mut sketch, scene.frame());
    let paper = &sketch.list[1];
    assert!(paper.bounds().w > 90.);
    assert!(scene.shine.list.contains(paper) && !scene.sketch.list.contains(paper));
}

/// Облачко любой строчки на любом языке — вместе со сценой, и всё нарисованное лежит на нём.
#[test]
fn every_scene_stays_on_its_bubble() {
    let (mut trip, _) = befriended("pal-scenes", Device::Touch, Temper::Digger);
    let scene = trip.scene();
    let at = scene.world.pal.as_ref().unwrap().at;
    for code in ["ru", "en", "es", "pt", "id", "tr"] {
        scene.lang = Lang::from_code(code);
        for text in TALES.iter().flat_map(|tale| tale.lines) {
            let speech = Speech {
                text: text.into(),
                age: 2.,
                left: 6.,
            };
            let bubble = scene.line_bubble(&speech, COLUMNS, LOW);
            let place = bubble.place(at, EVERYWHERE);
            assert!(REACH.moved(at).encloses(place), "{code}: {text}");
            let mut sketch = Canvas::default();
            sketch.move_to(at);
            bubble.draw(&mut sketch, at, EVERYWHERE);
            let paper = place.grow(1.6);
            let out = sketch.list.iter().map(Draw::bounds).filter(|part| {
                // Хвостик показывает вниз, на котёнка.
                let is_tail = part.w <= 3. && part.y >= place.bottom() - 2.;
                !is_tail && !paper.encloses(*part)
            });
            assert_eq!(out.collect::<Vec<_>>(), [], "{code}: {text}");
        }
    }
}

/// Котёнок далеко за краем кадра: волна стука идёт от того края, где он. В комнате её не видно, а замолчал — и её нет.
#[test]
fn a_far_knock_ripples_from_his_edge_of_the_frame() {
    let mut trip = Trip::new("pal-echo", Device::Touch);
    let player = worlds::player(&trip.app.profile, Device::Touch);
    trip.app
        .start_world(landed(star(), Temper::Digger, player), None);
    trip.live(0.1);
    let scene = trip.scene();
    let hero = scene.world.hero.position;
    let frame = Rect::new(hero.x - 160., hero.y - 90., 320., 180.);
    let way = scene.world.pal.as_ref().unwrap().at - hero;
    assert!(way.x.abs() > 400., "котёнок далеко");
    // Левый и правый край волны.
    let ripple = |scene: &mut Scene, struck: f64| {
        scene.world.pal.as_mut().unwrap().struck = struck;
        let mut shine = Canvas::default();
        scene.draw_pal_lights(&mut shine, frame);
        let across = shine.list.iter().map(|draw| match draw {
            Draw::Line { from, .. } => from.x,
            draw => panic!("{draw:?}"),
        });
        let (low, high) = (f32::min, f32::max);
        let ends = (across.clone().reduce(low), across.reduce(high));
        ends.0.zip(ends.1)
    };
    let (left, right) = ripple(scene, 0.3).expect("волна видна");
    let edge = if way.x > 0. { frame.right() } else { frame.x };
    assert!(
        ((left + right) / 2. - edge).abs() < 2.,
        "{left} {right} {edge}"
    );
    // Дальше она расходится.
    let (from, to) = ripple(scene, 0.6).unwrap();
    assert!(from < left && to > right);
    assert_eq!(ripple(scene, 5.), None);
    scene.world.hero.indoors = true;
    assert_eq!(ripple(scene, 0.3), None);
}

/// Стук светится сквозь землю и туман, а сам котёнок — только там, где уже видно.
#[test]
fn rings_shine_through_the_fog() {
    let mut trip = visit("pal-fog", Device::Keys, "ru", Temper::Digger);
    let scene = trip.scene();
    scene.world.pal.as_mut().unwrap().struck = 0.3;
    let near = lights(scene);
    scene.world.explored.fill(0);
    let far = lights(scene);
    assert!(near > far && far > 0, "{near} и {far}");
    scene.world.pal.as_mut().unwrap().struck = 5.;
    assert_eq!(lights(scene), 0, "не стучит — и не светится");
    scene.world.hero.indoors = true;
    assert!(
        !is_drawn(scene) && bubbles(scene).is_empty(),
        "из кабины его не видно"
    );
}

/// У молчуна видно одни глаза, пока рядом не посветили.
#[test]
fn a_silent_one_is_only_eyes_until_there_is_light() {
    let mut trip = visit("pal-eyes", Device::Keys, "ru", Temper::Silent);
    let scene = trip.scene();
    assert!(!is_drawn(scene) && lights(scene) > 0);
    assert!(scene.portrait(scene.world.pal.as_ref().unwrap()).hides());
    scene.world.pal.as_mut().unwrap().is_friend = true;
    assert!(is_drawn(scene));
}

/// Всё, что в этой главе говорят котята, и то, что о них скажет мир.
fn chapter_lines() -> Vec<String> {
    let mut lines: Vec<String> = Vec::new();
    for wanted in Temper::ALL {
        lines.extend([wanted.plea(), wanted.wish(), wanted.joy()].map(Into::into));
        lines.extend((0..3).map(|asked| chat(wanted, asked).into()));
    }
    lines.extend((0..RUNS).map(|run| runaway(run).into()));
    for (round, told) in TALES.iter().enumerate() {
        lines.push(told.title.into());
        for seat in 0..ROUND {
            // У каждой звезды третий слог — своя подвеска, а второй — своя причуда.
            let name = Name::new([seat as u8; 3]).unwrap();
            let next = Temper::ALL[seat];
            lines.extend(meeting(next, name.keepsake(), (tale(round), seat), next));
            lines.push(format!(
                "Посадка! Это звезда «{}». {}",
                name.title(),
                name.quirk().words()
            ));
            let sound = next.sound();
            lines.push(format!(
                "Стучит новая звезда: «{sound}». Ответь — позвони в колокольчик у Большого дерева!"
            ));
        }
    }
    let player = PLAYER;
    for wanted in Temper::ALL {
        let mut world = landed(star(), wanted, player);
        let mut cards = |world: &mut GameWorld| {
            for _ in 0..90 {
                world.play(Input::default());
            }
            let card = world.now(false).unwrap();
            lines.extend([card.text, card.title, card.detail, card.counter.into()]);
            lines.append(&mut world.said);
        };
        cards(&mut world);
        let at = world.pal.as_ref().unwrap().at;
        world.hero.teleport(at.offset(-30., -11.));
        cards(&mut world);
        world.pal.as_mut().unwrap().is_friend = true;
        cards(&mut world);
        let stars = [star(), Name::new([1, 2, 3]).unwrap()];
        for spot in stars.map(|name| SightSpot::Star(Some(name))) {
            for guide in [Guide::Computer, Guide::Stargazer] {
                lines.push(world.guide_words(guide, spot));
            }
            let sighting = world.sighting(spot);
            lines.extend([sighting.name, sighting.story, sighting.cargo]);
        }
    }
    lines.extend(home_lines(player));
    lines.retain(|line| !line.is_empty());
    lines.sort();
    lines.dedup();
    lines
}

/// Дома: стук, имя, курс к звезде, полёт и колокольчик на дереве.
fn home_lines(player: Player) -> Vec<String> {
    let mut lines: Vec<String> = Vec::new();
    let mut world = GameWorld::new(HOME, Biome::Meadow, player);
    world.knock.stage = KnockStage::Done;
    world.clock.time = 0.85;
    for phase in [StarPhase::Calls, StarPhase::Hears] {
        world.afar.phase = phase;
        lines.extend(world.bell_hint().map(Into::into));
        let sighting = world.sighting(SightSpot::Star(None));
        lines.extend([sighting.name, sighting.story]);
        for guide in [Guide::Computer, Guide::Stargazer] {
            lines.push(world.guide_words(guide, SightSpot::Star(None)));
        }
    }
    world.befriend_star(star());
    let to = Port::Star(star());
    lines.push(world.set_course(to).words(&world));
    lines.extend(world.course_words());
    for guide in [Guide::Computer, Guide::Stargazer] {
        lines.push(world.guide_words(guide, SightSpot::Star(Some(star()))));
    }
    let sighting = world.sighting(SightSpot::Star(Some(star())));
    lines.extend([sighting.name, sighting.story, sighting.cargo]);
    let name = star().title();
    for line in [
        "Колокольчик звенит сам, а под лапами тихо. Подними голову: в небе мигает звезда!",
        "Звезда опять стучит. Ответь ей — позвони в колокольчик у Большого дерева!",
        "Звезда повторила твой стук! Теперь её видно в телескоп.",
        "Пушок-сосед: Это не снизу! Гляди, звезда мигает в такт. Она тоже стучит!",
        "Пушок-сосед: Она тебя слышит! А имени у неё нет. Загляни ночью в телескоп и придумай!",
        "До колокольчика далеко? Постучи лапой там, где светится земля: звезда увидит!",
        "Звезда «{}» загорелась на карте полётов!",
        "Mura даёт звезде имя: «{}»!",
        "Mura летит к звезде «{}».",
        "Mura прилетает со звезды «{}»!",
        "Рейс к звезде «{}»! Кто в кабине — летит. 10… 9… 8…",
        "Новый друг! Колокольчик «{}» теперь у тебя: вези его домой, на Большое дерево.",
        "Колокольчик «{}» висит на Большом дереве. Теперь он звенит каждый вечер!",
        "Сказка «Где второй носок?» сложилась! Тим и Кир ставят у дерева кукольный театр: пойдём смотреть!",
        "Кукольный театр",
        "E - смотреть сказку",
        "E - дальше",
        "Ура! А ещё раз расскажете?",
        "Конец! А в небе ещё много звёзд, и каждая стучит по-своему.",
        "Земля тихонько мурлычет: сказка понравилась и Мурре. Она улыбается во сне!",
        "Посмотри сказку в театре",
        "Тим и Кир ждут тебя у Большого дерева",
        "Тим и Кир сыграли сказку «Где второй носок?» — Mura",
        "Кто-то мигает в темноте и молчит. Посвети ему: поставь рядом лампу!",
        "Красиво! Но это не я. Попробуй ещё: я подожду.",
        "Заправка пошла! Тени вышли проводить котолёт: «Возвращайся!»",
        "Груз в трюме котолёта! Летим к звезде «{}».",
        "Летим к звезде «{}»! 10… 9… 8…",
        "Летим к звезде «{}»…",
        "[E] — красная кнопка: летим к звезде «{}»!",
        "[E] — повесить колокольчик звезды",
        "[E] — ответить звезде",
        "Котолёт → «{}»",
        "Звёзды стучат",
        "Ответь звезде",
        "Звезда ждёт имени: сложи его из трёх голосов",
        "Найди там «{}» и жми «Летим туда!»",
        "Повесь колокольчик на дерево",
        "Подойди к колокольчику двора: место на ветке уже есть",
        "E - познакомиться",
        "E - поговорить",
        "E - угостить",
        "E - спеть имя",
        "всегда день",
        "всегда ночь",
        "Звезда получила имя «{}» — Mura",
        "Колокольчик звезды «{}» висит на Большом дереве — Mura",
        "Туда пока нельзя: к звёздам летают из Мурграда.",
    ] {
        lines.push(line.replace("{}", &name));
    }
    lines
}

/// Глава переведена на все языки, и в переводах не осталось русских букв.
#[test]
fn the_chapter_speaks_every_language() {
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

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_tale_lines -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_tale_lines() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    for home in [Device::Keys, Device::Touch] {
        for wanted in [Temper::Digger, Temper::Climber] {
            let name = format!("pal-tale-{home:?}-{wanted:?}");
            let (mut trip, _) = befriended(&name, home, wanted);
            trip.live(1.);
            let scene = trip.scene();
            let (wide, tall) = scene.shape.size;
            let bytes = scene.shot().into_iter().flat_map(u32::to_le_bytes);
            let file = format!("tale-{home:?}-{wanted:?}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes.collect::<Vec<u8>>()).unwrap();
        }
    }
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test pal_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn pal_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for (home, code) in [(Device::Keys, "ru"), (Device::Touch, "ru")] {
        for wanted in Temper::ALL {
            let mut trip = visit(
                &format!("pal-frames-{home:?}-{wanted:?}"),
                home,
                code,
                wanted,
            );
            let save = |trip: &mut Trip, name: &str| {
                let (wide, tall) = trip.app.frame.size;
                let mut pixels = vec![0u32; (wide * tall) as usize];
                trip.app.render(&mut pixels);
                let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("{home:?}-{wanted:?}-{name}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            };
            trip.live(0.6);
            save(&mut trip, "01-meets");
            trip.press(Action::Use);
            trip.live(0.6);
            save(&mut trip, "02-key");
            trip.scene().world.pal.as_mut().unwrap().is_friend = true;
            trip.live(0.6);
            save(&mut trip, "03-friend");
        }
    }
}
