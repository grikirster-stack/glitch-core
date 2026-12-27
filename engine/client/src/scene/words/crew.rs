//! Что делает клавиша E у рабочего места, у копилки и у почты. О том, как у них дела, и о норах с
//! кормушками рассказывает само ядро.
use mur_glitch_core::{
    catalog::{balance::FISH_MIN, Item},
    world::{
        work::{words::fishes, Cast, Job, Rod},
        GameWorld,
    },
};

/// Как дела у места, копилки или почты. Что отдадут и заберут, назовёт сама клавиша.
pub(super) fn status(world: &GameWorld, i: usize) -> Option<String> {
    if let Some(order) = world.handout_words(i) {
        return Some(format!("Просят: {order}"));
    }
    if let Some(pad) = world.mail_pad(i).filter(|pad| pad.has_fish(world.uid)) {
        return Some(format!("В почтовом ящике {}", fishes(pad.till)));
    }
    let hint = world.place_hint(i).or_else(|| world.pail_hint(i));
    hint.or_else(|| world.pad_hint(i))
        .or_else(|| world.pet_status(i))
}

pub(super) fn deed(world: &GameWorld, i: usize) -> Option<&'static str> {
    let held = world.bag.selected_stack().item;
    if let Some(pail) = world.pail(i) {
        return if !pail.is_ours(world.uid) {
            None
        } else if held == Item::FISH_PAIL {
            (!pail.is_grown()).then_some("вложить копилку: зона шире")
        } else {
            (pail.room() > 0).then_some("положить рыбки")
        };
    }
    if let Some(pad) = world.mail_pad(i) {
        return Some(if pad.has_fish(world.uid) {
            "забрать рыбок"
        } else {
            "спросить"
        });
    }
    let place = world.workplace(i)?;
    if let Job::Rod(rod) = &place.job {
        if place.is_ours(world.uid) {
            return rod_deed(rod, held, place.worker.is_some());
        }
    }
    Some(match place.job {
        Job::Stall(_) if world.handout_words(i).is_some() => "отдать",
        Job::Stall(_) => "спросить",
        Job::Cart(_) if world.asks_sample(i) => "что возить",
        Job::Bench(_) if world.asks_sample(i) => "выбрать образец",
        Job::Bench(_) if world.samples(i, held) && place.is_ours(world.uid) => "сделать образцом",
        Job::Cart(cart) if place.is_ours(world.uid) && cart.only == held => "возить всё подряд",
        Job::Cart(_) if place.is_ours(world.uid) => "возить только это",
        _ if place.worker.is_some() && place.is_ours(world.uid) => "погладить",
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
