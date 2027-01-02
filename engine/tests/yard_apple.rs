//! Пушок у Большого дерева. Игровая клавиша, сохранения и общая просьба для гостей.
use mur_glitch_core::{
    catalog::Item,
    inventory::Stack,
    paws::Hands,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{Deed, GameWorld, Guest, Input, Player, Purse, Reply, Sower, Tap},
    worldgen::Cell,
    yard,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn porch() -> GameWorld {
    let mut w = GameWorld::new(31337, Biome::Meadow, PLAYER);
    w.take_purse(
        Purse {
            fish: Some(10),
            ..Purse::default()
        },
        42,
    );
    w.hero.teleport(w.neighbour.pos.offset(12., 0.));
    w
}

fn press(w: &mut GameWorld) -> Option<Reply> {
    let mut input = Input::default();
    input.hands = Hands {
        at: w.neighbour.pos,
        ..Hands::default()
    };
    input.touch = true;
    w.play(input);
    let reply = w.reply;
    w.play(Input::default());
    reply
}

#[test]
fn the_first_apple_goes_to_the_neighbour_only_after_hello() {
    let mut w = porch();
    let seat = yard::home(w.land.camp);
    w.bag.slots[2] = Stack::new(Item::APPLE, 2);
    assert_eq!(w.neighbour_marker(), "!");
    assert_eq!(w.target(seat).unwrap().deed, Deed::Neighbour);
    assert_eq!(w.tap(w.neighbour.pos, false), Some(Tap::Use));
    assert_eq!(press(&mut w), Some(Reply::Neighbour));
    assert!(w.neighbour.say.contains("Я Пушок"));
    assert_eq!(w.neighbour_marker(), "?");
    assert_eq!(w.bag.count_of(Item::APPLE), 2);
    assert_eq!(press(&mut w), Some(Reply::Neighbour));
    assert!(w.neighbour.say.contains("Ням!"));
    assert_eq!(w.neighbour_marker(), "");
    assert_eq!(w.bag.count_of(Item::APPLE), 1);
    assert_eq!(w.purse.fish, Some(13));
    let bytes = w.snapshot();
    let mut peer = GameWorld::from_snapshot(&bytes).unwrap();
    assert_eq!(peer.neighbour, w.neighbour);
    assert_eq!(press(&mut w), None);
    assert_eq!(press(&mut peer), None);
    for _ in 0..180 {
        w.play(Input::default());
        peer.play(Input::default());
    }
    assert_eq!(press(&mut w), Some(Reply::Neighbour));
    assert_eq!(press(&mut peer), Some(Reply::Neighbour));
    assert!(w.neighbour.say.starts_with("В луже"));
    assert!(w.snapshot() == peer.snapshot());
}

#[test]
fn a_guest_can_finish_the_single_request_and_receives_the_reward() {
    let mut w = porch();
    assert_eq!(press(&mut w), Some(Reply::Neighbour));
    let guest = Guest {
        uid: 79,
        player: PLAYER,
        purse: Purse {
            fish: Some(4),
            ..Purse::default()
        },
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower {
            nick: "Лапа".into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    };
    assert_eq!(w.join(guest), 1);
    w.pass_turn(1);
    w.hero.teleport(w.neighbour.pos.offset(-12., 0.));
    w.bag.slots[2] = Stack::new(Item::APPLE, 1);
    assert_eq!(w.neighbour_marker(), "?");
    assert!(w.press_neighbour().unwrap().starts_with("Ням!"));
    assert_eq!(w.bag.count_of(Item::APPLE), 0);
    assert_eq!(w.purse.fish, Some(7));
    w.share_turn();
    assert_eq!(w.purse.fish, Some(10));
    assert_eq!(w.neighbour_state(), 2);
    assert_eq!(w.neighbour_marker(), "");
    assert!(w.press_neighbour().unwrap().starts_with("В луже"));
}

#[test]
fn talking_is_strictly_inside_the_radius_and_needs_the_yard() {
    let mut w = porch();
    let aim = Cell { x: -1, y: -1 };
    let porch = w.neighbour.pos;
    w.hero.teleport(porch.offset(46., 0.));
    let speaks = |w: &GameWorld| w.target(aim).is_some_and(|t| t.deed == Deed::Neighbour);
    assert!(!speaks(&w));
    w.hero.teleport(porch.offset(45.99, 0.));
    assert!(speaks(&w));
    w.land.has_yard = false;
    assert!(!speaks(&w));
    assert!(w.ask_neighbour().is_none());
    assert_eq!(w.neighbour_state(), 0);
}
