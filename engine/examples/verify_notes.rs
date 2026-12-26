//! Сверка очереди уведомлений с tools/notes_reference.gd после каждого действия.
use mur_glitch_core::{godot::Variant, notes::Feed};

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл notes.bin");
    let bytes = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&bytes).expect("Не удалось разобрать эталон");
    let steps = data.as_array().expect("Ожидался список действий");
    assert!(!steps.is_empty(), "Пустой эталон уведомлений");
    let mut feed = Feed::default();
    let mut checked = 0;
    for (i, step) in steps.iter().enumerate() {
        let text = |key| step.get(key).and_then(Variant::as_str).unwrap();
        let op = text("op");
        let at = format!("Шаг {} ({op})", i + 1);
        match op {
            "clear" => feed.clear(),
            "notify" => feed.notify(text("text"), 80, 3),
            "replace" => {
                let result = feed.replace(text("old"), text("text"));
                assert_eq!(
                    step.get("result"),
                    Some(&Variant::Bool(result)),
                    "{at} — замена"
                );
            }
            "age" => {
                let dt = step.get("dt").and_then(Variant::as_float).unwrap();
                let Some(Variant::Bool(visible)) = step.get("feed") else {
                    panic!("{at} — нет признака видимости ленты")
                };
                let Some(Variant::Int(mask)) = step.get("on") else {
                    panic!("{at} — нет маски видимых строк")
                };
                feed.age(
                    dt,
                    *visible,
                    u16::try_from(*mask).expect("Маска не входит в u16"),
                );
            }
            _ => panic!("{at} — неизвестное действие"),
        }
        let featured = feed.featured().map_or(-1, |n| n as i64);
        assert_eq!(
            step.get("featured"),
            Some(&Variant::Int(featured)),
            "{at} — главное уведомление"
        );
        let notes = step.get("notes").and_then(Variant::as_array).unwrap();
        assert_eq!(feed.notes().len(), notes.len(), "{at} — длина очереди");
        for (j, (note, expected)) in feed.notes().iter().zip(notes).enumerate() {
            let at = format!("{at}, уведомление {j}");
            assert_eq!(
                Some(note.text.as_str()),
                expected.get("text").and_then(Variant::as_str),
                "{at} — текст"
            );
            for (key, value) in [
                ("ttl", note.ttl),
                ("need", note.need),
                ("show", note.show),
                ("wait", note.wait),
            ] {
                assert_eq!(
                    Some(value),
                    expected.get(key).and_then(Variant::as_float),
                    "{at} — {key}"
                );
            }
            assert_eq!(
                expected.get("fade"),
                Some(&Variant::Int(i64::from(note.fade()))),
                "{at} — fade"
            );
            checked += 1;
        }
    }
    assert!(checked > 0, "Во всех кадрах очередь пуста");
    println!(
        "Очередь Godot и Rust совпала. Действий {}, проверено уведомлений {checked}",
        steps.len()
    );
}
