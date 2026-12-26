//! Слова о котолёте, которых в игре нет: у неё на их месте карточка «Сейчас».
use mur_glitch_core::world::GameWorld;

/// Ценник нажали один раз.
pub(in crate::scene) fn parcel(name: &str, count: u32, price: u32) -> String {
    let fish = match (price % 10, price % 100) {
        (1, rest) if rest != 11 => "рыбку",
        (2..=4, rest) if !(12..=14).contains(&rest) => "рыбки",
        _ => "рыбок",
    };
    format!("Нажми ещё раз — придёт {name} ×{count} за {price} {fish}")
}

/// Заправка встала, потому что у ядра не хватает дуг, а прогонять некого.
pub(in crate::scene) fn dark(world: &GameWorld) -> [String; 2] {
    let siege = &world.voyage.siege;
    let detail = if siege.core {
        super::rainbow::status(world)
    } else {
        "поставь Радужное ядро рядом с котолётом".into()
    };
    let (have, need) = (siege.arcs, siege.need);
    [format!("Заправка на паузе: дуг {have} из {need}"), detail]
}
