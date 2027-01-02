//! Мир дня глазами игрока: задание засчитывают за само дело, и радуются ему все. Календарь, выбор задания и
//! слова сверяет с Godot examples/verify_daily.rs.
use mur_glitch_core::{
    body::center,
    catalog::{balance::NIGHT_END, Item, Tile},
    daily::{Date, Goal},
    hero::Keys,
    inventory::Stack,
    math::Vec2,
    night::Shadow,
    paws::Hands,
    room::Fixture,
    skills::Skills,
    sound::Sound,
    terrain::{Biome, Lands, WIDTH},
    world::{
        save::{decode, encode},
        Firework, GameWorld, Guest, Input, Player, Purse, Sower, STEP,
    },
    worldgen::{house::Kind, Cell},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FRIEND: i64 = 77;
const ELDER: usize = 0;
/// Площадка в небе: столбец котика и ряд пола.
const HOME: i32 = 100;
const FLOOR: i32 = 14;

/// Мир дня и всё, что он успел сказать и показать.
struct Day {
    world: GameWorld,
    said: Vec<String>,
    salutes: Vec<Firework>,
    whooshes: usize,
}

impl Day {
    /// Утро мира с таким номером.
    fn start(number: i64) -> Self {
        let date = Date::of_world(number).expect("такая дата есть");
        Self::of(GameWorld::of_day(date, PLAYER))
    }

    fn of(mut world: GameWorld) -> Self {
        world.clock.time = 0.3;
        Self {
            world,
            said: Vec::new(),
            salutes: Vec::new(),
            whooshes: 0,
        }
    }

    fn play(&mut self, input: Input) {
        self.world.play(input);
        self.listen();
    }

    fn listen(&mut self) {
        self.said.append(&mut self.world.said);
        self.salutes.append(&mut self.world.fireworks);
        let cues = self.world.ear.cues.iter();
        self.whooshes += cues
            .filter(|cue| cue.sound == Sound::FireworkWhoosh)
            .count();
    }

    fn hold(&mut self, input: Input, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(input);
        }
    }

    fn live(&mut self, seconds: f64) {
        self.hold(Input::default(), seconds);
    }

    /// Нажать E.
    fn touch(&mut self) {
        let touch = true;
        self.play(Input {
            touch,
            ..Input::default()
        });
        self.live(0.05);
    }

    /// Копнуть или ударить лапой в эту точку.
    fn dig(&mut self, at: Vec2, seconds: f64) {
        let hands = Hands {
            at,
            dig: true,
            place: false,
        };
        let input = Input {
            hands,
            ..Input::default()
        };
        self.hold(input, seconds);
        self.live(STEP);
    }

    fn stand(&mut self, at: Vec2) {
        self.world.hero.teleport(at);
        self.live(0.1);
    }

    /// Ровный пол в небе над миром, и котик на нём.
    fn climb_to_the_sky(&mut self, floor: Tile) {
        for x in HOME - 30..=HOME + 30 {
            for y in 0..FLOOR {
                self.world.set_tile(x, y, Tile::AIR.0);
            }
            self.world.set_tile(x, FLOOR, floor.0);
        }
        self.stand(center((HOME, FLOOR - 1)));
    }

    fn enter(&mut self, kind: Kind) {
        let mut lots = self.world.land.houses.iter();
        let lot = lots.find(|lot| lot.house.kind == kind).expect("дом есть");
        let door = f64::from(lot.cell.x * 16) + lot.house.door + 11.0;
        self.stand(Vec2::new(door, f64::from(lot.cell.y * 16 - 12)));
        self.touch();
        assert!(self.world.hero.indoors, "вошёл");
    }

    fn approach(&mut self, kind: Fixture) {
        let room = self.world.room().expect("котик в гостях");
        let mut things = room.things.iter();
        let thing = things.find(|thing| thing.kind == kind).expect("вещь есть");
        self.world.hero.position = room.corner + room.middle(thing);
        self.live(0.05);
    }

    /// Сколько раз сказали, что задание выполнено.
    fn praises(&self) -> usize {
        let done = self.said.iter();
        done.filter(|line| line.starts_with("Задание дня выполнено: "))
            .count()
    }
}

/// Дело, за которое засчитывают задание этого дня. До него задание ждёт, а после о нём говорят один раз.
fn fulfil(number: i64, task: &str, act: impl FnOnce(&mut Day)) {
    let mut day = Day::start(number);
    let line = day.world.daily_line().expect("задание есть");
    assert!(line.starts_with(&format!("Задание дня: {task}")), "{line}");
    day.live(1.1);
    assert_eq!((day.praises(), day.salutes.len()), (0, 0), "{:?}", day.said);

    act(&mut day);
    day.live(1.1);
    let words =
        format!("Задание дня выполнено: {task}! Расскажи друзьям — у них сегодня такой же мир.");
    assert_eq!(day.praises(), 1, "{:?}", day.said);
    assert!(day.said.contains(&words), "{:?}", day.said);
    let salutes = day.salutes.iter();
    let ours =
        salutes.filter(|salute| matches!(salute, Firework::Burst { look, .. } if *look == number));
    assert_eq!((ours.count(), day.whooshes), (1, 1));
    let line = day.world.daily_line();
    assert_eq!(line, Some(format!("Задание дня выполнено: {task}.")));
}

#[test]
fn a_night_outlived() {
    fulfil(20261215, "переживи ночь", |day| {
        day.world.clock.time = NIGHT_END - 1e-4;
    });
}

#[test]
fn ten_ores_dug() {
    fulfil(
        20261216,
        "добудь десять кусков руды",
        |day| {
            day.climb_to_the_sky(Tile::STEEL);
            let ore = (HOME + 2, FLOOR - 1);
            for number in 1..=10 {
                assert_eq!(day.praises(), 0, "рано: кусок {number}");
                day.world.set_tile(ore.0, ore.1, Tile::COPPER_ORE.0);
                day.dig(center(ore), 3.0);
                assert_eq!(day.world.cells.tile(ore.0, ore.1), Tile::AIR.0);
            }
        },
    );
}

#[test]
fn a_villager_helped() {
    fulfil(
        20261217,
        "выполни задание жителя Мурграда",
        |day| {
            let elder = day.world.villagers[ELDER].body.at;
            day.stand(elder.offset(-20.0, 0.0));
            let slots = &mut day.world.bag.slots;
            let free = slots.iter_mut().find(|slot| slot.is_empty());
            *free.expect("место есть") = Stack::new(Item::STONE, 20);
            day.world.talk_to(ELDER).expect("Старейшина ответил");
            day.listen();
        },
    );
}

#[test]
fn three_seeds_sown() {
    fulfil(20261218, "посади три семечка", |day| {
        day.climb_to_the_sky(Tile::GRASS);
        let bag = &mut day.world.bag;
        bag.slots[bag.selected] = Stack::new(Item::SEED_APPLE, 3);
        for (sown, x) in [HOME - 8, HOME, HOME + 8].into_iter().enumerate() {
            let line = day.world.daily_line().expect("задание ждёт");
            assert!(line.ends_with(&format!("— {sown} из 3.")), "{line}");
            let bed = Cell { x, y: FLOOR - 1 };
            day.world.sow_held(bed).expect("место свободно");
        }
        day.listen();
    });
}

#[test]
fn own_chimney_climbed() {
    fulfil(
        20261230,
        "заберись на трубу своего дома",
        |day| {
            let mut lots = day.world.land.houses.iter();
            let lot = lots.find(|lot| lot.house.kind == Kind::Hero);
            let lot = lot.expect("дом котика на месте");
            let chimney = lot.house.chimney.expect("с трубой");
            let left = f64::from(lot.cell.x * 16);
            let top = Vec2::new(
                left + chimney.x + chimney.width * 0.5,
                f64::from(lot.cell.y * 16) + chimney.top - 30.0,
            );
            day.world.hero.teleport(top);
            let up = Keys {
                up: true,
                ..Keys::default()
            };
            let climb = Input {
                keys: up,
                ..Input::default()
            };
            day.hold(climb, 1.0);
            assert!(day.world.hero.ledge.is_some(), "стоит на трубе");
        },
    );
}

#[test]
fn five_shades_scattered() {
    fulfil(20261220, "рассей пять теней", |day| {
        day.climb_to_the_sky(Tile::STEEL);
        for _ in 0..60 {
            let Some(shade) = day.world.phantoms.first() else {
                let vent = Cell {
                    x: HOME + 3,
                    y: FLOOR - 1,
                };
                day.world.beckon(vent, Shadow::Swarm);
                day.live(2.1);
                continue;
            };
            let at = shade.position;
            day.world.hero.teleport(at.offset(-20.0, 0.0));
            day.world.hero.hp = 100.0;
            day.dig(at, STEP);
            day.live(0.4);
            if day.praises() > 0 {
                return;
            }
        }
        panic!("теней не рассеять");
    });
}

#[test]
fn a_kitten_brought_home() {
    fulfil(
        20261221,
        "сними котёнка с крыши и отнеси домой",
        |day| {
            // Пока его ждёт задание, малыш залезает на крышу каждую смену, начиная со второй.
            for number in 2..=6 {
                (day.world.clock.day, day.world.clock.time) = (number, 0.3);
                day.live(0.1);
                assert!(day.world.kitten.is_some(), "смена {number}");
                day.world.kitten = None;
            }
            (day.world.clock.day, day.world.clock.time) = (7, 0.3);
            day.live(0.1);
            let kitten = day.world.kitten.as_ref().expect("малыш на крыше");
            let (at, owner) = (kitten.body.position, kitten.numbers()[0] as usize);
            day.stand(at.offset(4.0, -7.0));
            day.live(1.0);
            assert_eq!(day.praises(), 0, "ещё не дома");
            day.stand(day.world.villagers[owner].home);
            day.live(1.0);
        },
    );
}

#[test]
fn fifty_cells_deep() {
    fulfil(
        20261222,
        "спустись на пятьдесят клеток под землю",
        |day| {
            let ground = i32::from(day.world.land.surface[HOME as usize]);
            for depth in [30, 52] {
                assert_eq!(day.praises(), 0, "рано: {depth}");
                for x in HOME - 2..=HOME + 2 {
                    for y in ground + depth - 2..=ground + depth {
                        day.world.set_tile(x, y, Tile::AIR.0);
                    }
                    day.world.set_tile(x, ground + depth + 1, Tile::STEEL.0);
                }
                day.stand(center((HOME, ground + depth)));
                day.live(1.1);
            }
        },
    );
}

#[test]
fn stars_looked_at() {
    fulfil(
        20261223,
        "загляни в телескоп Звездочёта",
        |day| {
            day.enter(Kind::Stars);
            day.approach(Fixture::Telescope);
            day.touch();
        },
    );
}

#[test]
fn mur_petted() {
    fulfil(
        20261224,
        "найди Большого Мура и погладь его",
        |day| {
            let giant = day.world.giant.as_ref().expect("Мур на месте");
            day.stand(giant.body.position.offset(24.0, 10.0));
            day.touch();
        },
    );
}

#[test]
fn a_secret_found() {
    fulfil(
        20261225,
        "найди секретик в домике Мурграда",
        |day| {
            day.enter(Kind::Smith);
            day.approach(Fixture::Secret);
            day.touch();
        },
    );
}

/// Суббота в Городе: у города и поручение своё.
#[test]
fn the_city_served() {
    fulfil(
        20270102,
        "выполни поручение города",
        |day| {
            assert_eq!(day.world.land.biome, Biome::City);
            let (item, count) = day.world.errand().expect("город просит").ask;
            day.enter(Kind::Hall);
            day.approach(Fixture::Desk);
            let slots = &mut day.world.bag.slots;
            slots[0] = Stack::new(item, count);
            day.touch();
        },
    );
}

#[test]
fn a_day_begins_with_words_about_it() {
    let hello = |number: i64| {
        let world = Day::start(number).world;
        assert_eq!((world.home, world.clock.day), (number, 1));
        (world.land.biome, world.daily_start(), world.daily_hello())
    };
    let (land, words, _) = hello(20261216);
    assert_eq!(land, Biome::Meadow);
    let today = "Мир дня 16 декабря. У всех котиков сегодня такой же!";
    let task = "Задание дня: добудь десять кусков руды — 0 из 10.";
    assert_eq!(words, [today, task]);

    // В субботу мир начинается в другом краю, и роща Мурграда там ни при чём.
    let (land, words, friend) = hello(20261219);
    assert_eq!(land, Biome::Snow);
    assert_eq!(
        words[0],
        "Мир дня 19 декабря. У всех котиков сегодня такой же!"
    );
    assert!(words[1].starts_with("Суббота — край дня: мир начинается не в Мурграде"));
    assert!(words[2].starts_with("Задание дня: спустись на пятьдесят клеток под землю"));
    // Друг мог зайти, когда котолёт уже улетел, поэтому о крае ему не говорят.
    assert_eq!(friend, [words[0].clone(), words[2].clone()]);
}

/// Номер можно набрать и руками. Мир тот же, но это обычная игра.
#[test]
fn a_world_typed_by_its_number_has_no_task() {
    let day = Day::start(20261216).world;
    let mut typed = Day::of(GameWorld::new(20261216, Biome::Meadow, PLAYER));
    assert_eq!(day.cells.tiles(), typed.world.cells.tiles());
    for _ in 0..10 {
        typed.world.note_task(Goal::Ore);
    }
    typed.live(1.1);
    assert_eq!((typed.praises(), typed.world.daily_line()), (0, None));
    assert!(typed.world.daily_start().is_empty());
}

#[test]
fn a_task_stays_in_the_file() {
    let mut day = Day::start(20261218);
    day.world.note_task(Goal::Seeds);
    let reopen = |world: &GameWorld| {
        let file = decode(&encode(&world.save())).expect("файл читается");
        Day::of(GameWorld::open(file, PLAYER).expect("мир открывается"))
    };
    let mut day = reopen(&day.world);
    let line = day.world.daily_line();
    assert_eq!(
        line.as_deref(),
        Some("Задание дня: посади три семечка — 1 из 3.")
    );
    // Она же на странице «Мир» в журнале.
    let card = day.world.world_card();
    assert!(card.into_iter().any(|(_, words)| Some(words) == line));

    day.world.note_task(Goal::Roof);
    day.world.note_task(Goal::Seeds);
    day.world.note_task(Goal::Seeds);
    let mut day = reopen(&day.world);
    let line = day.world.daily_line();
    assert_eq!(
        line.as_deref(),
        Some("Задание дня выполнено: посади три семечка.")
    );
    day.live(1.1);
    assert_eq!(day.praises(), 0, "второй раз не хвалят");
}

/// Семечко посадил друг, а рады оба, и над каждым свой салют.
#[test]
fn a_task_is_one_for_everyone() {
    let mut world = Day::start(20261218).world;
    world.join(Guest {
        uid: FRIEND,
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
    });
    world.play_turn(&[]);
    for who in [0, 1, 1] {
        world.pass_turn(who);
        world.note_task(Goal::Seeds);
        world.share_turn();
    }
    let mut heads = [0, 1].map(|who| {
        world.pass_turn(who);
        let praises = world.said.iter();
        let praises = praises.filter(|line| line.starts_with("Задание дня выполнено: "));
        assert_eq!(praises.count(), 1, "котик {who}");
        assert!(world.hero.feats.cheered);
        let head = world.hero.position.offset(0.0, -64.0);
        world.share_turn();
        Some(head)
    });
    assert_eq!(world.fireworks.len(), heads.len());
    for salute in &world.fireworks {
        let Firework::Burst { at, .. } = salute else {
            panic!("это не салют");
        };
        let head = heads.iter_mut().find(|head| **head == Some(*at));
        *head.expect("салют над котиком") = None;
    }
}

/// Мир начали, когда заданий ещё не было, и лугов в нём не осталось. Муру негде жить, и его не ищут.
#[test]
fn a_world_without_meadows_asks_for_something_simpler() {
    let mut world = Day::start(20261224).world;
    assert!(world.can_do(Goal::Mur));
    for x in 0..WIDTH as i32 {
        let ground = i32::from(world.land.surface[x as usize]);
        world.set_tile(x, ground, Tile::STONE.0);
    }
    let mut file = decode(&encode(&world.save())).expect("файл читается");
    let game = file.data.get_mut("game").expect("раздел игры");
    game.set("daily_key", "");
    let world = GameWorld::open(file, PLAYER).expect("мир открывается");
    assert!(!world.can_do(Goal::Mur));
    let line = world.daily_line();
    assert_eq!(line.as_deref(), Some("Задание дня: переживи ночь."));
}
