//! Имя у линзы и песня певуну — клавишами, пальцем и геймпадом. Что имя значит для мира, проверяет ядро.
use super::{
    super::{
        answers::tests::tap,
        tests::{by_the_map, check_page, every_page},
    },
    *,
};
use crate::{
    scene::{
        pal::tests::{star, visit},
        rocket::tests::PLAYER,
        Trip,
    },
    tr::Lang,
    Action, Button, Screen,
};
use mur_glitch_core::{
    afar::{tales::TALES, Temper},
    godot::Variant,
    legacy_save::LegacySave,
    telescope::stars::{near, Near},
    terrain::Biome,
    world::{GameWorld, Guide, Port, StarPhase},
};

const PORTRAIT: Screen = Screen {
    size: (1280, 2844),
    dpi: 420,
    insets: [0, 100, 0, 60],
};
const STEPS: [usize; 3] = [4, 3, 0];

/// Ночь, котик у карты в кабине. Звезда ответила и ждёт имени, а с `friends` уже подружились.
fn lens(name: &str, home: Device, friends: &[Name]) -> Trip {
    let mut trip = Trip::new(name, home);
    let mut scene = by_the_map(0.85);
    let mut data = scene.world.save();
    let mut afar = Variant::Nil;
    afar.set("phase", 2);
    let numbers = friends.iter().map(|name| name.number());
    afar.set("friends", numbers.collect::<Variant>());
    data.get_mut("game").unwrap().set("afar", afar);
    scene.world.afar = GameWorld::open(LegacySave { data }, PLAYER).unwrap().afar;
    assert_eq!(scene.world.afar.phase, StarPhase::Hears);
    scene.world.bag.selected = 6;
    scene.fit(trip.app.frame, home);
    scene.open_telescope(Guide::Computer);
    trip.app.scene = Some(Box::new(scene));
    trip
}

fn chosen(trip: &mut Trip) -> SightSpot {
    trip.scene().lookout.as_ref().unwrap().chosen
}

fn steps(trip: &mut Trip) -> Vec<u8> {
    let chant = trip.scene().chant.as_ref().expect("круг голосов открыт");
    chant.song.steps().to_vec()
}

fn told(trip: &mut Trip) -> Option<&'static str> {
    trip.scene().chant.as_ref().unwrap().told()
}

fn touch_voice(trip: &mut Trip, seat: usize) {
    let at = Desk::new(trip.scene().shape).frame.orbit.spot(seat);
    tap(trip, 0, (at.x as i32, at.y as i32));
}

fn touch(trip: &mut Trip, area: fn(&Desk) -> Area) {
    let at = area(&Desk::new(trip.scene().shape)).middle();
    tap(trip, 0, at);
}

/// Кнопка под рассказом стоит в обычном кадре, а он — посередине экрана.
fn touch_call(trip: &mut Trip) {
    let scene = trip.scene();
    let page = scene.page(scene.lookout.as_ref().unwrap());
    let (x, y) = page.call.expect("кнопка есть").middle();
    let (left, top) = scene.shape.stage();
    tap(trip, 0, (left + x, top + y));
}

/// Точка кадра посередине того, что палец найдёт в линзе.
fn in_lens(trip: &mut Trip, under: Near) -> (i32, i32) {
    let scene = trip.scene();
    let (sheet, view) = (
        scene.tube(),
        scene.lookout.as_ref().unwrap().view(&scene.world),
    );
    let (x, y, radius) = sheet.lens;
    let rows = y - radius..y + radius;
    let dots = rows.flat_map(|y| (x - radius..x + radius).map(move |x| (x, y)));
    let is_under = |&(x, y): &(i32, i32)| {
        near(sheet.lens(), &view, Vec2::new(x.into(), y.into())) == Some(under)
    };
    let dots: Vec<_> = dots.filter(is_under).collect();
    let (x, y) = dots[dots.len() / 2];
    let (left, top) = scene.shape.stage();
    (left + x, top + y)
}

fn hint(trip: &mut Trip) -> Option<String> {
    let lookout = trip.scene().lookout.as_ref().unwrap();
    lookout.told().map(str::to_owned)
}

/// Звезду рядом с Муррой трогают пальцем и мышью: раз — и линза у неё, ещё раз — круг голосов. А клубочек Мурры ведёт
/// обратно.
#[test]
fn a_star_beside_murra_answers_a_touch() {
    let friend = star();
    for home in [Device::Touch, Device::Keys] {
        let mut trip = lens(&format!("name-beside-{home:?}"), home, &[friend]);
        let touch = |trip: &mut Trip, under: Near| {
            let at = in_lens(trip, under);
            tap(trip, 0, at);
        };
        touch(&mut trip, Near::Murra);
        assert_eq!(chosen(&mut trip), SightSpot::Land(Biome::Meadow));
        // Первое место — у друга, второе — у той, что ждёт имени.
        touch(&mut trip, Near::Star(0));
        assert_eq!(chosen(&mut trip), SightSpot::Star(Some(friend)));
        touch(&mut trip, Near::Close);
        assert!(trip.scene().chant.is_none(), "у друга имя уже есть");
        touch(&mut trip, Near::Star(1));
        assert_eq!(chosen(&mut trip), SightSpot::Star(None));
        touch(&mut trip, Near::Close);
        assert_eq!(steps(&mut trip), [], "круг голосов открыт");
    }
}

/// Линзу открыли засветло, а стемнело — и рядом с Муррой мигает звезда. О ней скажут один раз, а мигать и тихонько
/// стучать она будет, пока ей не дадут имя.
#[test]
fn a_star_without_a_name_calls_from_beside_murra() {
    let mut trip = lens("name-dusk", Device::Touch, &[]);
    trip.scene().close_window();
    trip.scene().world.clock.time = 0.4;
    trip.scene().open_telescope(Guide::Stargazer);
    trip.live(1.);
    assert!(matches!(chosen(&mut trip), SightSpot::Land(_)));
    assert_eq!(hint(&mut trip), None);

    trip.scene().world.clock.time = 0.85;
    trip.live(0.1);
    assert!(hint(&mut trip).unwrap().contains("ещё нет имени"));
    let mut lights = Vec::new();
    for _ in 0..80 {
        trip.live(0.1);
        let scene = trip.scene();
        let view = scene.lookout.as_ref().unwrap().view(&scene.world);
        lights.push(view.specks[0].unwrap().star.light);
    }
    assert!(lights.iter().any(|&light| light > 0.5));
    assert!(lights.contains(&0.), "между стуками она молчит");
    assert!(hint(&mut trip).is_none_or(|words| !words.contains("нет имени")));
}

/// Имена есть у всех звёзд: о них у линзы тоже скажут один раз.
#[test]
fn named_stars_are_told_about_once() {
    let mut trip = lens("name-friends", Device::Touch, &[]);
    trip.scene().close_window();
    trip.scene().world.befriend_star(star());
    for is_first in [true, false] {
        trip.scene().open_telescope(Guide::Computer);
        trip.live(0.1);
        let words = hint(&mut trip);
        let is_told = words.is_some_and(|words| words.contains("Звёзды с именами"));
        assert_eq!(is_told, is_first);
        trip.scene().close_window();
    }
}

#[test]
fn a_star_gets_its_name_by_the_keys() {
    let mut trip = lens("name-keys", Device::Keys, &[]);
    assert_eq!(
        chosen(&mut trip),
        SightSpot::Star(None),
        "линза сама смотрит на неё"
    );
    trip.press(Action::Jump);
    assert_eq!(steps(&mut trip), []);
    assert_eq!(trip.scene().lens_layer(), Some(true), "цифры теперь поют");
    trip.press(Action::Enter);
    assert_eq!(steps(&mut trip), [0], "Enter поёт голос под рамкой");
    trip.scene().steer((0, 1));
    for seat in STEPS {
        trip.app.select(seat);
    }
    assert_eq!(steps(&mut trip), [4, 3, 0]);
    assert_eq!(
        trip.scene().world.bag.selected,
        6,
        "предмет в лапе не сменился"
    );
    trip.press(Action::Jump);
    trip.live(0.1);
    assert!(trip.scene().chant.is_none());
    assert_eq!(chosen(&mut trip), SightSpot::Star(Some(star())));
    let words = trip.scene().lookout.as_ref().unwrap().told().unwrap();
    assert!(words.contains(&star().title()), "{words}");
    // Лететь можно прямо отсюда.
    trip.press(Action::Jump);
    trip.live(0.1);
    assert_eq!(trip.scene().world.course(), Some(Port::Star(star())));
}

/// Рассказ о звезде, груз для неё и подсказка влезают рядом с линзой на любом языке: у безымянной, у той, где ждут,
/// и у друга — днём и ночью, дома и в другом краю.
#[test]
fn words_of_every_star_fit_beside_the_lens() {
    let friend = star();
    for name in (0..7).map(|step| Name::numbered(step * 50 + 3).unwrap()) {
        let mut trip = lens("name-fits", Device::Keys, &[friend]);
        let world = &mut trip.scene().world;
        let look = |world: &GameWorld, spot: SightSpot, answer: Option<String>| {
            let sighting = world.sighting(spot);
            let guides = [Guide::Computer, Guide::Stargazer];
            let says = guides.map(|guide| world.guide_words(guide, spot));
            for says in says.into_iter().chain(answer) {
                for page in every_page() {
                    check_page(page, &sighting, &says, false);
                }
            }
        };
        let nameless = SightSpot::Star(None);
        look(world, nameless, None);
        world.clock.time = 0.4;
        look(world, nameless, None);
        world.befriend_star(name);
        for star in [name, friend] {
            let spot = SightSpot::Star(Some(star));
            look(world, spot, None);
            let answer = world.set_course(Port::Star(star)).words(world);
            look(world, spot, Some(answer));
        }
        world.land.biome = Biome::Snow;
        look(world, SightSpot::Star(Some(name)), None);
    }
}

/// И рассказ о новом мире: до первого полёта, с курсом туда и после.
#[test]
fn words_of_the_new_world_fit_beside_the_lens() {
    let mut trip = lens("cradle-fits", Device::Keys, &[]);
    let world = &mut trip.scene().world;
    world.echo.song = crate::scene::cradle::tests::whole_song();
    world.bell_only = false;
    let spot = SightSpot::Cradle;
    assert!(world.sights().contains(&spot));
    let look = |world: &GameWorld, answer: Option<String>| {
        let sighting = world.sighting(spot);
        let guides = [Guide::Computer, Guide::Stargazer];
        let says = guides.map(|guide| world.guide_words(guide, spot));
        for says in says.into_iter().chain(answer) {
            for page in every_page() {
                check_page(page, &sighting, &says, false);
            }
        }
    };
    look(world, None);
    let answer = world.set_course(Port::Cradle).words(world);
    look(world, Some(answer));
    world.echo.song.visited = true;
    look(world, None);
}

/// У звезды друга можно перечитать его строчку сказки: любая из них влезает рядом с линзой, даже когда отсюда туда не
/// летают.
#[test]
fn a_friend_repeats_his_line_beside_the_lens() {
    let lines: Vec<&str> = TALES.iter().flat_map(|tale| tale.lines).collect();
    let numbers = 0..lines.len() as i64;
    let friends: Vec<Name> = numbers
        .map(|step| Name::numbered(step * 7 + 2).unwrap())
        .collect();
    let mut trip = lens("name-lines", Device::Keys, &friends);
    let world = &mut trip.scene().world;
    for land in [Biome::Meadow, Biome::Snow] {
        world.land.biome = land;
        for (&name, line) in friends.iter().zip(&lines) {
            let spot = SightSpot::Star(Some(name));
            let sighting = world.sighting(spot);
            assert!(sighting.story.contains(line), "{}", sighting.story);
            let guides = [Guide::Computer, Guide::Stargazer];
            for says in guides.map(|guide| world.guide_words(guide, spot)) {
                for page in every_page() {
                    check_page(page, &sighting, &says, false);
                }
            }
        }
    }
}

#[test]
fn a_taken_name_asks_for_another() {
    let mut trip = lens("name-taken", Device::Keys, &[star()]);
    trip.press(Action::Jump);
    for seat in STEPS {
        trip.app.select(seat);
    }
    trip.press(Action::Enter);
    assert_eq!((steps(&mut trip), told(&mut trip)), (vec![], Some(TAKEN)));
    // Стрелка вниз убирает слог, а когда убирать нечего — ведёт назад к карте.
    trip.app.select(2);
    trip.scene().steer((0, 1));
    assert_eq!(steps(&mut trip), []);
    trip.scene().steer((0, 1));
    assert!(trip.scene().chant.is_none() && trip.scene().lookout.is_some());
    assert_eq!(
        trip.scene().world.afar.phase,
        StarPhase::Hears,
        "она ещё подождёт"
    );
}

#[test]
fn a_finger_sings_a_name_and_takes_it_back() {
    let mut trip = lens("name-touch", Device::Touch, &[]);
    touch_call(&mut trip);
    touch_voice(&mut trip, 5);
    assert_eq!(steps(&mut trip), [5]);
    touch(&mut trip, |desk| desk.done);
    assert_eq!(told(&mut trip), Some(SHORT));
    // Телефон повернули — слоги на месте, а кнопки не накрывают голосов.
    trip.app.fit(PORTRAIT);
    assert_eq!(steps(&mut trip), [5]);
    let desk = Desk::new(trip.scene().shape);
    for seat in 0..7 {
        let at = desk.frame.orbit.spot(seat);
        let at = (at.x as i32, at.y as i32);
        for area in [&desk.again, &desk.done, &desk.frame.back, &desk.frame.close] {
            assert!(!area.holds(at) && area.3 >= 36, "{seat}");
        }
    }
    touch(&mut trip, |desk| desk.again);
    assert_eq!(steps(&mut trip), []);
    for seat in STEPS {
        touch_voice(&mut trip, seat);
    }
    touch(&mut trip, |desk| desk.done);
    trip.live(0.1);
    assert_eq!(chosen(&mut trip), SightSpot::Star(Some(star())));
    // «Закрыть» закрывает и круг, и линзу.
    let mut trip = lens("name-close", Device::Touch, &[]);
    touch_call(&mut trip);
    touch(&mut trip, |desk| desk.frame.back);
    assert!(trip.scene().chant.is_none() && trip.scene().lookout.is_some());
    touch_call(&mut trip);
    touch(&mut trip, |desk| desk.frame.close);
    assert!(!trip.scene().has_window());
}

#[test]
fn a_gamepad_goes_around_the_voices() {
    let mut trip = lens("name-pad", Device::Gamepad, &[]);
    trip.push(Button::A);
    trip.push(Button::A);
    assert_eq!(steps(&mut trip), [0], "рамка начинает с первого голоса");
    trip.push(Button::Down);
    for _ in 0..3 {
        trip.push(Button::Left);
    }
    trip.push(Button::A);
    trip.push(Button::Left);
    trip.push(Button::A);
    for _ in 0..3 {
        trip.push(Button::Left);
    }
    trip.push(Button::A);
    let name = trip.scene().chant.as_ref().unwrap().song.name();
    assert!(name.is_some(), "три слога — имя");
    trip.push(Button::A);
    assert_eq!(chosen(&mut trip), SightSpot::Star(name));
    // B закрывает круг, но не линзу.
    let mut trip = lens("name-pad-back", Device::Gamepad, &[]);
    trip.push(Button::A);
    trip.push(Button::B);
    assert!(trip.scene().chant.is_none() && trip.scene().lookout.is_some());
}

/// Певуну поют имя его звезды. Чужое он похвалит и подождёт ещё.
#[test]
fn a_singer_hears_his_name() {
    let mut trip = visit("name-singer", Device::Keys, "ru", Temper::Singer);
    trip.press(Action::Use);
    trip.live(0.1);
    assert_eq!(trip.scene().chant.as_ref().unwrap().whom, Whom::Pal);
    for seat in [1, 1, 1] {
        trip.app.select(seat);
    }
    assert!(!trip.scene().world.pal.as_ref().unwrap().is_friend);
    trip.live(5.);
    assert_eq!((steps(&mut trip), told(&mut trip)), (vec![], Some(NOT_HIS)));
    for seat in STEPS {
        trip.app.select(seat);
    }
    trip.live(5.);
    assert!(trip.scene().chant.is_none(), "допел — и круг закрылся сам");
    assert!(trip.scene().world.pal.as_ref().unwrap().is_friend);
}

/// Котёнка рядом больше нет — петь некому.
#[test]
fn the_circle_closes_when_the_guest_is_gone() {
    let mut trip = visit("name-gone", Device::Keys, "ru", Temper::Singer);
    trip.press(Action::Use);
    trip.live(0.1);
    assert!(trip.scene().chant.is_some());
    let hero = &mut trip.scene().world.hero;
    hero.teleport(hero.position.offset(200., -40.));
    trip.live(0.1);
    assert!(trip.scene().chant.is_none());
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test naming_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn naming_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    let save = |trip: &mut Trip, name: &str| {
        trip.scene().settle();
        let (wide, tall) = trip.app.frame.size;
        let mut pixels = vec![0u32; (wide * tall) as usize];
        trip.app.render(&mut pixels);
        let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
        let file = format!("{name}-{wide}x{tall}.bgra");
        std::fs::write(folder.join(file), bytes).unwrap();
    };
    for (home, code) in [
        (Device::Keys, "ru"),
        (Device::Touch, "ru"),
        (Device::Keys, "en"),
        (Device::Touch, "tr"),
    ] {
        let at = format!("{home:?}-{code}");
        let mut trip = lens(&format!("name-frames-{at}"), home, &[]);
        trip.scene().lang = Lang::from_code(code);
        trip.live(0.6);
        save(&mut trip, &format!("{at}-01-lens"));
        trip.scene().look_at(SightSpot::Land(Biome::Meadow));
        trip.live(0.6);
        save(&mut trip, &format!("{at}-01-murra"));
        // Семеро друзей, восьмая ждёт имени, письма прочитаны: Мурра — кошка.
        let friends = [3, 53, 103, 153, 203, 253, 303].map(|name| Name::numbered(name).unwrap());
        let mut sky = lens(&format!("name-sky-{at}"), home, &friends);
        let scene = sky.scene();
        scene.lang = Lang::from_code(code);
        let mut data = scene.world.save();
        let mut letters = Variant::Dictionary(Default::default());
        letters.set(
            "read_chapters",
            (9..30).map(Variant::from).collect::<Variant>(),
        );
        data.set("tech", letters);
        let read = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
        (scene.world.diary, scene.world.rainbow.sends) = (read.diary, 1);
        assert!(
            scene
                .world
                .set_course(Port::Star(friends[4]))
                .words(&scene.world)
                != ""
        );
        scene.look_at(SightSpot::Land(Biome::Meadow));
        sky.live(0.6);
        save(&mut sky, &format!("{at}-01-sky"));
        sky.scene().look_at(SightSpot::Star(Some(friends[4])));
        sky.live(0.6);
        save(&mut sky, &format!("{at}-01-friend"));
        trip.scene().open_chant(Whom::Star);
        trip.live(0.2);
        save(&mut trip, &format!("{at}-02-empty"));
        for (i, seat) in STEPS.into_iter().enumerate() {
            trip.app.select(seat);
            trip.live(0.3);
            save(&mut trip, &format!("{at}-0{}-voice", 3 + i));
        }
        if home == Device::Touch {
            trip.app.fit(PORTRAIT);
            save(&mut trip, &format!("{at}-06-portrait"));
        }
        trip.scene().confirm_chant();
        trip.live(0.3);
        save(&mut trip, &format!("{at}-07-named"));
        let mut trip = visit(&format!("name-song-{at}"), home, code, Temper::Singer);
        trip.press(Action::Use);
        trip.live(0.2);
        trip.app.select(STEPS[0]);
        trip.live(0.2);
        save(&mut trip, &format!("{at}-08-singer"));
    }
}
