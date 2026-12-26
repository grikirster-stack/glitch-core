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
        Lift::Hung => "Гондола на канате! Садись и поезжай",
        Lift::NoPylon => "Гондолу вешают у опоры с канатом",
        Lift::Far => "Далеко",
        Lift::Taken => "На этом канате уже есть гондола",
    };
    words.into()
}

/// Чего не хватает этой опоре.
pub(super) fn status(world: &GameWorld, pylon: Cell) -> Option<String> {
    let cable = &world.cable;
    let is_ready = cable.cabin_on_line(pylon);
    Some(match is_ready {
        _ if cable.tied(pylon).is_empty() => "Опора без каната".into(),
        None => "Канат готов: повесь у опоры гондолу".into(),
        Some(cabin) if world.is_automatic(cabin) => "Луч в опоре: гондола ходит сама".into(),
        Some(_) => return None,
    })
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
