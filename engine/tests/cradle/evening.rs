//! Первый вечер: построена дача, цветок поёт на ночь, и в новом мире темнеет (engine/src/world/cradle/evening.rs).
use super::{homes::landed_with, *};
use mur_glitch_core::{
    afar::Temper,
    cradle::evening::{self as words, TOLD},
    echo::song::Promise,
    world::CradleHour,
};

impl Trip {
    /// Новый мир, где построено столько дач.
    pub(super) fn village(homes: usize) -> Self {
        let mut trip = landed_with(homes);
        trip.name_all();
        for _ in 0..homes {
            let home = trip.await_friend();
            trip.wall(&home, 0);
            trip.live(12.);
        }
        trip
    }

    /// Попросить цветок спеть.
    pub(super) fn ask_flower(&mut self) {
        self.said.clear();
        self.meet(Host::Flower);
        self.press();
    }

    pub(super) fn is_dark(&self) -> bool {
        self.world.cradle.as_ref().unwrap().is_dark()
    }

    fn next_hour(&self) -> Option<CradleHour> {
        self.world.cradle.as_ref().unwrap().next_hour()
    }

    /// Что он скажет, если подойти к нему сейчас.
    pub(super) fn answer_of(&mut self, who: Host) -> String {
        self.meet(who);
        self.live(0.6);
        self.press();
        let (speaker, line) = self.speech().expect("кто-то ответил");
        assert_eq!(speaker, who);
        line
    }
}

/// Сколько света там, где он стоит.
fn light_at(trip: &Trip, who: Host) -> f64 {
    let (x, y) = cell_of(trip.world.host_place(who).offset(0., -24.));
    trip.world.lights.at(x, y)
}

#[test]
fn the_flower_sings_and_the_first_evening_comes() {
    let mut trip = Trip::village(1);
    let morning = trip.world.clock.sun();
    assert!(!trip.is_dark() && trip.next_hour() == Some(CradleHour::Evening));
    assert_eq!(
        trip.card(),
        Some(("Попроси цветок спеть на ночь".into(), 0))
    );
    assert_eq!(trip.answer_of(Host::Kitten), words::ASKS);
    trip.world.take_memos();
    trip.ask_flower();
    assert!(trip.has(words::FIRST), "{:?}", trip.said);
    assert!(trip.card().is_none(), "просьбу уже исполняют");
    let steps = trip.world.take_memos();
    assert!(steps.contains(&Memo::Story(StoryStep::CradleEvening)));

    // Солнце идёт через полдень и садится. Пока цветок поёт, вторая просьба песню не обрывает.
    let mut last = morning;
    let sung = trip.world.cradle.as_ref().unwrap().sings();
    for _ in 0..20 {
        trip.live(0.5);
        let sun = trip.world.clock.sun();
        assert!(sun >= last, "{sun} после {last}");
        last = sun;
    }
    assert_eq!(trip.next_hour(), None);
    trip.press();
    trip.live(2.);
    assert!(trip.is_dark() && trip.world.clock.is_night() && sung.1 <= 1.);
    assert_eq!(trip.next_hour(), Some(CradleHour::Morning));

    // Котёнок говорит сам, одно за другим, и только один раз.
    let mut said = Vec::new();
    for _ in 0..50 {
        trip.live(0.5);
        said.extend(trip.speech().filter(|(who, _)| *who == Host::Kitten));
    }
    said.dedup();
    let told = (0..TOLD).map(|n| (Host::Kitten, words::first(1, n).to_owned()));
    assert_eq!(said, told.collect::<Vec<_>>());

    // С поляны окошек не видно: рамка ведёт к ближнему, и друг там сам желает спокойной ночи. Один раз за вечер.
    assert_eq!(trip.card(), Some(("Загляни к соседу на огонёк".into(), 0)));
    let friend = Host::Friend(0);
    let at = trip.world.host_place(friend).offset(0., -11.);
    assert_eq!(trip.world.now(false).unwrap().at, Some(at));
    trip.meet(friend);
    trip.live(0.1);
    let wish = trip.homes()[0].temper.good_night();
    assert_eq!(trip.speech(), Some((friend, wish.into())));
    assert_eq!(trip.card(), Some(("Попроси у котёнка сказку".into(), 0)));
    // У двойника имя уже есть, и во сне к котёнку никто не придёт.
    assert!(trip.world.echo.song.name_twin(&[SCALE[6], SCALE[6]]));
    trip.ask_tale();
    trip.hear_out();
    assert!(trip.card().is_none(), "вечер уже был");
    trip.live(12.);
    assert_eq!(trip.speech(), None);

    // Никто не приходит пугать, и падать по-прежнему не больно.
    trip.live(60.);
    assert!(trip.world.phantoms.is_empty() && trip.world.raid.target.is_none());
    assert!(trip.world.hero.hp >= 100.);

    // Мир записали и открыли вечером — вечер и остался, а у соседа уже были. А цветок споёт — и снова утро.
    let mut trip = trip.reopened();
    trip.live(0.1);
    assert!(trip.is_dark() && trip.world.clock.is_night());
    assert!(trip.card().is_none() && trip.speech().is_none());
    trip.ask_flower();
    assert!(trip.has(words::DAWN));
    trip.live(9.);
    assert!(!trip.is_dark() && trip.world.clock.sun() == morning);

    // Второй вечер такой же, только о нём уже всё сказано. А друг снова желает спокойной ночи.
    trip.ask_flower();
    assert!(trip.has(words::DUSK) && !trip.has(words::FIRST));
    trip.live(16.);
    assert!(trip.is_dark() && trip.speech().is_none() && trip.card().is_none());
    trip.meet(friend);
    trip.live(0.1);
    assert_eq!(trip.speech(), Some((friend, wish.into())));
}

/// Вечером светят цветок и огоньки семёрки, а днём ламп на поляне нет.
#[test]
fn the_glade_is_lit_only_in_the_evening() {
    let mut trip = Trip::village(1);
    let hosts = || (0..7).map(Host::Seat).chain([Host::Flower]);
    let lit = |trip: &Trip| hosts().filter(|&who| light_at(trip, who) > 0.4).count();
    let before = trip.world.lights.count();
    assert_eq!(lit(&trip), 0);
    for _ in 0..2 {
        trip.ask_flower();
        trip.live(12.);
        assert_eq!((lit(&trip), trip.world.lights.count()), (8, before + 8));
        // Из файла огоньки зажигаются сами.
        trip = trip.reopened();
        trip.live(0.1);
        assert_eq!(lit(&trip), 8);
        trip.ask_flower();
        trip.live(8.);
        assert_eq!((lit(&trip), trip.world.lights.count()), (0, before));
    }
}

/// Дач ещё нет, и зажечь окошко некому: цветок просто поёт.
#[test]
fn without_a_house_the_flower_only_sings() {
    let mut trip = landed_with(0);
    trip.name_all();
    let morning = trip.world.clock.sun();
    assert_eq!(trip.next_hour(), None);
    trip.ask_flower();
    trip.live(14.);
    assert!(!trip.has(words::FIRST) && trip.world.clock.sun() == morning);
    assert!(trip.card().is_none());
    assert_ne!(trip.answer_of(Host::Kitten), words::ASKS);
}

/// Вечером у каждого для котика своё «спокойной ночи».
#[test]
fn everyone_says_good_night_in_his_own_way() {
    let mut trip = Trip::village(2);
    for seat in 0..7 {
        // Кубик он сперва подарит.
        trip.answer_of(Host::Seat(seat));
    }
    trip.ask_flower();
    trip.live(40.);
    assert!(trip.is_dark());
    for seat in 0..7 {
        let line = trip.answer_of(Host::Seat(seat));
        assert_eq!(line, words::SEVEN[usize::from(seat)]);
    }
    let tempers: Vec<Temper> = trip.homes().iter().map(|home| home.temper).collect();
    for (friend, temper) in (0..).zip(tempers) {
        assert_eq!(trip.answer_of(Host::Friend(friend)), temper.good_night());
    }
    // Котёнок болтает между сказками и через раз напоминает, что обещал отозваться, пока ему не постучали из дома.
    let chat = |trip: &mut Trip| {
        trip.ask_tale();
        trip.hear_out();
        trip.answer_of(Host::Kitten)
    };
    let mut hear = |count: usize| (0..count).map(|_| chat(&mut trip)).collect::<Vec<String>>();
    let (reminders, mut kitten): (Vec<_>, Vec<_>) =
        hear(6).into_iter().partition(|line| line == words::REMINDS);
    assert_eq!(reminders.len(), 3);
    kitten.sort();
    let mut all = words::KITTEN.map(String::from);
    all.sort();
    assert_eq!(kitten, all);
    trip.world.echo.song.promise = Promise::Kept;
    let lines: Vec<String> = (0..3).map(|_| chat(&mut trip)).collect();
    assert!(lines.iter().all(|line| line != words::REMINDS), "{lines:?}");
}

/// «Если у тебя дома станет темно — постучи. Теперь отзовусь я!» Обещание котёнок помнит с первого вечера, и у того, кто
/// встретил этот вечер раньше, — тоже.
#[test]
fn the_first_evening_ends_with_a_promise() {
    let mut trip = Trip::village(1);
    let promise = |trip: &Trip| trip.world.echo.song.promise;
    trip.ask_flower();
    trip.meet(Host::Kitten);
    trip.live(12.);
    assert!(
        trip.is_dark() && promise(&trip) == Promise::Unsaid,
        "ещё не сказал"
    );
    // Игру закрыли, не дослушав: слова ждут.
    let mut trip = trip.reopened();
    trip.meet(Host::Kitten);
    trip.live(4.);
    let first = words::first(1, 0);
    assert_eq!(trip.speech(), Some((Host::Kitten, first.into())));
    trip.live(26.);
    assert_eq!(promise(&trip), Promise::Given);

    trip.world.echo.song.promise = Promise::Unsaid;
    let mut trip = trip.reopened();
    trip.live(0.1);
    assert_eq!(promise(&trip), Promise::Given);
    trip.fly();
    assert_eq!(trip.world.harbour(), Port::Land(Biome::Meadow));
    assert_eq!(promise(&trip), Promise::Given, "обещание летит домой");
}
