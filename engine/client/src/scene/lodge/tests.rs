//! Домики у лагеря глазами игрока: дом и котики видны, сценка идёт по E и по касанию облачка, а слова переведены.
use super::*;
use crate::{
    render,
    scene::{pages::tests::poke, Trip},
    screen::Device,
    tr::Lang,
    worlds, Action,
};
use mur_glitch_core::{
    body::cell_of,
    campaign::Chapter,
    canvas::Draw,
    cat::Stance,
    catalog::{Rgba, Tile},
    godot::Variant,
    legacy_save::LegacySave,
    lodge::{pair, Line, Pair, Skit, FAR, MAIL},
    terrain::Biome,
    world::GameWorld,
};
use std::path::{Path, PathBuf};

const EVERYWHERE: Rect = Rect::new(-1e5, -1e5, 2e5, 2e5);
const LANGUAGES: [&str; 5] = ["en", "es", "pt", "id", "tr"];

/// Края, где у лагеря кто-то живёт, и кто.
fn pairs() -> impl Iterator<Item = (Biome, &'static Pair)> {
    let lands = Biome::ALL.into_iter();
    lands.filter_map(|land| Some((land, pair(land)?)))
}

fn snow() -> &'static Pair {
    pair(Biome::Snow).unwrap()
}

/// Котик прилетел в этот край и подошёл к этому котику.
fn visit_land(name: &str, home: Device, code: &str, land: Biome, who: Voice) -> Trip {
    let mut trip = Trip::new(name, home);
    trip.app.profile.language = code.into();
    let player = worlds::player(&trip.app.profile, home);
    let mut world = GameWorld::new(31337, land, player);
    world.clock.time = 0.4;
    // Домик встаёт, пока котик ещё далеко: первое, что он увидит, увидит уже игрок.
    let camp = world.hero.position;
    world.hero.teleport(camp.offset(-500., -40.));
    world.step();
    let site = world.lodge.site.expect("домик стоит");
    let aside = if who == Voice::First { -18. } else { 12. };
    let aside = aside * f64::from(site.way());
    world.hero.teleport(site.seat(who).offset(aside, -1.));
    trip.app.start_world(world, None);
    trip
}

/// То же в Снегу. `stars` — сколько звёзд у котика за пятую главу.
fn visit(name: &str, home: Device, code: &str, who: Voice, stars: u8) -> Trip {
    let mut trip = visit_land(name, home, code, Biome::Snow, who);
    trip.scene().world.laurels[Chapter::Snow as usize] = stars;
    trip.live(0.7);
    trip
}

fn line(trip: &mut Trip) -> Option<Line> {
    trip.scene().world.lodge.line().map(|(line, _)| *line)
}

fn count(draw: impl FnOnce(&mut Canvas)) -> usize {
    let mut sketch = Canvas::default();
    draw(&mut sketch);
    sketch.list.len()
}

#[test]
fn the_talk_starts_by_itself_and_the_key_goes_on() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = visit(&format!("post-{home:?}"), home, "ru", Voice::First, 3);
        let reunion = snow().lines(Skit::Reunion);
        assert_eq!(line(&mut trip).unwrap().words, reunion[0].words, "узнали");
        assert!(trip.said("почта Снега"));
        let scene = trip.scene();
        let (plate, is_button) = scene.plate_words().unwrap();
        assert_eq!(plate, ["Ива и Тиша. E - поговорить"]);
        assert!(is_button, "на телефоне плашка — кнопка");
        assert_eq!(scene.marked().unwrap().0.deed, Deed::Lodge);
        trip.press(Action::Use);
        trip.live(0.6);
        assert_eq!(line(&mut trip).unwrap().words, reunion[1].words);
        // Облачко стоит над Ивой, и Тишу за ним видно.
        let scene = trip.scene();
        let site = scene.world.lodge.site.unwrap();
        let mut sketch = Canvas::default();
        scene.draw_lodge_speech(&mut sketch, scene.frame());
        let [Draw::Rect(edge, _), ..] = sketch.list[..] else {
            panic!("облачко есть");
        };
        let (iva, tisha) = (site.seat(Voice::First), site.seat(Voice::Second));
        assert!(edge.x < iva.x && iva.x < edge.right() && edge.bottom() < iva.y);
        assert!(edge.right() < tisha.x, "{edge:?}");
        // Читают облачко — его и касаются.
        poke(&mut trip);
        assert_eq!(line(&mut trip).unwrap().words, reunion[2].words);
    }
}

/// В каждом краю у лагеря свои хозяева: знакомятся сами, плашка зовёт их по именам, а домик виден и днём, и ночью.
#[test]
fn every_land_has_a_lodge_by_the_camp() {
    for (land, pair) in pairs() {
        let name = format!("lodge-{}", land.id());
        let mut trip = visit_land(&name, Device::Keys, "ru", land, Voice::Second);
        trip.live(0.7);
        let hello = pair.lines(Skit::Hello);
        assert_eq!(line(&mut trip).unwrap().words, hello[0].words, "{land:?}");
        let scene = trip.scene();
        let plate = scene.plate_words().unwrap().0.join(" ");
        assert_eq!(plate, format!("{}. E - поговорить", pair.both));
        let house = count(|sketch| scene.draw_lodge_house(sketch, EVERYWHERE));
        let porch = count(|sketch| scene.draw_lodge(sketch, EVERYWHERE));
        let panes = count(|sketch| scene.draw_lodge_windows(sketch, EVERYWHERE, 1.));
        let fire = count(|sketch| scene.draw_lodge_fire(sketch, EVERYWHERE));
        assert!(
            house > 20 && porch > 20 && panes > 3 && fire > 1,
            "{land:?}"
        );
    }
    let meadow = pair(Biome::Meadow);
    assert!(meadow.is_none(), "дома котика и так встречают");
}

/// Домик рисуется за клетками, а котики — перед ним. Из комнаты его не видно.
#[test]
fn the_house_is_behind_and_the_cats_are_in_front() {
    let mut trip = visit("post-house", Device::Keys, "ru", Voice::Second, 0);
    let scene = trip.scene();
    let house = count(|sketch| scene.draw_lodge_house(sketch, EVERYWHERE));
    let porch = count(|sketch| scene.draw_lodge(sketch, EVERYWHERE));
    assert!(house > 20 && porch > 20, "{house} {porch}");
    scene.world.hero.indoors = true;
    assert_eq!(
        count(|sketch| scene.draw_lodge_house(sketch, EVERYWHERE)),
        0
    );
    assert_eq!(count(|sketch| scene.draw_lodge(sketch, EVERYWHERE)), 0);
    assert!(scene.lodge_bubble(EVERYWHERE).is_none());
}

/// Ночью дом темнеет, а его окна греют, как днём. Заслонили окно досками — света за ними нет.
#[test]
fn the_windows_are_warm_at_night() {
    let mut trip = visit("post-night", Device::Keys, "ru", Voice::Second, 0);
    let scene = trip.scene();
    let mut panes = Canvas::default();
    scene.draw_lodge_windows(&mut panes, EVERYWHERE, 0.);
    let glass = Rgba::opaque(0xffcf6e);
    let window = panes.list.iter().find_map(|draw| match draw {
        Draw::Rect(rect, color) if *color == glass => Some(*rect),
        _ => None,
    });
    let window = window.expect("стекло есть");
    // Насколько ярок кусочек кадра на стольких точках вправо от края окна.
    let bright = |scene: &mut Scene, time: f64, aside: f32| {
        scene.world.clock.time = time;
        let dots = scene.shot();
        let (left, top) = scene.corner();
        let (x, y) = ((window.x + aside) as i32 - left, window.y as i32 + 3 - top);
        let spots = (0..25).map(|i| (y + i / 5) * scene.shape.size.0 + x + i % 5);
        let lights = spots.map(|spot| {
            let [_, red, green, _] = dots[spot as usize].to_be_bytes();
            u32::from(red) + u32::from(green)
        });
        lights.sum::<u32>() / 50
    };
    let (noon, night) = (0.5, 0.9);
    for time in [noon, night] {
        assert!(bright(scene, time, 3.) > 180, "{time}");
    }
    assert!(bright(scene, night, -14.) < 70, "стена ночью темнеет");
    let (x, y) = cell_of(Vec2::new(window.x.into(), window.y.into()));
    for (x, y) in (0..4).map(|i| (x + i % 2, y + i / 2)) {
        scene.world.set_tile(x, y, Tile::PLANKS.0);
    }
    assert!(bright(scene, night, 3.) < 100, "за досками окна не видно");
}

/// Над Ивой прыгает голубой конверт, и плашка зовёт взять письмо. Взяли — конверт стоит над тем, кому оно, вместо метки о
/// задании, и E отдаёт письмо.
#[test]
fn a_blue_envelope_goes_from_iva_to_the_village() {
    let mut trip = visit("post-mail", Device::Keys, "ru", Voice::First, 3);
    let over_iva = |scene: &Scene| count(|sketch| scene.draw_mail(sketch, EVERYWHERE));
    let over_cat = |scene: &Scene| count(|sketch| scene.draw_addressee(sketch, EVERYWHERE));
    assert_eq!(over_iva(trip.scene()), 0, "сперва встреча");
    for _ in 0..120 {
        if trip.scene().lodge_letter().is_some() {
            break;
        }
        trip.live(0.5);
    }
    let scene = trip.scene();
    assert!(over_iva(scene) > 0 && over_cat(scene) == 0);
    assert_eq!(
        scene.plate_words().unwrap().0,
        ["Ива и Тиша. E - взять письмо"]
    );
    trip.press(Action::Use);
    trip.live(0.1);
    assert_eq!(over_iva(trip.scene()), 0, "облачку конверт не мешает");
    for _ in 0..40 {
        if trip.scene().world.mail_to().is_some() {
            break;
        }
        trip.live(0.5);
    }
    let scene = trip.scene();
    let to = scene.world.mail_to().expect("письмо взяли");
    assert!(over_iva(scene) == 0 && over_cat(scene) > 0);
    let at = scene.world.villagers[to].body.at;
    scene.world.hero.teleport(at.offset(12., -1.));
    trip.live(0.1);
    let scene = trip.scene();
    let plate = scene.plate_words().unwrap().0.join(" ");
    assert_eq!(plate, "Бабушка Мурлыка. E - отдать письмо");
    trip.press(Action::Use);
    trip.live(0.2);
    let scene = trip.scene();
    assert!(scene.world.mail_to().is_none() && over_cat(scene) == 0);
    let speech = scene.world.villagers[to].body.speech.as_ref().unwrap();
    assert_eq!(speech.text, MAIL[0].words);
}

/// Тот же мир, но с дальней почтой: какие письма взяли, отдали и чьи флажки висят.
fn with_far_mail(trip: &mut Trip, far: i64) {
    let player = worlds::player(&trip.app.profile, Device::Keys);
    let mut file = trip.scene().world.save();
    let game = file.get_mut("game").unwrap();
    game.set("far_mail", far);
    // На стук снизу он давно ответил: вечером клавиша E свободна.
    let mut knock = Variant::Nil;
    knock.set("state", 9);
    knock.set("rang", 1);
    game.set("knock", knock);
    let lodge = game.get_mut("lodge").unwrap();
    lodge.set("met", true);
    lodge.set("day", 1);
    lodge.set("stamps", MAIL.len() as i64);
    lodge.set("brought", MAIL.len() as i64);
    let world = GameWorld::open(LegacySave { data: file }, player).unwrap();
    trip.app.start_world(world, None);
    trip.live(0.7);
}

/// С письмом прилетели в другой край: конверт прыгает над тем, кому оно, а плашка зовёт его отдать.
#[test]
fn a_far_letter_finds_its_friend() {
    for (number, &(land, to)) in FAR.iter().enumerate() {
        let name = format!("far-mail-{number}");
        let mut trip = visit_land(&name, Device::Keys, "ru", land, to);
        with_far_mail(&mut trip, 1);
        for _ in 0..60 {
            if trip.scene().world.lodge.line().is_none() {
                break;
            }
            trip.live(0.5);
        }
        let scene = trip.scene();
        let mut sketch = Canvas::default();
        scene.draw_mail(&mut sketch, EVERYWHERE);
        let site = scene.world.lodge.site.unwrap();
        let envelope = sketch.list.first().expect("конверт виден").bounds();
        assert!(
            (envelope.x + 6. - site.seat(to).x).abs() < 10.,
            "{land:?}: {envelope:?}"
        );
        let plate = scene.plate_words().unwrap().0.join(" ");
        let friend = pair(land).unwrap().name(to);
        assert_eq!(plate, format!("{friend}. E - отдать письмо"));
        trip.press(Action::Use);
        trip.live(0.1);
        let far = pair(land).unwrap().lines(Skit::Far);
        assert_eq!(line(&mut trip).unwrap().words, far[0].words, "{land:?}");
        let over = count(|sketch| trip.scene().draw_mail(sketch, EVERYWHERE));
        assert_eq!(over, 0, "облачку конверт не мешает");
    }
}

/// Флажки прибавляются под крышей почты, а в вечер друзей на ней сидят гости, и над тем, кто говорит, стоит его имя.
#[test]
fn flags_and_friends_come_to_the_post() {
    let mut trip = visit("far-evening", Device::Keys, "ru", Voice::First, 3);
    let mut house = Vec::new();
    for far in [0, 1, (1 << 12) - 1, (1 << 13) - 1] {
        with_far_mail(&mut trip, far);
        let scene = trip.scene();
        house.push(count(|sketch| scene.draw_lodge_house(sketch, EVERYWHERE)));
    }
    assert!(house.is_sorted_by(|a, b| a < b), "{house:?}");
    for _ in 0..40 {
        trip.live(0.5);
    }
    trip.scene().world.clock.time = 0.62;
    let quiet = count(|sketch| trip.scene().draw_lodge_fire(sketch, EVERYWHERE));
    trip.live(0.5);
    assert!(trip.scene().world.lodge.evening.is_on);
    let evening = count(|sketch| trip.scene().draw_lodge_fire(sketch, EVERYWHERE));
    assert!(evening > quiet + 100, "{evening} {quiet}");
    let mut speakers = Vec::new();
    for _ in 0..400 {
        trip.live(0.1);
        let scene = trip.scene();
        let Some((who @ Voice::Guest(_), ..)) = scene.lodge_line() else {
            continue;
        };
        if speakers.last() != Some(&who) {
            speakers.push(who);
            let (at, bubble, room) = scene.lodge_bubble(scene.frame()).expect("облачко есть");
            let seat = scene.world.lodge.site.unwrap().seat(who);
            let place = bubble.place(at, room);
            assert_eq!(at, seat);
            assert!(place.y > seat.y + 8., "{who:?}: {place:?} {seat:?}");
        }
    }
    assert!(speakers.len() >= 4, "{speakers:?}");
}

/// В вечер друзей плашка зовёт на крышу. Там котик сидит, как все, плашка говорит, как слезть, а небо над ним видно целиком.
#[test]
fn the_cat_climbs_up_to_the_friends() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = visit(&format!("far-roof-{home:?}"), home, "ru", Voice::First, 3);
        with_far_mail(&mut trip, (1 << 13) - 1);
        trip.live(20.);
        trip.scene().world.clock.time = 0.62;
        trip.live(0.6);
        let plate = |trip: &mut Trip| trip.scene().plate_words().unwrap().0.join(" ");
        assert!(trip.scene().world.can_climb());
        assert_eq!(
            plate(&mut trip),
            "Ива и Тиша. E - залезть на крышу к друзьям"
        );
        trip.press(Action::Use);
        trip.live(1.5);
        let scene = trip.scene();
        let site = scene.world.lodge.site.unwrap();
        let (hero, seat) = (scene.world.hero, site.perch(0).unwrap());
        assert!(hero.is_perched() && hero.position.distance_to(seat) < 0.1);
        let own = scene.own_cat();
        let pose = scene.draw_player(&mut Canvas::default(), &own, None, |_, _| {});
        assert_eq!(pose.stance, Stance::Sit);
        let sky = seat.y() - f64::from(scene.frame().y);
        assert!(sky > 100., "{home:?}: {sky}");
        let words = plate(&mut trip);
        assert!(
            words.contains("салют") && words.contains("E - поговорить, "),
            "{words}"
        );
        trip.press(Action::Jump);
        trip.live(3.);
        let hero = trip.scene().world.hero;
        assert!(!hero.is_perched() && hero.on_ground);
        for code in LANGUAGES {
            let lang = Lang::from_code(code);
            for words in [
                "Ива и Тиша. E - залезть на крышу к друзьям",
                crate::scene::words::on_the_roof(home == Device::Touch),
            ] {
                let shown = lang.say(words).expect("переведено");
                assert!(
                    !shown.chars().any(|ch| ('а'..='я').contains(&ch)),
                    "{code}: {shown}"
                );
            }
        }
    }
}

/// Голубой ящик у крыльца: E — и окно открытки, а почта попадает на снимок. Терминал рядом свою E не отдаёт.
#[test]
fn the_blue_box_takes_postcards() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = visit(&format!("post-box-{home:?}"), home, "ru", Voice::First, 3);
        let scene = trip.scene();
        let at = scene.world.lodge.site.unwrap().postbox();
        scene.world.hero.teleport(at.offset(4., -3.));
        trip.live(0.1);
        let scene = trip.scene();
        assert_eq!(scene.marked().unwrap().0.deed, Deed::Postbox);
        let plate = scene.plate_words().unwrap().0.join(" ");
        assert_eq!(plate, "Почтовый ящик. E - послать открытку");
        trip.press(Action::Use);
        trip.live(0.1);
        assert!(trip.scene().postcard.is_some());
        trip.scene().postcard = None;
        trip.scene().world.hero.teleport(at.offset(-26., -3.));
        trip.live(0.1);
        assert_eq!(trip.scene().marked().unwrap().0.deed, Deed::Read);
    }
}

/// Каждая реплика переведена, и ни в одном переводе не осталось русских букв.
#[test]
fn every_line_speaks_every_language() {
    let words = pairs().flat_map(|(_, pair)| pair.words());
    for key in words.chain(MAIL.iter().map(|mail| mail.words)) {
        for code in LANGUAGES {
            let shown = Lang::from_code(code).text(key);
            let is_russian =
                |letter: char| ('а'..='я').contains(&letter.to_lowercase().next().unwrap());
            assert!(!shown.chars().any(is_russian), "{code}: {key}");
        }
    }
}

/// На каждом языке двух котиков не зовут одинаково.
#[test]
fn nobody_shares_a_name_in_any_language() {
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        let lang = Lang::from_code(code);
        let names = pairs().flat_map(|(_, pair)| pair.names);
        let mut names: Vec<&str> = names.map(|name| lang.text(name)).collect();
        let all = names.len();
        names.sort_unstable();
        names.dedup();
        assert_eq!(names.len(), all, "{code}: {names:?}");
    }
}

/// На каждом языке облачко любой реплики помещается в кадр телефона, а котика, который говорит, не закрывает.
#[test]
fn every_bubble_fits_the_phone() {
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        for (land, pair) in pairs() {
            let name = format!("lodge-fit-{code}-{}", land.id());
            let mut trip = visit_land(&name, Device::Touch, code, land, Voice::First);
            trip.live(0.1);
            let site = trip.scene().world.lodge.site.unwrap();
            for line in pair.skits().flat_map(|kind| pair.lines(kind)) {
                // Гости говорят с крыши, и в вечер друзей кадр приподнят.
                let scene = trip.scene();
                scene.world.lodge.evening.is_on = matches!(line.who, Voice::Guest(_));
                scene.camera = scene.aim();
                let frame = scene.frame();
                let speech = Speech {
                    text: line.words.into(),
                    age: 1.,
                    left: 3.,
                };
                let (feet, bubble, room) = scene.lodge_said(frame, site, line.who, &speech);
                let place = bubble.place(feet, room);
                let words = scene.lang.text(line.words);
                assert!(
                    place.y >= frame.y && place.x >= frame.x,
                    "{code}: {place:?} {words}"
                );
                assert!(place.right() <= frame.right(), "{code}: {place:?} {words}");
                let is_clear = match line.who {
                    // Под гостем, на крыше, и до окон с хозяевами не достаёт.
                    Voice::Guest(_) => {
                        place.y > feet.y + 8. && place.bottom() < site.root().y - 48.
                    }
                    _ => place.bottom() <= feet.y - 12.,
                };
                assert!(is_clear, "{code}: {place:?} {words}");
            }
        }
    }
}

/// Кадр на диск: файлы `.bgra` с размером в имени.
fn keep_frame(folder: &Path, name: &str, scene: &Scene, dots: &[u32]) {
    let (wide, tall) = scene.shape.size;
    let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
    let file = format!("{name}-{wide}x{tall}.bgra");
    std::fs::write(folder.join(file), bytes).unwrap();
}

/// Тот же кадр, но без плашек.
fn bare(scene: &mut Scene) -> Vec<u32> {
    let (wide, tall) = scene.shape.size;
    let mut dots = vec![0; (wide * tall) as usize];
    let mut canvas = render::Canvas::new(&mut dots, (wide, tall));
    canvas.lang = scene.lang;
    scene.draw_land(&mut canvas);
    dots
}

/// Кадры каждого края для глаз: `MUR_FRAMES=папка cargo test frames_of_lodges -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_lodges() {
    let folder = PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    const READY: i64 = 1 << 5;
    for (land, _) in pairs() {
        for (moment, time, days, told) in [
            ("1-знакомство", 0.3, 0, 0),
            ("2-день", 0.5, 2, 0),
            ("3-готово", 0.5, 5, READY),
            ("4-ночь", 0.9, 5, READY),
        ] {
            let name = format!("lodge-frames-{}-{days}", land.id());
            let mut trip = visit_land(&name, Device::Keys, "ru", land, Voice::First);
            let player = worlds::player(&trip.app.profile, Device::Keys);
            let mut file = trip.scene().world.save();
            let game = file.get_mut("game").unwrap();
            game.set("time_of_day", time);
            let lodge = game.get_mut("lodge").unwrap();
            lodge.set("met", days > 0);
            lodge.set("day", days.min(1));
            lodge.set("days", days);
            lodge.set("told", told);
            lodge.set("stamps", days);
            lodge.set("brought", days);
            let world = GameWorld::open(LegacySave { data: file }, player).unwrap();
            trip.app.start_world(world, None);
            trip.live(0.7);
            let name = format!("{}-{moment}", land.id());
            let dots = trip.scene().shot();
            keep_frame(&folder, &name, trip.scene(), &dots);
            if told == READY {
                // Котик отошёл к ящику и никого не заслоняет.
                let world = &mut trip.scene().world;
                let at = world.lodge.site.unwrap().postbox();
                world.hero.teleport(at.offset(0., -3.));
                trip.live(0.4);
                let dots = bare(trip.scene());
                keep_frame(&folder, &format!("{name}-без-плашек"), trip.scene(), &dots);
            }
        }
    }
}

/// То же для дальней почты: письмо в каждом краю, флажки под крышей и вечер друзей до самого салюта.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_the_far_mail() {
    let folder = PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    let keep = |trip: &mut Trip, name: &str| {
        let (shot, bare) = (trip.scene().shot(), bare(trip.scene()));
        keep_frame(&folder, name, trip.scene(), &shot);
        keep_frame(&folder, &format!("{name}-без-плашек"), trip.scene(), &bare);
    };
    for &(land, to) in &FAR {
        let name = format!("far-frames-{}", land.id());
        let mut trip = visit_land(&name, Device::Keys, "ru", land, to);
        with_far_mail(&mut trip, 1);
        while trip.scene().world.lodge.line().is_some() {
            trip.live(0.5);
        }
        keep(&mut trip, &format!("far-1-{}-конверт", land.id()));
        trip.press(Action::Use);
        trip.live(0.9);
        keep(&mut trip, &format!("far-2-{}-письмо", land.id()));
    }
    let mut trip = visit("far-frames-post", Device::Keys, "ru", Voice::First, 3);
    for (far, name) in [
        (1, "сумка"),
        ((1 << 10) - 1, "три-флажка"),
        ((1 << 13) - 1, "все-флажки"),
    ] {
        with_far_mail(&mut trip, far);
        keep(&mut trip, &format!("far-3-{name}"));
    }
    trip.live(20.);
    trip.scene().world.clock.time = 0.62;
    for number in 0..18 {
        // Под конец — салют, и его снимают чаще. А котик уже сидит на крыше, вместе со всеми.
        trip.live(if number < 11 { 4. } else { 0.9 });
        if number > 3 && trip.scene().world.can_climb() {
            trip.press(Action::Use);
            trip.live(0.5);
        }
        keep(&mut trip, &format!("far-4-вечер-{number:02}"));
    }
}
