//! Палец на рисунке станции: до чего на нём можно дотронуться и что из этого выходит.
use mur_glitch_core::{
    campaign::{
        chart::{self, Ground, Walk},
        crossing::{self, Bridge},
        device::CALL,
        poke, scope, Device, Dial, Hands,
    },
    math::Vec2,
    worldgen::Cell,
};
use std::collections::BTreeSet;

/// Рамки рисунка в окне на телефоне и под мышью: слов над ними бывает больше и меньше.
const FRAMES: [(f64, f64); 4] = [(304., 252.), (304., 196.), (264., 246.), (264., 180.)];
const DEVICES: [Device; 16] = [
    Device::Bearing,
    Device::Trail,
    Device::Stow,
    Device::Scope,
    Device::Beam,
    Device::BeamShort,
    Device::BeamReturn,
    Device::Deck,
    Device::DeckFar,
    Device::Tunnel,
    Device::TunnelFar,
    Device::Glass,
    Device::Order,
    Device::Kit,
    Device::Probe,
    Device::Guard,
];

/// Точки рисунка через каждые четыре: чаще палец не промахнётся.
fn points((wide, tall): (f64, f64)) -> impl Iterator<Item = Vec2> {
    let steps = |size: f64| (size / 4.) as i32;
    let at = |i: i32| f64::from(i) * 4. + 1.;
    (0..steps(tall)).flat_map(move |y| (0..steps(wide)).map(move |x| Vec2::new(at(x), at(y))))
}

fn presses(device: Device, dial: &Dial, (wide, tall): (f64, f64), at: Vec2) -> Vec<usize> {
    poke::presses(device, &dial.hands, Vec2::new(wide, tall), at)
}

/// Тронуть эту точку. `true` — дело сделано.
fn touch(device: Device, dial: &mut Dial, frame: (f64, f64), at: Vec2) -> bool {
    let ways = presses(device, dial, frame, at);
    ways.into_iter()
        .fold(false, |_, button| dial.press(device, button))
}

fn walk(device: Device, dial: &Dial) -> Walk {
    match &dial.hands {
        Hands::Walk(walk) => walk.clone(),
        _ => chart::initial(device),
    }
}

fn cells(device: Device) -> Vec<Cell> {
    let (wide, tall) = chart::size(device);
    let all = (0..tall).flat_map(|y| (0..wide).map(move |x| Cell { x, y }));
    all.filter(|&cell| chart::ground(device, cell) != Ground::Wall)
        .collect()
}

/// Рисунок нажимает только те кнопки, что у прибора есть, и на нём есть что трогать.
#[test]
fn a_picture_presses_the_buttons_beside_it() {
    for device in DEVICES {
        for frame in FRAMES {
            let dial = Dial::default();
            let known = points(frame).flat_map(|at| presses(device, &dial, frame, at));
            let known: BTreeSet<usize> = known.collect();
            let count = device.options().len();
            assert!(!known.is_empty(), "{device:?}: трогать нечего");
            assert!(known.iter().all(|&button| button < count), "{device:?}");
        }
    }
    // Сигнал слушают глазами, а в разговоре трогать нечего. Где кнопка одна, там она — весь рисунок.
    let whole = |device: Device, ways: &[usize]| {
        let dial = Dial::default();
        points(FRAMES[0]).all(|at| presses(device, &dial, FRAMES[0], at) == ways)
    };
    for device in [Device::Observe, Device::Signal, Device::Cat, Device::Crew] {
        assert!(whole(device, &[]), "{device:?}");
    }
    for device in [Device::Read, Device::Shutter, Device::Load, Device::Sled] {
        assert!(whole(device, &[0]), "{device:?}");
    }
    assert_eq!(CALL.len(), 3);
}

/// Кружок идёт к клетке под пальцем, куда бы ни показали, и сквозь стены не ходит.
#[test]
fn the_walker_goes_where_the_finger_points() {
    for device in [Device::Bearing, Device::Trail] {
        for frame in FRAMES {
            let mut reached = Vec::new();
            for at in points(frame) {
                let mut dial = Dial::default();
                let start = walk(device, &dial).at;
                let way = presses(device, &dial, frame, at);
                assert!(!touch(device, &mut dial, frame, at));
                let here = walk(device, &dial).at;
                if way == [4] {
                    // Показал на себя — посмотрел отсюда.
                    assert!(here == start && !dial.note.is_empty());
                } else if !way.is_empty() {
                    assert!(here != start && dial.note.is_empty());
                    assert_eq!(presses(device, &dial, frame, at), [4]);
                }
                if !reached.contains(&here) {
                    reached.push(here);
                }
            }
            assert!(cells(device).iter().all(|cell| reached.contains(cell)));
            assert_eq!(reached.len(), cells(device).len(), "{device:?} {frame:?}");
        }
    }
}

/// Карту проходят одним пальцем: флажок А, флажок Б, колечко.
#[test]
fn the_map_is_solved_by_pointing_alone() {
    let frame = FRAMES[0];
    for device in [Device::Bearing, Device::Trail] {
        let mut dial = Dial::default();
        let mut is_done = false;
        for flag in 0..3 {
            let is_goal = |cell: &Cell| match flag {
                2 => (0..2).all(|flag| chart::is_sighted(device, flag, *cell)),
                flag => chart::ground(device, *cell) == Ground::Flag(flag),
            };
            let goal = cells(device).into_iter().find(is_goal).unwrap();
            let arrives = |at: &Vec2| {
                let mut dial = dial.clone();
                touch(device, &mut dial, frame, *at);
                walk(device, &dial).at == goal
            };
            let at = points(frame).find(arrives).unwrap();
            touch(device, &mut dial, frame, at);
            is_done = touch(device, &mut dial, frame, at);
        }
        assert!(is_done, "{device:?}");
    }
}

/// Тележка объезжает ящики, а ящик рядом с ней толкает.
#[test]
fn the_cart_goes_round_boxes_and_pushes_the_one_beside_it() {
    let (device, frame) = (Device::Stow, FRAMES[0]);
    let boxes = chart::initial(device).boxes;
    for at in points(frame) {
        let mut dial = Dial::default();
        touch(device, &mut dial, frame, at);
        assert_eq!(walk(device, &dial).boxes, boxes, "далеко до ящиков");
    }
    // Встать справа от ящика и показать на него.
    let place = |wanted: Cell, dial: &Dial| {
        let arrives = |at: &Vec2| {
            let mut dial = dial.clone();
            touch(device, &mut dial, frame, *at);
            walk(device, &dial).at == wanted
        };
        points(frame).find(arrives).unwrap()
    };
    let mut dial = Dial::default();
    let own = boxes[1];
    let beside = Cell {
        x: own.x + 1,
        ..own
    };
    let at = place(beside, &dial);
    touch(device, &mut dial, frame, at);
    let at = place(own, &dial);
    assert_eq!(presses(device, &dial, frame, at).len(), 1);
    touch(device, &mut dial, frame, at);
    let pushed = Cell {
        x: own.x - 1,
        ..own
    };
    assert!(walk(device, &dial).boxes.contains(&pushed));
}

/// В телескопе показывают на дом — и он в кружке. Показали ещё раз — видно ближе.
#[test]
fn the_telescope_turns_to_the_house_under_the_finger() {
    for frame in FRAMES {
        let mut found = Vec::new();
        for at in points(frame) {
            let mut dial = Dial::default();
            touch(Device::Scope, &mut dial, frame, at);
            found.push(scope::sight(&dial.hands).at);
        }
        for house in scope::SIGHTS {
            assert!(found.contains(&house), "{frame:?} {house:?}");
        }
        let mut dial = Dial::default();
        let middle = Vec2::new(frame.0 / 2., frame.1 / 2.);
        for zoom in [1, 2, 2] {
            touch(Device::Scope, &mut dial, frame, middle);
            assert_eq!(scope::sight(&dial.hands).zoom, zoom);
        }
    }
}

/// Уголок крутится под пальцем, а кольцо проверяет луч. Соседние уголки не путаются.
#[test]
fn a_corner_turns_under_the_finger_and_the_ring_checks_the_beam() {
    for device in [Device::Beam, Device::BeamShort, Device::BeamReturn] {
        for frame in FRAMES {
            let dial = Dial::default();
            let all = points(frame).map(|at| presses(device, &dial, frame, at));
            let known: BTreeSet<Vec<usize>> = all.collect();
            let wanted = (0..5).map(|button| vec![button]).chain([Vec::new()]);
            assert_eq!(known, wanted.collect(), "{device:?} {frame:?}");
        }
    }
}

/// Опора встаёт на столбик под пальцем, а балки меняются местами.
#[test]
fn a_prop_stands_on_the_post_under_the_finger() {
    for device in [Device::Deck, Device::DeckFar] {
        for frame in FRAMES {
            let mut stood = Vec::new();
            for at in points(frame) {
                let mut dial = Dial::default();
                assert!(!touch(device, &mut dial, frame, at));
                stood.push(crossing::bridge(&dial.hands));
                // Показали туда же ещё раз — опора уже стоит, а балки вернулись.
                touch(device, &mut dial, frame, at);
                let again = crossing::bridge(&dial.hands);
                let now = stood[stood.len() - 1];
                assert!(again == now || now.swapped && again == Bridge::default());
            }
            for post in 0..4 {
                let is_left = |bridge: &Bridge| (bridge.left, bridge.right) == (post, 0);
                let is_right = |bridge: &Bridge| (bridge.left, bridge.right) == (0, post);
                assert!(stood.iter().any(is_left) && stood.iter().any(is_right));
            }
            assert!(stood.iter().any(|bridge| bridge.swapped));
        }
    }
}

/// В тёмном ходе фонарь встаёт там, куда показали, и там же его убирают.
#[test]
fn a_lamp_appears_under_the_finger() {
    for device in [Device::Tunnel, Device::TunnelFar] {
        for frame in FRAMES {
            let mut lit = BTreeSet::new();
            for at in points(frame) {
                let mut dial = Dial::default();
                touch(device, &mut dial, frame, at);
                let lamps = crossing::tunnel(&dial.hands).lamps;
                lit.extend(lamps.iter().copied());
                touch(device, &mut dial, frame, at);
                assert!(crossing::tunnel(&dial.hands).lamps.is_empty());
            }
            let places = 1..crossing::lane(device).len() - 1;
            assert_eq!(lit, places.collect(), "{device:?} {frame:?}");
        }
    }
}

/// Посылка, листок, набор и лампа отвечают каждая своей кнопкой.
#[test]
fn each_thing_in_a_row_presses_its_own_button() {
    for (device, count) in [
        (Device::Glass, 3),
        (Device::Order, 3),
        (Device::Kit, 2),
        (Device::Probe, 3),
        (Device::Guard, 3),
    ] {
        for frame in FRAMES {
            let dial = Dial::default();
            let all = points(frame).map(|at| (at.x() as i32, presses(device, &dial, frame, at)));
            let mut hits: Vec<(i32, usize)> = all
                .filter_map(|(x, ways)| Some((x, *ways.first()?)))
                .collect();
            hits.sort_unstable();
            let order: Vec<usize> = hits.iter().map(|&(_, button)| button).collect();
            assert!(order.is_sorted(), "{device:?}: слева направо");
            let known: BTreeSet<usize> = order.into_iter().collect();
            assert_eq!(known, (0..count).collect(), "{device:?} {frame:?}");
        }
    }
}
