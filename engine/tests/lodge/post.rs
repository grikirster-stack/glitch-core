//! Почта Снега: кого узнают Ива с Тишей, как носят письма и чем Тиша отвечает на стук.
use super::*;
use mur_glitch_core::{
    catalog::balance::DUSK_START,
    letters::Envelope,
    lodge::MAIL,
    math::Vec2,
    sound::Sound,
    world::{Purse, Reply, NPCS},
};

/// Кто разжёг им печку, того узнают, а с остальными знакомятся. И каждому Ива даёт карту: туман вокруг почты рассеивается.
#[test]
fn they_know_the_cat_who_lit_the_stove() {
    for (stars, kind) in [(3, Skit::Reunion), (0, Skit::Hello)] {
        let mut visit = Visit::to(31337);
        visit.world.laurels[Chapter::Snow as usize] = stars;
        let camp = visit.world.land.camp.x;
        let column = camp as usize + 60;
        let row = usize::from(visit.world.land.surface[column]) - 2;
        let sees = |visit: &Visit| visit.world.explored[row * WIDTH + column] != 0;
        assert!(!sees(&visit));
        visit.come();
        visit.live(0.5);
        visit.listen();
        assert!(visit.said.iter().any(|line| line.contains("почта Снега")));
        assert!(visit.heard(kind), "{:?}", visit.told);
        assert!(sees(&visit), "карта Ивы");
        assert!(visit
            .said
            .iter()
            .any(|line| line.contains("дала тебе карту")));
        // Про письмо фонарщика скажут тут же, а дальше сами молчат до завтра.
        visit.live(4.);
        visit.listen();
        assert!(visit.heard(Skit::Letter), "{:?}", visit.told);
        visit.told.clear();
        visit.live(30.);
        assert!(visit.told.is_empty(), "{:?}", visit.told);
    }
}

/// Новость рассказывают один раз: о шахте — тому, кто в ней был, о письме — когда оно сложено.
#[test]
fn news_are_told_once_and_to_the_right_cat() {
    let mut visit = Visit::to(31337);
    visit.world.laurels[Chapter::Snow as usize] = 1;
    visit.world.laurels[Chapter::Mine as usize] = 1;
    visit.come();
    visit.live(0.5);
    visit.listen();
    assert!(visit.press());
    visit.listen();
    assert!(visit.heard(Skit::Shaft), "{:?}", visit.told);
    visit.told.clear();
    for _ in 0..10 {
        visit.live(0.5);
        visit.press();
        visit.listen();
    }
    assert!(!visit.heard(Skit::Shaft) && visit.heard(Skit::Letter));
    assert!(!visit.heard(Skit::Whole), "письмо ещё не сложено");
}

/// Игру начали в Снегу, и снизу стучат здесь. Тиша дослушает и повторит ложкой по трубе: два раза коротко, один длинно. А
/// потом постучит и сам.
#[test]
fn tisha_answers_with_a_spoon() {
    let mut world = GameWorld::new(31337, Biome::Snow, PLAYER);
    world.clock.time = 0.3;
    let mut visit = Visit::of(world);
    visit.come();
    visit.live(0.5);
    visit.listen();
    visit.live(4.);
    visit.listen();
    visit.world.clock.time = DUSK_START - 0.0001;
    let pipe = visit.site().pipe();
    let mut rings = Vec::new();
    let (mut below, mut seconds) = (0., 0.);
    for _ in 0..1200 {
        visit.world.play(Input::default());
        seconds += STEP;
        for cue in visit.world.ear.cues.drain(..) {
            let is_near = cue.at.is_some_and(|at: Vec2| at.distance_to(pipe) < 1.);
            match cue.sound {
                Sound::KnockDing | Sound::KnockDong if is_near => rings.push((cue.sound, seconds)),
                Sound::KnockDeep | Sound::KnockPurr => below = seconds,
                _ => {}
            }
        }
    }
    assert!(below > 0. && rings[0].1 > below, "{below}: {rings:?}");
    let sounds: Vec<Sound> = rings.iter().map(|(sound, _)| *sound).collect();
    let call = [Sound::KnockDing, Sound::KnockDing, Sound::KnockDong];
    assert_eq!(sounds, [call, call].concat(), "{rings:?}");
}

/// Рядом с почтой стоит маяк из пятой главы, и наверху у него светло. В других краях маяка нет.
#[test]
fn the_lighthouse_stands_by_the_post() {
    for seed in SEEDS {
        let visit = Visit::to(seed);
        let (site, beacon) = (visit.site(), visit.world.beacon().expect("маяк стоит"));
        let gap = beacon.x() - 16. * f64::from(site.columns().end);
        assert!((30. ..60.).contains(&gap), "{seed}: {gap}");
        let (x, y) = cell_of(beacon);
        assert!(visit.world.space().def(x, y).solid, "{seed}: на земле");
        let light = |up: i32| visit.world.lights.at(x, y - up);
        assert!(light(10) > 0.5 && light(3) < light(10), "{seed}: лампа");
    }
    for land in lands().filter(|&land| land != Biome::Snow) {
        assert!(Visit::to_land(31337, land).world.beacon().is_none());
    }
}

/// Запись тех времён, когда домик был только в Снегу: почта, марки и письмо в сумке на месте.
#[test]
fn an_older_save_keeps_the_post() {
    let mut visit = Visit::to(31337);
    let to = take_letter(&mut visit);
    let site = visit.site();
    let mut file = visit.world.save();
    let game = file.get_mut("game").unwrap();
    let lodge = game.get("lodge").unwrap().clone();
    game.set_or_drop("lodge", None::<Variant>);
    game.set("snow_post", lodge);
    let world = GameWorld::open(LegacySave { data: file }, PLAYER).unwrap();
    let mut visit = Visit::of(world);
    assert_eq!((visit.site(), visit.world.mail_to()), (site, Some(to)));
    visit.come();
    visit.live(4.);
    visit.listen();
    assert!(!visit.heard(Skit::Hello));
    let game = visit.world.save().get("game").unwrap().clone();
    assert!(game.get("lodge").is_some() && game.get("snow_post").is_none());
}

/// Подойти к Иве, выслушать всё, что она скажет сама, и попросить письмо.
fn take_letter(visit: &mut Visit) -> usize {
    visit.world.clock.time = 0.3;
    visit.come();
    visit.live(0.5);
    visit.listen();
    visit.live(4.);
    visit.listen();
    assert!(
        visit.world.mail_to().is_none(),
        "само письмо в лапы не лезет"
    );
    assert!(visit.world.has_letter_to_send());
    assert!(visit.press());
    visit.listen();
    visit.world.mail_to().expect("письмо взяли")
}

/// Шесть писем: взять у Ивы, отдать тому, над кем конверт, и вернуться за маркой. Карточка ведёт и туда, и обратно.
#[test]
fn six_letters_make_a_postman() {
    let mut visit = Visit::to(31337);
    visit.world.take_memos();
    visit.world.take_purse(Purse::default(), 1);
    visit.world.purse.fish = Some(0);
    for (number, mail) in MAIL.iter().enumerate() {
        let to = take_letter(&mut visit);
        assert_eq!(to, mail.to, "{number}");
        assert!(!visit.world.has_letter_to_send(), "письмо одно");
        let card = visit.world.now(false).unwrap();
        assert_eq!(
            (card.text.as_str(), card.letter),
            ("Отнеси письмо", Some(Envelope::Mail))
        );
        assert_eq!(card.title, NPCS[to].name);
        assert!(visit
            .said
            .iter()
            .any(|line| line.contains("голубой конверт")));
        // Чужого письма никто не берёт.
        let other = (to + 1) % NPCS.len();
        visit.world.talk_to(other).unwrap();
        assert_eq!(visit.world.mail_to(), Some(to));
        let Some(Reply::Talked(_)) = visit.world.talk_to(to) else {
            panic!("{number}: письмо отдали");
        };
        let speech = visit.world.villagers[to].body.speech.as_ref().unwrap();
        assert_eq!(speech.text, mail.words);
        assert_eq!(visit.world.mail_to(), None);
        let (card, stove) = (visit.world.now(false).unwrap(), visit.site().hearth());
        assert_eq!(card.text, "Вернись за маркой");
        assert!(card.at.unwrap().distance_to(stove) < 40.);
        assert_eq!(usize::from(visit.world.lodge.bag.stamps), number);
        // Марку вешают, как только он подошёл: нажимать ничего не нужно.
        visit.go_away();
        visit.live(4.);
        visit.come();
        visit.live(0.5);
        visit.listen();
        assert!(visit.heard(Skit::Stamp(number as u8)), "{:?}", visit.told);
        assert_eq!(usize::from(visit.world.lodge.bag.stamps), number + 1);
    }
    assert_eq!(visit.world.purse.fish, Some(3 * MAIL.len() as i64));
    assert_eq!(visit.world.bag.count_of(Item::FIREWORK), 3);
    assert!(visit
        .said
        .iter()
        .any(|line| line.contains("почтальон Снега")));
    // Здешние письма кончились, зато почтальону дают сумку с дальней почтой. А потом с ним просто болтают.
    visit.live(4.);
    assert!(visit.world.has_letter_to_send());
    for is_far in [true, false] {
        visit.told.clear();
        assert!(visit.press());
        visit.listen();
        visit.live(4.);
        assert_eq!(visit.heard(Skit::FarBag), is_far, "{:?}", visit.told);
        assert!(!visit.told.is_empty() && !visit.world.has_letter_to_send());
    }
    // Запись прогона помнит всю дорогу: по ней видно, дошёл ли ребёнок до почты.
    let memos = visit.world.take_memos();
    let count = |step| {
        memos
            .iter()
            .filter(|&&memo| memo == Memo::Story(step))
            .count()
    };
    let steps = [
        StoryStep::LodgeMet,
        StoryStep::LetterTaken,
        StoryStep::LetterGiven,
        StoryStep::Postman,
    ];
    assert_eq!(steps.map(count), [1, 6, 6, 1]);
}

/// Разведчик живёт в норе под улицей. Карточка ведёт к крышке колодца, у неё — вниз по лиане, а отдали письмо — вверх. И
/// так в любом Мурграде: на траве, на летающем острове и в пещере.
#[test]
fn the_card_goes_down_the_liana_to_the_burrow() {
    let card = |visit: &mut Visit| {
        visit.live(0.1);
        let card = visit.world.now(false).unwrap();
        let (x, y) = cell_of(card.at.unwrap());
        (card.detail, Cell { x, y })
    };
    let mut places = Vec::new();
    for seed in [31337, 7, 99, 424_242, 20_270_101] {
        let mut visit = Visit::to(seed);
        for mail in &MAIL[..2] {
            assert_eq!(take_letter(&mut visit), mail.to);
            visit.world.talk_to(mail.to).unwrap();
            visit.live(4.);
        }
        let to = take_letter(&mut visit);
        let village = visit.world.land.village.as_ref().unwrap();
        let (lid, den) = (village.lid(), village.homes[to]);
        assert!(den.y > lid.y + 3, "{seed}: нора под улицей");
        places.push(village.place);
        // По улице до крышки ещё несколько шагов.
        let street = lid.y - 1;
        visit.world.hero.teleport(center((lid.x - 6, street)));
        let (detail, at) = card(&mut visit);
        assert!(detail.starts_with("Вниз по лиане"), "{seed}: {detail}");
        assert!(
            (at.x - lid.x).abs() <= 1 && at.y == street,
            "{seed}: {at:?}"
        );
        visit.world.hero.teleport(center((at.x, street)));
        let (detail, down) = card(&mut visit);
        assert!(detail.starts_with("Вниз по лиане"), "{seed}: {detail}");
        assert!(
            down.x == at.x && (down.y - den.y).abs() <= 2,
            "{seed}: {down:?}"
        );
        visit.world.hero.teleport(center((den.x, den.y - 1)));
        visit.world.talk_to(to).unwrap();
        let (detail, _) = card(&mut visit);
        assert!(detail.starts_with("Вверх по лиане"), "{seed}: {detail}");
    }
    places.sort_by_key(|&place| place as u8);
    places.dedup();
    assert!(places.len() > 1, "{places:?}");
}

/// Ночью почту не носят. О письме, которое взяли, Ива напомнит один раз. Карточка ведёт недолго, а конверт над адресатом
/// остаётся, и запись мира о нём помнит.
#[test]
fn a_letter_waits_as_long_as_it_takes() {
    let mut visit = Visit::to(31337);
    visit.come();
    visit.live(0.5);
    visit.listen();
    visit.live(4.);
    visit.listen();
    visit.world.clock.time = 0.9;
    assert!(!visit.world.has_letter_to_send(), "ночью почта закрыта");
    let to = take_letter(&mut visit);
    visit.told.clear();
    for reminds in [true, false] {
        visit.live(0.5);
        visit.press();
        visit.listen();
        assert_eq!(visit.heard(Skit::Waits), reminds, "{:?}", visit.told);
        visit.told.clear();
    }
    let leads = |world: &mut GameWorld| {
        let card = world.now(false);
        card.is_some_and(|card| card.letter == Some(Envelope::Mail))
    };
    assert!(leads(&mut visit.world));
    visit.live(250.);
    assert!(!leads(&mut visit.world), "карточка снова о своём");
    assert_eq!(visit.world.mail_to(), Some(to), "а конверт прыгает");

    let file = encode(&visit.world.save());
    let world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    let mut visit = Visit::of(world);
    assert_eq!(visit.world.mail_to(), Some(to));
    assert!(
        leads(&mut visit.world),
        "вернулись в игру — карточка напомнит"
    );
    visit.world.talk_to(to).unwrap();
    assert_eq!(visit.world.mail_to(), None);
}
