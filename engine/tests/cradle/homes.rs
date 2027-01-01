//! «Новоселье»: друзья со звёзд слетают в новый мир, и котик строит им дачи (engine/src/world/cradle/homes.rs).
use super::*;
use mur_glitch_core::{
    afar::{Name, ROUND},
    cradle::homes::{self as plans, Home, Part, TALL, WIDE},
    echo::song::Promise,
};

/// Имена звёзд, с которыми котик подружился.
fn friends(count: usize) -> Vec<Name> {
    let names = (0..count as i64).map(|i| Name::numbered(41 * i + 3).unwrap());
    names.collect()
}

/// Новый мир, в который прилетел котик со столькими друзьями на Большом дереве.
pub(super) fn landed_with(count: usize) -> Trip {
    landed_from(HOME, count)
}

fn landed_from(home: i64, count: usize) -> Trip {
    let mut data = Trip::of(home).world.save();
    let mut afar = Variant::Nil;
    let numbers = friends(count).into_iter().map(|name| name.number());
    afar.set("friends", numbers.map(Variant::Int).collect::<Variant>());
    data.get_mut("game").unwrap().set("afar", afar);
    let mut trip = Trip::open(data);
    trip.fly();
    trip
}

impl Trip {
    pub(super) fn homes(&self) -> &[Home] {
        self.world.cradle.as_ref().unwrap().homes()
    }

    /// Дождаться следующего друга.
    pub(super) fn await_friend(&mut self) -> Home {
        let known = self.homes().len();
        for _ in 0..60 {
            self.live(0.5);
            if self.homes().len() > known {
                return self.homes()[known].clone();
            }
        }
        panic!("никто не прилетел: {:?}", self.said);
    }

    /// Поставить все стены дачи, кроме стольких последних.
    pub(super) fn wall(&mut self, home: &Home, but: usize) {
        let walls: Vec<Cell> = home.walls().collect();
        for &Cell { x, y } in &walls[but..] {
            self.world.set_tile(x, y, Tile::PLANKS.0);
        }
        self.live(0.4);
    }
}

#[test]
fn a_friend_from_a_star_asks_for_a_house_and_lives_in_it() {
    let mut trip = landed_with(2);
    trip.live(15.);
    assert!(trip.homes().is_empty(), "сперва — имена");
    trip.name_all();
    trip.world.take_memos();
    let home = trip.await_friend();
    let [name, _] = friends(2)[..] else {
        unreachable!()
    };
    assert!(home.name == name && !home.is_built);
    assert!(trip.has(&plans::arrives(name)), "{:?}", trip.said);
    let friend = Host::Friend(0);
    let asks = home.temper.dream_home();
    assert_eq!(trip.speech(), Some((friend, asks.into())));

    // Он стоит на траве у будущей двери, а место под дачу ровное и пустое.
    let Cell { x, y } = home.seat();
    assert_eq!(trip.world.host_place(friend), center((x, y)).offset(0., 8.));
    for x in home.cell.x..home.cell.x + WIDE {
        assert_eq!(trip.tile(Cell { x, y: y + 1 }), Tile::GRASS);
        let trees = trip.world.plants.iter().filter(|plant| plant.alive);
        assert!(trees.into_iter().all(|tree| tree.ground.x != x));
    }
    let walls = home.walls().count();
    assert_eq!(trip.card(), Some(("Построй другу дачу".into(), 0)));

    trip.meet(friend);
    let target = trip.world.target(Cell { x: 0, y: 0 }).unwrap();
    assert_eq!(target.deed, Deed::Host);
    trip.press();
    assert_eq!(trip.speech(), Some((friend, plans::advice(walls))));
    trip.live(0.6);
    trip.press();
    assert_eq!(trip.speech(), Some((friend, asks.into())));

    // Последний блок котик кладёт лапой туда, куда показывает рамка.
    trip.wall(&home, 1);
    assert_eq!(trip.card().map(|(_, have)| have), Some(walls as u32 - 1));
    let last = home.walls().next().unwrap();
    let card = trip.world.now(false).unwrap();
    assert_eq!(card.at, Some(center((last.x, last.y))));
    trip.world.set_tile(last.x - 2, last.y + 1, Tile::GLASS.0);
    trip.stand(Cell {
        x: last.x - 2,
        y: last.y,
    });
    trip.hold(Item::PLANKS);
    trip.said.clear();
    trip.paw(last, false, 0.);
    trip.live(6.);
    assert!(trip.has(&plans::finishes(name)) && trip.has(&plans::settled(name)));
    assert!(trip.homes()[0].is_built && trip.card().is_none());
    assert_eq!(trip.speech(), Some((friend, home.temper.moves_in().into())));
    let steps = trip.world.take_memos();
    assert!(steps.contains(&Memo::Story(StoryStep::CradleHome)));
    assert_eq!(trip.world.echo.song.homes, 1);

    // Внутри пусто и светло, а друг стоит на полу комнаты.
    for (cell, part) in home.parts() {
        match part {
            Part::Wall => assert_eq!(trip.tile(cell), Tile::PLANKS),
            Part::Room => assert_eq!(trip.tile(cell), Tile::AIR),
            _ => assert_eq!(Some(trip.tile(cell)), part.tile(name)),
        }
    }
    let seat = trip.homes()[0].seat();
    assert_eq!(
        trip.world.host_place(friend),
        center((seat.x, seat.y)).offset(0., 8.)
    );

    // Из файла дача та же, а следом прилетает второй друг.
    let mut trip = trip.reopened();
    assert_eq!(trip.homes().len(), 1);
    assert!(trip.homes()[0].is_built && trip.homes()[0].cell == home.cell);
    let second = trip.await_friend();
    assert_eq!(second.name, friends(2)[1]);
    assert_ne!(second.cell.x, home.cell.x);
    trip.meet(friend);
    trip.press();
    let (_, line) = trip.speech().unwrap();
    assert!(line.starts_with("Живу я у своей звезды"), "{line}");
}

/// Дача есть у каждого нрава, и всем находится место. А когда их семь, котёнок рассказывает, почему стучал.
#[test]
fn seven_friends_make_a_housewarming() {
    let mut trip = landed_with(ROUND + 2);
    trip.name_all();
    let mut plots = Vec::new();
    for number in 0..ROUND {
        let home = trip.await_friend();
        let near = |x: &i32| (x - home.cell.x).abs() < WIDE;
        assert!(!plots.iter().any(near), "{number}: дачи не толкаются");
        plots.push(home.cell.x);
        trip.wall(&home, 0);
        trip.live(6.);
        assert!(trip.homes()[number].is_built, "{:?}", home.temper);
        assert_eq!(trip.world.echo.song.homes, number as u8 + 1);
        // Котик живёт дальше: облачко гаснет, и песенка кончается.
        trip.live(6.);
    }
    assert!(trip.has(plans::HOUSEWARMING), "{:?}", trip.said);
    let tempers: std::collections::BTreeSet<_> =
        trip.homes().iter().map(|home| home.temper).collect();
    assert_eq!(tempers.len(), ROUND);
    trip.live(30.);
    assert_eq!(trip.homes().len(), ROUND, "второй хоровод живёт на звёздах");
    let mut said = Vec::new();
    for _ in 0..4 {
        trip.meet(Host::Kitten);
        trip.press();
        said.push(trip.speech().unwrap().1);
        trip.live(0.6);
    }
    let why = plans::kitten(ROUND, 0);
    assert!(said.iter().any(|line| line == why), "{said:?}");
    // Друзья вспоминают соседей.
    trip.meet(Host::Friend(2));
    trip.press();
    trip.live(0.6);
    trip.press();
    let (_, gossip) = trip.speech().unwrap();
    assert!(!gossip.is_empty() && gossip != plans::chat(&[], 1));
}

/// Котик стоит как раз там, куда падает звёздочка, или уже что-то построил — друг не обижается.
#[test]
fn a_friend_waits_for_the_cat_and_goes_round_his_buildings() {
    let mut trip = landed_with(1);
    trip.name_all();
    let camp = trip.world.land.camp.x;
    let near = above(&trip.world, camp + 48 + WIDE / 2);
    trip.stand(near);
    trip.live(14.);
    assert!(trip.homes().is_empty(), "под лапами землю не ровняют");
    // Отошёл и поставил там столбик: дача встанет в другой прогалине.
    for up in 0..3 {
        trip.world.set_tile(near.x, near.y - up, Tile::PLANKS.0);
    }
    trip.stand(above(&trip.world, camp));
    let home = trip.await_friend();
    assert!((home.cell.x - near.x).abs() > TALL + WIDE);
    assert_eq!(trip.tile(near), Tile::PLANKS);

    // Не достроил и улетел — пунктир ждёт, и друг тоже.
    trip.wall(&home, 3);
    let mut trip = trip.reopened();
    let [again] = trip.homes() else {
        panic!("дача одна");
    };
    assert!(!again.is_built && again.cell == home.cell);
    let walls = home.walls().count() as u32;
    assert_eq!(trip.card(), Some(("Построй другу дачу".into(), walls - 3)));
    // Котик стоит внутри и мешает: друг доделает, как только тот отойдёт.
    let inside = home
        .parts()
        .filter(|(_, part)| matches!(part, Part::Own(_)));
    let inside = inside.map(|(cell, _)| cell).next();
    trip.wall(&home, 0);
    if let Some(cell) = inside {
        trip.world.hero.teleport(center((cell.x, cell.y)));
    }
    trip.live(8.);
    trip.stand(above(&trip.world, camp));
    trip.live(3.);
    assert!(trip.homes()[0].is_built);
}

/// Дома карточка и страница истории говорят, кто собирается в новый мир.
#[test]
fn at_home_they_say_who_is_waiting() {
    let mut trip = landed_with(2);
    trip.fly();
    assert_eq!(trip.world.harbour(), Port::Land(Biome::Meadow));
    let page = |trip: &Trip| {
        let page = trip.world.story_page();
        let act = page
            .into_iter()
            .find(|act| act.title == "Точка сбора")
            .unwrap();
        act.todos.into_iter().next()
    };
    let [first, second] = friends(2)[..] else {
        unreachable!()
    };
    // Первая дача построена, и зовёт уже второй друг.
    for (homes, name) in [(0, first), (1, second)] {
        trip.world.echo.song.homes = homes;
        let todo = page(&trip).expect("есть что делать");
        let words = format!("В новый мир собирается «{}»", name.title());
        assert!(todo.detail.starts_with(&words), "{}", todo.detail);
        assert_eq!(trip.world.awaited_friend(), Some(name));
    }
    // Дачи стоят, а вечера там ещё не было. А был — котёнок ждёт, что ему постучат из дома.
    trip.world.echo.song.homes = 2;
    let evening = page(&trip).expect("есть что делать");
    assert!(
        evening.detail.starts_with("Котёнок ждёт вечера"),
        "{}",
        evening.detail
    );
    trip.world.echo.song.promise = Promise::Given;
    assert_eq!(page(&trip).unwrap().text, "Постучи котёнку");
    // Постучали — а там ждёт имени двойник. Дали и ему — дальше котёнок повторяет то, что построят дома.
    trip.world.echo.song.promise = Promise::Kept;
    let dream = page(&trip).unwrap();
    assert!(dream.detail.contains("кто-то без имени"), "{dream:?}");
    assert!(trip.world.echo.song.name_twin(&[SCALE[6], SCALE[6]]));
    assert_eq!(page(&trip).unwrap().text, "Построй дома что-нибудь новое");
}

/// Места под дачи хватает в любом новом мире: где лужа, друг её засыпает.
#[test]
fn every_new_world_has_room_for_seven() {
    let homes = std::env::var("MUR_HOMES")
        .ok()
        .and_then(|homes| homes.parse().ok());
    for home in 1..=homes.unwrap_or(4) {
        let mut trip = landed_from(home, ROUND);
        trip.name_all();
        for number in 0..ROUND {
            let home = trip.await_friend();
            let Cell { x: left, y } = home.cell;
            for x in left..left + WIDE {
                assert_eq!(trip.tile(Cell { x, y: y + 1 }), Tile::GRASS, "{number}");
            }
            trip.wall(&home, 0);
            trip.live(12.);
            let is_whole = home.parts().all(|(cell, part)| match part {
                Part::Wall => trip.tile(cell) == Tile::PLANKS,
                Part::Room => trip.tile(cell) == Tile::AIR,
                _ => Some(trip.tile(cell)) == part.tile(home.name),
            });
            assert!(
                trip.homes()[number].is_built && is_whole,
                "{:?}",
                home.temper
            );
        }
    }
}
