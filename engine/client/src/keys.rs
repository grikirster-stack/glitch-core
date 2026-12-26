//! Подписи клавиш. Слова игры написаны для клавиатуры и мыши, а игрок видит то, что у него под
//! лапами: играет геймпадом — его кнопки (`GamePad.relabel`).
use crate::screen::Device;

/// Кнопка геймпада вместо этой клавиши. У остальных клавиш кнопки нет, их подпись остаётся.
fn button(key: &str) -> Option<&'static str> {
    Some(match key {
        "E" => "X",
        "X" => "R3",
        "Q" => "B",
        "W" => "↑",
        "S" => "↓",
        "A" => "←",
        "D" => "→",
        "M" => "Start",
        "пробел" | "Пробел" | "Enter" => "A",
        "ЛКМ" => "RT",
        "ПКМ" => "LT",
        "Shift+ЛКМ" => "Y",
        _ => return None,
    })
}

/// Клавиша, как её назвать на этом устройстве.
pub(crate) fn label(key: &'static str, device: Device) -> &'static str {
    match device {
        Device::Gamepad => button(key).unwrap_or(key),
        Device::Touch | Device::Keys => key,
    }
}

/// Строка с подписями этого устройства. Латинские E, X или Q в русских словах — всегда клавиши.
pub(crate) fn relabel(words: &str, device: Device) -> String {
    if device != Device::Gamepad {
        return words.to_owned();
    }
    let mut line = String::new();
    let mut rest = words;
    while !rest.is_empty() {
        let is_key = |ch: char| ch.is_alphanumeric() || ch == '+';
        let skipped = rest.find(is_key).unwrap_or(rest.len());
        line.push_str(&rest[..skipped]);
        rest = &rest[skipped..];
        let word = rest.find(|ch| !is_key(ch)).unwrap_or(rest.len());
        line.push_str(button(&rest[..word]).unwrap_or(&rest[..word]));
        rest = &rest[word..];
    }
    line
}

#[test]
fn a_gamepad_reads_its_own_buttons_and_nothing_else_changes() {
    let words = "Сундук. E - открыть, X - забрать";
    assert_eq!(relabel(words, Device::Keys), words);
    assert_eq!(
        relabel(words, Device::Gamepad),
        "Сундук. X - открыть, R3 - забрать"
    );
    assert_eq!(
        relabel(
            "W и S - лезть по лиане, пробел - спрыгнуть",
            Device::Gamepad
        ),
        "↑ и ↓ - лезть по лиане, A - спрыгнуть"
    );
    assert_eq!(
        relabel(
            "Shift+ЛКМ - переложить. ПКМ - одну. Сигнал ×2",
            Device::Gamepad
        ),
        "Y - переложить. LT - одну. Сигнал ×2"
    );
}
