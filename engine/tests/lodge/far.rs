//! Дальняя почта: шесть писем в шесть краёв, флажки под крышей почты и вечер друзей на ней самой.
use super::*;
use mur_glitch_core::{
    catalog::balance::DUSK_START,
    hero::Keys,
    letters::Envelope,
    lodge::{pair, FAR, MAIL},
    terrain::Lands,
    world::{Firework, Guest, Moment, Purse, Sower},
};

/// Снег, где все марки уже на дощечке, а у лагеря стоит котолёт.
fn postman() -> Visit {
    let mut world = GameWorld::new(31337, Biome::Snow, PLAYER);
    world.clock.time = 0.3;
    let mut visit = Visit::of(world);
    visit.meet();
    let camp = visit.world.land.camp;
    let mut file = visit.world.save();
    let lodge = file.get_mut("game").unwrap().get_mut("lodge").unwrap();
    lodge.set("brought", MAIL.len() as i64);
    lodge.set("stamps", MAIL.len() as i64);
    let voyage = file.get_mut("voyage").unwrap();
    voyage.set(
        "rocket_cell",
        Cell {
            x: camp.x - 8,
            y: camp.y,
        },
    );
    voyage.set("rocket_build", 1.);
    let mut visit = Visit::of(GameWorld::open(LegacySave { data: file }, PLAYER).unwrap());
    assert!(visit.world.voyage.rocket.is_some());
    visit.world.take_purse(Purse::default(), 1);
    visit.world.purse.fish = Some(0);
    // Дороги во все края уже открыты.
    visit.world.voyage.visited = Biome::ALL.to_vec();
    visit
}

/// Взять у Ивы сумку с дальней почтой.
fn take_bag(visit: &mut Visit) {
    visit.come();
    visit.live(4.);
    visit.listen();
    assert!(!visit.world.lodge.bag.far.is_taken(), "сама не даётся");
    assert!(visit.world.has_letter_to_send(), "а конверт прыгает");
    assert!(visit.press());
    visit.listen();
    assert!(visit.heard(Skit::FarBag), "{:?}", visit.told);
    assert!(visit.world.lodge.bag.far.is_taken() && !visit.world.has_letter_to_send());
    assert!(visit.is_said("Сумка с дальней почтой"));
}

/// Бак полон, груз в трюме: сесть в котолёт и долететь.
fn fly(visit: &mut Visit, to: Biome) {
    let world = &mut visit.world;
    world.set_course(to);
    assert_eq!(world.course(), Some(to.into()));
    let rocket = world.voyage.rocket.as_mut().unwrap();
    (rocket.fuel, rocket.hold) = (1., Some(to.into()));
    let Cell { x, y } = rocket.cell;
    world.hero.teleport(center((x, y)));
    visit.press();
    let corner = visit.world.room().expect("котик в кабине").corner;
    visit.world.hero.teleport(corner.offset(168., -11.));
    visit.press();
    assert!(visit.world.voyage.countdown.is_some(), "{:?}", visit.said);
    visit.live(16.5);
    assert_eq!(visit.world.land.biome, to);
    assert!(visit.world.voyage.flight.is_none());
    visit.world.clock.time = 0.3;
    visit.told.clear();
}

fn rockets(visit: &mut Visit, seconds: f64) -> usize {
    let mut seen = 0;
    for _ in 0..(seconds / STEP) as usize {
        visit.live(STEP);
        let fresh = visit.world.fireworks.drain(..);
        seen += fresh
            .filter(|firework| matches!(firework, Firework::Salute { .. }))
            .count();
    }
    seen
}

/// Шесть писем: взять сумку, отдать каждое тому, над кем конверт, и привезти флажки. Карточка ведёт и туда, и обратно. А потом
/// друзья прилетают на вечер: играют три сценки, и с крыши взлетает салют.
#[test]
fn six_flags_bring_all_the_friends_together() {
    let mut visit = postman();
    visit.world.take_memos();
    take_bag(&mut visit);
    for (number, &(land, to)) in FAR.iter().enumerate() {
        // Доска котолёта подскажет, где письма ждут, а где уже получили.
        for (other, &(home, to)) in FAR.iter().enumerate() {
            visit.world.set_course(home);
            let friend = pair(home).unwrap().name(to);
            let waits = visit.world.course_words()[1].contains(&format!("Письма ждёт {friend}!"));
            assert_eq!(waits, other >= number, "{home:?}");
        }
        fly(&mut visit, land);
        assert_eq!(visit.world.far_letter_to(), Some(to), "{land:?}");
        let card = visit.world.now(false).unwrap();
        assert_eq!(
            (card.text.as_str(), card.letter),
            ("Отнеси письмо", Some(Envelope::Mail)),
            "{land:?}"
        );
        assert_eq!(card.title, visit.pair().name(to));
        visit.meet();
        assert!(visit.heard(Skit::Hello), "{land:?}: {:?}", visit.told);
        assert!(!visit.heard(Skit::Far), "само письмо в лапы не лезет");
        visit.live(4.);
        assert!(visit.press());
        visit.listen();
        assert!(visit.heard(Skit::Far), "{land:?}: {:?}", visit.told);
        let far = visit.world.lodge.bag.far;
        assert!(far.is_given(number) && !far.is_hung(number));
        assert_eq!(visit.world.far_letter_to(), None, "письмо одно");
        assert!(visit.is_said("тебе дали флажок"));
        visit.said.clear();

        fly(&mut visit, Biome::Snow);
        let (card, stove) = (visit.world.now(false).unwrap(), visit.site().hearth());
        assert_eq!(card.text, "Отнеси флажок");
        assert!(card.at.unwrap().distance_to(stove) < 40.);
        // Флажок вешают, как только он подошёл: нажимать ничего не нужно.
        visit.come();
        visit.live(4.);
        visit.listen();
        let flag = Skit::Flag(number as u8);
        assert!(visit.heard(flag), "{land:?}: {:?}", visit.told);
        assert!(visit.world.lodge.bag.far.is_hung(number));
    }
    assert_eq!(visit.world.purse.fish, Some(3 * FAR.len() as i64));

    // Всё на месте: зовут на вечер, и больше ничего носить не нужно.
    visit.live(4.);
    visit.listen();
    assert!(visit.heard(Skit::Invite), "{:?}", visit.told);
    assert!(visit.is_said("почтальон всей планеты"));
    assert_eq!(visit.world.bag.count_of(Item::FIREWORK), 6);
    assert!(!visit.world.has_letter_to_send() && !visit.world.lodge.evening.is_on);

    assert_eq!(on_the_roof(&visit), 0., "на крыше темно");
    evening(&mut visit);
    for tale in 0..3 {
        assert!(visit.heard(Skit::Gather(tale)), "{tale}: {:?}", visit.told);
    }
    let moments = visit.world.moments();
    for moment in [Moment::Planet, Moment::Party] {
        assert!(moments.contains(&moment) && visit.world.has_in_view(moment));
    }
    assert!(visit.is_said("Вечер друзей"));
    visit.told.clear();
    assert!(visit.press(), "E поднимает к ним на крышу");
    assert!(visit.world.hero.is_perched());
    visit.press();
    visit.listen();
    assert!(!visit.told.is_empty(), "и поболтать с ними можно");
    assert!(on_the_roof(&visit) > 0.5, "на крыше светло");

    // Рассвело — разлетелись. А через неделю прилетят опять. Никто не пришёл — соберутся и на следующий вечер.
    visit.go_away();
    let wait = |visit: &mut Visit| {
        visit.world.clock.day += 1;
        visit.world.clock.time = 0.3;
        visit.live(1.);
        assert!(!visit.world.lodge.evening.is_on);
        assert_eq!(on_the_roof(visit), 0., "фонарь унесли");
        visit.world.clock.time = DUSK_START + 0.001;
        visit.live(1.);
        visit.world.lodge.evening.is_on
    };
    for day in 1..=8 {
        assert_eq!(wait(&mut visit), day >= 7, "{day}");
    }
    visit.come();
    visit.live(60.);
    for tale in 3..6 {
        assert!(visit.heard(Skit::Gather(tale)), "{tale}: {:?}", visit.told);
    }
    let moments = visit.world.moments();
    assert!(!moments.contains(&Moment::Party), "снимают первый вечер");
    assert!(!wait(&mut visit), "а теперь опять через неделю");
    let memos = visit.world.take_memos();
    let count = |step| {
        let steps = memos.iter().filter(|&&memo| memo == Memo::Story(step));
        steps.count()
    };
    for (step, times) in [
        (StoryStep::FarTaken, 1),
        (StoryStep::FarGiven, 6),
        (StoryStep::FarFlag, 6),
        (StoryStep::FarPostman, 1),
        (StoryStep::Evening, 2),
        (StoryStep::Roof, 1),
    ] {
        assert_eq!(count(step), times, "{step:?}");
    }
}

/// Сколько света там, где сидят гости.
fn on_the_roof(visit: &Visit) -> f64 {
    let seat = visit.site().seat(Voice::Guest(5));
    let (x, y) = cell_of(seat);
    visit.world.lights.at(x, y)
}

/// Дождаться темноты у почты и досмотреть вечер до салюта.
fn evening(visit: &mut Visit) {
    visit.go_away();
    visit.world.clock.time = DUSK_START + 0.001;
    visit.live(1.);
    assert!(visit.world.lodge.evening.is_on);
    assert!(visit.told.is_empty(), "издалека их не слышно");
    assert!(visit.world.is_night_calm(), "а бояться сегодня некого");
    assert!(visit.world.rules().giant, "Большой Мур не в счёт");
    visit.come();
    visit.world.fireworks.clear();
    let shots = rockets(visit, 90.);
    assert_eq!(shots, 6, "салют");
}

/// Почта, где висят все флажки и только что начался вечер друзей.
fn feast() -> Visit {
    let mut file = postman().world.save();
    let game = file.get_mut("game").unwrap();
    game.set("far_mail", (1_i64 << 13) - 1);
    game.get_mut("lodge").unwrap().set("invited", true);
    let mut visit = Visit::of(GameWorld::open(LegacySave { data: file }, PLAYER).unwrap());
    visit.world.clock.time = DUSK_START + 0.001;
    visit.live(1.);
    assert!(visit.world.lodge.evening.is_on);
    visit
}

/// Сидит ли этот котик на крыше, на месте под этим номером.
fn is_perched(visit: &Visit, who: usize, number: usize) -> bool {
    let (cat, seat) = (visit.world.cat(who), visit.site().perch(number).unwrap());
    cat.is_perched() && cat.position.distance_to(seat) < 0.1
}

/// В вечер друзей E у печки поднимает котика на крышу, на свободное место между гостями. Сценки он слышит и оттуда, а прыжок
/// мягко спускает его в снег.
#[test]
fn a_cat_sits_on_the_roof_among_the_friends() {
    let mut visit = feast();
    visit.come();
    visit.listen();
    assert!(visit.world.can_climb());
    assert!(visit.press());
    assert!(is_perched(&visit, 0, 0), "{:?}", visit.world.hero.position);
    assert!(!visit.world.can_climb());
    let party = Moment::Party;
    assert!(visit.world.moments().contains(&party) && visit.world.has_in_view(party));
    // Сел — и слушает дальше, нажимать ничего не нужно.
    visit.live(40.);
    for tale in 0..2 {
        assert!(visit.heard(Skit::Gather(tale)), "{tale}: {:?}", visit.told);
    }
    assert!(is_perched(&visit, 0, 0));
    // Запись на крыше ставит котика у печки: падать ему незачем.
    let again = visit.reopen();
    let porch = again.site().seat(Voice::First);
    assert!(again.world.hero.position.distance_to(porch) < 20.);

    // E — следующая реплика, а не спуск.
    visit.live(40.);
    visit.told.clear();
    visit.press();
    visit.live(0.1);
    assert!(is_perched(&visit, 0, 0) && !visit.told.is_empty());

    let jump = Input {
        keys: Keys {
            jump: true,
            ..Keys::default()
        },
        ..Input::default()
    };
    let health = visit.world.hero.hp;
    visit.world.play(jump);
    assert!(!visit.world.hero.is_perched());
    visit.live(3.);
    let hero = &visit.world.hero;
    assert!(hero.on_ground && hero.hp >= health, "{} {health}", hero.hp);
    assert!(hero.position.distance_to(visit.site().root()) < 400.);

    // Рассвело — гости разлетелись, и он тоже на земле.
    visit.come();
    visit.live(0.2);
    while !visit.world.hero.is_perched() {
        visit.press();
        visit.live(0.5);
    }
    visit.world.clock.time = 0.3;
    visit.live(3.);
    let hero = &visit.world.hero;
    assert!(!hero.is_perched() && hero.on_ground && hero.hp >= health);
}

/// Утром того дня, когда друзья соберутся снова, Ива зовёт котика — и в Снегу, и там, куда он улетел. Один раз за день.
#[test]
fn iva_calls_for_the_next_evening() {
    const CALL: &str = "Ива зовёт в Снег";
    const HERE: &str = "Сегодня вечером у почты";
    let mut visit = feast();
    visit.come();
    // Досмотрели хотя бы одну сценку — значит, на вечере были.
    visit.live(40.);
    let day = visit.world.clock.day;
    let mornings = |visit: &mut Visit, after: i64| {
        visit.said.clear();
        visit.world.clock.day = day + after;
        visit.world.clock.time = 0.2;
        visit.live(2.);
        let count = |words: &str| {
            visit
                .said
                .iter()
                .filter(|line| line.contains(words))
                .count()
        };
        (count(HERE), count(CALL))
    };
    for after in 1..7 {
        assert_eq!(mornings(&mut visit, after), (0, 0), "{after}");
    }
    assert_eq!(mornings(&mut visit, 7), (1, 0));
    assert_eq!(mornings(&mut visit, 7), (0, 0), "один раз за день");
    // В другом краю — то же, а не пришёл — позовёт ещё, но не каждый день.
    let mut wood = Visit::of(visit.world.open_land(Biome::Mushroom, None).unwrap());
    assert_eq!(mornings(&mut wood, 7), (0, 0), "сегодня уже звали");
    for (after, calls) in [(8, 0), (9, 0), (10, 1), (11, 0), (13, 1)] {
        assert_eq!(mornings(&mut wood, after), (0, calls), "{after}");
    }
}

/// Вдвоём садятся рядом с разными гостями, а не друг на друга.
#[test]
fn two_cats_take_two_seats_on_the_roof() {
    let mut visit = feast();
    let pushok = Guest {
        uid: 77,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower::default(),
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    };
    assert_eq!(visit.world.join(pushok), 1);
    visit.come();
    visit.listen();
    let at = visit.world.hero.position;
    visit.world.pass_turn(1);
    visit.world.hero.teleport(at);
    visit.world.share_turn();
    visit.live(0.1);
    let touch = Input {
        touch: true,
        ..Input::default()
    };
    for who in 0..2 {
        let mut inputs = [Input::default(); 2];
        visit.world.play_turn(&inputs);
        inputs[who] = touch;
        visit.world.play_turn(&inputs);
        visit.world.play_turn(&[Input::default(); 2]);
    }
    assert!(is_perched(&visit, 0, 0) && is_perched(&visit, 1, 1));
}

/// Запись помнит и сумку, и флажки, и вечер, который застали посередине.
#[test]
fn the_file_remembers_the_far_mail() {
    let mut visit = postman();
    take_bag(&mut visit);
    let game = visit.world.save().get("game").unwrap().clone();
    assert_eq!(game.int("far_mail", 0), 1);
    let mut file = visit.world.save();
    let game = file.get_mut("game").unwrap();
    // Все письма отдали и все флажки, кроме последнего, повесили.
    game.set("far_mail", (1_i64 << 12) - 1);
    let mut visit = Visit::of(GameWorld::open(LegacySave { data: file }, PLAYER).unwrap());
    let far = visit.world.lodge.bag.far;
    assert!((0..5).all(|number| far.is_hung(number)) && !far.is_hung(5));
    visit.come();
    visit.live(4.);
    visit.listen();
    visit.live(4.);
    visit.listen();
    assert!(visit.heard(Skit::Flag(5)) && visit.heard(Skit::Invite));
    visit.world.clock.time = DUSK_START + 0.001;
    visit.live(1.);
    assert!(visit.world.lodge.evening.is_on);
    let mut again = visit.reopen();
    assert!(again.world.lodge.evening.is_on && again.world.lodge.bag.far.is_done());
    again.come();
    again.live(4.);
    again.listen();
    assert!(again.heard(Skit::Gather(0)), "{:?}", again.told);
    assert!(!again.heard(Skit::Invite));
}

/// Во вселенной письмо отдаёт один котик, а другой тем временем остался у почты: флажок вешают и без того, кто его привёз.
#[test]
fn every_land_of_the_universe_knows_about_the_mail() {
    let mut post = postman();
    take_bag(&mut post);
    let mut world = post.world.open_land(Biome::Mushroom, None).unwrap();
    world.clock.time = 0.3;
    let mut wood = Visit::of(world);
    assert_eq!(wood.world.far_letter_to(), Some(FAR[0].1));
    wood.meet();
    wood.live(4.);
    wood.press();
    wood.listen();
    assert!(wood.heard(Skit::Far), "{:?}", wood.told);
    assert!(post.world.common().lacks(&wood.world.common()));
    post.world.share_common(&wood.world.common());
    assert!(!post.world.common().lacks(&wood.world.common()));
    post.told.clear();
    post.live(4.);
    post.listen();
    assert!(post.heard(Skit::Flag(0)), "{:?}", post.told);
    wood.world.share_common(&post.world.common());
    assert!(wood.world.lodge.bag.far.is_hung(0));
}

/// Пока сумку не взяли, писем никто не ждёт: ни конверта, ни разговоров о них.
#[test]
fn nobody_waits_for_a_letter_without_the_bag() {
    for &(land, _) in &FAR {
        let mut visit = Visit::to_land(31337, land);
        assert_eq!(visit.world.far_letter_to(), None);
        visit.meet();
        for _ in 0..8 {
            visit.live(0.5);
            visit.press();
            visit.listen();
        }
        assert!(!visit.heard(Skit::Far), "{land:?}: {:?}", visit.told);
        assert!(!visit.world.lodge.bag.far.is_taken());
    }
}
