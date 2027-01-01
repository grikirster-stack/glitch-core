//! Новый мир котёнка во вселенной: туда летит тот, кто сел в котолёт, а остальные играют где играли
//! (docs/adr/0039-answer-me.md, глава 5, «Свой сад»). Что там делают, проверяет `cradle.rs`.
use super::{stars::whole_song, *};
use mur_glitch_core::{
    cradle::{cube, toy},
    world::Host,
};

const TIM: i64 = 14;

/// Мурград вселенной, где в новом мире уже растёт семечко.
fn garden() -> GameWorld {
    let mut home = town();
    home.knock.stage = KnockStage::Done;
    home.echo.song = whole_song();
    home
}

/// Подойти к одному из семёрки и нажать E.
fn meet(world: &mut GameWorld, uid: i64, seat: u8) {
    let at = world.host_place(Host::Seat(seat)).offset(0., -11.);
    as_cat(world, uid, |world| world.hero.teleport(at));
    let who = world.seat_of(uid).unwrap();
    turn(world, Vec::new(), &[who]);
    turn(world, Vec::new(), &[]);
}

fn cubes(world: &mut GameWorld, uid: i64) -> u32 {
    as_cat(world, uid, |world| {
        (0..7).map(|seat| world.bag.count_of(toy(seat))).sum()
    })
}

#[test]
fn a_rider_visits_the_new_world_while_the_others_stay() {
    let mut home = garden();
    assert!(home.can_fly(Port::Cradle));
    load(&mut home, Port::Cradle);
    let said = launch(&mut home, MURA);
    let start = "Рейс в новый мир! Кто в кабине — летит. 10… 9… 8…";
    assert!(said.contains(&start.to_owned()), "{said:?}");
    let (to, mura) = home.traveler(MURA).expect("она летит");
    assert_eq!((to, mura.from), (Port::Cradle, HOME));
    turn(&mut home, vec![Crossing::Part(MURA)], &[]);
    live(&mut home, 4.);

    let mut far = home.open_land(to, None).unwrap();
    assert!(far.is_cradle() && far.is_served() && far.is_universe);
    assert_eq!(
        far.voyage.visited, home.voyage.visited,
        "новый мир — не край"
    );
    turn(&mut far, vec![Crossing::Land(mura.into())], &[]);
    let rocket = far.voyage.rocket.as_ref().unwrap();
    assert_eq!((rocket.fuel, rocket.hold), (1., Some(HOME)));
    assert!(as_cat(&mut far, MURA, |world| world.traits.world_fall_damage) == 0.);

    // Пришёл и Тим. Кубики у каждого свои, а место они называют вдвоём.
    let guests = vec![join(&far, TIM, "Тим")];
    turn(&mut far, guests, &[]);
    for uid in [MURA, TIM] {
        meet(&mut far, uid, 5);
        let speech = far.cradle.as_ref().unwrap().speech();
        assert_eq!(cubes(&mut far, uid), 1, "{uid}: {speech:?}");
    }
    let places = far.cradle.as_ref().unwrap().places();
    let i = places
        .iter()
        .position(|place| place.notes.is_empty())
        .unwrap();
    let slots = far.land.isles[i].slots();
    for slot in &slots[..2] {
        far.set_tile(slot.x, slot.y, cube(SCALE[5]).0);
    }
    let said = live(&mut far, 1.5);
    let grows = said.iter().filter(|line| line.starts_with("Имя прочитано"));
    assert_eq!(grows.count(), 2, "слышат оба: {said:?}");

    // Тим вышел прямо здесь: кубик остался, а Тима мир помнит.
    turn(&mut far, vec![Crossing::Part(TIM)], &[]);
    let file = encode(&far.save());
    let mut again = home.open_land(Port::Cradle, Some(&file)).unwrap();
    assert!(again.residents().contains(&TIM));
    let guests = vec![join(&again, TIM, "Тим")];
    turn(&mut again, guests, &[]);
    assert_eq!(cubes(&mut again, TIM), 0);
    assert_eq!(again.cradle.unwrap().places()[i].notes, [SCALE[5]; 2]);

    // Мура летит домой, и кубик тоже остаётся. А что в новом мире уже бывали, знает теперь и дом.
    launch(&mut far, MURA);
    let (to, mura) = far.traveler(MURA).unwrap();
    assert_eq!((to, mura.from), (HOME, Port::Cradle));
    turn(&mut far, vec![Crossing::Part(MURA)], &[]);
    let said = turn(&mut home, vec![Crossing::Land(mura.into())], &[]);
    assert_eq!(said[0], ["Мура прилетает из нового мира!"]);
    assert_eq!(cubes(&mut home, MURA), 0);
    assert!(!home.echo.song.visited);
    home.share_common(&far.common());
    assert!(home.echo.song.visited);
}
