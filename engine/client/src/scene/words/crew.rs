//! Что делает клавиша E у рабочего места и у копилки. О том, как у них дела, рассказывает само ядро.
use mur_glitch_core::{
    catalog::{balance::FISH_MIN, Item},
    world::{
        work::{Cast, Job, Rod},
        GameWorld,
    },
};

pub(super) fn deed(world: &GameWorld, i: usize) -> Option<&'static str> {
    let held = world.bag.selected_stack().item;
    if let Some(pail) = world.pail(i) {
        return if !pail.is_ours() {
            None
        } else if held == Item::FISH_PAIL {
            (!pail.is_grown()).then_some("вложить копилку: зона шире")
        } else {
            (pail.room() > 0).then_some("положить рыбки")
        };
    }
    let place = world.workplace(i)?;
    if let Job::Rod(rod) = &place.job {
        if place.is_ours() {
            return rod_deed(rod, held, place.worker.is_some());
        }
    }
    Some(match place.job {
        Job::Stall(_) if world.handout_words(i).is_some() => "отдать",
        Job::Stall(_) => "спросить",
        Job::Cart(_) if world.asks_sample(i) => "что возить",
        Job::Bench(_) if world.asks_sample(i) => "выбрать образец",
        Job::Bench(_) if world.samples(i, held) && place.is_ours() => "сделать образцом",
        Job::Cart(cart) if place.is_ours() && cart.only == held => "возить всё подряд",
        Job::Cart(_) if place.is_ours() => "возить только это",
        _ if place.worker.is_some() && place.is_ours() => "погладить",
        _ => "спросить",
    })
}

/// Удочка: покормить рыбу, завести её в пустой воде, закинуть и тянуть. `None` — остаётся ждать.
fn rod_deed(rod: &Rod, held: Item, is_hired: bool) -> Option<&'static str> {
    match rod.cast {
        Cast::Waits(_) => None,
        Cast::Bites(_) => Some("тянуть"),
        Cast::Idle if rod.eats(held) => {
            let is_hungry = rod.fish > 0 && !rod.is_fed;
            is_hungry.then_some("покормить рыбу: вырастет быстрее")
        }
        Cast::Idle if rod.cap > 0 && rod.fish < 1 => Some("выпустить двух рыбок из копилки"),
        Cast::Idle if is_hired => Some("погладить"),
        Cast::Idle => (f64::from(rod.fish) >= FISH_MIN).then_some("закинуть удочку"),
    }
}
