//! Что делает клавиша E у рабочего места и у копилки. О том, как у них дела, рассказывает само ядро.
use mur_glitch_core::{
    catalog::Item,
    world::{work::Job, GameWorld},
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
    Some(match place.job {
        Job::Cart(_) if world.asks_sample(i) => "что возить",
        Job::Bench(_) if world.asks_sample(i) => "выбрать образец",
        Job::Bench(_) if world.samples(i, held) && place.is_ours() => "сделать образцом",
        Job::Cart(cart) if place.is_ours() && cart.only == held => "возить всё подряд",
        Job::Cart(_) if place.is_ours() => "возить только это",
        _ if place.worker.is_some() && place.is_ours() => "погладить",
        _ => "спросить",
    })
}
