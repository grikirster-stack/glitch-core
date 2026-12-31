//! Что говорят в новом мире. За раз — не длиннее ста сорока знаков, а перевод — в engine/client/i18n/story.tsv.

use crate::echo::song::{title, Word, SYLLABLES};
use alloc::{format, string::String};

/// Посадка: первая и любая другая.
pub const LANDED: &str =
    "Посадка! Это новый мир. Всё, что знает своё имя, стоит тут по-настоящему!";
pub const BACK: &str = "Посадка! Новый мир узнаёт тебя по шагам.";
/// Поставили первый блок, а он не кончился.
pub const ENDLESS: &str =
    "Котёнок повторяет за тобой: блоки здесь не кончаются. Строй сколько хочешь!";
/// Семечко посадили через линзу.
pub const INVITES: &str = "Теперь в новый мир можно прилететь: он есть на карте котолёта!";

/// Тот из семёрки, чей это голос, даёт свой кубик.
pub fn gift(seat: usize) -> String {
    let syllable = SYLLABLES[seat];
    format!(
        "«{syllable}» — это мой голос! Держи поющий кубик. Ставь сколько хочешь: он не кончится."
    )
}

/// То же, а котик принёс гостинец: яблоко — ему, кубик — котику.
pub fn thanks(seat: usize) -> String {
    let syllable = SYLLABLES[seat];
    format!(
        "Мур, яблоко! Вот спасибо! А это тебе: кубик с моим голосом, «{syllable}». Он не кончится!"
    )
}

/// То же, а рюкзак полон.
pub const NO_ROOM: &str = "У меня для тебя кубик, а рюкзак полный! Освободи местечко и приходи.";

/// Где стоит место, имя которого начинается с этого голоса.
pub fn points(place: &Word, is_right: bool) -> String {
    let side = if is_right {
        "справа"
    } else {
        "слева"
    };
    let (shape, name) = (place.shape.name().to_lowercase(), title(&place.notes));
    format!("Вон там, {side}, — {shape} «{name}»! Залезай по лиане: там поёт каждый кубик.")
}

/// Что вспоминает каждый из семёрки, по порядку гаммы: звонарь, лекарь, рудокоп, мастер, летун, вожак, фонарщик. О том же
/// их письма.
pub const MEMORIES: [&str; 7] = [
    "Приложи ухо к Ядру — услышишь стук. А теперь мы стоим там, откуда стучали!",
    "Помнишь тень, которую угостили чаем? Это был он. И до сих пор за мной повторяет!",
    "Я копал всё глубже и глубже. А надо было просто постучать!",
    "Я строил ему дом за домом, а он всё не шёл. Построй ты: к тебе он точно придёт!",
    "Отсюда до звёзд лапой подать. Залезай на самый высокий островок — увидишь!",
    "Я вырастил шестерых котят. Этот — самый звонкий!",
    "Раньше я мигал с маяка, а отвечали из-под снега. А теперь все рядом, и мигать не надо!",
];

/// Котёнок: пока есть места без имён.
pub const NAMELESS: [&str; 2] = [
    "Мур! Вот и ты! Видишь пунктир? Там ещё ничего нет: у этих мест нет имени.",
    "Поставь на камень два поющих кубика — это и будет имя. А я прочитаю, и место вырастет!",
];
/// И когда они есть у всех.
pub const COMPLETE: [&str; 3] = [
    "Теперь тут у всего есть имя. А сколько ещё места! Построй что хочешь.",
    "Наступи на кубик — он споёт. А если выложить дорожку, выйдет песенка!",
    "Твоё семечко выросло и знает все наши имена. Подойди к цветку: он споёт!",
];

/// Место прочитали, и оно растёт.
pub fn grows(place: &Word) -> String {
    let (shape, name) = (place.shape.name().to_lowercase(), title(&place.notes));
    format!("Имя прочитано: {shape} «{name}»! Смотри, как тут всё растёт!")
}

/// Имя из стольких кубиков уже носит вот это место.
pub fn taken(place: &Word, laid: usize) -> String {
    let why = namesake(place);
    if laid < 3 {
        format!("{why}. Поставь третий кубик, с другим голосом!")
    } else {
        format!("{why}. Сломай один кубик и поставь другой!")
    }
}

/// Кто его носит.
pub fn namesake(place: &Word) -> String {
    let (shape, name) = (place.shape.name().to_lowercase(), title(&place.notes));
    format!("Тут уже есть {shape} «{name}»")
}

/// Последнее место без имени выросло.
pub const WHOLE: &str = "Слышишь? Это поёт весь новый мир: теперь тут у всего есть имя!";

#[cfg(test)]
mod tests {
    use super::*;
    use crate::echo::song::Shape;
    use alloc::{vec, vec::Vec};

    /// Все слова нового мира, какими их увидит игрок.
    pub fn lines() -> Vec<String> {
        let word = |shape| Word {
            shape,
            color: 6,
            notes: vec![6, 7, 6],
        };
        let places = Shape::ALL.map(word);
        let gifts = (0..7).flat_map(|seat| [gift(seat), thanks(seat)]);
        let points = places
            .iter()
            .flat_map(|place| [true, false].map(|side| points(place, side)));
        let grown = places.iter().map(grows);
        let taken = places
            .iter()
            .flat_map(|place| [2, 3].map(|laid| taken(place, laid)));
        let plain = [LANDED, BACK, ENDLESS, INVITES, NO_ROOM, WHOLE];
        let plain = plain
            .into_iter()
            .chain(MEMORIES)
            .chain(NAMELESS)
            .chain(COMPLETE);
        let plain = plain.map(String::from).chain(taken);
        gifts.chain(points).chain(grown).chain(plain).collect()
    }

    #[test]
    fn nobody_talks_too_long() {
        for line in lines() {
            assert!(line.chars().count() <= 140, "{line}");
        }
    }
}
