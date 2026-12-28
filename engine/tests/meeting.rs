//! Общей остаётся только посадка: повтор запроса, поздний вход и повреждённый цвет в старом файле.
use mur_glitch_core::{
    echo::song::{Shape, Song, SCALE},
    godot::Variant,
    telescope::meeting::{Action, Meeting},
    world::STEP,
};

fn full_song() -> Song {
    let mut s = Song::default();
    (s.color, s.awake, s.beats) = (SCALE[0], true, 2);
    for i in 1..7 {
        let shape = Shape::ALL[i];
        s.remember(shape);
        assert!(s.learn(shape, SCALE[i], &[SCALE[i], s.color, SCALE[i]]));
    }
    s
}

fn advance(visit: &mut Meeting, song: &Song, n: usize) {
    let mut sounds = Vec::new();
    for _ in 0..n {
        visit.tick(STEP, song, true, &mut sounds);
        sounds.clear();
    }
}

#[test]
fn a_guest_waits_for_the_world_and_does_not_replant_a_friends_flower() {
    let mut song = full_song();
    let mut guest = Meeting::new(&song, true, true, false);
    advance(&mut guest, &song, 24);
    guest.walk(Some(4), &song);
    advance(&mut guest, &song, 120);
    assert_eq!(guest.act(&song), None);
    advance(&mut guest, &song, 120);
    assert_eq!(guest.act(&song), Some(SCALE[4]));
    assert_eq!(guest.act(&song), None);
    assert_eq!(song.gift, 0);
    guest.sown(&song); // отказ: можно спросить ещё раз
    assert_eq!(guest.action(&song), Some(Action::Plant));
    assert_eq!(guest.act(&song), Some(SCALE[4]));
    assert!(song.plant(SCALE[5])); // ход другого игрока пришёл первым
    assert!(!song.plant(SCALE[4]));
    guest.sown(&song);
    advance(&mut guest, &song, 720);
    assert_eq!(guest.mask(&song), SCALE[5]);
    assert_eq!(guest.bloom, 1.);
    assert!(guest.heard);
    for already_heard in [false, true] {
        let mut visitor = Meeting::new(&song, true, true, already_heard);
        advance(&mut visitor, &song, 720);
        assert_eq!(
            visitor.heard, !already_heard,
            "друг слышит последние слова один раз"
        );
        assert_eq!(visitor.action(&song), Some(Action::Duet));
    }
}

#[test]
fn a_saved_gift_is_an_integer_colour_not_a_truthy_value() {
    let song = full_song();
    let orig = song.save(0, false).unwrap();
    for wrong in [
        Variant::Nil,
        Variant::Bool(true),
        Variant::Float(3.),
        Variant::String("3".into()),
        Variant::Int(-1),
        Variant::Int(257),
    ] {
        let mut tree = orig.clone();
        tree.set("gift", wrong);
        let found = Song::read(Some(&tree), true);
        assert_eq!(found.gift, 0);
        assert_eq!(found.words, song.words);
    }
    for mask in SCALE {
        let mut tree = orig.clone();
        tree.set("gift", mask);
        assert_eq!(Song::read(Some(&tree), true).gift, mask);
    }
}
