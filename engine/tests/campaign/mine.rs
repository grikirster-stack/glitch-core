//! Глава 6, шахта фонарщика: в ней всё делают в самом мире, и ни одна ошибка новичка не должна запереть его внизу.
use super::{guest, Flight, PLAYER};
use mur_glitch_core::{
    body::{cell_of, center},
    campaign::{
        props::{self, Style},
        scenery, Chapter,
        Station::{self, *},
    },
    canvas::Canvas,
    catalog::{Item, Tile},
    hero::{Landing, Soft},
    knock::CALL,
    math::Vec2,
    paws::Hands,
    rocket::Hold,
    strange::Strange,
    world::{
        save::{decode, encode},
        Command, GameWorld, Input, STEP,
    },
    worldgen::Cell,
};

/// Сколько рядов от люка до дна шахты.
const DEPTH: i32 = 54;

impl Flight {
    fn mouth(&self) -> Cell {
        let at = self.mission().place(Drift).expect("люк");
        let (x, y) = cell_of(at);
        Cell { x, y }
    }

    /// Клетка в стольких клетках от люка вбок и вниз.
    fn below(&self, aside: i32, below: i32) -> Cell {
        let Cell { x, y } = self.mouth();
        Cell {
            x: x + aside,
            y: y + below,
        }
    }

    fn stand(&mut self, Cell { x, y }: Cell) {
        self.world.hero.teleport(center((x, y)).offset(0., -3.));
        self.live(0.1);
    }

    /// Убрать снег над крышкой, поговорить с Ивой — и шахта открыта.
    fn open_lid(&mut self) {
        self.visit(Wake);
        for aside in -1..=1 {
            for up in 0..3 {
                let Cell { x, y } = self.below(aside, -up);
                self.world.set_tile(x, y, Tile::AIR.0);
            }
        }
        let mouth = self.mouth();
        self.stand(mouth);
        self.live(0.5);
        assert_eq!(self.mission().stage, 1);
        self.visit(Lid);
    }

    fn touch(&mut self) {
        self.world.play(Input {
            touch: true,
            ..Input::default()
        });
        self.said.append(&mut self.world.said);
        self.live(STEP);
    }

    /// Натянуть трос и повесить гондолу у той опоры, что под лапой.
    fn mend_lift(&mut self, pylon: Cell) {
        self.stand(Cell {
            x: pylon.x - 1,
            ..pylon
        });
        self.world.fulfil(Command::Grab(Item::CABLE));
        self.touch();
        assert_eq!(self.world.cable.tied(pylon).len(), 1, "трос натянут");
        self.world.fulfil(Command::Grab(Item::GONDOLA));
        let hands = Hands {
            at: center((pylon.x, pylon.y)),
            place: true,
            dig: false,
        };
        self.world.play(Input {
            hands,
            ..Input::default()
        });
        self.live(0.3);
        assert!(self.world.cable.cabin_on_line(pylon).is_some());
    }

    /// Сесть у этой опоры и доехать до другого конца.
    fn ride(&mut self, pylon: Cell) {
        self.stand(Cell {
            x: pylon.x - 1,
            ..pylon
        });
        self.touch();
        assert!(self.world.hero.ride.is_some(), "котик в гондоле");
        self.live(16.);
        assert!(self.world.hero.ride.is_none(), "и вышел из неё сам");
    }

    fn row(&self) -> i32 {
        cell_of(self.world.hero.position).1 - self.mouth().y
    }

    /// Глава на последнем этапе: завал разобран, котик стоит у стенки.
    fn at_the_wall() -> Self {
        let mut flight = Self::begin(Chapter::Mine);
        flight.open_lid();
        let mouth = flight.mouth();
        flight.mend_lift(mouth);
        let mission = flight.mission_mut();
        mission.found.extend([Depth, Torch, Wick, Rubble]);
        let at = flight.mission().place(Wall).unwrap();
        flight.world.hero.teleport(at.offset(0., -3.));
        flight.live(1.5);
        assert_eq!(flight.mission().stage, 3);
        flight
    }

    /// Постучать через столько секунд от первого удара. Ответ — когда оттуда стучали, от первого их удара.
    fn knock(&mut self, taps: &[f64]) -> Vec<f64> {
        let (mut heard, mut next) = (Vec::new(), 0);
        for step in 0..(9. / STEP) as usize {
            let now = step as f64 * STEP;
            let is_tap = taps.get(next).is_some_and(|&tap| now >= tap);
            next += usize::from(is_tap);
            self.world.play(Input {
                touch: is_tap,
                ..Input::default()
            });
            self.said.append(&mut self.world.said);
            let knocks = self.world.knock.strikes.iter().filter(|hit| hit.knocks);
            heard.extend(knocks.map(|_| now));
            if next == taps.len() && !heard.is_empty() && now > heard[heard.len() - 1] + 1.4 {
                break;
            }
        }
        let first = heard[0];
        heard.iter().map(|at| at - first).collect()
    }
}

/// Оступился у открытого люка — упал в сугроб, и ничего не болит. Трос натягивают и гондолу вешают и снизу.
#[test]
fn a_cat_who_falls_into_the_shaft_mends_the_lift_from_below() {
    let mut flight = Flight::begin(Chapter::Mine);
    flight.open_lid();
    let (mouth, bottom) = (flight.mouth(), flight.below(0, DEPTH));
    let hp = flight.world.hero.hp;
    flight.world.hero.teleport(center((mouth.x, mouth.y)));
    let mut landings = Vec::new();
    for _ in 0..300 {
        flight.world.play(Input::default());
        landings.extend(flight.world.hero.feats.landed);
    }
    assert_eq!(landings, [Landing::Soft(Soft::Drift)]);
    assert_eq!((flight.world.hero.hp, flight.row()), (hp, DEPTH));

    // Дела наверху, а стрелка ведёт к опоре, до которой он достаёт.
    let card = flight.world.now(false).unwrap();
    assert_eq!(card.text, "Натяни трос подъёмника");
    assert_eq!(card.at.map(cell_of), Some((bottom.x, bottom.y)));
    flight.mend_lift(bottom);
    flight.live(0.5);
    assert!(flight.mission().has(Depth), "он уже на дне");
    flight.ride(bottom);
    assert!((-1..=1).contains(&flight.row()), "и наверху");
}

/// Крышку люка до разговора с Ивой не выкопать, пол хода — никогда: под ним пещеры, из которых не выбраться.
#[test]
fn the_lid_and_the_floor_hold() {
    let mut flight = Flight::begin(Chapter::Mine);
    let digs = |flight: &mut Flight, from: Cell, cell: Cell| {
        flight.stand(from);
        let hands = Hands {
            at: center((cell.x, cell.y)),
            dig: true,
            place: false,
        };
        for _ in 0..360 {
            flight.world.play(Input {
                hands,
                ..Input::default()
            });
        }
        !flight.world.space().def(cell.x, cell.y).solid
    };
    for aside in -1..=1 {
        for up in 0..3 {
            let Cell { x, y } = flight.below(aside, -up);
            flight.world.set_tile(x, y, Tile::AIR.0);
        }
    }
    for aside in -2..=2 {
        let (from, lid) = (flight.below(0, 0), flight.below(aside, 1));
        assert!(!digs(&mut flight, from, lid), "{aside}");
    }
    let (x, y) = cell_of(flight.mission().place(Wall).unwrap());
    let (wall, floor) = (Cell { x, y }, Cell { x, y: y + 1 });
    assert!(!digs(&mut flight, wall, floor));
}

/// От шахты до стенки — ход, по которому пройдёт каждый: везде можно стоять, ступени не выше клетки, а завал закрывает
/// его весь. У завала ступеней нет: прокопанный в нём ход низкий, и запрыгнуть в него не выйдет.
#[test]
fn the_tunnel_is_open_except_for_the_rubble() {
    let flight = Flight::begin(Chapter::Mine);
    let is_solid = |Cell { x, y }: Cell| flight.world.space().def(x, y).solid;
    let (mut row, mut shut, mut steps) = (DEPTH, Vec::new(), Vec::new());
    for aside in (-70..=2).rev() {
        let rows = row - 1..=row + 1;
        let stands = |below: &i32| {
            !is_solid(flight.below(aside, *below)) && is_solid(flight.below(aside, below + 1))
        };
        match rows.rev().find(stands) {
            Some(below) => {
                let head = flight.below(aside, below - 1);
                assert!(!is_solid(head), "{aside}: низко");
                if below != row {
                    steps.push(aside);
                }
                row = below;
            }
            None => {
                let column = (row - 6..=row + 1).map(|below| flight.below(aside, below));
                assert!(column.into_iter().all(is_solid), "{aside}: дыра в завале");
                shut.push(aside);
            }
        }
    }
    assert_eq!(shut, [-39, -40, -41, -42]);
    assert!(
        steps.iter().all(|step| !(-45..=-36).contains(step)),
        "{steps:?}"
    );
}

/// Стенка повторяет любой ритм с теми же промежутками и добавляет своё: точка, точка, тире. Пока она отвечает, лапа не
/// перебивает.
#[test]
fn the_wall_repeats_any_rhythm() {
    let mut flight = Flight::at_the_wall();
    for (round, taps) in [vec![0.2, 0.5, 1.1], vec![0.2, 0.9, 1.1, 1.3, 2.0]]
        .iter()
        .enumerate()
    {
        assert_eq!(flight.world.tasks()[0].have, round as i32);
        let heard = flight.knock(taps);
        assert_eq!(heard.len(), taps.len() + CALL.len());
        for (echo, tap) in heard.iter().zip(taps) {
            assert!((echo - (tap - taps[0])).abs() < 0.05, "{heard:?}");
        }
        let sign = &heard[taps.len()..];
        for (own, hit) in sign.iter().zip(CALL) {
            assert!((own - sign[0] - hit.at).abs() < 0.05, "{heard:?}");
        }
    }
    flight.live(0.5);
    assert!(flight.mission().has(Wall));
    assert!(flight.said.iter().any(|line| line.contains("Точь-в-точь")));
    // Дело сделано, а постучать просто так можно ещё.
    assert_eq!(flight.knock(&[0.1, 0.4]).len(), 2 + CALL.len());
}

/// Пока котик у стенки молчит, оттуда зовут сами, а на стенке проступают круги.
#[test]
fn the_wall_calls_by_itself_and_its_pads_show() {
    let mut flight = Flight::at_the_wall();
    let (mut most, mut least) = (0_f64, 1_f64);
    let mut frames = Vec::new();
    for _ in 0..900 {
        flight.world.play(Input::default());
        let push = flight.world.knock.push();
        if push > 0.9 {
            let card = flight.world.now(false).unwrap();
            assert_eq!(card.at, None, "рамка заслонила бы круги");
        }
        if push > most || push < least {
            let mut canvas = Canvas::default();
            scenery::draw(&mut canvas, &flight.world, &Hold::default(), 0.);
            frames.push(format!("{:?}", canvas.list));
        }
        (most, least) = (most.max(push), least.min(push));
    }
    assert!(most > 0.9 && least == 0., "{least}..{most}");
    frames.dedup();
    assert!(frames.len() > 1, "стенка отвечает на стук");
}

/// Пыхтуны любят вылезти из-под земли и посмотреть на котика. Здесь он ищет, кто стучит, и принял бы их за ответ.
#[test]
fn nobody_else_looks_out_of_the_ground() {
    let mut flight = Flight::at_the_wall();
    let has_guests = |flight: &Flight| {
        let mut strange = Strange::new(7);
        strange.hurry();
        let hero = Some(flight.world.hero.position);
        (0..600).for_each(|_| strange.step(&flight.world, hero, STEP));
        !strange.beings.is_empty()
    };
    assert!(!has_guests(&flight));
    flight.world.mission = None;
    assert!(has_guests(&flight), "а в свободной игре вылезли бы и тут");
}

/// Журнал помнит и шахту, и подъёмник: вышел внизу — продолжил внизу, и домой уедет.
#[test]
fn the_journal_keeps_the_shaft_and_the_lift() {
    let mut flight = Flight::begin(Chapter::Mine);
    flight.open_lid();
    let (mouth, bottom) = (flight.mouth(), flight.below(0, DEPTH));
    flight.mend_lift(mouth);
    flight.ride(mouth);
    assert_eq!((flight.mission().stage, flight.row()), (2, DEPTH));
    let file = encode(&flight.world.save());
    let world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    let mut flight = Flight::of(world);
    flight.live(0.5);
    assert_eq!(flight.mission().stage, 2);
    assert_eq!(flight.mission().party.len(), 3);
    assert!(flight.world.cable.cabin_on_line(bottom).is_some());
    flight.ride(bottom);
    assert!((-1..=1).contains(&flight.row()));
}

/// Потерял трос или гондолу — запас в сундуке у люка и ещё один на дне.
#[test]
fn spare_things_wait_at_both_ends() {
    let flight = Flight::begin(Chapter::Mine);
    for cell in [flight.below(6, 0), flight.below(3, DEPTH)] {
        let near = |own: Cell| own.x == cell.x && (own.y - cell.y).abs() < 6;
        let mut buildings = flight.world.buildings.iter();
        let chest = buildings.find(|building| near(building.cell) && building.chest.is_some());
        let chest = chest.and_then(|building| building.chest.as_ref());
        let chest = chest.expect("сундук");
        for item in [Item::CABLE, Item::GONDOLA, Item::FLASHLIGHT] {
            assert!(chest.slots.iter().any(|slot| slot.item == item), "{item:?}");
        }
    }
}

/// Друг спустился первым, хозяин остался наверху: глава общая, а гондола выпускает только того, кто в ней.
#[test]
fn a_friend_goes_down_for_both() {
    let mut flight = Flight::begin(Chapter::Mine);
    flight.world.uid = 1;
    assert_eq!(flight.world.join(guest("Пушок")), 1);
    flight.open_lid();
    let mouth = flight.mouth();
    flight.mend_lift(mouth);
    flight.stand(Cell {
        x: mouth.x - 9,
        ..mouth
    });
    let host = flight.world.hero.position;
    flight.world.pass_turn(1);
    flight.world.hero.teleport(center((mouth.x - 1, mouth.y)));
    flight.world.share_turn();
    let press = Input {
        touch: true,
        ..Input::default()
    };
    flight.world.play_turn(&[Input::default(), press]);
    flight.live(16.);
    assert!(flight.mission().has(Depth));
    let friend = flight.world.cat(1);
    assert!(friend.ride.is_none() && friend.position.y() > host.y() + 800.);
    assert!(flight.world.hero.position.distance_to(host) < 8.);
}

/// Трое котиков при деле, и каждый нарисован один раз — и до, и после, и когда глава пройдена.
#[test]
fn the_three_cats_are_drawn_once() {
    let cats = |flight: &Flight| {
        let cats = props::draw(&mut Canvas::default(), &flight.world, 0., Style::Ours);
        let mut names: Vec<Station> = cats.iter().map(|cat| cat.station.actor()).collect();
        names.sort();
        names
    };
    let mut flight = Flight::begin(Chapter::Mine);
    flight.live(0.1);
    assert_eq!(cats(&flight), [Iva, Tisha, Ember]);
    let home: Vec<Vec2> = flight.mission().party.clone();
    flight.open_lid();
    flight.live(6.);
    assert_eq!(cats(&flight), [Iva, Tisha, Ember]);
    let party = flight.mission().party.clone();
    assert!(party[0].distance_to(home[0]) < 1., "Уголёк у печки");
    let lid = flight.mission().place(Lid).unwrap();
    assert!(party[1].distance_to(lid) < 20., "Ива у люка");
    let mission = flight.mission_mut();
    mission.found.extend([Wall, Rise, Bell]);
    mission.stage = 3;
    flight.live(0.5);
    assert!(!flight.mission().is_running());
    assert_eq!(cats(&flight), [Iva, Tisha, Ember]);
}
