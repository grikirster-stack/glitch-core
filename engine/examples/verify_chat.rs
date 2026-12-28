//! Сверка чата с tools/chat_reference.gd: что фильтр оставил от каждого сообщения и что решил о каждом мир.
use mur_glitch_core::{
    chat::{
        clean, clean_digits, digits_in, is_name, purr, Line, Mode, Talker, Words, LONGEST, PHRASES,
    },
    godot::Variant,
};

fn list<'a>(data: &'a Variant, key: &str) -> &'a [Variant] {
    data.get(key)
        .and_then(Variant::as_array)
        .expect("нет раздела")
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл chat.bin");
    let bytes = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&bytes).expect("Не удалось разобрать эталон");
    let phrases: Vec<_> = list(&data, "phrases")
        .iter()
        .filter_map(Variant::as_str)
        .collect();
    assert_eq!(phrases, PHRASES, "готовые фразы");

    let lines = list(&data, "lines");
    let mut replaced = 0;
    for answer in lines {
        let answer = answer.as_array().unwrap();
        let text = |i: usize| answer[i].as_str().unwrap();
        let count = |i: usize| answer[i].as_int().unwrap() as usize;
        let line = text(0);
        let filtered = clean(line, LONGEST);
        assert_eq!(
            (filtered.text.as_str(), filtered.hits),
            (text(1), count(2)),
            "{line:?}"
        );
        assert_eq!(
            Variant::Bool(filtered.is_private),
            answer[3],
            "{line:?}, личное"
        );
        assert_eq!(clean(line, 48).text, text(4), "{line:?}, название");
        assert_eq!(Variant::Bool(is_name(line)), answer[5], "{line:?}, имя");
        assert_eq!(purr(line), text(6), "{line:?}, мурчание");
        assert_eq!(digits_in(line), count(7), "{line:?}, цифры");
        let hidden = clean_digits(line);
        assert_eq!(
            (hidden.text.as_str(), hidden.hits),
            (text(8), count(9)),
            "{line:?}, числа"
        );
        replaced += usize::from(filtered.hits > 0);
    }

    let signs = list(&data, "signs");
    for sign in signs {
        let [word, text] = sign.as_array().unwrap() else {
            panic!("знак не из двух частей");
        };
        let word = word.as_str().unwrap();
        let filtered = clean(word, LONGEST).text;
        assert_eq!(Some(filtered.as_str()), text.as_str(), "{word:?}");
    }

    let (mut heard, mut noted) = (0, 0);
    for talk in list(&data, "talks") {
        let mut talker = Talker::default();
        for (i, step) in talk.as_array().unwrap().iter().enumerate() {
            let [now, mode, phrase, line, is_heard, text, note] = step.as_array().unwrap() else {
                panic!("шаг {i} не из семи частей");
            };
            let mode = [Mode::Off, Mode::Phrases, Mode::Text][mode.as_int().unwrap() as usize];
            let line = line.as_str().unwrap();
            let words = match u8::try_from(phrase.as_int().unwrap()) {
                Ok(phrase) => Words::Phrase(phrase),
                Err(_) => Words::Text(Line::new(line)),
            };
            let verdict = talker.judge(now.as_float().unwrap(), mode, &words);
            let (said, remark) = match verdict {
                Ok((said, note)) => (Some(said), note),
                Err(note) => (None, note),
            };
            assert_eq!(
                Variant::Bool(said.is_some()),
                *is_heard,
                "шаг {i}: {words:?}"
            );
            assert_eq!(
                said.as_deref().unwrap_or(""),
                text.as_str().unwrap(),
                "шаг {i}"
            );
            let remark = remark.map_or("", |note| note.words());
            assert_eq!(remark, note.as_str().unwrap(), "шаг {i}: {words:?}");
            heard += usize::from(said.is_some());
            noted += usize::from(!remark.is_empty());
        }
    }
    assert!(
        replaced > 2000 && heard > 500 && noted > 500,
        "эталон беден"
    );
    println!(
        "Godot и Rust совпали. Сообщений {}, с заменами {replaced}, знаков {}. Услышано {heard}, замечаний {noted}",
        lines.len(),
        signs.len()
    );
}
