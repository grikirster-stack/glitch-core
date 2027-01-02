//! Альбом истории (docs/adr/0039-answer-me.md, пятьдесят четвёртый проход): какие минуты запоминают и что под снимком пишут.
//! Всю историю подряд с альбомом проходит `tests/story`, а снимает экран — его проверки в клиенте.
use mur_glitch_core::{
    afar::{Keepsake, Name},
    body::center,
    campaign::Chapter,
    catalog::Machine,
    echo::song::{compose, Shape, SCALE},
    godot::Variant,
    legacy_save::LegacySave,
    lore::{Page, PARTS},
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, KnockStage, Moment, Player, Work, WorldFile},
    worldgen::Cell,
    yard,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn home() -> GameWorld {
    GameWorld::new(31337, Biome::Meadow, PLAYER)
}

/// Открыть тот же мир, поправив в файле раздел игры и то, что прочитано.
fn reopen(world: &GameWorld, edit: impl FnOnce(&mut Variant)) -> GameWorld {
    let mut data = world.save();
    edit(&mut data);
    GameWorld::open(LegacySave { data }, PLAYER).unwrap()
}

/// В новом мире помнить ещё нечего. В мастерской, в главе и на Godot альбома нет.
#[test]
fn a_new_world_has_nothing_to_remember() {
    assert_eq!(home().moments(), []);
    let mut world = home();
    world.knock.stage = KnockStage::Done;
    assert_eq!(world.moments(), [Moment::Answer, Moment::Gift]);
    world.bell_only = true;
    assert_eq!(world.moments(), []);
    let pack = include_str!("../../worlds/murgrad.json");
    let world = WorldFile::read(pack).unwrap().found(7, PLAYER);
    assert_eq!(world.moments(), [], "мир с соседом котика ещё не поёт");
}

/// Подарок и первый цветок снимают, когда котик к ним подошёл: издалека их на снимке не было бы.
#[test]
fn a_gift_and_a_flower_wait_for_the_cat() {
    let mut world = home();
    (world.knock.stage, world.clock.day) = (KnockStage::Gift, 2);
    let bell = yard::bell_center(world.land.camp);
    let away = bell.offset(900., 0.);
    world.hero.teleport(away);
    assert_eq!(world.moments(), [Moment::Answer]);
    world.hero.teleport(bell);
    assert_eq!(world.moments(), [Moment::Answer, Moment::Gift]);

    let camp = world.land.camp.x;
    let grass = |world: &GameWorld, x: i32| Cell {
        x,
        y: i32::from(world.land.surface[x as usize]) - 1,
    };
    let cell = (camp + 12..camp + 60).find_map(|x| {
        let cell = grass(&world, x);
        world.build(Machine::LightBud, cell).ok().map(|_| cell)
    });
    let cell = cell.expect("ростку есть где встать");
    let at = center((cell.x, cell.y));
    world.hero.teleport(at);
    assert!(!world.moments().contains(&Moment::Bloom), "ещё бутон");
    let bud = world.buildings.iter_mut().find_map(|building| {
        let is_it = building.cell == cell;
        match &mut building.work {
            Work::Bud(bud) if is_it => Some(bud),
            _ => None,
        }
    });
    bud.unwrap().bloom = 1;
    assert!(world.moments().contains(&Moment::Bloom));
    world.hero.teleport(away);
    assert!(!world.moments().contains(&Moment::Bloom), "отсюда не видно");
}

/// Имена, письма и друзья — каждому свой снимок, а подпись называет их так, как назвал котик.
#[test]
fn every_name_gets_its_own_caption() {
    let mut world = home();
    world.knock.stage = KnockStage::Done;
    let song = &mut world.echo.song;
    (song.awake, song.color, song.beats) = (true, SCALE[0], 2);
    song.remember(Shape::Lake);
    assert!(song.learn(Shape::Lake, SCALE[1], &compose(SCALE[1], SCALE[0], 2)));
    let star = Name::numbered(41).unwrap();
    let world = reopen(&world, |data| {
        let pages = (0..PARTS).map(|part| Page::Letter { land: 0, part }.number());
        let tech = data.get_mut("tech").unwrap();
        tech.set("read_chapters", Variant::from_iter(pages));
        let mut afar = Variant::Nil;
        afar.set("friends", Variant::from_iter([star.number()]));
        afar.set("tales", 1);
        afar.set("own_tale", 5);
        data.get_mut("game").unwrap().set("afar", afar);
    });
    let words: Vec<_> = world.moments();
    let words: Vec<_> = words
        .into_iter()
        .map(|moment| moment.words(&world))
        .collect();
    let expected = [
        "Мне постучали в ответ!".into(),
        "Подарок от того, кто стучал".into(),
        "У рощи есть имя: «Лу-лу»".into(),
        "Новое имя: Озеро «На-лу»".into(),
        "Письмо из Снега".into(),
        format!("Мой друг со звезды «{}»", star.title()),
        "Сказка «Куда укатился красный клубок?»".into(),
    ];
    assert_eq!(words[..7], expected);
    assert!(words[7].starts_with("Моя сказка: «"), "{words:?}");
}

/// Подпись читают с одного взгляда: даже с самым длинным именем это две короткие строки.
#[test]
fn a_caption_fits_two_short_lines() {
    let mut world = home();
    let song = &mut world.echo.song;
    (song.awake, song.color, song.beats) = (true, 6, 3);
    for (&shape, &color) in Shape::ALL[1..]
        .iter()
        .zip(SCALE.iter().filter(|&&color| color != 6))
    {
        song.remember(shape);
        song.learn(shape, color, &[color, 6, color]);
    }
    let names = Shape::ALL.map(Moment::Named);
    world.echo.song.said.word = Name::new([4, 4, 4]);
    let letters = (0..7).map(Moment::Letter);
    let friends = (0..Name::COUNT)
        .filter_map(Name::numbered)
        .map(Moment::Friend);
    let tales = (0..7).map(Moment::Tale);
    let own = (0..40).map(|i| Moment::OwnTale(i * 2741));
    let rest = [
        Moment::Answer,
        Moment::Gift,
        Moment::Bloom,
        Moment::RollCall,
        Moment::Meeting,
        Moment::Cradle,
        Moment::Home,
        Moment::Evening,
        Moment::Reply,
        Moment::Sung,
        Moment::Luminara(Keepsake::Feather),
        Moment::Planet,
        Moment::Party,
        Moment::Word,
        Moment::Round,
    ];
    let chapters = Chapter::ALL.map(Moment::Chapter);
    let lands = Biome::ALL.into_iter().filter(|&land| land != Biome::Meadow);
    let lodges = lands.flat_map(|land| [Moment::Hosts(land), Moment::Deed(land)]);
    let all = names.into_iter().chain(letters).chain(friends).chain(tales);
    let all = all.chain(chapters).chain(lodges);
    for moment in all.chain(own).chain(rest) {
        let words = moment.words(&world);
        let letters = words.chars().count();
        assert!((12..=48).contains(&letters), "{letters}: {words}");
    }
}

/// Котик далеко — и рядом с ним в альбоме ничего не появляется само.
#[test]
fn a_moment_never_goes_away_at_home() {
    let mut world = home();
    world.knock.stage = KnockStage::Done;
    let before = world.moments();
    for x in [0., 400., 4000.] {
        world.hero.teleport(Vec2::new(900. + x, 200.));
        assert_eq!(world.moments(), before);
    }
}
