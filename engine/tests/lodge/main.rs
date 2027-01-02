//! Домики у лагеря в свободной игре: где они встают, как хозяева знакомятся с котиком, что у них растёт день за днём и как они
//! гадают, кто стучит. Почта Снега, её письма и ложка Тиши — в [`post`], а письма в другие края и вечер друзей — в [`far`].
mod far;
mod post;

use mur_glitch_core::{
    body::{cell_of, center},
    brew::potion,
    campaign::Chapter,
    catalog::{Item, Machine, Tile},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    lodge::{Pair, Site, Skit, Voice, GROWS, WALLS},
    lore::{Page, LETTER_COUNT, PARTS},
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{
        save::{decode, encode},
        Command, Deed, GameWorld, Input, KnockStage, Memo, Player, StoryStep, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const SEEDS: [i64; 5] = [31337, 7, 99, 424_242, 20_270_101];

struct Visit {
    world: GameWorld,
    /// Что говорили у очага и что написали в ленте.
    told: Vec<&'static str>,
    said: Vec<String>,
}

impl Visit {
    fn of(world: GameWorld) -> Self {
        let mut visit = Self {
            world,
            told: Vec::new(),
            said: Vec::new(),
        };
        visit.live(1.);
        visit
    }

    /// Прилететь в этот край из Мурграда, который стоит на этом сиде.
    fn to_land(seed: i64, land: Biome) -> Self {
        let home = GameWorld::new(seed, Biome::Meadow, PLAYER);
        let mut world = home.open_land(land, None).unwrap();
        world.clock.time = 0.3;
        Self::of(world)
    }

    /// То же в Снег.
    fn to(seed: i64) -> Self {
        Self::to_land(seed, Biome::Snow)
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.world.play(Input::default());
            self.said.append(&mut self.world.said);
            if let Some((line, _)) = self.world.lodge.line() {
                if self.told.last() != Some(&line.words) {
                    self.told.push(line.words);
                }
            }
        }
    }

    fn site(&self) -> Site {
        self.world.lodge.site.expect("домик стоит")
    }

    fn pair(&self) -> &'static Pair {
        self.world.lodgers().expect("здесь живут")
    }

    fn come(&mut self) {
        let at = self.site().seat(Voice::First).offset(-20., 0.);
        self.world.hero.teleport(at);
    }

    fn go_away(&mut self) {
        let at = self.site().hearth().offset(-600., -40.);
        self.world.hero.teleport(at);
        self.live(0.2);
        self.told.clear();
    }

    /// Нажать E. Ответ — досталась ли она хозяевам домика.
    fn press(&mut self) -> bool {
        let (x, y) = cell_of(self.world.hero.position);
        let target = self.world.target(Cell { x, y });
        let input = Input {
            touch: true,
            ..Input::default()
        };
        self.world.play(input);
        self.live(STEP);
        target.is_some_and(|target| target.deed == Deed::Lodge)
    }

    fn heard(&self, kind: Skit) -> bool {
        let lines = self.pair().lines(kind).iter().map(|line| line.words);
        let words: Vec<_> = lines.collect();
        self.told.windows(words.len()).any(|told| told == words)
    }

    fn is_said(&self, words: &str) -> bool {
        self.said.iter().any(|line| line.contains(words))
    }

    /// Дослушать сценку до конца.
    fn listen(&mut self) {
        self.live(0.1);
        while self.world.lodge.line().is_some() {
            self.live(0.5);
        }
    }

    /// Познакомиться и выслушать про письмо: больше хозяева сегодня сами не заговорят.
    fn meet(&mut self) {
        self.come();
        self.live(0.5);
        self.listen();
        self.live(4.);
        self.listen();
    }

    /// Настал новый день, и котик снова заглянул.
    fn wake(&mut self) {
        self.go_away();
        self.world.clock.day += 1;
        self.world.clock.time = 0.3;
        self.come();
        self.live(4.);
        self.listen();
    }

    fn reopen(&self) -> Self {
        let file = encode(&self.world.save());
        Self::of(GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap())
    }

    /// Тот же мир, но все письма Первой семёрки уже сложены.
    fn with_letters(&self) -> Self {
        let lands = 0..LETTER_COUNT;
        let pages = lands.flat_map(|land| (0..PARTS).map(move |part| Page::Letter { land, part }));
        let mut file = self.world.save();
        let diary = file.get_mut("tech").unwrap();
        diary.set("read_chapters", Variant::from_iter(pages.map(Page::number)));
        let world = GameWorld::open(LegacySave { data: file }, PLAYER).unwrap();
        assert!(world.letter_news().is_cat);
        Self::of(world)
    }
}

/// Края, куда прилетают из Мурграда.
fn lands() -> impl Iterator<Item = Biome> {
    Biome::ALL.into_iter().filter(|&land| land != Biome::Meadow)
}

/// В каждом краю домик встаёт у самого лагеря, на ровном полу, и не занимает ни клетки. А дома, в Мурграде, его нет.
#[test]
fn a_lodge_stands_by_the_camp_of_every_land() {
    let mut across = 0;
    for seed in SEEDS {
        for land in lands() {
            let visit = Visit::to_land(seed, land);
            let (site, camp) = (visit.site(), visit.world.land.camp);
            // На площади Города по одну сторону бывает канатка, и тогда домик встаёт по другую.
            let is_beside = !site.flips && site.corner.x == camp.x + 4;
            let is_across = site.flips && site.columns().end == camp.x - 4;
            assert!(
                is_beside || is_across && land == Biome::City,
                "{seed} {land:?}"
            );
            assert!(visit.world.lodge_depths().iter().all(|&depth| depth == 0));
            for x in site.columns() {
                let is_solid = |y: i32| visit.world.space().def(x, y).solid;
                assert!(is_solid(site.corner.y + 1), "{seed} {land:?}: на земле");
                // Перед домиком стоят заборчик и фонарь лагеря, а стен там нет.
                let mut rows = 1..WALLS;
                assert!(
                    rows.all(|up| !is_solid(site.corner.y - up)),
                    "{seed} {land:?}"
                );
            }
            assert!(visit.world.lodge.is_out, "{seed} {land:?}");
            across += usize::from(site.flips);
        }
    }
    assert!(
        (1..SEEDS.len()).contains(&across),
        "{across}: канатка бывает и там, и тут"
    );
    let home = Visit::of(GameWorld::new(31337, Biome::Meadow, PLAYER));
    assert!(home.world.lodge.site.is_none() && home.world.lodgers().is_none());
    for land in lands() {
        let mut godot = GameWorld::new(31337, land, PLAYER);
        godot.bell_only = true;
        let visit = Visit::of(godot);
        assert!(
            visit.world.lodge.site.is_none(),
            "{land:?}: в Godot его нет"
        );
    }
}

/// Прилетел — и карточка ведёт к хозяевам домика, а не сразу в лес. Познакомились — дальше своё дело. Ушёл далеко — не зовёт.
#[test]
fn in_a_new_land_the_card_says_hello_first() {
    for land in lands() {
        let mut visit = Visit::to_land(31337, land);
        let (pair, hearth) = (visit.pair(), visit.site().hearth());
        let card = visit.world.now(false).unwrap();
        assert_eq!(card.text, "Подойди и поздоровайся", "{land:?}");
        assert_eq!((card.title.as_str(), card.at), (pair.both, Some(hearth)));
        visit.world.hero.teleport(hearth.offset(-70. * 16., -40.));
        assert_ne!(visit.world.now(false).unwrap().text, card.text, "{land:?}");

        visit.come();
        visit.live(1.);
        let listens = visit.world.now(false).unwrap();
        assert_eq!(
            (listens.text.as_str(), listens.at),
            ("Послушай, что расскажут", None)
        );
        visit.meet();
        assert_ne!(visit.world.now(false).unwrap().title, pair.both, "{land:?}");
    }
    let mut godot = GameWorld::new(31337, Biome::Snow, PLAYER);
    godot.bell_only = true;
    let mut visit = Visit::of(godot);
    assert_ne!(
        visit.world.now(false).unwrap().text,
        "Подойди и поздоровайся"
    );
}

/// Убежал, не дослушав, а карточка зовёт знакомиться. Вернулся в тот же день — хозяева здороваются заново.
#[test]
fn a_hello_cut_short_begins_again() {
    let mut visit = Visit::to(31337);
    visit.come();
    visit.live(2.);
    assert!(visit.world.lodge.line().is_some());
    visit.go_away();
    assert!(visit.world.lodge.line().is_none() && !visit.world.lodge.has_met());
    let card = visit.world.now(false).unwrap();
    assert_eq!(card.text, "Подойди и поздоровайся");
    visit.meet();
    assert!(visit.heard(Skit::Hello) && visit.world.lodge.has_met());
}

/// Мурград, в котором котолёт готов лететь в этот край, а котик уже нажал красную кнопку.
fn take_off(seed: i64, land: Biome) -> GameWorld {
    let home = GameWorld::new(seed, Biome::Meadow, PLAYER);
    // Поодаль от домиков: E у дверцы достаётся котолёту.
    let x = home.land.camp.x - 30;
    let y = i32::from(home.land.surface[x as usize]) - 1;
    let mut file = home.save();
    let voyage = file.get_mut("voyage").unwrap();
    voyage.set("rocket_cell", Cell { x, y });
    voyage.set("rocket_build", 1.);
    voyage.set("fuel", 1.);
    voyage.set("loaded_for", land.id());
    voyage.set("target", land.id());
    let visited = [Biome::Meadow, land].map(Biome::id);
    voyage.set("visited", Variant::from_iter(visited));
    let mut world = GameWorld::open(LegacySave { data: file }, PLAYER).unwrap();
    world.clock.time = 0.3;
    let press = |world: &mut GameWorld| {
        for touch in [true, false] {
            world.play(Input {
                touch,
                ..Input::default()
            });
        }
    };
    world.hero.teleport(center((x, y)));
    press(&mut world);
    let cabin = world.room().expect("котик в кабине").corner;
    world.hero.position = cabin.offset(168., -11.);
    press(&mut world);
    assert!(world.voyage.countdown.is_some());
    world
}

/// Котолёт садится у середины лагеря, а домик стоит рядом, как почта в кампании: котик выходит, а его уже зовут к очагу.
#[test]
fn the_catcopter_lands_beside_the_lodge() {
    for (seed, land) in [31337, 7, 424_242]
        .into_iter()
        .flat_map(|seed| lands().map(move |land| (seed, land)))
    {
        let mut visit = Visit::of(take_off(seed, land));
        visit.live(17.);
        assert_eq!(visit.world.land.biome, land, "{seed}");
        let (site, camp) = (visit.site(), visit.world.land.camp);
        let rocket = visit.world.voyage.rocket.as_ref().unwrap().cell.x;
        let columns = site.columns();
        let is_clear = rocket + 2 < columns.start || rocket - 2 >= columns.end;
        assert!(is_clear, "{seed} {land:?}: {rocket} {columns:?}");
        assert!(
            (site.root().x() - f64::from(camp.x) * 16.).abs() < 100.,
            "{seed} {land:?}"
        );
        let pair = visit.pair();
        let is_told = visit.is_said(pair.names[0]) && visit.world.lodge.is_out;
        assert!(is_told, "{seed} {land:?}: {:?}", visit.said);
    }
}

/// Везде знакомятся сами, показывают карту окрестностей и тут же говорят, где искать письмо этого края. А потом молчат до
/// завтра.
#[test]
fn every_pair_meets_the_cat_and_shows_the_way() {
    for land in lands() {
        let mut visit = Visit::to_land(31337, land);
        visit.world.take_memos();
        // Улицы Города видно и без карты, а окрестности — нет.
        let seen = |visit: &Visit| visit.world.explored.iter().filter(|&&dot| dot != 0).count();
        let before = seen(&visit);
        visit.meet();
        let pair = visit.pair();
        let names = pair.names.map(|name| name.rsplit(' ').next().unwrap());
        assert!(
            names.iter().all(|name| visit.is_said(name)),
            "{:?}",
            visit.said
        );
        assert!(visit.heard(Skit::Hello), "{:?}", visit.told);
        assert!(visit.heard(Skit::Letter), "{:?}", visit.told);
        assert!(
            seen(&visit) > before + 500,
            "{land:?}: {before} {}",
            seen(&visit)
        );
        assert!(visit.is_said("тебе карту"), "{land:?}");
        let met = Memo::Story(StoryStep::LodgeMet);
        assert!(visit.world.take_memos().contains(&met), "{land:?}");
        visit.told.clear();
        visit.live(30.);
        assert!(visit.told.is_empty(), "{land:?}: {:?}", visit.told);
    }
}

/// День за днём у хозяев что-то растёт, а на пятый — готово, и котику дарят зелье края. Один раз. Не зашёл — день не в счёт.
#[test]
fn the_fifth_day_brings_a_potion() {
    for land in lands().filter(|&land| land != Biome::Snow) {
        let mut visit = Visit::to_land(7, land);
        visit.world.take_memos();
        visit.meet();
        assert_eq!(visit.world.lodge.days, 1);
        for day in 2..GROWS {
            visit.wake();
            assert_eq!(visit.world.lodge.days, day, "{land:?}");
            assert!(!visit.heard(Skit::Ready) && !visit.told.is_empty());
        }
        visit.go_away();
        visit.world.clock.day += 3;
        visit.live(5.);
        assert_eq!(visit.world.lodge.days, GROWS - 1, "{land:?}: не заходил");
        assert_eq!(visit.world.bag.count_of(potion(land)), 0);
        visit.wake();
        assert!(visit.heard(Skit::Ready), "{land:?}: {:?}", visit.told);
        assert!(visit.world.lodge.is_done());
        assert_eq!(visit.world.bag.count_of(potion(land)), 1, "{land:?}");
        assert!(visit.is_said("зелье"), "{:?}", visit.said);
        let treat = Memo::Story(StoryStep::LodgeTreat);
        let memos = visit.world.take_memos();
        assert_eq!(memos.iter().filter(|&&memo| memo == treat).count(), 1);
        // Назавтра снова болтают, а запись помнит, что дело доделано.
        visit.wake();
        assert!(!visit.heard(Skit::Ready) && !visit.told.is_empty());
        assert_eq!(visit.world.bag.count_of(potion(land)), 1);
        let again = visit.reopen();
        assert!(again.world.lodge.is_done() && again.world.lodge.days == GROWS);
    }
}

/// Кто стучит, у очага гадают каждый по-своему и ошибаются. Сложили последнее письмо — смеются над собой, и гадать больше
/// не о чем.
#[test]
fn they_guess_until_the_letters_tell() {
    for land in lands() {
        let mut visit = Visit::to_land(31337, land);
        visit.world.knock.stage = KnockStage::Answered;
        visit.meet();
        assert!(!visit.heard(Skit::Knock) && !visit.heard(Skit::Solved));
        visit.wake();
        assert!(visit.heard(Skit::Knock), "{land:?}: {:?}", visit.told);

        // Кто узнал разгадку раньше, чем прилетел, догадок уже не услышит.
        let mut fresh = Visit::to_land(7, land);
        fresh.world.knock.stage = KnockStage::Answered;
        for (mut visit, was_told) in [(visit.with_letters(), true), (fresh.with_letters(), false)] {
            let mut told = Vec::new();
            for _ in 0..4 {
                visit.wake();
                told.extend(&visit.told);
            }
            let has = |kind: Skit| told.contains(&visit.pair().lines(kind)[0].words);
            assert!(has(Skit::Whole) && has(Skit::Solved), "{land:?}: {told:?}");
            assert!(
                !has(Skit::Knock) && !has(Skit::Letter),
                "{land:?}: {told:?}"
            );
            assert_eq!(has(Skit::Hello), !was_told, "{land:?}");
        }
    }
}

/// Клавиша E листает сценку, а когда молчат — начинает новую. Болтают каждый раз о другом.
#[test]
fn the_key_turns_the_lines_and_asks_for_more() {
    for land in lands() {
        let mut visit = Visit::to_land(7, land);
        visit.come();
        visit.live(0.6);
        let first = visit.told.clone();
        assert_eq!(first.len(), 1, "{land:?}");
        assert!(visit.press(), "{land:?}: E достаётся хозяевам");
        assert_eq!(visit.told.len(), 2, "{land:?}: следующая реплика");
        visit.listen();
        visit.live(4.);
        visit.listen();
        let count = (0..u8::MAX).take_while(|&i| !visit.pair().lines(Skit::Chat(i)).is_empty());
        let count = count.count();
        assert!(count >= 5, "{land:?}");
        let mut chats = Vec::new();
        for _ in 0..count {
            visit.told.clear();
            assert!(visit.press());
            visit.listen();
            chats.push(visit.told[0]);
            visit.live(0.5);
        }
        chats.sort_unstable();
        chats.dedup();
        assert_eq!(chats.len(), count, "{chats:?}");
    }
}

/// Ночью у очага своя сценка, а на Новый год — своя.
#[test]
fn nights_and_new_years_have_their_own_talks() {
    for land in lands() {
        let mut visit = Visit::to_land(99, land);
        visit.meet();
        visit.go_away();
        visit.world.clock.time = 0.9;
        visit.come();
        assert!(
            visit.press(),
            "{land:?}: {:?} {:?}",
            visit.world.hero.position,
            visit.world.hero.hp
        );
        visit.listen();
        assert!(visit.heard(Skit::Night), "{land:?}: {:?}", visit.told);
        // Салют ждёт сумерек, а поздравляют с утра.
        visit.world.clock.time = 0.3;
        visit.world.fulfil(Command::NewYear(2027));
        visit.wake();
        assert!(visit.heard(Skit::NewYear), "{land:?}: {:?}", visit.told);
        visit.wake();
        assert!(!visit.heard(Skit::NewYear), "{land:?}");
    }
}

/// Пол раскопали — дом стоит на сваях. Застроили место у печки — Ива с Тишей греются внутри и возвращаются, когда его
/// освободят.
#[test]
fn the_cats_go_in_while_their_place_is_taken() {
    let mut visit = Visit::to(31337);
    let site = visit.site();
    let Cell { x, y } = site.corner;
    visit.world.set_tile(x + 2, y + 1, Tile::AIR.0);
    assert!(visit.world.lodge_depths()[2] > 0);
    assert!(visit.world.lodge_depths()[3] == 0);
    visit.live(1.);
    assert!(visit.world.lodge.is_out, "у двери они не стоят");
    let porch = site.porch().start + 1;
    visit.world.set_tile(porch, y, Tile::PLANKS.0);
    visit.live(1.);
    assert!(!visit.world.lodge.is_out && visit.world.lodger_at_hand().is_none());
    assert_eq!(visit.site(), site, "дом стоит где стоял");
    visit.world.set_tile(porch, y, Tile::AIR.0);
    visit.live(1.);
    assert!(visit.world.lodge.is_out);
}

/// Игрок обжил правую половину лагеря раньше, чем пришла почта, — она встаёт неподалёку и его базу не заслоняет.
#[test]
fn the_post_leaves_the_home_of_the_cat_alone() {
    let mut world = GameWorld::new(31337, Biome::Snow, PLAYER);
    let camp = world.land.camp;
    let bed = Cell {
        x: camp.x + 12,
        ..camp
    };
    world.bag.slots[0] = Stack::new(Item::CHEST, 1);
    world.build(Machine::Chest, bed).unwrap();
    let visit = Visit::of(world);
    let (columns, yard) = (visit.site().columns(), camp.x - 17..=camp.x + 17);
    assert!(columns.clone().all(|x| !yard.contains(&x)), "{columns:?}");
    assert!(visit.world.lodge.is_out);
}

/// Домик помнит запись: он на том же месте, второй раз не знакомятся, а болтают дальше.
#[test]
fn the_save_remembers_the_lodge() {
    for land in lands() {
        let mut visit = Visit::to_land(31337, land);
        visit.meet();
        let (site, pair) = (visit.site(), visit.pair());
        let mut visit = visit.reopen();
        assert_eq!(visit.site(), site);
        visit.come();
        visit.live(4.);
        visit.listen();
        assert!(!visit.is_said(pair.names[0]), "{land:?}: {:?}", visit.said);
        visit.press();
        visit.listen();
        assert!(
            !visit.heard(Skit::Hello) && !visit.told.is_empty(),
            "{land:?}"
        );
        visit.go_away();
        assert!(visit.world.lodge.line().is_none());
    }
}

/// Место для очага и котиков на виду: под ними пол, и курсор на них показывает E.
#[test]
fn a_finger_finds_them_by_the_stove() {
    let mut visit = Visit::to(31337);
    visit.come();
    visit.live(0.2);
    let at = visit.world.lodger_at_hand().expect("хозяйка рядом");
    let target = visit.world.target_shown(at).unwrap();
    assert_eq!(target.deed, Deed::Lodge);
    let floor = center((visit.site().corner.x, visit.site().corner.y)).y();
    assert!((at.y() - floor).abs() < 8.);
}
