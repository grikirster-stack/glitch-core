//! Склянки с крыльца Большого дерева. Формы и реплики по кадрам сверяет verify_yard_spell.
use mur_glitch_core::{
    catalog::{balance::NPC_SPELL_TIME, Form, Item},
    inventory::Stack,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{save, GameWorld, Input, Omen, Player, STEP},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn throw(w: &mut GameWorld, item: Item) {
    let at = w.neighbour.pos;
    assert!(w.is_cat_aimed(at));
    w.bag.selected = 0;
    w.bag.slots[0] = Stack::new(item, 1);
    let hands = Hands {
        at,
        place: true,
        ..Hands::default()
    };
    w.play(Input {
        hands,
        ..Input::default()
    });
    assert_eq!(w.bag.count_of(item), 0);
    assert_eq!(w.flasks.len(), 1);
}

fn land(w: &mut GameWorld) {
    let form = w.flasks[0].potion.unwrap();
    for _ in 0..60 {
        w.play(Input::default());
        if w.flasks.is_empty() {
            assert!(w.omens.iter().any(|o| matches!(
                *o, Omen::Shattered { at, potion: Some(p) } if p == form && w.is_cat_aimed(at)
            )));
            assert_eq!(w.hero.shape.body, None);
            assert_eq!(w.neighbour.spell.unwrap().left, NPC_SPELL_TIME - STEP);
            return;
        }
    }
    panic!("Склянка не долетела до Пушка");
}

fn mouse_on_porch() -> GameWorld {
    let mut w = GameWorld::new(31337, Biome::Meadow, PLAYER);
    w.hero.teleport(w.neighbour.pos.offset(-32., 0.));
    throw(&mut w, Item::FLASK_MOUSE);
    assert!(w.neighbour.spell.is_none());
    land(&mut w);
    let spell = w.neighbour.spell.unwrap();
    assert_eq!((spell.body, spell.head), (Form::Mouse, None));
    assert!(w.neighbour.say.contains("мышка"));
    w
}

#[test]
fn snapshot_keeps_the_spell_and_flying_flask_but_save_keeps_only_the_request() {
    let mut w = mouse_on_porch();
    for _ in 0..30 {
        w.play(Input::default());
    }
    let left = w.neighbour.spell.unwrap().left;
    throw(&mut w, Item::FLASK_ICE);
    let mut peer = GameWorld::from_snapshot(&w.snapshot()).unwrap();
    assert_eq!(peer.neighbour, w.neighbour);
    assert_eq!(peer.flasks, w.flasks);
    land(&mut w);
    land(&mut peer);
    let mixed = w.neighbour.spell.unwrap();
    let halves = [mixed.body, mixed.head.unwrap()];
    assert!(halves.contains(&Form::Mouse) && halves.contains(&Form::Penguin));
    assert!(mixed.left > left);
    assert!(w.snapshot() == peer.snapshot());

    // Знакомство доступно и под чарами. Просьба и яблоко останутся после перезапуска.
    w.bag.slots[2] = Stack::new(Item::APPLE, 1);
    assert!(w.press_neighbour().unwrap().contains("Я Пушок"));
    assert_eq!(w.neighbour.spell, Some(mixed));
    let file = save::encode(&w.save());
    let loaded = GameWorld::open(save::decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(loaded.neighbour_state(), 1);
    assert_eq!(loaded.neighbour_marker(), "?");
    assert!(loaded.neighbour.spell.is_none());
    assert_eq!(loaded.neighbour.say_t, 0.);
    assert_eq!(loaded.bag.count_of(Item::FLASK_ICE), 0);
}

#[test]
fn spell_runs_out_even_when_the_tree_is_gone_but_only_visible_cats_announce_it() {
    let mut w = mouse_on_porch();
    let mut hidden = GameWorld::from_snapshot(&w.snapshot()).unwrap();
    hidden.land.has_yard = false;
    let at = w.neighbour.pos;
    assert!(!hidden.is_cat_aimed(at));
    assert_eq!(hidden.bewitch(at, Form::Penguin, 2), 0);
    let words = hidden.neighbour.say.clone();
    let time = hidden.neighbour.say_t;
    let puff = Omen::Puff { at };

    // Первый шаг уже прошёл при попадании. До последнего двигаем только Пушка.
    for _ in 2..(NPC_SPELL_TIME / STEP).round() as usize {
        w.move_neighbour();
        hidden.move_neighbour();
    }
    assert_eq!(w.neighbour.spell, hidden.neighbour.spell);
    assert!((w.neighbour.spell.unwrap().left - STEP).abs() < 1e-10);
    assert_eq!(w.neighbour.say_t, 0.);
    let mut puffs = 0;
    for _ in 0..3 {
        w.play(Input::default());
        hidden.play(Input::default());
        puffs += w.omens.iter().filter(|&&o| o == puff).count();
        assert!(!hidden.omens.contains(&puff));
    }
    assert!(w.neighbour.spell.is_none() && hidden.neighbour.spell.is_none());
    assert_eq!(puffs, 1);
    assert!(w.neighbour.say_t > 0. && w.neighbour.say != words);
    assert_eq!(hidden.neighbour.say_t, time);
    hidden.land.has_yard = true;
    hidden.play(Input::default());
    assert!(hidden.is_cat_aimed(at));
    assert_eq!(hidden.neighbour.say, words);
    assert!(!hidden.omens.contains(&puff));
}

#[test]
fn the_apple_reply_reaches_the_player_even_when_the_spell_ends_in_the_same_step() {
    let mut w = mouse_on_porch();
    w.bag.slots[2] = Stack::new(Item::APPLE, 1);
    assert!(w.press_neighbour().unwrap().contains("Я Пушок"));
    w.neighbour.spell.as_mut().unwrap().left = STEP / 2.;
    w.play(Input {
        hands: Hands {
            at: w.neighbour.pos,
            ..Hands::default()
        },
        touch: true,
        ..Input::default()
    });
    assert!(w.neighbour.spell.is_none());
    assert_eq!(w.neighbour_state(), 2);
    assert!(!w.neighbour.say.contains("Ням!"));
    assert_eq!(
        w.said
            .iter()
            .filter(|s| s.contains("Ням!") && s.contains("Мурград"))
            .count(),
        1
    );
}
