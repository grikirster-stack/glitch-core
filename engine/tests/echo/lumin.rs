//! Луминара глазами игрока: круг голосов над лапой, праздник, картинка в небе до рассвета и слово, которое знает одна лапа.
//! Круг, партитуру и огоньки проверяют тесты `echo::lumin` ядра.
use super::*;
use mur_glitch_core::{
    afar::{Keepsake, Name},
    catalog::balance::NIGHT_START,
    echo::lumin::VOICES,
    knock::CALL,
    night::Shadow,
    world::{Heading, KnockStage, Memo, Moment, RaidStage, StoryStep},
};

const DUSK: f64 = DUSK_START + 0.005;
/// Куда показывают: на хор над лапой. Пока голоса ходят по кругу, здесь никого.
const RING: (f64, f64) = (0., -88.);
/// Голоса встают в круг за столько секунд.
const GATHER: f64 = 0.9;
const WAITS: &str = "[E] — сказать хору одно слово";
const CATCH: &str = "[E] — поймать голос, который поёт";

fn word(steps: [u8; 3]) -> Name {
    Name::new(steps).unwrap()
}

/// Имена есть у всех семи голосов.
fn name_all(world: &mut GameWorld) {
    let song = &mut world.echo.song;
    (song.awake, song.fallen) = (true, true);
    (song.color, song.beats) = (SCALE[0], 2);
    for (i, shape) in Shape::ALL.into_iter().enumerate().take(VOICES).skip(1) {
        song.remember(shape);
        assert!(song.learn(shape, SCALE[i], &[SCALE[i], SCALE[0], SCALE[i]]));
    }
    assert!(song.is_whole());
}

impl Lake {
    /// Сумерки, котик на берегу, и хор ждёт слова. Снизу в этот вечер уже постучали.
    fn whole() -> Self {
        let mut lake = Self::new();
        name_all(&mut lake.world);
        lake.world.knock.stage = KnockStage::Done;
        lake.world.take_memos();
        lake.evening();
        lake
    }

    fn evening(&mut self) {
        (self.world.clock.day, self.world.clock.time) = (self.world.clock.day + 1, DUSK);
        self.live(4.);
        self.come(32.);
        self.live(0.2);
    }

    fn open(&mut self) {
        self.press(PALM);
        self.live(GATHER);
    }

    /// Дождаться, когда этот голос выйдет вперёд, и поймать его.
    fn catch(&mut self, step: u8) {
        for _ in 0..600 {
            self.live(STEP);
            if self.front() == Some(step) {
                self.live(0.2);
                self.press(RING);
                return self.live(0.4);
            }
        }
        panic!("голос {step} так и не вышел вперёд");
    }

    /// Поймать всё слово и дослушать его.
    fn word(&mut self, steps: [u8; 3]) {
        self.open();
        steps.into_iter().for_each(|step| self.catch(step));
        self.live(2.5);
    }

    /// Чей голос сейчас впереди.
    fn front(&self) -> Option<u8> {
        self.world.circle()?.front()
    }

    /// На чью голову показывают этой точкой от ладони.
    fn pick(&self, (x, y): (f64, f64)) -> Option<u8> {
        self.world.circle()?.pick(Vec2::new(x, y), false)
    }

    fn hint_at(&self, (x, y): (f64, f64)) -> String {
        self.world.paw_hint(self.paw().offset(x, y))
    }

    /// Дослушать праздник до конца.
    fn listen(&mut self) {
        assert!(self.world.lumin().is_some(), "хор запел: {:?}", self.said);
        for _ in 0..40 {
            self.live(1.);
            if self.world.lumin().is_none() {
                return;
            }
        }
        panic!("праздник не кончается");
    }

    fn steps(&mut self) -> Vec<StoryStep> {
        let memos = self.world.take_memos().into_iter();
        let steps = memos.filter_map(|memo| match memo {
            Memo::Story(step @ (StoryStep::Luminara | StoryStep::Whisper)) => Some(step),
            _ => None,
        });
        steps.collect()
    }
}

#[test]
fn the_choir_waits_only_in_the_evening_and_only_when_it_is_whole() {
    let mut lake = Lake::singing(&[]);
    lake.world.clock.time = DUSK;
    lake.live(0.5);
    assert_eq!(lake.hint(), "[E] — позвать рощу «На-на»", "голос пока один");

    let mut lake = Lake::new();
    name_all(&mut lake.world);
    lake.live(0.2);
    assert_eq!(lake.hint(), "[E] — позвать рощу «Лу-лу»", "днём хор спит");
    lake.evening();
    assert_eq!(lake.hint(), WAITS);
    // Голову по-прежнему можно послушать саму по себе.
    let (x, y) = head(3, 7);
    assert!(lake.hint_at((x, y)).starts_with("[E] "));
    assert_ne!(lake.hint_at((x, y)), WAITS);
}

#[test]
fn three_voices_make_a_word_and_all_the_worlds_hear_it() {
    let mut lake = Lake::whole();
    lake.open();
    assert!(lake.has("Хор зовёт: скажи одно слово, а мы повторим его на все миры!"));
    assert_eq!(lake.hint(), CATCH);
    lake.catch(5);
    assert_eq!(lake.hint(), "[E] — поймать ещё один голос · «Ля-…»");
    lake.catch(2);
    lake.catch(0);
    assert_eq!(lake.hint(), "Слушай: «Ля-ми-лу»!", "слово ещё поют");
    lake.press(RING);
    assert!(lake.world.lumin().is_none(), "второй раз лапка нажала зря");
    lake.live(2.5);
    assert_eq!(lake.hint_at(RING), "[E] — спеть «Ля-ми-лу» на все миры");
    assert_eq!(lake.hint(), "[E] — шепнуть «Ля-ми-лу» только лапе");

    assert!(lake.world.sky_word().is_none());
    lake.press(RING);
    assert_eq!(lake.hint(), "Тс-с… слушай!");
    lake.press(PALM);
    lake.live(12.);
    assert!(lake.world.sky_word().is_none(), "картинки ещё нет");
    lake.live(3.);
    let (shown, share) = lake.world.sky_word().expect("огоньки складываются");
    assert!(shown == word([5, 2, 0]) && share > 0. && share < 1.);
    let ember = Moment::Luminara(Keepsake::Ember);
    let snaps = |lake: &Lake| lake.world.moments().contains(&ember);
    assert!(!snaps(&lake), "снимать ещё рано");
    lake.live(3.);
    assert!(
        snaps(&lake) && lake.world.lumin().is_some(),
        "голоса ещё в кругу"
    );
    let caption = ember.words(&lake.world);
    assert_eq!(caption, "Моё слово на все миры: «Ля-ми-лу»");
    lake.listen();
    assert!(lake.has("Луминара! «Ля-ми-лу» слышали все миры. Смотри, что горит в небе: уголёк!"));
    assert!(lake.has("Кто-то повторил последним, тихо-тихо, из темноты."));
    assert_eq!(lake.steps(), [StoryStep::Luminara]);

    // Картинка горит до рассвета, а слово хор помнит.
    assert_eq!(lake.world.sky_word(), Some((word([5, 2, 0]), 1.)));
    assert_eq!(lake.hint(), WAITS, "можно спеть и ещё одно");
    let data = lake.world.save();
    let world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    assert_eq!(world.echo.song.said, lake.world.echo.song.said);
    assert!(world.sky_word().is_some(), "игру закрыли и открыли");
    lake.world.clock.day += 1;
    lake.world.clock.time = NOON;
    lake.live(0.2);
    assert!(lake.world.sky_word().is_none(), "утром её нет");

    // Второй раз ни учить, ни удивлять незачем.
    lake.said.clear();
    lake.evening();
    lake.word([6, 6, 6]);
    lake.press(RING);
    lake.listen();
    assert!(lake.has("«Ви-ви-ви» слышали все миры. Смотри, что горит в небе: снежинка!"));
    assert!(!lake.has("Хор зовёт") && !lake.has("Кто-то повторил"));
    assert_eq!(lake.world.echo.song.said.seen(), 2);
}

/// Зовёт хор сам всего три вечера: лентой, карточкой и заглавием. Спели — или промолчали трижды, — и он просто ждёт.
#[test]
fn the_choir_calls_for_three_evenings_and_then_just_waits() {
    let called = |lake: &Lake| lake.has("У озера запели все семь голосов сразу.");
    let card = |lake: &mut Lake| {
        lake.world.now(false);
        lake.world.clock.seconds += 61.;
        lake.world.now(false).map(|card| (card.title, card.text))
    };
    let invites = |card: &Option<(String, String)>| {
        let words = card
            .as_ref()
            .map(|(title, text)| (title.as_str(), text.as_str()));
        words == Some(("Луминара", "Скажи хору одно слово"))
    };
    let mut lake = Lake::new();
    name_all(&mut lake.world);
    lake.world.knock.stage = KnockStage::Done;
    let headings = |lake: &Lake| lake.world.story_headings().unwrap();
    assert!(!headings(&lake).contains(&Heading::Luminara));
    for evening in 1..=4 {
        lake.said.clear();
        lake.evening();
        assert_eq!(called(&lake), evening <= 3, "вечер {evening}");
        let now = card(&mut lake);
        assert_eq!(invites(&now), evening <= 3, "вечер {evening}: {now:?}");
        assert!(headings(&lake).contains(&Heading::Luminara));
        assert_eq!(lake.hint(), WAITS, "а хор ждёт и молча");
        // Игру закрыли и открыли: счёт тот же.
        let data = lake.world.save();
        lake.world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
        lake.live(1.2);
        assert!(!called(&lake) || evening <= 3);
    }

    let mut lake = Lake::whole();
    lake.word([1, 2, 3]);
    lake.press(RING);
    lake.listen();
    lake.said.clear();
    assert!(!invites(&card(&mut lake)), "дело сделано");
    lake.evening();
    assert!(!called(&lake));
}

/// В ночь, когда хор зовёт сам, тени слушают вместе со всеми: налёт не прогонит лапу, которая только что позвала. А там, где
/// слово уже спели, ночи обычные.
#[test]
fn no_raid_comes_on_the_night_the_choir_calls() {
    for (sung, is_calm) in [(None, true), (Some(word([1, 2, 3])), false)] {
        let mut lake = Lake::new();
        name_all(&mut lake.world);
        lake.world.knock.stage = KnockStage::Done;
        lake.world.echo.song.said.word = sung;
        lake.world.clock.day = 6;
        lake.evening();
        lake.world.clock.time = NIGHT_START + 0.001;
        lake.live(3.);
        assert_eq!(lake.world.raid.stage == RaidStage::Quiet, is_calm);
        assert_eq!(lake.hint() == WAITS, is_calm, "лапа у озера ждёт слова");
        if is_calm {
            // Слово спели — и до утра всё равно тихо.
            lake.word([4, 5, 6]);
            lake.press(RING);
            lake.listen();
            lake.live(5.);
            assert!(lake.world.clock.is_night());
            assert_eq!(lake.world.raid.stage, RaidStage::Quiet);
        }
    }
}

/// Показал на голову — поймал её, даже если впереди другая.
#[test]
fn a_pointed_head_is_caught_wherever_it_is() {
    let mut lake = Lake::whole();
    lake.open();
    let front = lake.front().expect("круг собрался");
    let far = (front + 3) % VOICES as u8;
    let spots = (-80..=80).flat_map(|x| [-80, -74, -68].map(|y| (x.into(), y.into())));
    let spot = spots.into_iter().find(|&spot| lake.pick(spot) == Some(far));
    lake.press(spot.expect("дальнюю голову видно"));
    let syllable = ["Лу", "На", "Ми", "Ра", "Мур", "Ля", "Ви"][usize::from(far)];
    let words = format!("[E] — поймать ещё один голос · «{syllable}-…»");
    assert_eq!(lake.hint(), words);
}

#[test]
fn a_whisper_is_heard_by_the_paw_alone() {
    let mut lake = Lake::whole();
    lake.word([5, 5, 0]);
    lake.heard.clear();
    lake.press(PALM);
    assert!(lake.has("Тс-с… Слово «Ля-ля-лу» знаете теперь только ты и лапа."));
    assert!(lake.world.lumin().is_none() && lake.world.sky_word().is_none());
    lake.live(4.);
    let deep = |cue: &&Cue| matches!(cue.sound, Sound::KnockDeep | Sound::KnockPurr);
    assert_eq!(
        lake.heard.iter().filter(deep).count(),
        CALL.len(),
        "снизу повторили"
    );
    assert_eq!(lake.steps(), [StoryStep::Whisper]);
    let said = &lake.world.echo.song.said;
    assert_eq!((said.secret, said.word), (Some(word([5, 5, 0])), None));
    assert!(
        lake.has("Хор зовёт"),
        "на все миры ещё не пели, и хор зовёт по-прежнему"
    );
}

/// Отошёл — голоса встают по местам, и слово начинают сначала.
#[test]
fn a_cat_who_walks_away_loses_nothing() {
    let mut lake = Lake::whole();
    lake.open();
    lake.catch(1);
    lake.come(140.);
    lake.live(0.5);
    assert!(lake.front().is_none());
    lake.come(32.);
    lake.live(0.5);
    assert_eq!(lake.hint(), WAITS);
    // И рассвет слово не отнимает: его просто ещё не сказали.
    lake.open();
    lake.world.clock.time = NOON;
    lake.live(0.5);
    assert_eq!(lake.hint(), "[E] — позвать рощу «Лу-лу»");
}

/// Тени стоят и слушают. С первым праздником за вечер они тают, а после второго идут дальше по своим делам: имя — не сила.
#[test]
fn shadows_listen_and_only_the_first_song_sees_them_home() {
    let mut lake = Lake::whole();
    lake.world.clock.time = NIGHT;
    for turn in 0..2 {
        lake.world.phantoms.clear();
        lake.word([2, 3, 4]);
        let shore = lake.world.echo.shore.unwrap();
        let x = shore.bank.x + if shore.is_right() { 9 } else { -9 };
        let y = i32::from(lake.world.land.surface[x as usize]) - 1;
        lake.world.beckon(Cell { x, y }, Shadow::Shade);
        for _ in 0..300 {
            lake.world.hero.hp = 100.;
            lake.live(STEP);
            if !lake.world.phantoms.is_empty() {
                break;
            }
        }
        lake.press(RING);
        lake.live(2.);
        let place = |lake: &Lake| lake.world.phantoms[0].position;
        let (first, hp) = (place(&lake), lake.world.hero.hp);
        lake.live(8.);
        let moved = first.distance_to(place(&lake));
        assert!(
            moved < 4. && lake.world.hero.hp >= hp,
            "тень слушает: {moved}"
        );
        lake.listen();
        assert_eq!(lake.world.phantoms.is_empty(), turn == 0, "праздник {turn}");
    }
}

/// Праздник один на всех: друг на другом конце мира слышит то же слово и видит ту же картинку.
#[test]
fn a_friend_hears_the_same_word() {
    let mut lake = Lake::whole();
    lake.word([0, 1, 2]);
    let friend = lake.world.join(Guest {
        uid: FRIEND,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower {
            nick: "Том".into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    });
    let mut heard = Vec::new();
    let hands = Hands {
        at: lake.paw().offset(RING.0, RING.1),
        ..Hands::default()
    };
    let mut input = Input {
        hands,
        touch: true,
        ..Input::default()
    };
    while input.touch || lake.world.lumin().is_some() {
        lake.play(input);
        input.touch = false;
        lake.world.pass_turn(friend);
        heard.append(&mut lake.world.said);
        lake.world.share_turn();
    }
    let has = |words: &str| heard.iter().filter(|line| line.contains(words)).count();
    assert_eq!(has("Мура зовёт всех на Луминару!"), 1, "{heard:?}");
    assert_eq!(has("Луминара! «Лу-на-ми» слышали все миры."), 1);
    assert!(!lake.has("зовёт всех"), "себя не зовут");
    assert_eq!(lake.world.sky_word(), Some((word([0, 1, 2]), 1.)));
}
