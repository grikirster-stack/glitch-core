//! «Теперь отзовусь я»: после первого вечера в новом мире на стук дома отвечает котёнок (engine/src/world/knock/wisp.rs).
use super::*;
use mur_glitch_core::{
    afar::Name,
    cradle::reply as words,
    echo::song::{Promise, Shape, Song, SCALE},
    world::{Memo, StarPhase, StoryStep},
};

const HUSH: &str = "Тс-с… слушай!";

/// Песня, в которой есть все имена, а семечко посажено, и в новом мире уже был вечер.
pub(super) fn song(promise: Promise) -> Song {
    let mut song = Song::default();
    (song.color, song.beats) = (SCALE[0], 2);
    (song.awake, song.fallen) = (true, true);
    for (i, shape) in Shape::ALL.into_iter().enumerate().skip(1).take(6) {
        song.remember(shape);
        assert!(song.learn(shape, SCALE[i], &[SCALE[i], SCALE[0], SCALE[i]]));
    }
    assert!(song.plant(SCALE[2]));
    (song.visited, song.homes, song.promise) = (true, 1, promise);
    song
}

impl Evening {
    /// Котёнок пообещал, котик вернулся домой, и наступил вечер.
    fn promised() -> Self {
        let mut evening = Self::new();
        evening.world.knock.stage = Stage::Done;
        evening.world.echo.song = song(Promise::Given);
        evening.world.take_memos();
        evening
    }

    fn promise(&self) -> Promise {
        self.world.echo.song.promise
    }

    /// Простучать ритм и дождаться, пока его повторят.
    fn knock(&mut self, taps: usize) {
        for _ in 0..taps {
            assert_eq!(self.press(), None);
            self.live(0.3);
        }
    }

    /// Всё, что скажет огонёк за столько секунд, по порядку.
    fn listen(&mut self, seconds: f64) -> Vec<String> {
        let mut said = Vec::new();
        for _ in 0..(seconds / 0.2) as usize {
            self.live(0.2);
            said.extend(
                self.world
                    .wisp()
                    .and_then(|wisp| wisp.speech())
                    .map(|it| it.text),
            );
        }
        said.dedup();
        said
    }

    fn card(&mut self) -> Option<String> {
        self.world.now(false).map(|card| card.text)
    }
}

#[test]
fn the_kitten_keeps_the_promise_at_the_bell() {
    let mut evening = Evening::promised();
    assert_ne!(
        evening.card().as_deref(),
        Some("Постучи котёнку"),
        "ещё светло"
    );
    evening.live(4.);
    // Колокольчик здоровается сам, а снизу никто не стучит: котёнок там больше не живёт. И звезда молчит: это его вечер.
    let below =
        |evening: &Evening| evening.count(Sound::KnockDeep) + evening.count(Sound::KnockPurr);
    assert_eq!((evening.sways, below(&evening)), (3, 0));
    assert!(
        !evening.has("звезда") && !evening.has("стучат"),
        "{:?}",
        evening.said
    );
    assert_eq!(evening.world.afar.phase, StarPhase::Quiet);
    assert_eq!(evening.card().as_deref(), Some("Постучи котёнку"));
    let bell = yard::bell_center(evening.world.land.camp);
    assert_eq!(evening.world.now(false).unwrap().at, Some(bell));
    assert_eq!(evening.hint(), "[E] — постучать котёнку");
    assert!(evening.world.knock_waits() && evening.world.wisp().is_none());

    // Три удара в любом ритме. Огонёк слетает с неба и повторяет их.
    evening.forget();
    evening.knock(3);
    assert!(evening.world.wisp().is_none(), "пока стучат, слушают");
    evening.live(1.2);
    let high = evening.world.wisp().expect("слетает").place(false);
    assert_eq!(evening.hint(), HUSH);
    assert_eq!(evening.promise(), Promise::Given);
    evening.live(1.3);
    let low = evening.world.wisp().unwrap().place(false);
    let head = evening.world.hero.position;
    assert!(
        high.y < low.y - 40. && low.distance_to(head) < 70.,
        "{high:?} {low:?}"
    );
    let said = evening.listen(16.);
    assert_eq!(said, [words::FIRST, words::ALWAYS]);
    assert_eq!(
        (evening.count(Sound::KnockDing), below(&evening)),
        (3 + 3, 0)
    );
    assert_eq!(evening.promise(), Promise::Kept);
    let steps = evening.world.take_memos();
    assert!(steps.contains(&Memo::Story(StoryStep::KittenReply)));
    assert_ne!(evening.card().as_deref(), Some("Постучи котёнку"));

    // Сказал и улетел. Но отзывается он теперь всегда: и сегодня, и завтра.
    evening.live(8.);
    assert!(evening.world.wisp().is_none());
    assert_eq!(evening.hint(), "[E] — позвонить: котёнок отзовётся");
    let mut heard = Vec::new();
    for _ in 0..2 {
        evening.knock(1);
        heard.extend(evening.listen(16.));
    }
    assert!(heard.len() == 2 && heard[0] != heard[1], "{heard:?}");
    assert!(
        heard
            .iter()
            .all(|line| words::TALK.contains(&line.as_str())),
        "{heard:?}"
    );

    // Днём он занят, как и раньше.
    evening.world.clock.time = 0.4;
    assert_eq!(evening.hint(), "");
}

/// До колокольчика полмира: земля светится и зовёт постучать лапой.
#[test]
fn far_from_home_the_kitten_hears_a_paw() {
    let mut evening = Evening::promised();
    evening.go_far();
    evening.live(6.);
    assert_eq!(evening.times(words::INVITES), 1, "{:?}", evening.said);
    let spot = evening.world.knock_spot().expect("земля светится");
    assert_eq!(evening.deed(spot), Some(Deed::Knock));
    assert_eq!(evening.world.spot_hint(), "[E] — постучать котёнку");
    let card = evening.world.now(false).unwrap();
    assert_eq!(
        (card.text.as_str(), card.at),
        ("Постучи котёнку", Some(center((spot.x, spot.y))))
    );
    evening.forget();
    evening.knock(2);
    let said = evening.listen(18.);
    assert_eq!(said, [words::FIRST, words::ALWAYS]);
    // Две лапы и два тоненьких ответа сверху, а колокольчик молчит.
    let sounds = [Sound::KnockDeep, Sound::KnockDing, Sound::KnockPurr];
    assert_eq!(sounds.map(|sound| evening.count(sound)), [2, 2, 0]);
    assert_eq!(evening.sways, 0);
    // До рассвета здесь же можно постучать ещё.
    assert_eq!(evening.world.knock_spot(), Some(spot));
    assert_eq!(
        evening.world.spot_hint(),
        "[E] — постучать: котёнок отзовётся"
    );
    evening.dawn();
    assert_eq!(evening.world.knock_spot(), None);
}

/// Улетал к котёнку вечером и тем же вечером вернулся. Колокольчик уже звонил за звезду, а стучат всё равно сперва котёнку.
#[test]
fn the_same_evening_is_good_enough() {
    let mut evening = Evening::promised();
    evening.world.echo.song.promise = Promise::Unsaid;
    evening.world.echo.song.said.word = Name::numbered(0); // Хор в этот вечер не зовёт.
    evening.live(6.);
    assert_eq!(evening.card().as_deref(), Some("Ответь звезде"));
    evening.world.echo.song.promise = Promise::Given;
    evening.live(1.);
    assert_eq!(evening.card().as_deref(), Some("Постучи котёнку"));
    assert_eq!(evening.hint(), "[E] — постучать котёнку");
}

/// Звезда давно ждёт ответа. Сперва котёнок, а он посылает и к ней.
#[test]
fn the_kitten_sends_to_the_star_that_waits() {
    let mut evening = Evening::promised();
    evening.world.afar.phase = StarPhase::Calls;
    evening.live(4.);
    assert_eq!(evening.hint(), "[E] — постучать котёнку");
    evening.knock(1);
    assert_eq!(evening.listen(16.), [words::FIRST, words::STAR]);
    assert_eq!(evening.hint(), "[E] — ответить звезде");
    evening.press();
    assert_eq!(evening.world.afar.phase, StarPhase::Hears);
}

/// Не постучал — карточка зовёт ещё два вечера, а потом молчит. Обещание остаётся в силе, и всё это помнит файл.
#[test]
fn the_promise_waits_for_any_evening() {
    let mut evening = Evening::promised();
    let mut called = 0;
    for _ in 0..5 {
        evening.next_evening();
        evening.live(1.);
        called += usize::from(evening.card().as_deref() == Some("Постучи котёнку"));
        let data = evening.world.save();
        evening.world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
        evening.come_to_bell();
        assert_eq!(evening.promise(), Promise::Given);
    }
    assert_eq!(called, 3);
    // Звёзды в эти вечера уже стучат, но отзовётся сперва он.
    evening.next_evening();
    assert_eq!(evening.hint(), "[E] — постучать котёнку");
    evening.live(3.);
    evening.knock(1);
    assert_eq!(evening.listen(8.)[0], words::FIRST);
    let data = evening.world.save();
    evening.world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    assert_eq!(evening.promise(), Promise::Kept);
}

/// Кто стучал, за тем огонёк и летает. Ушёл в дом — он улетает к себе.
#[test]
fn the_wisp_follows_the_cat_and_leaves_when_the_cat_goes_in() {
    let mut evening = Evening::promised();
    evening.live(4.);
    evening.knock(1);
    evening.live(3.);
    let near = evening.world.wisp().unwrap().place(true);
    let step = evening.world.hero.position.offset(60., 0.);
    evening.world.hero.teleport(step);
    evening.live(1.5);
    let next = evening.world.wisp().unwrap().place(true);
    assert!(next.x > near.x + 40., "{near:?} {next:?}");
    evening.world.hero.indoors = true;
    evening.live(0.1);
    assert!(evening.world.wisp().unwrap().speech().is_none());
    evening.live(1.5);
    assert!(evening.world.wisp().is_none());
}

/// Ни обещания, ни вечера в новом мире ещё не было — всё, как раньше: повторяют снизу.
#[test]
fn without_the_promise_they_still_answer_from_below() {
    let mut evening = Evening::promised();
    evening.world.echo.song = song(Promise::Unsaid);
    evening.world.afar.phase = StarPhase::Named;
    evening.live(4.);
    assert_ne!(evening.card().as_deref(), Some("Постучи котёнку"));
    assert_eq!(evening.hint(), "[E] — позвонить: снизу повторят");
    evening.forget();
    evening.knock(1);
    evening.live(6.);
    assert!(evening.count(Sound::KnockPurr) == 1 && evening.world.wisp().is_none());
}

/// Обещание дали в одном краю вселенной, а сдержали в другом: назад оно не отматывается.
#[test]
fn the_promise_goes_with_the_song() {
    let (given, kept) = (song(Promise::Given), song(Promise::Kept));
    for (mut mine, other) in [(given.clone(), &kept), (kept.clone(), &given)] {
        mine.absorb(other);
        assert_eq!(mine.promise, Promise::Kept);
    }
}
