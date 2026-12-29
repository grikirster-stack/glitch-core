//! Телескоп глазами игрока: какие края видно, что о них написано, падающие звёзды и желание. Линзу
//! сверяет с Godot examples/verify_telescope.rs, слова — examples/verify_voyage.rs.
use mur_glitch_core::{
    godot::Variant,
    math::Vec2,
    skills::Skills,
    telescope::{land_near, Choir, Falls, Lens},
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Guide, Player, Purse, STEP,
    },
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn meadow() -> GameWorld {
    GameWorld::new(4242, Biome::Meadow, PLAYER)
}

#[test]
fn the_chain_of_lands_opens_one_by_one() {
    let mut world = meadow();
    let known = |world: &GameWorld| {
        let lands = Biome::ALL.into_iter();
        let lands = lands.filter(|&land| world.sighting(land).is_known);
        lands.collect::<Vec<_>>()
    };
    assert_eq!(known(&world), [Biome::Meadow, Biome::Snow]);
    let here = world.sighting(Biome::Meadow);
    assert_eq!(here.story, "Мы здесь — луга, сакуры и Мурград");
    assert!(here.cargo.is_empty() && here.offer.is_none());
    let far = world.sighting(Biome::Mushroom);
    assert_eq!(far.name, "Далёкий край");
    let story = "Его ещё не разглядеть — сначала открой ближние края";
    assert_eq!(far.story, story);

    // В Снегу были, дальше — Грибной лес: он виден, но пускает только за помощь котикам.
    world.voyage.visited.push(Biome::Snow);
    let snow = world.sighting(Biome::Snow);
    assert!(snow.story.starts_with("Уже были: снег, лёд и ёлочки"));
    assert!(snow
        .cargo
        .starts_with("Груз для котолёта: бревно 8, камень 20,"));
    assert_eq!(snow.offer, None, "склад и так собирает груз туда");
    let next = world.sighting(Biome::Mushroom);
    let shut = "Закрыт: помоги котикам этого края: заданий 0/5";
    assert!(next.is_known && next.cargo.is_empty() && next.story.ends_with(shut));
}

#[test]
fn letters_change_the_planet() {
    let world = meadow();
    let news = |pages: &[i64]| {
        let mut file = decode(&encode(&world.save())).unwrap();
        let pages = pages.iter().copied().map(Into::into).collect();
        let mut journal = Variant::Dictionary(Default::default());
        journal.set("read_chapters", Variant::Array(pages));
        file.data.set("tech", journal);
        let news = GameWorld::open(file, PLAYER).unwrap().letter_news();
        [news.breathes, news.knocks, news.is_cat]
    };
    // Письмо с Гор — листки 18, 19 и 20: пока одного нет, о нём молчат.
    assert_eq!(news(&[]), [false; 3]);
    assert_eq!(news(&[0, 8, 18, 20]), [false; 3]);
    assert_eq!(news(&[20, 18, 19]), [true, false, false]);
    assert_eq!(news(&[21, 22, 23, 27, 28, 29]), [false, true, true]);
}

#[test]
fn the_seven_answer_the_signal() {
    let world = meadow();
    let choir = |pages: std::ops::Range<i64>, sends: i64, names: usize, gift: i64| {
        let mut file = decode(&encode(&world.save())).unwrap();
        let mut journal = Variant::Dictionary(Default::default());
        journal.set(
            "read_chapters",
            pages.map(Variant::from).collect::<Variant>(),
        );
        let mut song = Variant::Dictionary(Default::default());
        song.set("color", 2);
        song.set("beats", 2);
        song.set("worked", 0x1FE);
        // Каждому месту за озером — свой лепесток, кроме зелёного: им назвали рощу.
        let words = (1..).zip([1, 3, 4, 5, 6, 7]).take(names);
        let words = words.map(|(shape, color)| {
            let mut word = Variant::Dictionary(Default::default());
            word.set("shape", shape);
            word.set("color", color);
            word.set("notes", Variant::Array(vec![color.into(); 2]));
            word
        });
        song.set("words", words.collect::<Variant>());
        song.set("gift", gift);
        let game = file.data.get_mut("game").unwrap();
        game.set("signal_sends", sends);
        game.set("star_echo", song);
        file.data.set("tech", journal);
        GameWorld::open(file, PLAYER).unwrap().choir()
    };
    assert_eq!(
        choir(9..30, 0, 6, 3),
        Choir::default(),
        "сигнала ещё не было"
    );
    // Письма из Снега и Грибного леса: их места в кругу — последнее и второе.
    assert_eq!(choir(9..15, 1, 6, 0).voices, 0b100_0010);
    let all = choir(9..30, 1, 5, 3);
    assert_eq!((all.voices, all.newborn, all.planted), (0x7F, None, None));
    let all = choir(9..30, 1, 6, 0);
    assert_eq!((all.newborn, all.planted), (Some(2), None));
    assert_eq!(choir(9..30, 1, 6, 3).planted, Some(3));
}

#[test]
fn stars_fall_only_at_night() {
    let mut falls = Falls::new(7);
    let mut watch = |seconds: f64, is_night: bool| {
        let mut fell = Vec::new();
        for step in 0..(seconds / STEP) as usize {
            if falls.step(STEP, is_night) {
                fell.push(step as f64 * STEP);
                let shot = falls.shot().unwrap();
                assert!(shot.to.x > shot.from.x && shot.to.y > shot.from.y);
            }
        }
        (fell, falls.shot().is_some())
    };
    assert_eq!(watch(60., false), (Vec::new(), false));
    let (fell, _) = watch(60., true);
    assert!((1.5..1.7).contains(&fell[0]), "{fell:?}");
    let gaps: Vec<f64> = fell.windows(2).map(|pair| pair[1] - pair[0]).collect();
    assert!(gaps.len() > 7 && gaps.iter().all(|gap| (4.0..7.1).contains(gap)));
    // Рассвело: звезда долетает, а новых нет.
    assert_eq!(watch(1., false), (Vec::new(), false));
}

#[test]
fn one_wish_a_night() {
    let mut world = meadow();
    let purse = Purse {
        fish: Some(5),
        ..Purse::default()
    };
    world.take_purse(purse, 77);
    assert!(world.wish());
    assert!(!world.wish(), "вторая звезда просто падает");
    world.clock.day += 1;
    assert!(world.wish());
    assert_eq!((world.purse.fish, world.purse.earned), (Some(7), 2));
    // Днём Звёздочка зовёт прийти ночью, но не того, чьё желание сегодня уже сбылось.
    world.clock.time = 0.3;
    let call = |world: &GameWorld| world.guide_words(Guide::Stargazer, Biome::Meadow);
    assert!(call(&world).starts_with("Котолёт полетит в «Снег»"));
    world.clock.day += 1;
    assert!(call(&world).starts_with("Днём видно только Мурру."));
    world.clock.day -= 1;
    // Тот же вечер из старой записи желания не возвращает.
    let mut again = GameWorld::open(decode(&encode(&world.save())).unwrap(), PLAYER).unwrap();
    again.take_purse(world.purse.clone(), 0);
    assert!(!again.wish());
}

#[test]
fn city_shops_call_for_the_rare_thing() {
    let mut world = meadow();
    world.voyage.visited = Biome::ALL[..4].to_vec();
    let mut said = |day: i64| {
        world.clock.day = day;
        world.guide_words(Guide::Computer, Biome::City)
    };
    let launcher = "в Городе редкость: салютница — в лавке игрушек";
    assert_eq!(said(1), format!("Через 3 дня {launcher}."));
    assert_eq!(said(3), format!("Завтра {launcher}."));
    assert_eq!(said(4), format!("Сегодня {launcher}!"));
    assert!(said(5).contains("блинчики ×3 — в пекарне"));
    assert!(said(17).contains("салютница"), "лавки идут по кругу");
    // Курс уже на Город — важнее, что держит старт.
    world.set_course(Biome::City);
    let words = world.guide_words(Guide::Computer, Biome::City);
    assert_eq!(words, "Курс на «Город котиков». Котолёт ещё собирается…");
    // А Звёздочка старта не считает и всё равно зовёт в лавку.
    let words = world.guide_words(Guide::Stargazer, Biome::City);
    assert!(words.contains("салютница"), "{words}");
}

#[test]
fn a_finger_finds_the_nearest_land() {
    let world = meadow();
    let lens = Lens {
        center: Vec2::new(200., 180.),
        radius: 130.,
    };
    let view = world.view(Biome::Meadow, 0., None);
    let mut seen = Vec::new();
    for x in 60..340 {
        for y in 40..320 {
            let at = Vec2::new(x.into(), y.into());
            let land = land_near(lens, &view, at);
            assert!(land.is_none() || at.distance_to(lens.center) < lens.radius);
            seen.extend(land.filter(|land| !seen.contains(land)));
        }
    }
    assert_eq!(seen.len(), 8);
    assert_eq!(land_near(lens, &view, lens.center), None);
}
