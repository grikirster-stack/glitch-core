//! Слова праздника. За раз — не длиннее ста сорока знаков, а перевод — в engine/client/i18n/story.tsv.

use crate::{afar::Name, catalog::Rgba, echo::art::LIGHT};
use alloc::{format, string::String};

/// Что просит хор: сказать слово, а потом — решить, кому его повторить.
pub const SAY_IT: &str = "Скажи одно слово, а мы повторим!";
pub const WHOM: &str = "Всем или только лапе?";
/// Как отзывается тот, чьё имя спели: друг со звезды и двойник.
pub const CALLED: &str = "Это меня зовут!";
pub const MINE: &str = "Это же я!";

/// Стемнело, и хор зовёт. В самый первый раз он объясняет, что делать, а последним отзывается кто-то, кого не видно.
pub const CALLS: &str = "У озера запели все семь голосов сразу. Кажется, они зовут тебя!";
pub const OPENS: &str = "Хор зовёт: скажи одно слово, а мы повторим его на все миры! Поймай три голоса — жми, когда поёт тот, что нравится.";
pub const TAIL: &str = "Кто-то повторил последним, тихо-тихо, из темноты. Кто бы это?";

/// Плашка у лапы.
pub const WAITS: &str = "[E] — сказать хору одно слово";
pub const CATCH: &str = "[E] — поймать голос, который поёт";
pub const LISTEN: &str = "Тс-с… слушай!";

/// Часть слова уже поймали.
pub fn catch_more(part: &str) -> String {
    format!("[E] — поймать ещё один голос · «{part}-…»")
}

/// Слово сложено, и хор поёт его целиком.
pub fn hear(name: &str) -> String {
    format!("Слушай: «{name}»!")
}

pub fn sing(name: &str) -> String {
    format!("[E] — спеть «{name}» на все миры")
}

pub fn whisper(name: &str) -> String {
    format!("[E] — шепнуть «{name}» только лапе")
}

/// Друзьям: кто их зовёт.
pub fn invites(nick: &str) -> String {
    format!("{nick} зовёт всех на Луминару! Слышишь? Это поёт озеро.")
}

/// Слово разнеслось, и огоньки сложились в картинку.
pub fn heard(word: Name) -> String {
    let (name, what) = (word.title(), word.keepsake().name());
    format!("Луминара! «{name}» слышали все миры. Смотри, что горит в небе: {what}!")
}

/// Спели имя друга со звезды. `calls` — рупор у радистов уже висит, и он позвонит.
pub fn friend(word: Name, calls: bool) -> String {
    let name = word.title();
    if calls {
        format!("«{name}» услышал своё имя: «Это меня зовут? Утром позвоню!»")
    } else {
        format!("«{name}» услышал своё имя и мигает тебе с неба!")
    }
}

/// Спели имя двойника.
pub fn twin(word: Name) -> String {
    let name = word.title();
    format!("«{name}» — это же имя двойника! Поёт всё небо, а он слушает и не прячется.")
}

/// Слово шепнули лапе.
pub fn secret(word: Name) -> String {
    let name = word.title();
    format!("Тс-с… Слово «{name}» знаете теперь только ты и лапа. Она его никому не скажет!")
}

/// Котик в гостях, и его слово загорелось в здешнем небе. А остальным говорят, чьё оно.
pub fn arrived(word: Name) -> String {
    let name = word.title();
    format!("Твоё слово «{name}» долетело и сюда!")
}

pub fn brought(nick: &str, word: Name) -> String {
    let name = word.title();
    format!("В небе слово котика {nick}: «{name}»!")
}

/// Гостей уже нет, а слова их горят.
pub fn left(nicks: &[&str]) -> String {
    format!("Слова в небе оставили гости: {}!", nicks.join(", "))
}

/// Слова праздника в ленте светятся, как и остальные слова у озера. `None` — они не о нём.
pub fn ink(words: &str) -> Option<Rgba> {
    let starts = [
        "Луминара! ",
        "Тс-с… Слово «",
        "Твоё слово «",
        "В небе слово котика ",
        "Слова в небе оставили гости: ",
    ];
    let parts = ["на Луминару!", "услышал своё имя", "это же имя двойника"];
    let is_ours = [CALLS, OPENS, TAIL].contains(&words)
        || starts.iter().any(|start| words.starts_with(start))
        || parts.iter().any(|part| words.contains(part));
    is_ours.then_some(LIGHT)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Самое длинное слово — «Мур-мур-мур», и с ним всё ещё можно прочесть за раз.
    #[test]
    fn nobody_talks_too_long() {
        let word = Name::new([4, 4, 4]).unwrap();
        let name = word.title();
        let feed = [
            CALLS.into(),
            OPENS.into(),
            TAIL.into(),
            invites("Котофей Котофеич"),
            heard(word),
            friend(word, true),
            friend(word, false),
            twin(word),
            secret(word),
            arrived(word),
            brought("Котофей Котофеич", word),
            left(&["Котофей Котофеич"; 3]),
        ];
        for line in &feed {
            assert!(line.chars().count() <= 140, "{line}");
            assert_eq!(ink(line), Some(LIGHT), "{line}");
        }
        for plate in [
            WAITS.into(),
            CATCH.into(),
            catch_more(&name),
            sing(&name),
            whisper(&name),
        ] {
            assert!(plate.chars().count() <= 56, "{plate}");
        }
        assert_eq!(ink("Луминара"), None);
    }
}
