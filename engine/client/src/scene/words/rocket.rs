//! Слова о складе, которых в игре нет: её доска обходится без второго нажатия.

/// Ценник нажали один раз.
pub(in crate::scene) fn parcel(name: &str, count: u32, price: u32) -> String {
    let fish = match (price % 10, price % 100) {
        (1, rest) if rest != 11 => "рыбку",
        (2..=4, rest) if !(12..=14).contains(&rest) => "рыбки",
        _ => "рыбок",
    };
    format!("Нажми ещё раз — придёт {name} ×{count} за {price} {fish}")
}
