//! Слова канатки. Смысл — из scripts/machines/pylon.gd и scripts/world/cableway.gd.
use mur_glitch_core::{
    catalog::{balance::CABLE_RANGE, Item},
    world::{GameWorld, Lift, Snag},
    worldgen::Cell,
};

/// Что вышло у котика. `rides` — он в гондоле.
pub(in crate::scene) fn lift(lift: Lift, rides: bool) -> String {
    let range = CABLE_RANGE as i32;
    let words = match lift {
        Lift::Boarded => "Едет до конца каната, встаёт у площадок",
        Lift::Moving if rides => "Гондола едет, выйти можно у опоры",
        Lift::Moving => "Гондола едет, подожди её у опоры",
        Lift::Called => "Гондола едет к этой опоре",
        Lift::Bare => "К опоре не идёт канат. Возьми трос в лапу и нажми E",
        Lift::Empty => "На этом канате нет гондолы: повесь её у опоры",
        Lift::Roped(cells, true) => return format!("Канат натянут, клеток: {cells}"),
        Lift::Roped(cells, false) => {
            return format!("Канат натянут, клеток: {cells}. Теперь повесь у опоры гондолу");
        }
        Lift::Loose(None) => {
            return format!("Опора одна: поставь вторую не дальше {range} клеток");
        }
        Lift::Loose(Some(Snag::Tied)) => "Эти опоры уже связаны",
        Lift::Loose(Some(Snag::Full)) => "К опоре уже идут два каната",
        Lift::Loose(Some(Snag::Looped)) => "Опоры уже на одном канате",
        Lift::Loose(Some(Snag::Far)) => return format!("Далеко: канат - до {range} клеток"),
        Lift::Loose(Some(Snag::Blocked)) => "Гондоле не пройти: под канатом земля или стена",
        Lift::NoRope => "Опора рядом есть! С тросом в лапе E натянет канат",
        Lift::Hung(false) => "Гондола на канате! Садись и поезжай",
        Lift::Hung(true) => "Гондола на канате! Она возит и груз - в ящик заказа у опоры",
        Lift::Boxed => "Ящик заказа у опоры: гондола привезёт заказанное с других станций",
        Lift::NoPylon => "Гондолу вешают у опоры с канатом",
        Lift::Far => "Далеко",
        Lift::Taken => "На этом канате уже есть гондола",
        Lift::Ridden => "В гондоле кто-то едет",
    };
    words.into()
}

/// Чего не хватает этой опоре.
pub(super) fn status(world: &GameWorld, pylon: Cell) -> Option<String> {
    let cable = &world.cable;
    if cable.tied(pylon).is_empty() {
        return Some("Опора без каната".into());
    }
    let Some(cabin) = cable.cabin_on_line(pylon) else {
        return Some("Канат готов: повесь у опоры гондолу".into());
    };
    let cargo = world.cargo_brief(cabin);
    let cargo = cargo.map(|cargo| format!("Груз: {cargo}"));
    let runs = world.is_automatic(cabin);
    cargo.or_else(|| runs.then(|| "Луч в опоре: гондола ходит сама".into()))
}

/// Что сделает E у опоры.
pub(super) fn deed(world: &GameWorld, pylon: Cell) -> Option<&'static str> {
    if world.bag.selected_stack().item == Item::CABLE {
        return Some("натянуть канат");
    }
    let cabin = world.cable.cabin_on_line(pylon)?;
    Some(if cabin.stands_at(pylon) {
        "сесть в гондолу"
    } else {
        "позвать гондолу"
    })
}
