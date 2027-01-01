//! Окна станций на телефоне и на компьютере: кнопки помещаются и не прыгают под пальцем, а нажимают их мышью,
//! пальцем, с клавиатуры и геймпадом.
use super::*;
use crate::{scene::Trip, Action, Button as Pad};
use mur_glitch_core::campaign::{crossing, scope, Cargo, Chapter, Station as Place};
use std::collections::{BTreeSet, VecDeque};

/// Приборы, на которых видно и слышно всё, что они умеют показать и ответить. Обход долгий, поэтому он один на все
/// проверки этого файла: пока его делает одна, другая ждёт, а не обходит то же рядом.
fn answers(device: Device) -> Vec<Dial> {
    static KNOWN: std::sync::Mutex<Vec<(Device, Vec<Dial>)>> = std::sync::Mutex::new(Vec::new());
    let mut known = KNOWN.lock().unwrap();
    if let Some((_, dials)) = known.iter().find(|(other, _)| *other == device) {
        return dials.clone();
    }
    let dials = walk_answers(device);
    known.push((device, dials.clone()));
    dials
}

fn walk_answers(device: Device) -> Vec<Dial> {
    /// Столько положений подряд без новых слов — и хватит: ящики на складе встают сотнями тысяч способов, а говорит
    /// он при этом одно и то же.
    const QUIET: usize = 2_000;
    let mut hands = BTreeSet::from([format!("{:?}", Hands::default())]);
    let mut words = BTreeSet::new();
    let mut found = vec![Dial::default()];
    let mut queue = VecDeque::from([Dial::default()]);
    let mut quiet = 0;
    while let Some(dial) = queue.pop_front().filter(|_| quiet < QUIET) {
        quiet += 1;
        for button in 0..device.options().len() {
            let mut next = dial.clone();
            if next.press(device, button) {
                continue;
            }
            if words.insert((device.readout(&next.hands), next.note.clone())) {
                found.push(next.clone());
                quiet = 0;
            }
            if hands.insert(format!("{:?}", next.hands)) {
                queue.push_back(next);
            }
        }
    }
    found
}

fn crosses(a: Area, b: Area) -> bool {
    a.0 < b.0 + b.2 && b.0 < a.0 + a.2 && a.1 < b.1 + b.3 && b.1 < a.1 + a.3
}

/// Остановки главы: её станции, а ещё сани и третий ящик у котолёта. Что делают в самом мире, то без окна.
fn stops(chapter: Chapter) -> Vec<Stop> {
    let spots = chapter.book().spots.iter();
    let spots = spots.filter(|spot| spot.device != Device::Bare);
    let mut stops: Vec<_> = spots.map(|spot| Stop::Station(spot.station)).collect();
    match chapter {
        Chapter::Cargo => stops.push(Stop::Sled),
        Chapter::Launch => stops.push(Stop::Crate),
        _ => {}
    }
    stops
}

#[test]
fn every_window_fits_and_its_words_never_push_the_buttons() {
    let mut known: Vec<(Device, Vec<Dial>)> = Vec::new();
    for home in [Hand::Keys, Hand::Touch] {
        let mut trip = Trip::new(&format!("fits-{home:?}"), home);
        for chapter in Chapter::ALL {
            trip.app.begin_flight(chapter);
            let scene = trip.scene();
            for stop in stops(chapter) {
                scene.open_station(stop);
                let station = scene.station.as_ref().unwrap();
                let (sheet, places) = (station.sheet, scene.station_places(station).unwrap());
                let least = if scene.phone { 32 } else { 18 };
                let mut areas = vec![places.picture];
                areas.extend(sheet.close);
                for (_, area) in &places.buttons {
                    assert!(area.3 >= least && area.2 >= 70, "{stop:?} {area:?}");
                    areas.push(*area);
                }
                let (Area(x, y, wide, tall), room) = (sheet.frame, places.picture.3);
                let enough = if sheet.beside.is_some() { 100 } else { 120 };
                assert!(room >= enough, "{stop:?}: рисунку мало места, {room}");
                for (i, area) in areas.iter().enumerate() {
                    let Area(left, top, w, h) = *area;
                    let is_inside =
                        left >= x && top >= y && left + w <= x + wide && top + h <= y + tall;
                    assert!(is_inside, "{stop:?} {area:?}");
                    let mut rest = areas[i + 1..].iter();
                    assert!(!rest.any(|other| crosses(*area, *other)), "{stop:?}");
                }
                // Что бы прибор ни ответил, строки остаются над кнопками.
                let device = scene.mission().unwrap().device(stop);
                if !known.iter().any(|(other, _)| *other == device) {
                    known.push((device, answers(device)));
                }
                let (_, dials) = known.iter().find(|(other, _)| *other == device).unwrap();
                for dial in dials {
                    let words = scene.station_words(stop, dial);
                    let [body, now, note] = words.each_ref().map(|words| match words.as_str() {
                        "" => 0,
                        words => sheet.count(words),
                    });
                    let shown = if note == 0 { body + now } else { now + note };
                    assert!(shown <= station.rows, "{stop:?} {words:?}");
                }
            }
        }
    }
}

#[test]
fn keys_open_the_window_walk_the_map_and_close_it() {
    let mut trip = Trip::new("keys", Hand::Keys);
    trip.app.begin_flight(Chapter::Postcard);
    trip.skip_to(1, &[Place::Table, Place::Shutter, Place::Puddle]);
    trip.come(Place::Roof);
    trip.press(Action::Use);
    trip.live(0.1);
    let walk = |trip: &mut Trip| match trip.scene().dial().unwrap().2.hands {
        Hands::Walk(walk) => walk.at,
        _ => chart::initial(Device::Bearing).at,
    };
    let start = walk(&mut trip);
    trip.press(Action::Left);
    assert_eq!(walk(&mut trip).x, start.x - 1);
    // Enter смотрит отсюда. Огонька с этого места не видно, и прибор говорит, куда идти.
    trip.press(Action::Enter);
    let note = trip.scene().dial().unwrap().2.note;
    assert!(!note.is_empty());

    // Esc закрывает окно, а не ставит паузу. Набранное прибор помнит.
    trip.press(Action::Close);
    assert!(trip.scene().station.is_none() && !trip.scene().is_paused());
    trip.press(Action::Use);
    trip.live(0.1);
    assert_eq!(walk(&mut trip).x, start.x - 1);
    // Та же E закрывает, и окно закрывается само, когда котик ушёл.
    trip.press(Action::Use);
    assert!(trip.scene().station.is_none());
    trip.live(0.1);
    trip.press(Action::Use);
    trip.live(0.1);
    assert!(trip.scene().station.is_some());
    trip.come(Place::Table);
    assert!(trip.scene().station.is_none());

    // Кнопка одна, и Enter нажимает её сразу.
    trip.app.begin_flight(Chapter::Radio);
    trip.come(Place::Ryzh);
    trip.press(Action::Use);
    trip.live(0.1);
    assert!(trip.scene().station.is_some());
    trip.press(Action::Enter);
    assert!(trip.has(Place::Ryzh) && trip.scene().station.is_none());
}

/// Просили читать вслух: звучит и разговор, и что ответил прибор. О самом приборе второй раз не рассказывают.
#[test]
fn a_talk_and_an_answer_of_the_device_are_read_aloud() {
    let mut trip = Trip::new("spoken", Hand::Keys);
    trip.read_aloud();
    trip.app.begin_flight(Chapter::Postcard);
    trip.listen();
    trip.come(Place::Table);
    trip.press(Action::Use);
    let talk = trip.listen();
    assert_eq!(talk.len(), 1, "{talk:?}");
    assert_eq!(talk[0].tone, -4, "Бабушка говорит низко");
    let told = |trip: &mut Trip| trip.scene().station_told().unwrap();
    let start = told(&mut trip)[0].replace(['«', '»'], "");
    assert_eq!(talk[0].text, start);

    trip.skip_to(1, &[Place::Table, Place::Shutter, Place::Puddle]);
    trip.come(Place::Roof);
    trip.press(Action::Use);
    let about = trip.listen();
    assert!(about.len() == 1 && about[0].tone == 0, "{about:?}");
    trip.press(Action::Enter);
    let answer = trip.listen();
    let [_, note] = told(&mut trip);
    assert!(!note.is_empty() && answer.len() == 1, "{note}: {answer:?}");
    assert_ne!(answer, about);
    trip.press(Action::Left);
    assert_eq!(trip.listen(), [], "шаг по карте — ещё не ответ");
}

/// Полосу открывает и закрывает одна и та же E: «Понятно!» — и дело сделано.
#[test]
fn the_key_that_opens_a_strip_presses_its_button() {
    for leave in [Action::Use, Action::Jump, Action::Close] {
        let mut trip = Trip::new(&format!("hears-{leave:?}"), Hand::Keys);
        trip.app.begin_flight(Chapter::Postcard);
        trip.come(Place::Table);
        trip.press(Action::Use);
        trip.live(0.1);
        // Второе нажатие подряд слов не проглотит.
        trip.press(Action::Use);
        assert!(trip.scene().station.is_some() && !trip.has(Place::Table));
        trip.live(1.);
        let scene = trip.scene();
        let here = scene.world.hero.position;
        let (_, paws) = scene.onto((here.x() as i32, here.y() as i32 + 12));
        let top = scene.strip_top().unwrap();
        assert!(
            (top / 2..top).contains(&paws),
            "котик над полосой: {paws} из {top}"
        );
        // Что Бабушка сказала, то услышано, как бы разговор ни закончили.
        trip.press(leave);
        trip.live(0.1);
        assert!(trip.has(Place::Table) && trip.scene().station.is_none());
        assert!(!trip.scene().is_paused());
    }

    // От прибора можно и отойти, а сделать дело — та же E.
    let mut trip = Trip::new("shutter", Hand::Keys);
    trip.app.begin_flight(Chapter::Postcard);
    trip.skip_to(0, &[Place::Table]);
    trip.come(Place::Shutter);
    for (leave, is_done) in [(Action::Close, false), (Action::Use, true)] {
        trip.press(Action::Use);
        trip.live(1.);
        assert!(trip.scene().strip_top().is_some());
        trip.press(leave);
        trip.live(0.1);
        assert_eq!(trip.has(Place::Shutter), is_done);
        assert!(trip.scene().station.is_none());
    }

    // И у геймпада та же X.
    trip.app.begin_flight(Chapter::Radio);
    trip.come(Place::Ryzh);
    trip.push(Pad::X);
    trip.live(1.);
    assert!(trip.scene().station.is_some());
    trip.push(Pad::X);
    assert!(trip.has(Place::Ryzh) && trip.scene().station.is_none());
}

/// Кадр рисовался долго, и за это время клавишу успели нажать и отпустить. Дело всё равно открылось.
#[test]
fn a_key_tapped_within_one_long_frame_still_works() {
    let mut trip = Trip::new("blink", Hand::Keys);
    trip.app.begin_flight(Chapter::Postcard);
    trip.come(Place::Table);
    for down in [true, false] {
        trip.app.key(Action::Use, down);
    }
    trip.app.advance(100);
    assert!(trip.scene().station.is_some());
}

/// По тёмному ходу ходят стрелки, и первый же Enter ставит фонарь.
#[test]
fn the_first_enter_puts_a_lamp_in_the_tunnel() {
    let mut trip = Trip::new("tunnel", Hand::Keys);
    trip.app.begin_flight(Chapter::Snow);
    trip.skip_to(1, &[]);
    trip.scene().world.mission.as_mut().unwrap().cargo = Cargo::Light;
    trip.come(Place::Cross1);
    trip.press(Action::Use);
    trip.live(0.1);
    for lamps in [&[2][..], &[]] {
        if !lamps.is_empty() {
            trip.press(Action::Right);
        }
        trip.press(Action::Enter);
        let hands = trip.scene().dial().unwrap().2.hands;
        assert_eq!(crossing::tunnel(&hands).lamps, lamps);
    }
}

#[test]
fn a_gamepad_drives_the_telescope_without_a_frame() {
    let mut trip = Trip::new("pad", Hand::Keys);
    trip.app.begin_flight(Chapter::Postcard);
    trip.skip_to(3, &[Place::Card]);
    trip.come(Place::Scope);
    trip.push(Pad::X);
    let sight = |trip: &mut Trip| scope::sight(&trip.scene().dial().unwrap().2.hands);
    let start = sight(&mut trip);
    trip.push(Pad::Right);
    assert_eq!(sight(&mut trip).at.0, start.at.0 + 1);
    // X — другой край, и смотрят на него с середины. Y — ближе.
    trip.push(Pad::X);
    trip.push(Pad::Y);
    let now = sight(&mut trip);
    assert_eq!((now.land, now.zoom), (start.land + 1, start.zoom + 1));
    // A — «Это он!». Пока не он, и окно остаётся.
    trip.push(Pad::A);
    assert!(!trip.scene().dial().unwrap().2.note.is_empty());
    trip.push(Pad::B);
    assert!(trip.scene().station.is_none());

    // На пульте с кнопками рамка сразу стоит на первой.
    trip.app.begin_flight(Chapter::Radio);
    trip.come(Place::Ryzh);
    trip.push(Pad::X);
    assert!(trip.scene().is_steered());
    trip.push(Pad::A);
    assert!(trip.has(Place::Ryzh));
}

#[test]
fn a_finger_presses_buttons_and_misses_do_nothing() {
    let mut trip = Trip::new("finger", Hand::Touch);
    trip.app.begin_flight(Chapter::Postcard);
    trip.skip_to(0, &[Place::Table, Place::Shutter]);
    let stop = Stop::Station(Place::Puddle);
    trip.come(Place::Puddle);
    trip.scene().open_station(stop);
    let areas = |trip: &mut Trip| {
        let scene = trip.scene();
        let station = scene.station.as_ref().unwrap();
        scene.station_places(station).unwrap()
    };
    // По рисунку и мимо кнопок можно водить пальцем сколько угодно.
    let picture = areas(&mut trip).picture;
    trip.tap(picture.middle());
    assert_eq!(trip.scene().dial().unwrap().2, Dial::default());
    // Точка, точка, тире. Последнюю кнопку жмут, когда всё набрано.
    for button in [0, 0, 1, 3] {
        assert!(!trip.has(Place::Puddle));
        let (_, area) = areas(&mut trip).buttons[button];
        trip.tap(area.middle());
    }
    assert!(trip.has(Place::Puddle) && trip.scene().station.is_none());

    trip.scene().open_station(Stop::Station(Place::Roof));
    let sheet = trip.scene().station.as_ref().unwrap().sheet;
    trip.tap(sheet.close.unwrap().middle());
    assert!(trip.scene().station.is_none());
}

/// Ставню закрывают, тронув саму ставню. А мордочка в разговоре слов не перебивает.
#[test]
fn a_finger_on_the_thing_itself_does_the_only_deed() {
    let mut trip = Trip::new("thing", Hand::Touch);
    trip.app.begin_flight(Chapter::Postcard);
    for (done, station) in [(&[][..], Place::Table), (&[Place::Table], Place::Shutter)] {
        trip.skip_to(0, done);
        trip.come(station);
        let scene = trip.scene();
        scene.open_station(Stop::Station(station));
        let places = scene.station_places(scene.station.as_ref().unwrap());
        let picture = places.unwrap().picture.middle();
        for wait in [0.1, 1.] {
            assert!(!trip.has(station), "второй тап вдогонку ничего не нажмёт");
            trip.tap(picture);
            trip.live(wait);
        }
        trip.tap(picture);
        trip.live(0.1);
        assert_eq!(trip.has(station), station == Place::Shutter);
    }
}

/// Рисунок слушается и сам: кружок идёт по карте туда, куда показали, шаг за шагом. Кнопка его останавливает.
#[test]
fn a_finger_on_the_map_walks_there_step_by_step() {
    let mut trip = Trip::new("points", Hand::Touch);
    trip.app.begin_flight(Chapter::Postcard);
    trip.skip_to(1, &[Place::Table, Place::Shutter, Place::Puddle]);
    trip.come(Place::Roof);
    let scene = trip.scene();
    scene.open_station(Stop::Station(Place::Roof));
    let places = scene.station_places(scene.station.as_ref().unwrap());
    let Places { picture, buttons } = places.unwrap();
    let Area(x, y, wide, tall) = picture;
    let size = Vec2::new(wide.into(), tall.into());
    // Кнопки, которые палец в этой точке рисунка нажмёт за раз.
    let road = |hands: &Hands, (u, v): (i32, i32)| {
        poke::presses(Device::Bearing, hands, size, Vec2::new(u.into(), v.into()))
    };
    let pressed = |presses: &[usize]| {
        let mut dial = Dial::default();
        for &button in presses {
            dial.press(Device::Bearing, button);
        }
        dial
    };
    let dots = (0..tall).flat_map(|v| (0..wide).map(move |u| (u, v)));
    let start = Hands::default();
    let far = dots.clone().max_by_key(|&dot| road(&start, dot).len());
    let far = far.unwrap();
    let there = road(&start, far);
    assert!(there.len() > 8, "{there:?}");
    trip.tap((x + far.0, y + far.1));
    trip.live(0.05);
    let now = |trip: &mut Trip| trip.scene().dial().unwrap().2;
    assert_eq!(now(&mut trip), pressed(&there[..1]), "дорогу видно");
    trip.live(there.len() as f64 * 0.1);
    assert_eq!(now(&mut trip), pressed(&there));

    // Обратно идти передумали.
    let mut dots = dots;
    let home = dots.find(|&dot| road(&start, dot) == [4]).unwrap();
    let back = road(&now(&mut trip).hands, home);
    trip.tap((x + home.0, y + home.1));
    trip.live(0.05);
    trip.tap(buttons[4].1.middle());
    trip.live(1.);
    let way = [&there[..], &back[..1], &[4]].concat();
    assert_eq!(now(&mut trip), pressed(&way));
}

#[test]
fn the_logbook_replaces_the_journal_and_turns_its_pages() {
    let mut trip = Trip::new("logbook", Hand::Keys);
    trip.app.begin_flight(Chapter::Snow);
    let done: Vec<_> = stops(Chapter::Snow)
        .into_iter()
        .filter_map(|stop| match stop {
            Stop::Station(station) if station != Place::Reply => Some(station),
            _ => None,
        })
        .collect();
    trip.skip_to(3, &done);
    trip.press(Action::Journal);
    assert!(trip.scene().logbook.is_some() && trip.scene().journal.is_none());
    let mut pages = vec![trip.scene().shot()];
    for _ in 0..40 {
        trip.app.wheel(-1.);
    }
    pages.push(trip.scene().shot());
    assert!(pages[0] != pages[1], "журнал листается");
    trip.press(Action::Up);
    pages.push(trip.scene().shot());
    assert!(pages[1] != pages[2]);
    trip.press(Action::Close);
    assert!(trip.scene().logbook.is_none() && !trip.scene().is_paused());
    // Из паузы открывается он же.
    trip.scene().open_pause();
    trip.scene().open_journal();
    assert!(trip.scene().logbook.is_some() && !trip.scene().is_paused());
}

/// Окна всех станций на каждом языке и за каждым экраном: по-русски в них ничего не осталось, надписи целиком видны и не
/// налезают друг на друга.
#[test]
fn every_window_reads_well_on_every_screen() {
    use crate::scene::tests::{
        language::LANGUAGES,
        proof::{hush, seats, Proof},
    };
    let seats = seats();
    let mut proof = Proof::new("station");
    let mut trip = Trip::new("reads", Hand::Keys);
    for (turn, code) in ["ru"].into_iter().chain(LANGUAGES).enumerate() {
        trip.app.profile.language = code.into();
        for chapter in Chapter::ALL {
            trip.app.begin_flight(chapter);
            let scene = trip.scene();
            for (seat, &(screen, home, device)) in seats.iter().enumerate() {
                scene.fit(screen.frame(), home);
                scene.play_with(device);
                hush(scene);
                for (number, stop) in stops(chapter).into_iter().enumerate() {
                    // Станций много: на каждом следующем языке её читаем на следующем экране.
                    if turn > 0 && (number + turn) % seats.len() != seat {
                        continue;
                    }
                    scene.open_station(stop);
                    proof.read(scene, &format!("{}-{number:02}", chapter.number()));
                }
            }
        }
    }
    proof.done();
}

/// Окна всех станций на каждом языке: слова, кнопка и заголовок переведены, а рисунок и кнопки
/// по-прежнему помещаются.
#[test]
fn every_window_fits_in_every_language() {
    let russian = |line: &str| {
        line.chars()
            .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
    };
    for code in ["en", "es", "pt", "id", "tr"] {
        let mut trip = Trip::new(&format!("windows-{code}"), Hand::Keys);
        trip.app.profile.language = code.into();
        for chapter in Chapter::ALL {
            trip.app.begin_flight(chapter);
            let scene = trip.scene();
            for stop in stops(chapter) {
                scene.open_station(stop);
                let station = scene.station.as_ref().unwrap();
                let (sheet, places) = (station.sheet, scene.station_places(station).unwrap());
                let enough = if sheet.beside.is_some() { 100 } else { 120 };
                assert!(
                    places.picture.3 >= enough,
                    "{code} {stop:?}: {:?}",
                    places.picture
                );
                let Area(x, y, wide, tall) = sheet.frame;
                for (_, Area(left, top, w, h)) in places.buttons {
                    let is_inside =
                        left >= x && top >= y && left + w <= x + wide && top + h <= y + tall;
                    assert!(is_inside, "{code} {stop:?}");
                }
            }
        }
        // Бабушка в первой главе: ни одного русского слова.
        trip.app.begin_flight(Chapter::Postcard);
        let scene = trip.scene();
        let stop = Stop::Station(Place::Table);
        scene.open_station(stop);
        let words = scene.station_words(stop, &Dial::default());
        let button = scene.station_label(Device::Cat, 0, "Понятно!");
        let title = scene.lang.text(scene.mission().unwrap().label(stop));
        for line in words
            .iter()
            .map(String::as_str)
            .chain([button.as_str(), title])
        {
            assert!(!russian(line), "{code}: {line}");
        }
    }
}

/// Окна всех станций кампании на каждом языке: что бы ни ответил прибор, по-русски в нём не остаётся
/// ни заголовка, ни кнопки, ни строки. Ответы собираем один раз, а переводим на каждом языке.
#[test]
fn every_answer_of_every_window_is_translated() {
    let russian = |line: &str| {
        line.chars()
            .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
    };
    let mut said = BTreeSet::from([" · Можно стрелками на клавиатуре".to_owned()]);
    let mut known: Vec<(Device, Vec<Dial>)> = Vec::new();
    let mut trip = Trip::new("answers", Hand::Keys);
    for chapter in Chapter::ALL {
        trip.app.begin_flight(chapter);
        let scene = trip.scene();
        for stop in stops(chapter) {
            let mission = scene.mission().unwrap();
            let device = mission.device(stop);
            said.insert(mission.label(stop).to_owned());
            said.insert(mission.text(stop));
            said.extend(mission.buttons(stop).into_iter().map(String::from));
            if !known.iter().any(|(other, _)| *other == device) {
                known.push((device, answers(device)));
            }
            let (_, dials) = known.iter().find(|(other, _)| *other == device).unwrap();
            for dial in dials {
                said.insert(device.readout(&dial.hands));
                said.insert(dial.note.clone());
            }
        }
    }
    said.retain(|line| russian(line));
    for code in ["en", "es", "pt", "id", "tr"] {
        let lang = crate::tr::Lang::from_code(code);
        let left: Vec<_> = said
            .iter()
            .filter(|line| lang.say(line).is_none())
            .collect();
        assert!(left.is_empty(), "{code}: {left:#?}");
    }
}
