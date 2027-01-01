//! «Имя для двойника»: он прячется от того, кто за ним гонится, подходит к тому, кто отвернулся, и просит имя
//! (engine/src/world/cradle/twin.rs). С именем он ночью приходит домой в гости и больше не кусается (engine/src/world/twin.rs).
use super::*;
use mur_glitch_core::{
    catalog::balance::NIGHT_START,
    cradle::{bedtime, twin as words},
    echo::song::title,
    night::Shadow,
    world::{Guest, TwinShow},
};

impl Trip {
    fn twin(&self) -> Option<TwinShow> {
        self.world.twin()
    }

    /// Вечер, сказка рассказана, котёнок уснул, а на краю поляны кто-то стоит.
    fn dreaming(friends: usize) -> Self {
        let mut trip = Trip::evening_with(friends);
        trip.ask_tale();
        trip.hear_out();
        trip.meet(Host::Flower);
        for _ in 0..80 {
            if trip.twin().is_some() {
                return trip;
            }
            trip.live(0.25);
        }
        panic!("двойник не вышел: {:?}", trip.said);
    }

    /// Бежать к нему, пока он не спрячется.
    fn chase(&mut self) {
        for _ in 0..400 {
            let twin = self.twin().expect("он тут");
            let is_right = twin.at.x > self.world.hero.position.x;
            self.walk(towards(is_right), STEP);
            if self.cradle().twin_is_shy() {
                return;
            }
        }
        panic!("он не испугался");
    }

    /// Отвернуться от него и ждать.
    fn turn_away(&mut self) {
        let twin = self.twin().expect("он тут");
        let is_right = twin.at.x > self.world.hero.position.x;
        self.walk(towards(!is_right), 2. * STEP);
        self.live(0.3);
    }

    /// Двойник осмелел и просит имя.
    fn befriended(friends: usize) -> Self {
        let mut trip = Self::dreaming(friends);
        trip.live(6.);
        trip.turn_away();
        for _ in 0..120 {
            if trip.cradle().twin_asks().is_some() {
                trip.live(4.);
                return trip;
            }
            trip.live(0.25);
        }
        panic!("он не подошёл: {:?}", trip.twin());
    }

    /// Отдать ему поющие кубики.
    fn give(&mut self, seats: [usize; 2]) -> String {
        let mut line = String::new();
        for seat in seats {
            self.hold(toy(seat));
            line = self.answer_of(Host::Twin);
        }
        line
    }
}

fn towards(is_right: bool) -> Keys {
    Keys {
        right: is_right,
        left: !is_right,
        ..Keys::default()
    }
}

/// Имя, которого ни у кого тут нет.
fn free_name(trip: &Trip) -> ([usize; 2], String) {
    let places = trip.cradle().places();
    let pairs = (0..7).flat_map(|first| (0..7).map(move |second| [first, second]));
    let mut free = pairs.filter(|pair| {
        let sung = pair.map(|seat| SCALE[seat]);
        // «Ми-на», «ра-на» и «ви-на» котёнок допевает сам, с ними сложнее.
        pair[1] != 1 && !places.iter().any(|place| place.notes == sung)
    });
    let pair = free.next().unwrap();
    (pair, title(&pair.map(|seat| SCALE[seat])))
}

/// Сказка оборвалась, с котёнком не говорят — он засыпает сам, и его самый старый сон выходит на поляну.
#[test]
fn the_oldest_dream_hides_from_those_who_chase_it() {
    let mut trip = Trip::evening_with(3);
    assert_eq!(trip.ask_tale(), bedtime::LISTENS[0]);
    trip.hear_out();
    assert!(!trip.cradle().is_kitten_asleep() && trip.twin().is_none());
    trip.meet(Host::Flower);
    trip.live(12.);
    assert!(trip.cradle().is_kitten_asleep(), "оставили в покое — уснул");

    let mut trip = Trip::dreaming(3);
    let twin = trip.twin().unwrap();
    let middle = trip.world.host_place(Host::Flower).x;
    let away = (twin.at.x - middle).abs();
    assert!(
        (180. ..300.).contains(&away),
        "на виду, но не рядом: {away}"
    );
    assert_eq!(
        trip.speech(),
        Some((Host::Kitten, words::MUMBLES[0].into())),
        "котёнок о нём бормочет"
    );
    assert_eq!(trip.card(), Some(("Кто там, в темноте?".into(), 0)));
    assert_eq!(
        trip.answer_of(Host::Kitten),
        words::MUMBLES[0],
        "и не просыпается"
    );
    assert!(trip.cradle().is_kitten_asleep());

    trip.meet(Host::Flower);
    trip.said.clear();
    trip.chase();
    assert!(trip.has(words::SCARED), "{:?}", trip.said);
    assert_eq!(trip.card(), Some(("Отвернись от него".into(), 0)));
    let side = |trip: &Trip| trip.twin().unwrap().at.x - trip.world.hero.position.x;
    let was = side(&trip);
    trip.live(1.);
    let now = side(&trip);
    assert!(was * now < 0., "вышел с другой стороны: {was} → {now}");
}

/// Не смотришь — подойдёт. Посмотрел — замер на полдороге, но не убежал.
#[test]
fn he_comes_closer_only_while_nobody_looks() {
    let mut trip = Trip::dreaming(3);
    trip.turn_away();
    let at = trip.twin().unwrap().at;
    trip.live(2.);
    assert_eq!(trip.twin().unwrap().at, at, "сперва пусть его заметят");
    trip.live(5.);
    let gap = |trip: &Trip| (trip.twin().unwrap().at.x - trip.world.hero.position.x).abs();
    while gap(&trip) > 120. {
        trip.live(0.1);
    }
    let twin = trip.twin().unwrap();
    assert!(twin.walks && !twin.is_frozen);
    let is_right = twin.at.x > trip.world.hero.position.x;
    trip.walk(towards(is_right), STEP);
    trip.live(0.5);
    let at = trip.twin().unwrap();
    assert!(at.is_frozen && !at.walks, "{at:?}");
    trip.live(3.);
    assert_eq!(trip.twin().unwrap().at, at.at, "под взглядом не шевелится");

    trip.turn_away();
    for _ in 0..40 {
        trip.live(0.1);
        if trip.cradle().twin_asks().is_some() {
            break;
        }
    }
    assert_eq!(trip.cradle().twin_asks(), Some(0));
    assert_eq!(trip.speech(), Some((Host::Twin, words::HELLO.into())));
    assert_eq!(trip.card(), Some(("Придумай двойнику имя".into(), 0)));
}

/// Котик ушёл с поляны — двойник ждёт у её края, а не идёт за ним по воздуху.
#[test]
fn he_never_leaves_the_glade() {
    let mut trip = Trip::dreaming(3);
    let camp = trip.world.land.camp.x;
    let is_right = trip.twin().unwrap().at.x < center((camp, 0)).x;
    let aside = if is_right { 27 } else { -27 };
    trip.stand(above(&trip.world, camp + aside));
    trip.walk(towards(is_right), STEP);
    trip.live(14.);
    let edge = trip.twin().unwrap().at.x - center((camp, 0)).x;
    assert!((300. ..=304.5).contains(&edge.abs()), "ждёт у края: {edge}");
    assert!(trip.cradle().twin_hides(), "и ещё не подошёл");
}

/// Вдвоём отвернуться довольно одному: к нему двойник и подойдёт, хоть второй и глядит во все глаза.
#[test]
fn he_comes_to_the_one_who_looks_away() {
    let mut trip = Trip::dreaming(3);
    let world = &mut trip.world;
    let friend = world.join(Guest {
        uid: 52,
        ..world.guest()
    });
    let twin = world.twin().unwrap().at;
    let way = if twin.x > world.hero.position.x {
        1.
    } else {
        -1.
    };
    // Пушок отвернулся, а Мура смотрит на двойника у него из-за спины.
    for (who, aside, facing) in [(friend, 90., -way), (0, 160., way)] {
        world.pass_turn(who);
        let at = twin.offset(-way * aside, -11.);
        world.hero.teleport(at);
        world.hero.facing = facing as i32;
    }
    world.pass_turn(0);
    let mut nearest = f64::INFINITY;
    for _ in 0..900 {
        world.play_turn(&[Input::default(); 2]);
        let cradle = world.cradle.as_ref().unwrap();
        if cradle.twin_asks().is_some() {
            let at = f64::from(world.twin().unwrap().at.x);
            nearest = (at - f64::from(world.cat(friend).position.x)).abs();
            break;
        }
    }
    assert!(nearest < 30., "подошёл к тому, кто не смотрел: {nearest}");
}

/// Два кубика — и у двойника есть имя. Он возвращает карандаш и остаётся жить на поляне.
#[test]
fn two_cubes_make_a_name_and_he_stays() {
    let mut trip = Trip::befriended(3);
    trip.world.bag.hold(Item::APPLE);
    let hand = trip.world.bag.slots.iter().position(|slot| slot.is_empty());
    trip.world.bag.selected = hand.expect("есть пустая ячейка");
    for line in words::ASKS {
        assert_eq!(trip.answer_of(Host::Twin), line);
    }
    // Чужое имя ему не нужно: он и так всю жизнь ходил с чужим.
    let place = trip.cradle().places()[0].clone();
    let seat = |note: u8| SCALE.iter().position(|&own| own == note).unwrap();
    if place.notes.len() == 2 {
        let taken = trip.give([seat(place.notes[0]), seat(place.notes[1])]);
        assert_eq!(taken, words::taken(&title(&place.notes)));
        assert_eq!(trip.cradle().twin_asks(), Some(0));
    }

    let (pair, name) = free_name(&trip);
    trip.hold(toy(pair[0]));
    let first = title(&[SCALE[pair[0]]]);
    assert_eq!(trip.answer_of(Host::Twin), words::first(&first));
    // Игру закрыли и открыли: он ждёт у грядки и первый слог помнит.
    let mut trip = trip.reopened();
    trip.meet(Host::Flower);
    trip.live(4.);
    assert!(trip.cradle().is_kitten_asleep());
    assert_eq!(trip.card(), Some(("Придумай двойнику имя".into(), 1)));
    trip.world.take_memos();
    trip.said.clear();
    trip.hold(toy(pair[1]));
    assert_eq!(trip.answer_of(Host::Twin), words::named(&name));
    assert!(trip.has(&words::told(&name)), "{:?}", trip.said);
    let steps = trip.world.take_memos();
    assert!(steps.contains(&Memo::Story(StoryStep::TwinName)));
    assert_eq!(trip.world.echo.song.twin_title(), Some(name.clone()));

    // Договорил — и пошёл отдавать карандаш.
    let mut heard = Vec::new();
    for _ in 0..120 {
        trip.live(0.25);
        heard.extend(trip.speech());
    }
    let pencil = words::pencil(&name);
    let owner = heard.iter().find(|(_, line)| *line == pencil);
    let Some(&(Host::Seat(seat), _)) = owner else {
        panic!("карандаш никто не забрал: {heard:?}");
    };
    let home = trip.world.host_place(Host::Seat(seat)).x;
    assert!((trip.twin().unwrap().at.x - home).abs() < 40.);
    assert_eq!(trip.answer_of(Host::Kitten), words::MUMBLES[2]);
    assert_eq!(
        trip.answer_of(Host::Kitten),
        bedtime::WAKES,
        "порадовался — и можно будить"
    );
    assert_eq!(trip.answer_of(Host::Twin), words::glad(&name));
    assert_eq!(trip.answer_of(Host::Twin), words::TALK[0]);

    // С именем он не сон: он тут и утром, и после сохранения.
    trip.ask_flower();
    trip.live(9.);
    assert!(!trip.is_dark() && trip.twin().is_some());
    let mut trip = trip.reopened();
    trip.live(0.1);
    assert_eq!(trip.world.echo.song.twin_title(), Some(name.clone()));
    assert_eq!(trip.answer_of(Host::Twin), words::glad(&name));
}

/// Настало утро, а имени ещё нет: он тает. Следующим вечером ждёт у грядки и больше не прячется.
#[test]
fn he_waits_for_the_next_evening() {
    let mut trip = Trip::befriended(1);
    // Хвостиком он встаёт поодаль, и до цветка достать можно.
    trip.meet(Host::Seat(6));
    trip.live(3.);
    assert!(trip.twin().unwrap().at.x > trip.world.host_place(Host::Seat(4)).x);
    trip.ask_flower();
    trip.live(9.);
    assert!(!trip.is_dark() && trip.twin().is_none());
    let mut trip = trip.reopened();
    trip.live(9.);
    let card = trip.world.now(false).expect("он ждёт темноты");
    assert_eq!(card.text, "Попроси цветок спеть на ночь");
    assert!(card.detail.contains("кто-то без имени"), "{card:?}");
    trip.ask_flower();
    trip.live(13.);
    assert!(trip.is_dark());
    trip.meet(Host::Flower);
    trip.live(4.);
    assert_eq!(
        trip.cradle().twin_asks(),
        Some(0),
        "сказки второй раз не просит"
    );
}

/// Тёзок у него нет: островок его именем не назвать.
#[test]
fn nobody_else_can_take_his_name() {
    let mut trip = Trip::landed();
    trip.take_cubes();
    assert!(trip.world.echo.song.name_twin(&[SCALE[5], SCALE[3]]));
    let (isle, slots) = trip.nameless();
    trip.name(slots, &[5, 3]);
    trip.live(1.5);
    let name = title(&[SCALE[5], SCALE[3]]);
    assert!(trip.has(&words::mine(&name)), "{:?}", trip.said);
    assert!(trip.cradle().places()[isle].is_nameless());
    let card = trip.world.now(false).unwrap();
    assert!(card.detail.contains("зовут двойника"), "{card:?}");
}

// ---------------------------------------------------------------------- ДОМА

/// Ночь дома, а у двойника есть имя.
fn night_at_home() -> Trip {
    let mut trip = Trip::new();
    let song = &mut trip.world.echo.song;
    song.visited = true;
    assert!(song.name_twin(&[SCALE[4], SCALE[2]]));
    trip.world.clock.day = 12;
    trip.world.clock.time = NIGHT_START + 0.01;
    trip
}

#[test]
fn at_night_he_comes_to_visit_and_does_not_bite() {
    let mut trip = night_at_home();
    assert!(trip.twin().is_none());
    for _ in 0..80 {
        trip.live(0.1);
        if trip.twin().is_some() {
            break;
        }
    }
    let twin = trip.twin().expect("пришёл в гости");
    let away = (twin.at.x - trip.world.hero.position.x).abs();
    assert!((100. ..200.).contains(&away), "{away}");

    // Пока на него не смотрят, он подходит и здоровается.
    trip.turn_away();
    let mut line = None;
    for _ in 0..80 {
        trip.live(0.25);
        if let Some((_, speech)) = trip.world.twin_speech() {
            line = Some(speech.text);
            break;
        }
    }
    let name = title(&[SCALE[4], SCALE[2]]);
    assert_eq!(line, Some(words::visits(&name, 12)));
    let hp = trip.world.hero.hp;
    trip.live(5.);
    let near = (trip.twin().unwrap().at.x - trip.world.hero.position.x).abs();
    assert!(near < 90., "{near}");
    let is_bitten = trip.world.hero.hp < hp && trip.world.phantoms.is_empty();
    assert!(!is_bitten, "двойник с именем не кусается");

    // Светает — прощается и тает.
    trip.world.clock.time = 0.3;
    trip.live(0.1);
    let (_, speech) = trip.world.twin_speech().expect("прощается");
    assert_eq!(speech.text, words::DAWN);
    trip.live(6.);
    assert!(trip.twin().is_none());
}

/// С тенями он больше не выходит, в какую бы ночь ни звали.
#[test]
fn he_no_longer_walks_with_the_shadows() {
    let mut trip = night_at_home();
    trip.world.beckon(trip.world.land.camp, Shadow::Doppel);
    let mut kinds = Vec::new();
    for _ in 0..240 {
        trip.live(0.5);
        kinds.extend(trip.world.phantoms.iter().map(|shade| shade.kind));
    }
    assert!(!kinds.contains(&Shadow::Doppel));
}
