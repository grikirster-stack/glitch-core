//! Сказка на ночь: огоньки друзей собираются над поляной, и каждый говорит свою строчку (engine/src/world/cradle/bedtime.rs).
use super::{homes::landed_with, *};
use mur_glitch_core::{
    afar::{tales::TALES, ROUND},
    cradle::bedtime as words,
};

impl Trip {
    /// Вечер, когда первые слова уже сказаны, а у соседа уже были. Котик знает столько друзей со звёзд, а дача построена одна.
    pub(super) fn evening_with(friends: usize) -> Self {
        let mut trip = landed_with(friends);
        trip.name_all();
        let home = trip.await_friend();
        trip.wall(&home, 0);
        trip.live(12.);
        trip.ask_flower();
        trip.meet(Host::Kitten);
        trip.live(45.);
        trip.meet(Host::Friend(0));
        trip.live(8.);
        assert!(trip.is_dark() && trip.speech().is_none());
        trip
    }

    /// Попросить сказку. Ответ — что сказал котёнок.
    pub(super) fn ask_tale(&mut self) -> String {
        self.said.clear();
        self.answer_of(Host::Kitten)
    }

    pub(super) fn cradle(&self) -> &mur_glitch_core::world::Cradle {
        self.world.cradle.as_ref().unwrap()
    }

    /// Какую строчку говорит сейчас звезда и которая она.
    fn line(&self) -> Option<(usize, String)> {
        let (star, _, speech) = self.world.tale_speech()?;
        Some((star, speech.text))
    }

    /// Дослушать до конца: что говорили звёзды и что потом сказал котёнок.
    pub(super) fn hear_out(&mut self) -> (Vec<String>, String) {
        let (mut stars, mut kitten) = (Vec::new(), String::new());
        for _ in 0..600 {
            self.live(0.25);
            stars.extend(self.line().map(|(_, line)| line));
            if let Some((Host::Kitten, line)) = self.speech() {
                kitten = line;
            }
            if !self.cradle().tells_tale() {
                stars.dedup();
                return (stars, kitten);
            }
        }
        panic!("сказка не кончается");
    }
}

/// Друзей пока трое. Сказка обрывается на самом интересном месте, и котёнок зовёт к следующей звезде.
#[test]
fn a_tale_goes_star_by_star_and_breaks_off() {
    let mut trip = Trip::evening_with(3);
    assert_eq!(
        trip.card(),
        Some(("Построй другу дачу".into(), 0)),
        "сперва дом"
    );
    assert!(trip.cradle().offers_tale() && !trip.cradle().tells_tale());
    trip.world.take_memos();
    assert_eq!(trip.ask_tale(), words::LISTENS[0]);
    assert!(
        trip.has("Сказка на ночь: «Куда укатился красный клубок?»"),
        "{:?}",
        trip.said
    );
    let steps = trip.world.take_memos();
    assert!(steps.contains(&Memo::Story(StoryStep::CradleTale)));
    assert!(
        trip.cradle().tells_tale() && trip.line().is_none(),
        "сперва котёнок"
    );

    let (stars, kitten) = trip.hear_out();
    assert_eq!(stars, TALES[0].lines[..3]);
    assert!(words::GOES_ON.contains(&kitten.as_str()), "{kitten}");
    // Теперь он просто поболтает, а потом попросит ещё.
    assert!(!trip.cradle().offers_tale() && !trip.cradle().is_kitten_asleep());
    let chat = trip.answer_of(Host::Kitten);
    assert!(!words::LISTENS.contains(&chat.as_str()), "{chat}");
    assert!(trip.cradle().offers_tale());
}

/// Семеро друзей — и ответ. Колокольчики поют по слогу, а котёнок засыпает до утра.
#[test]
fn a_whole_tale_ends_with_the_answer_and_a_sleepy_kitten() {
    let mut trip = Trip::evening_with(ROUND);
    trip.ask_tale();
    let (stars, kitten) = trip.hear_out();
    assert_eq!(stars, TALES[0].lines);
    assert!(words::SLEEPS.contains(&kitten.as_str()), "{kitten}");
    assert!(trip.cradle().is_kitten_asleep());
    assert_eq!(trip.answer_of(Host::Kitten), words::WAKES);
    assert!(!trip.cradle().is_kitten_asleep());

    // Ещё раз ту же: сказка одна. А утром не до сказок.
    trip.ask_tale();
    let (again, _) = trip.hear_out();
    assert_eq!(again, TALES[0].lines);
    trip.ask_flower();
    trip.live(9.);
    assert!(!trip.is_dark() && !trip.cradle().is_kitten_asleep() && !trip.cradle().offers_tale());
}

/// E листает, а ушли с поляны — сказка ждёт. Утро её обрывает.
#[test]
fn a_tale_waits_for_the_cat_and_can_be_turned() {
    let mut trip = Trip::evening_with(3);
    trip.ask_tale();
    trip.live(0.5);
    trip.press();
    trip.live(2.);
    assert_eq!(trip.line().unwrap().0, 0);
    trip.press();
    trip.live(1.5);
    assert_eq!(trip.line().unwrap().0, 1);

    trip.meet(Host::Friend(0));
    let before = trip.line();
    trip.live(20.);
    assert_eq!(trip.line(), before, "без котика не рассказывают");
    trip.meet(Host::Kitten);
    trip.live(12.);
    assert_ne!(trip.line(), before);

    trip.ask_flower();
    trip.live(0.1);
    assert!(!trip.cradle().tells_tale() && trip.line().is_none());
}

/// Появился новый друг — его строчка первая. А всё уже слышали — сказки идут по кругу. Счёт хранит файл.
#[test]
fn the_newest_tale_goes_first_and_then_they_come_round() {
    let title = |trip: &Trip| {
        let told = |tale: &&mur_glitch_core::afar::tales::Tale| trip.has(tale.title);
        TALES.iter().find(told).unwrap().title
    };
    let mut trip = Trip::evening_with(ROUND + 2);
    let mut heard = Vec::new();
    for turn in 0..3 {
        trip.ask_tale();
        heard.push(title(&trip));
        let (stars, _) = trip.hear_out();
        assert_eq!(stars.len(), [2, ROUND, 2][turn]);
        // Он поболтает или проснётся — и можно просить ещё.
        trip.answer_of(Host::Kitten);
        if turn == 0 {
            trip = trip.reopened();
            trip.live(0.1);
        }
    }
    assert_eq!(heard, [TALES[1].title, TALES[0].title, TALES[1].title][..]);
}

/// Новая сказка только началась. Одна строчка на ночь — обидно: сперва прошлая, целиком, а потом и эта.
#[test]
fn one_line_is_not_a_bedtime_tale() {
    let mut trip = Trip::evening_with(ROUND + 1);
    let mut lengths = Vec::new();
    for _ in 0..3 {
        trip.ask_tale();
        lengths.push(trip.hear_out().0.len());
        trip.answer_of(Host::Kitten);
    }
    assert_eq!(lengths, [ROUND, 1, ROUND]);
}

/// Дачи все, у соседа были — и карточка один раз зовёт за сказкой.
#[test]
fn the_card_asks_for_the_first_tale() {
    let mut trip = Trip::evening_with(1);
    assert_eq!(trip.card(), Some(("Попроси у котёнка сказку".into(), 0)));
    trip.ask_tale();
    assert!(trip.card().is_none());
    trip.hear_out();
    trip.answer_of(Host::Kitten);
    assert!(trip.card().is_none(), "одной довольно: дальше решает котик");
}
