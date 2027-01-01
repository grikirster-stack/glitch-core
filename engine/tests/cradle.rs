//! Новый мир котёнка глазами игрока (docs/adr/0039-answer-me.md, глава 5, «Свой сад»): котолёт садится на поляне, где
//! ждут семеро, кубики поют, блоки не кончаются, а по имени на камне вырастает место. Как стоят островки, проверяют
//! тесты `worldgen::cradle`.
use mur_glitch_core::{
    afar::Name,
    body::{cell_of, center},
    catalog::{Item, Machine, Tile},
    cradle::{
        cube,
        drawing::{Drawing, NIGHTS},
        toy, words, Model, Site,
    },
    echo::song::{Shape, Song, DRAWINGS, SCALE},
    godot::Variant,
    hero::Keys,
    inventory::Stack,
    legacy_save::LegacySave,
    paws::Hands,
    skills::Skills,
    sound::Sound,
    terrain::Biome,
    world::{
        save::{decode, encode},
        Deed, GameWorld, Host, Input, KnockStage, Memo, Player, Port, StoryStep, STEP,
    },
    worldgen::Cell,
};

#[path = "cradle/bedtime.rs"]
mod bedtime;
#[path = "cradle/evening.rs"]
mod evening;
#[path = "cradle/homes.rs"]
mod homes;
#[path = "cradle/twin.rs"]
mod twin;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const HOME: i64 = 31337;

/// Песня котёнка рассказана: названы роща и шесть мест, а без имени остались базар и маяк.
fn whole_song() -> Song {
    let mut song = Song::default();
    (song.color, song.beats) = (SCALE[0], 2);
    (song.awake, song.fallen) = (true, true);
    let shapes = [
        Shape::Lake,
        Shape::Cottage,
        Shape::Mountain,
        Shape::Bridge,
        Shape::Gate,
        Shape::Mill,
    ];
    for (shape, color) in shapes.into_iter().zip(&SCALE[1..]) {
        song.remember(shape);
        assert!(song.learn(shape, *color, &[*color, SCALE[0], *color]));
    }
    song
}

struct Trip {
    world: GameWorld,
    said: Vec<String>,
    heard: Vec<(Sound, f64)>,
}

impl Trip {
    /// Дом, где у лагеря стоит заправленный котолёт с гостинцами для семёрки.
    fn new() -> Self {
        Self::of(HOME)
    }

    fn of(home: i64) -> Self {
        let mut world = GameWorld::new(home, Biome::Meadow, PLAYER);
        world.sower.nick = "Мура".into();
        world.knock.stage = KnockStage::Done;
        world.echo.song = whole_song();
        assert!(world.echo.song.plant(SCALE[2]));
        let Cell { x, y } = world.land.camp;
        let pad = x + 30;
        for x in pad - 2..=pad + 2 {
            (0..=y).for_each(|y| world.set_tile(x, y, Tile::AIR.0));
            world.set_tile(x, y + 1, Tile::STONE.0);
        }
        let mut data = world.save();
        load(&mut data, "cradle", Cell { x: pad, y });
        Self::open(data)
    }

    fn open(data: Variant) -> Self {
        Self {
            world: GameWorld::open(LegacySave { data }, PLAYER).unwrap(),
            said: Vec::new(),
            heard: Vec::new(),
        }
    }

    /// Новый мир, в который только что прилетели.
    fn landed() -> Self {
        let mut trip = Self::new();
        trip.fly();
        assert_eq!(trip.world.harbour(), Port::Cradle);
        trip
    }

    fn play(&mut self, input: Input) {
        self.world.play(input);
        self.said.append(&mut self.world.said);
        let events: Vec<_> = self.world.voyage.events.drain(..).collect();
        let words = events.into_iter().map(|event| event.words(&self.world));
        self.said.extend(words);
        let cues = self.world.ear.cues.drain(..);
        self.heard
            .extend(cues.map(|cue| (cue.sound, cue.pitch.low.into())));
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(Input::default());
        }
    }

    fn walk(&mut self, keys: Keys, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(Input {
                keys,
                ..Input::default()
            });
        }
    }

    fn press(&mut self) {
        let hands = Hands {
            at: self.world.hero.position,
            ..Hands::default()
        };
        self.play(Input {
            hands,
            touch: true,
            ..Input::default()
        });
        self.play(Input::default());
    }

    /// Правая или левая кнопка мыши у этой клетки, пока котик стоит рядом с ней.
    fn paw(&mut self, cell: Cell, is_digging: bool, seconds: f64) {
        let hands = Hands {
            at: center((cell.x, cell.y)),
            dig: is_digging,
            place: !is_digging,
        };
        for _ in 0..(seconds / STEP).round().max(1.) as usize {
            self.play(Input {
                hands,
                ..Input::default()
            });
        }
        self.play(Input::default());
    }

    fn fly(&mut self) {
        let rocket = self.world.voyage.rocket.as_ref().expect("котолёт стоит");
        let hatch = rocket.cell;
        self.world.hero.teleport(center((hatch.x, hatch.y)));
        self.press();
        let corner = self.world.room().expect("котик в кабине").corner;
        self.world.hero.teleport(corner.offset(168., -11.));
        self.press();
        assert!(self.world.voyage.countdown.is_some(), "{:?}", self.said);
        self.said.clear();
        self.live(990. * STEP);
        assert!(self.world.voyage.flight.is_none() && !self.world.hero.indoors);
    }

    fn stand(&mut self, Cell { x, y }: Cell) {
        self.world.hero.teleport(center((x, y)).offset(0., -3.));
        self.live(0.2);
    }

    fn meet(&mut self, who: Host) {
        let at = self.world.host_place(who).offset(0., -11.);
        self.world.hero.teleport(at);
        self.live(0.1);
    }

    fn has(&self, words: &str) -> bool {
        self.said.iter().any(|line| line.contains(words))
    }

    /// Что сейчас говорят на поляне.
    fn speech(&self) -> Option<(Host, String)> {
        let cradle = self.world.cradle.as_ref().unwrap();
        cradle.speech().map(|(who, speech)| (who, speech.text))
    }

    /// Взять вещь в лапу.
    fn hold(&mut self, item: Item) {
        let world = &mut self.world;
        if world.bag.count_of(item) == 0 {
            world.bag.add(&world.catalog, Stack::new(item, 1));
        }
        world.bag.hold(item);
        assert_eq!(world.bag.selected_stack().item, item);
    }

    fn tile(&self, Cell { x, y }: Cell) -> Tile {
        Tile(self.world.cells.tile(x, y))
    }

    /// Островок без имени: его номер и клетки над камнем.
    fn nameless(&self) -> (usize, [Cell; 3]) {
        let places = self.world.cradle.as_ref().unwrap().places();
        let i = places.iter().position(|place| place.notes.is_empty());
        let i = i.expect("есть место без имени");
        (i, self.world.land.isles[i].slots())
    }

    /// Поставить на камень эти кубики.
    fn name(&mut self, slots: [Cell; 3], seats: &[usize]) {
        for (slot, &seat) in slots.into_iter().zip(seats) {
            self.stand(Cell {
                x: slots[0].x + 5,
                ..slot
            });
            self.hold(toy(seat));
            self.world
                .hero
                .teleport(center((slot.x + 3, slot.y)).offset(0., -3.));
            self.live(0.1);
            self.paw(slot, false, 0.);
            assert_eq!(self.tile(slot), cube(SCALE[seat]));
        }
    }

    /// Семеро уже подарили котику свои кубики.
    fn take_cubes(&mut self) {
        for seat in 0..SCALE.len() {
            let world = &mut self.world;
            world.bag.add(&world.catalog, Stack::new(toy(seat), 1));
        }
    }

    /// Встать в трёх клетках от камня, лицом к нему.
    fn stand_by(&mut self, slot: Cell) {
        let at = center((slot.x + 3, slot.y)).offset(0., -3.);
        self.world.hero.teleport(at);
        self.live(0.2);
    }

    fn reopened(&self) -> Self {
        let file = encode(&self.world.save());
        Self::open(decode(&file).unwrap().data)
    }

    /// Дать имена всему, у чего их нет: каждый раз другое.
    fn name_all(&mut self) {
        self.take_cubes();
        for seats in [
            [5, 3],
            [5, 4],
            [5, 6],
            [6, 3],
            [6, 4],
            [6, 5],
            [3, 4],
            [3, 5],
            [3, 6],
        ] {
            let places = self.world.cradle.as_ref().unwrap().places();
            let sung = seats.map(|seat| SCALE[seat]);
            if places.iter().any(|place| place.notes.starts_with(&sung)) {
                continue;
            } else if !places.iter().any(Site::is_nameless) {
                break;
            }
            let (_, slots) = self.nameless();
            self.name(slots, &seats);
            self.stand(Cell {
                x: slots[0].x + 1,
                y: slots[0].y - 1,
            });
            self.live(7.);
        }
        let places = self.world.cradle.as_ref().unwrap().places();
        assert!(!places.iter().any(Site::is_nameless));
    }

    /// Слетать домой, сделать там `deed` и вернуться.
    fn return_after(mut self, deed: impl Fn(&mut GameWorld)) -> Self {
        self.fly();
        assert_eq!(self.world.harbour(), Port::Land(Biome::Meadow));
        deed(&mut self.world);
        let mut data = self.world.save();
        let pad = self.world.voyage.rocket.as_ref().unwrap().cell;
        load(&mut data, "cradle", pad);
        let mut trip = Self::open(data);
        trip.fly();
        assert_eq!(trip.world.harbour(), Port::Cradle);
        trip
    }

    /// Рисунки котёнка и чьи они.
    fn drawings(&self) -> &[Site] {
        &self.world.cradle.as_ref().unwrap().places()[Shape::ALL.len()..]
    }

    fn card(&mut self) -> Option<(String, u32)> {
        self.world.now(false).map(|card| (card.text, card.have))
    }
}

/// Сколько яблок лежит в сундуках.
fn apples(world: &GameWorld) -> u32 {
    let chests = world.buildings.iter().filter_map(|b| b.chest.as_ref());
    let slots = chests.flat_map(|chest| &chest.slots);
    let apples = slots.filter(|slot| slot.item == Item::APPLE);
    apples.map(|slot| slot.count).sum()
}

/// Ряд, где кончается земля этого столбца, и клетка над ней.
fn grass(world: &GameWorld, x: i32) -> Cell {
    let y = world.land.surface[x as usize].into();
    Cell { x, y }
}

fn above(world: &GameWorld, x: i32) -> Cell {
    let Cell { y, .. } = grass(world, x);
    Cell { x, y: y - 1 }
}

/// Котолёт стоит на этой клетке, заправлен и загружен для полёта туда.
fn load(data: &mut Variant, to: &str, pad: Cell) {
    let voyage = data.get_mut("voyage").unwrap();
    voyage.set("rocket_cell", pad);
    voyage.set("rocket_build", 1.0);
    voyage.set("fuel", 1.0);
    voyage.set("loaded_for", to);
    voyage.set("target", to);
}

#[test]
fn the_road_opens_when_the_seed_is_planted() {
    let mut world = GameWorld::new(HOME, Biome::Meadow, PLAYER);
    world.knock.stage = KnockStage::Done;
    world.echo.song = whole_song();
    let ports = |world: &GameWorld| world.sights();
    assert!(!world.can_fly(Port::Cradle));
    let before = ports(&world).len();
    assert!(world.echo.song.plant(SCALE[2]));
    assert!(world.can_fly(Port::Cradle));
    assert_eq!(ports(&world).len(), before + 1);
    // Карточка зовёт к линзе, а страница истории — лететь.
    let page = world.story_page();
    let meeting = page.iter().find(|act| act.title == "Точка сбора").unwrap();
    assert_eq!(meeting.todos.len(), 1);
    // Выбирают его стрелками доски, как и всё остальное.
    let mut port = world.course();
    let turns = (0..12).map(|_| {
        port = world.turn_course(1);
        world.set_course(port.unwrap());
        port
    });
    assert!(turns.collect::<Vec<_>>().contains(&Some(Port::Cradle)));
    // В Godot этой дороги нет.
    world.bell_only = true;
    assert!(!world.can_fly(Port::Cradle));
}

#[test]
fn a_rocket_lands_on_the_glade_and_flies_home_empty_of_toys() {
    let mut trip = Trip::new();
    let visited = trip.world.voyage.visited.clone();
    let day = trip.world.clock.day;
    trip.world.take_memos();
    trip.fly();
    assert!(trip.has(words::LANDED), "{:?}", trip.said);
    let world = &mut trip.world;
    assert!(world.is_cradle() && !world.is_star() && world.is_beyond());
    assert_eq!(
        (world.voyage.visited.clone(), world.clock.day),
        (visited.clone(), day)
    );
    assert!(world.echo.song.visited);
    let steps = [Memo::Story(StoryStep::CradleVisit)];
    assert!(world.take_memos().iter().any(|memo| steps.contains(memo)));
    // Утро, никого страшного, и котолёт готов обратно.
    let rules = world.rules();
    assert!(!world.clock.is_night() && rules.danger == 0. && !rules.ninjas);
    let rocket = world.voyage.rocket.as_ref().unwrap();
    assert_eq!((rocket.fuel, rocket.hold), (1., Some(Biome::Meadow.into())));
    assert_eq!(world.course(), Some(Port::Land(Biome::Meadow)));
    // Гостинцы — в сундуке у котолёта.
    assert_eq!(apples(world), 7);
    // Котёнок здоровается сам.
    assert_eq!(
        trip.speech(),
        Some((Host::Kitten, words::NAMELESS[0].into()))
    );

    trip.hold(Item::STONE);
    trip.meet(Host::Seat(3));
    trip.press();
    assert_eq!(trip.world.bag.count_of(toy(3)), 1);
    trip.fly();
    assert_eq!(trip.world.harbour(), Port::Land(Biome::Meadow));
    assert_eq!(trip.world.voyage.visited, visited);
    assert_eq!(trip.world.bag.count_of(toy(3)), 0, "дома кубик замолчал бы");
    assert_eq!(trip.world.bag.count_of(Item::STONE), 1);
    assert!(trip.world.clock.held.is_none());
    assert!(trip.world.echo.song.visited);

    // Прилетели снова: мир тот же, и он котика узнаёт.
    let mut data = trip.world.save();
    let pad = trip.world.voyage.rocket.as_ref().unwrap().cell;
    load(&mut data, "cradle", pad);
    let mut trip = Trip::open(data);
    trip.fly();
    assert!(trip.has(words::BACK), "{:?}", trip.said);
    assert_eq!(apples(&trip.world), 14);
}

#[test]
fn each_of_the_seven_gives_a_cube_of_his_own_voice() {
    let mut trip = Trip::landed();
    assert_eq!(trip.card(), Some(("Возьми гостинцы с собой".into(), 0)));
    let world = &mut trip.world;
    world.bag.add(&world.catalog, Stack::new(Item::APPLE, 3));
    for seat in 0..7 {
        assert_eq!(
            trip.card(),
            Some(("Поздоровайся с семёркой".into(), seat as u32))
        );
        let who = Host::Seat(seat as u8);
        trip.meet(who);
        let target = trip.world.target(Cell { x: 0, y: 0 }).unwrap();
        assert_eq!(target.deed, Deed::Host);
        trip.press();
        // Пока яблоки есть, на них меняются.
        let words = if seat < 3 {
            words::thanks(seat)
        } else {
            words::gift(seat)
        };
        assert_eq!(trip.speech(), Some((who, words)));
        assert_eq!(trip.world.bag.count_of(toy(seat)), 1);
        // Потом он показывает место, которое начинается с его голоса, а после — вспоминает.
        trip.live(0.6);
        trip.press();
        let (_, points) = trip.speech().unwrap();
        assert!(points.starts_with("Вон там"), "{points}");
        trip.live(0.6);
        trip.press();
        assert_eq!(trip.speech(), Some((who, words::MEMORIES[seat].into())));
        assert_eq!(trip.world.bag.count_of(toy(seat)), 1, "второй ни к чему");
    }
    assert_eq!(trip.world.bag.count_of(Item::APPLE), 0);
    assert_eq!(trip.card(), Some(("Дай имя месту".into(), 0)));
}

#[test]
fn blocks_never_run_out_and_nothing_falls_out_of_them() {
    let mut trip = Trip::landed();
    let Cell { x, y } = trip.world.land.camp;
    // Правее поляны ничего не стоит и ничего не защищено.
    let spot = above(&trip.world, x + 30);
    trip.stand(above(&trip.world, spot.x - 2));
    trip.hold(Item::PLANKS);
    let drops = trip.world.drops.list.len();
    trip.paw(spot, false, 0.);
    assert_eq!(trip.tile(spot), Tile::PLANKS);
    assert_eq!(trip.world.bag.count_of(Item::PLANKS), 1);
    assert!(trip.has(words::ENDLESS), "{:?}", trip.said);
    trip.said.clear();
    trip.paw(spot, true, 2.);
    assert_eq!(trip.tile(spot), Tile::AIR);
    trip.live(1.);
    assert_eq!(trip.world.drops.list.len(), drops);
    assert_eq!(trip.world.bag.count_of(Item::PLANKS), 1);
    let game = trip.world.save();
    assert_eq!(game.get("game").unwrap().int("stats_mined", 0), 0);
    trip.paw(spot, false, 0.);
    assert!(!trip.has(words::ENDLESS), "об этом говорят один раз");
    // Поляну и грядку не раскопать.
    for right in [-15, 0, 12] {
        let floor = Cell {
            x: x + right,
            y: y + 1,
        };
        trip.stand(Cell {
            x: x + right - 1,
            y,
        });
        trip.paw(floor, true, 3.);
        assert_ne!(trip.tile(floor), Tile::AIR);
    }
}

#[test]
fn a_name_on_the_stone_grows_a_place() {
    let mut trip = Trip::landed();
    let (i, slots) = trip.nameless();
    let isle = trip.world.land.isles[i].clone();
    assert!(isle
        .bricks()
        .all(|(cell, _)| cell.y > isle.cell.y || trip.tile(cell) == Tile::AIR));
    // Один кубик — ещё не имя.
    trip.name(slots, &[4]);
    trip.live(3.);
    assert!(trip.world.cradle.as_ref().unwrap().places()[i]
        .notes
        .is_empty());
    assert_eq!(
        trip.card().map(|(text, _)| text),
        Some("Поздоровайся с семёркой".into())
    );
    trip.name(slots, &[4, 6]);
    trip.world.take_memos();
    trip.live(1.5);
    let place = trip.world.cradle.as_ref().unwrap().places()[i].clone();
    assert_eq!(place.notes, [SCALE[4], SCALE[6]]);
    assert!(trip.has(&words::grows(&place)), "{:?}", trip.said);
    assert!(trip
        .world
        .take_memos()
        .contains(&Memo::Story(StoryStep::CradleName)));
    assert!(trip.world.cradle.as_ref().unwrap().growing().is_some());
    trip.live(6.);
    assert!(trip.world.cradle.as_ref().unwrap().growing().is_none());
    for (cell, brick) in isle.bricks() {
        if let Some(tile) = brick.tile(&place.notes) {
            assert_eq!(trip.tile(cell), tile, "{cell:?}");
        }
    }
    // Имя теперь не сломать, а мир помнит его и после загрузки.
    trip.stand(Cell {
        x: slots[0].x - 1,
        ..slots[0]
    });
    trip.paw(slots[0], true, 3.);
    assert_eq!(trip.tile(slots[0]), cube(SCALE[4]));
    let mut again = trip.reopened();
    again.paw(slots[0], true, 3.);
    assert_eq!(again.tile(slots[0]), cube(SCALE[4]));
    assert_eq!(again.world.harbour(), Port::Cradle);
    assert_eq!(again.world.cradle.as_ref().unwrap().places()[i], place);
    for (cell, brick) in isle.bricks() {
        if let Some(tile) = brick.tile(&place.notes) {
            assert_eq!(again.tile(cell), tile, "{cell:?}");
        }
    }
    assert_eq!(again.world.clock.held, trip.world.clock.held);
}

#[test]
fn a_name_is_taken_only_once() {
    let mut trip = Trip::landed();
    trip.take_cubes();
    let (i, slots) = trip.nameless();
    // «На-лу-на» уже зовут озеро.
    let lake = trip.world.echo.song.tune(SCALE[1]);
    assert_eq!(lake, [SCALE[1], SCALE[0], SCALE[1]]);
    trip.said.clear();
    trip.name(slots, &[1, 0, 1]);
    trip.live(1.5);
    // Котёнок далеко, на поляне: говорит лента, а озеро отзывается со своей стороны.
    let cradle = trip.world.cradle.as_ref().unwrap();
    let (at, owner) = cradle.refused().expect("имя занято");
    assert_eq!((at, cradle.places()[owner].model.shape()), (i, Shape::Lake));
    assert!(cradle.places()[i].notes.is_empty());
    let words = words::taken(&cradle.places()[owner], 3);
    assert_eq!(words.matches("«На-лу-на»").count(), 1);
    assert!(trip.has(&words), "{:?}", trip.said);
    let card = trip.world.now(false).unwrap();
    assert_eq!(
        (card.text.as_str(), card.paw),
        ("Сломай крайний кубик", None)
    );
    assert_eq!(card.at, Some(center((slots[2].x, slots[2].y))));
    // Кубик меняют, и имя выходит новым.
    let last = slots[2];
    trip.paw(last, true, 1.);
    assert_eq!(trip.tile(last), Tile::AIR);
    trip.live(1.5);
    let place = &trip.world.cradle.as_ref().unwrap().places()[i];
    assert_eq!(place.notes, [SCALE[1], SCALE[0]]);
}

/// Имя придумывает котик: какой кубик он взял, такой и просит рамка на камне. С ним вышел бы тёзка — она просит другой.
#[test]
fn the_frame_asks_for_the_cube_the_cat_has_chosen() {
    let mut trip = Trip::landed();
    trip.take_cubes();
    let (_, slots) = trip.nameless();
    trip.stand_by(slots[1]);
    trip.world.bag.hold(Item::APPLE);
    let paw = |trip: &mut Trip| trip.world.now(false).unwrap().paw;
    assert_eq!(paw(&mut trip), Some(toy(0)), "пока в лапе другое — любой");
    for seat in [3, 6, 1] {
        trip.hold(toy(seat));
        assert_eq!(paw(&mut trip), Some(toy(seat)));
    }
    trip.name(slots, &[2]);
    trip.stand_by(slots[1]);
    // «Ми-на» — уже слово, котёнок споёт «Ми-на-ми», а так тут никого не зовут.
    trip.hold(toy(1));
    assert_eq!(paw(&mut trip), Some(toy(1)));
    let cradle = trip.world.cradle.as_ref().unwrap();
    assert_eq!(cradle.namesake(&[SCALE[2]]), None, "один кубик — не имя");
    // «Лу-лу» — это роща: вторым к «лу» рамка просит не «лу».
    let mut trip = Trip::landed();
    trip.take_cubes();
    trip.name(slots, &[0]);
    trip.stand_by(slots[1]);
    trip.hold(toy(0));
    assert_eq!(paw(&mut trip), Some(toy(1)));
}

/// Ребёнок просто жмёт на рамку, и ничего больше: оба места получают имена, и ни одного тёзки.
#[test]
fn pressing_the_frame_is_enough_to_name_everything() {
    let mut trip = Trip::landed();
    trip.take_cubes();
    trip.said.clear();
    for _ in 0..2 {
        let (i, slots) = trip.nameless();
        for _ in 0..2 {
            trip.stand_by(slots[1]);
            let card = trip.world.now(false).unwrap();
            assert_eq!(card.text, "Дай имя месту");
            let (cube, at) = (card.paw.unwrap(), card.at.unwrap());
            trip.hold(cube);
            let slot = slots
                .into_iter()
                .find(|slot| center((slot.x, slot.y)) == at);
            trip.paw(slot.expect("рамка на камне"), false, 0.);
        }
        trip.heard.clear();
        trip.live(1.5);
        let cradle = trip.world.cradle.as_ref().unwrap();
        assert!(!cradle.places()[i].notes.is_empty(), "имя прочитано");
        assert!(!cradle.rings.is_empty(), "кубики на камне отзываются");
        trip.stand(Cell {
            x: slots[0].x - 1,
            ..slots[0]
        });
        assert!(!trip.has(words::WHOLE));
        trip.live(5.);
    }
    let places = trip.world.cradle.as_ref().unwrap().places();
    for (i, place) in places.iter().enumerate() {
        assert!(!place.notes.is_empty());
        assert!(places[..i].iter().all(|other| other.notes != place.notes));
    }
    // Последнее место выросло — и поёт весь новый мир.
    let notes: usize = places.iter().map(|place| place.notes.len()).sum();
    assert!(trip.has(words::WHOLE), "{:?}", trip.said);
    assert_eq!(trip.card(), None);
    trip.live(notes as f64 * 0.4);
    let is_ding = |(sound, _): &&(Sound, f64)| *sound == Sound::KnockDing;
    let dings = trip.heard.iter().filter(is_ding).count();
    assert!(dings >= notes, "{dings} из {notes}");
}

/// Два кубика сложили сами, а такое имя уже есть: карточка просит третий, и выходит новое.
#[test]
fn a_third_cube_makes_a_new_name() {
    let mut trip = Trip::landed();
    trip.take_cubes();
    let (i, slots) = trip.nameless();
    trip.said.clear();
    // «Лу-лу» уже зовут рощу.
    trip.name(slots, &[0, 0]);
    trip.live(1.5);
    let cradle = trip.world.cradle.as_ref().unwrap();
    assert_eq!(cradle.refused(), Some((i, 0)));
    assert!(trip.has(&words::taken(&cradle.places()[0], 2)));
    trip.stand_by(slots[1]);
    trip.hold(toy(0));
    let card = trip.world.now(false).unwrap();
    assert_eq!(card.text, "Поставь третий кубик");
    assert_eq!((card.have, card.need), (2, 3));
    assert!(card.detail.ends_with("Тут уже есть роща «Лу-лу»"));
    assert_eq!(card.at, Some(center((slots[2].x, slots[2].y))));
    trip.hold(card.paw.unwrap());
    trip.paw(slots[2], false, 0.);
    trip.live(1.5);
    let cradle = trip.world.cradle.as_ref().unwrap();
    assert_eq!(cradle.refused(), None);
    let (notes, lu) = (&cradle.places()[i].notes, SCALE[0]);
    assert_eq!(notes[..2], [lu, lu]);
    assert_eq!(notes.len(), 3);
}

#[test]
fn a_growing_place_waits_until_the_cat_steps_aside() {
    let mut trip = Trip::landed();
    let (i, slots) = trip.nameless();
    let isle = trip.world.land.isles[i].clone();
    trip.name(slots, &[5, 2]);
    // Котик стоит там, где вырастет стена.
    let solid = |(cell, brick): (Cell, mur_glitch_core::cradle::Brick)| {
        let tile = brick.tile(&[SCALE[5], SCALE[2]])?;
        (cell.y == isle.cell.y && tile != Tile::WATER && tile != Tile::TREE).then_some(cell)
    };
    let Some(wall) = isle.bricks().find_map(solid) else {
        return;
    };
    trip.stand(wall);
    trip.live(8.);
    assert_eq!(trip.tile(wall), Tile::AIR);
    assert!(!trip.world.hero.is_dead());
    trip.stand(Cell {
        x: slots[0].x - 1,
        ..slots[0]
    });
    trip.live(1.);
    assert_ne!(trip.tile(wall), Tile::AIR);
}

#[test]
fn a_cube_sings_when_it_is_stepped_on() {
    let mut trip = Trip::landed();
    let Cell { x, .. } = trip.world.land.camp;
    let at = grass(&trip.world, x + 40);
    trip.world.set_tile(at.x, at.y, cube(SCALE[4]).0);
    trip.stand(above(&trip.world, at.x - 3));
    trip.heard.clear();
    trip.stand(above(&trip.world, at.x));
    trip.live(1.);
    let dings: Vec<f64> = trip
        .heard
        .iter()
        .filter(|(sound, _)| *sound == Sound::KnockDing)
        .map(|(_, pitch)| *pitch)
        .collect();
    assert_eq!(dings.len(), 1, "пока на нём стоят, он молчит");
    assert!((dings[0] - 1.498).abs() < 0.01, "{dings:?}");
}

/// Рюкзак полон, а кубикам место есть: в новом мире он открыт весь. Дома лишние ячейки снова заперты.
#[test]
fn a_full_bag_still_has_room_for_the_cubes() {
    let mut trip = Trip::new();
    let open = trip.world.bag.open();
    assert!(open < 30);
    for slot in &mut trip.world.bag.slots[..open] {
        *slot = Stack::new(Item::STONE, 5);
    }
    trip.fly();
    assert_eq!(trip.world.bag.open(), 36);
    for seat in 0..7 {
        trip.meet(Host::Seat(seat as u8));
        trip.press();
        assert_eq!(trip.world.bag.count_of(toy(seat)), 1);
    }
    let mut trip = trip.reopened();
    assert_eq!(trip.world.bag.open(), 36);
    trip.fly();
    assert_eq!(trip.world.bag.open(), open);
    assert_eq!(trip.world.bag.count_of(Item::STONE), 5 * open as u32);
}

/// По лиане залезают с травы прямо на островок: справа и слева от поляны.
#[test]
fn a_liana_leads_from_the_grass_to_the_isle() {
    let mut trip = Trip::landed();
    for i in 0..trip.world.land.isles.len() {
        let isle = trip.world.land.isles[i].clone();
        let ground = above(&trip.world, isle.hole());
        trip.stand(ground);
        let up = Keys {
            up: true,
            ..Keys::default()
        };
        trip.walk(up, 6.);
        let feet = trip.world.hero.position.y + 11.;
        let grass = (isle.cell.y + 1) as f32 * 16.;
        assert!(feet < grass + 2., "островок {i}: {feet} ниже травы {grass}");
        // С лианы сходят к камню с именем.
        let way = if isle.hole() < isle.cell.x { 1. } else { -1. };
        let aside = Keys {
            left: way < 0.,
            right: way > 0.,
            jump: true,
            ..Keys::default()
        };
        trip.walk(aside, 0.4);
        trip.live(1.);
        let shift = (trip.world.hero.position.x - center((isle.hole(), 0)).x) * way as f32;
        assert!(shift > 8., "островок {i}: {shift}");
        assert!(
            trip.world.hero.position.y + 11. < grass + 2.,
            "островок {i}"
        );
    }
}

#[test]
fn a_fall_from_the_highest_isle_is_soft() {
    let mut trip = Trip::landed();
    let hp = trip.world.hero.hp;
    let isle = trip.world.land.isles[5].clone();
    let edge = Cell {
        x: isle.cell.x + 20,
        y: isle.cell.y,
    };
    trip.world.hero.teleport(center((edge.x, edge.y)));
    trip.live(3.);
    assert_eq!(trip.world.hero.hp, hp);
}

/// Цветок поёт все имена подряд, от ближнего островка к дальнему.
#[test]
fn the_flower_sings_every_name() {
    let mut trip = Trip::landed();
    // Рядом стоит чей-то сундук, но цветок ближе.
    let Cell { x, y } = trip.world.land.camp;
    trip.world
        .build(Machine::Chest, Cell { x: x - 2, y })
        .unwrap();
    trip.meet(Host::Flower);
    let who = trip.world.host_at_hand().map(|(who, _)| who);
    assert_eq!(who, Some(Host::Flower));
    let target = trip.world.target(Cell { x: 0, y: 0 }).unwrap();
    assert_eq!(target.deed, Deed::Host);
    trip.heard.clear();
    trip.press();
    trip.live(12.);
    let dings = trip
        .heard
        .iter()
        .filter(|(sound, _)| *sound == Sound::KnockDing);
    let song = whole_song();
    let notes = song
        .words
        .iter()
        .map(|word| word.notes.len())
        .sum::<usize>();
    assert_eq!(dings.count(), notes + usize::from(song.beats));
}

// ------------------------------------------------------------------ КОТЁНОК СТРОИТ САМ

/// Домик, который котик построил у себя дома: крыша, стены из досок, окна и дверь.
const HOUSE: [&str; 6] = [
    "...***...",
    "..*****..",
    ".=======.",
    ".=%.%.%=.",
    ".=.....|.",
    ".=.....|.",
];

/// Поставить такой домик на траву в стороне от лагеря, расчистив для него место.
fn build_house(world: &mut GameWorld, aside: i32) {
    let left = world.land.camp.x + aside;
    let grass = (left..left + 9).map(|x| above(world, x).y).min().unwrap();
    for (y, row) in (grass - 5..).zip(HOUSE) {
        for (x, sign) in (left..).zip(row.bytes()) {
            let tile = match sign {
                b'*' => Tile::ROOF,
                b'=' => Tile::PLANKS,
                b'%' => Tile::GLASS,
                b'|' => Tile::DOOR,
                _ => Tile::AIR,
            };
            world.set_tile(x, y, tile.0);
        }
    }
}

/// Котик построил дома домик, а котёнок повторил его в новом мире — и ждёт у пунктира, пока у домика нет имени.
#[test]
fn the_kitten_builds_what_the_cat_has_built_at_home() {
    let mut trip = Trip::landed();
    trip.name_all();
    assert!(trip.drawings().is_empty() && trip.has(words::WHOLE));
    let mut trip = trip.return_after(|world| build_house(world, -70));
    let [site] = trip.drawings() else {
        panic!("рисунков {}", trip.drawings().len());
    };
    let Model::Own(Drawing::Corner(corner)) = &site.model else {
        panic!("{site:?}");
    };
    let picture = [
        ".......BBB.......",
        "......BBBBB......",
        ".....AAAAAAA.....",
        ".....A%.%.%A.....",
        ".....A...........",
        ".....A...........",
    ];
    assert_eq!(corner.rows, picture);
    assert_eq!(trip.world.echo.song.drawn, [corner.from]);

    // Встречает мастер, а котёнок ждёт на новом островке, рядом с камнем.
    assert!(trip.has(words::BACK_TO_DRAWING), "{:?}", trip.said);
    let hello = trip.speech();
    assert_eq!(hello, Some((Host::Seat(3), words::BUILDER.into())));
    let isle = trip.world.land.isles.last().unwrap().clone();
    let kitten = trip.world.host_place(Host::Kitten);
    let camp = center((trip.world.land.camp.x, 0)).x;
    assert!((kitten.x - camp).abs() > 150. * 16., "котёнок на поляне");
    trip.meet(Host::Kitten);
    trip.press();
    let Some((Host::Kitten, line)) = trip.speech() else {
        panic!("котёнок молчит");
    };
    assert!(line.starts_with("Узнаёшь? Это твой двор!"), "{line}");

    // Два кубика уже есть — карточка ведёт к рисунку, и не просит обойти всех семерых.
    let card = trip.card().map(|(text, _)| text);
    assert_eq!(card.as_deref(), Some("Поздоровайся с семёркой"));
    for seat in 0..2 {
        trip.meet(Host::Seat(seat));
        trip.press();
    }
    let card = trip.card().map(|(text, _)| text);
    assert_eq!(card.as_deref(), Some("Дай имя рисунку котёнка"));

    // Имя прочитано — и домик вырос таким же, только поёт.
    trip.name_all();
    assert!(trip.has(words::FIRST_OWN), "{:?}", trip.said);
    let site = trip.drawings()[0].clone();
    let is_same = |trip: &Trip| {
        isle.bricks().all(|(cell, brick)| {
            let tile = brick.tile(&site.notes);
            tile.is_none_or(|tile| trip.tile(cell) == tile)
        })
    };
    assert!(is_same(&trip) && isle.bricks().count() == 8 + 7 + 5 + 2);
    let Some((Host::Kitten, line)) = trip.speech() else {
        panic!("котёнок молчит");
    };
    assert!(line.starts_with("Выросло!") || line.starts_with("Построй дома"));

    // Из файла островок поднимется там же, со своей лианой и под тем же именем.
    let again = trip.reopened();
    assert_eq!(again.drawings(), trip.drawings());
    assert_eq!(again.world.land.isles, trip.world.land.isles);
    assert!(is_same(&again));
    // Последней в списке стоит лиана Большого дерева, а его тут нет.
    let lianas = &again.world.land.lianas;
    let own = lianas.len() - 2;
    assert_eq!(lianas[own].top.x, isle.hole());
    assert!(!again.world.liana_runs(own).is_empty());
    assert!(again.world.liana_runs(own + 1).is_empty());

    // Нового дома не построил — второй раз тот же домик котёнок не рисует.
    let trip = again.return_after(|_| {});
    let models: Vec<_> = trip.drawings().iter().map(|site| &site.model).collect();
    assert_eq!(models.len(), 2);
    assert_eq!(models[1], &Model::Own(Drawing::Dream(0)));
}

/// Дома пусто — котёнок рисует сны. Островков у него семь, а дальше у него есть свой двор.
#[test]
fn the_kitten_draws_seven_dreams_and_no_more() {
    let mut trip = Trip::landed();
    for night in 0..DRAWINGS {
        trip.name_all();
        trip = trip.return_after(|_| {});
        // Имени ещё нет — ничего нового он не рисует.
        trip = trip.return_after(|_| {});
        assert_eq!(trip.drawings().len(), night + 1);
        let model = &trip.drawings()[night].model;
        assert_eq!(model, &Model::Own(Drawing::Dream((night % NIGHTS) as u8)));
        let song = &trip.world.echo.song;
        assert_eq!(song.drawn.len(), night + 1);
    }
    trip.name_all();
    assert!(trip.has(words::LAST_OWN), "{:?}", trip.said);
    let trip = trip.return_after(|world| {
        build_house(world, -70);
        let page = world.story_page();
        let meeting = page.iter().find(|act| act.title == "Точка сбора").unwrap();
        assert!(meeting.todos.is_empty(), "рисовать больше негде");
    });
    assert_eq!(trip.drawings().len(), DRAWINGS);
    let hello = trip.speech();
    assert_eq!(hello, Some((Host::Kitten, words::BUILT[0].into())));
    assert!(trip.has(words::BACK), "{:?}", trip.said);
}

/// Страница истории дома зовёт построить что-нибудь новое, пока у котёнка есть место.
#[test]
fn the_page_at_home_asks_to_build_something_new() {
    let mut trip = Trip::landed();
    trip.name_all();
    trip.fly();
    let page = trip.world.story_page();
    let meeting = page.iter().find(|act| act.title == "Точка сбора").unwrap();
    assert_eq!(meeting.todos[0].text, "Построй дома что-нибудь новое");
}

/// Слово, которое шепнули лапе у озера, котёнок помнит и встречает им котика. В первый раз он ещё только знакомится.
#[test]
fn the_kitten_keeps_the_word_whispered_to_the_paw() {
    let word = Name::new([5, 5, 0]).unwrap();
    let mut trip = Trip::new();
    trip.world.echo.song.said.secret = Some(word);
    trip.fly();
    assert_eq!(
        trip.speech(),
        Some((Host::Kitten, words::NAMELESS[0].into()))
    );
    let mut trip = trip.return_after(|_| {});
    let (who, line) = trip.speech().unwrap();
    assert_eq!(who, Host::Kitten);
    let turns = [0, 1].map(|turn| words::password("Ля-ля-лу", turn));
    assert!(turns.contains(&line), "{line}");
    // Дальше он говорит, как обычно.
    trip.live(9.);
    trip.meet(Host::Kitten);
    trip.press();
    assert!(!trip.speech().unwrap().1.contains("Ля-ля-лу"));
}
