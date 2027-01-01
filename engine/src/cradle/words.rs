//! Что говорят в новом мире. За раз — не длиннее ста сорока знаков, а перевод — в engine/client/i18n/story.tsv.

use super::{drawing::Drawing, Model, Site};
use crate::echo::song::{title, SYLLABLES};
use alloc::{format, string::String};

/// Посадка: первая и любая другая.
pub const LANDED: &str =
    "Посадка! Это новый мир. Всё, что знает своё имя, стоит тут по-настоящему!";
pub const BACK: &str = "Посадка! Новый мир узнаёт тебя по шагам.";
/// Посадка, а котёнок ждёт у своего рисунка.
pub const BACK_TO_DRAWING: &str =
    "Посадка! Котёнок сам что-то нарисовал и ждёт тебя на новом островке: стрелка покажет дорогу.";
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
pub fn points(place: &Site, is_right: bool) -> String {
    let side = if is_right {
        "справа"
    } else {
        "слева"
    };
    let (shape, name) = named(place);
    format!("Вон там, {side}, — {shape} «{name}»! Залезай по лиане: там поёт каждый кубик.")
}

/// Что это, со строчной буквы, и как зовётся.
fn named(place: &Site) -> (String, String) {
    (place.model.name().to_lowercase(), title(&place.notes))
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
pub const COMPLETE: [&str; 4] = [
    "Теперь тут у всего есть имя. А сколько ещё места! Построй что хочешь.",
    "Слетай домой и построй что-нибудь новое, а я тут повторю. Я всё вижу во сне!",
    "Наступи на кубик — он споёт. А если выложить дорожку, выйдет песенка!",
    "Твоё семечко выросло и знает все наши имена. Подойди к цветку: он споёт!",
];
/// И когда на всех островках уже стоят его рисунки.
pub const BUILT: [&str; 2] = [
    "Семь островков — и все мои! Только учился я у тебя.",
    "Теперь у меня есть свой двор, как у тебя дома. Приходи играть!",
];

/// Котёнок встречает словом, которое котик шепнул лапе у озера.
pub fn password(word: &str, turn: usize) -> String {
    if turn.is_multiple_of(2) {
        format!("{word}! Видишь, я помню. И никому не сказал!")
    } else {
        format!("{word}! Это наше слово: по нему я узнаю тебя даже в темноте.")
    }
}

/// Мастер встречает гостя, пока котёнок ждёт у рисунка.
pub const BUILDER: &str =
    "Смотри-ка! Я строил ему дом за домом, а теперь он строит сам! Беги к нему на новый островок.";

/// Котёнок у своего рисунка: сперва без имени, потом — когда он вырос.
pub fn drawn(site: &Site, turn: usize) -> String {
    let is_even = turn.is_multiple_of(2);
    let line = match (&site.model, site.is_nameless()) {
        (Model::Own(Drawing::Dream(_)), true) if is_even => {
            let what = site.model.name();
            return format!("Мур! Знаешь, что мне приснилось? {what}! Я всё запомнил и нарисовал.");
        }
        (Model::Own(Drawing::Dream(_)), true) => {
            "Поставь на камень два кубика: будет имя — и мой сон вырастет!"
        }
        (_, true) if is_even => {
            "Узнаёшь? Это твой двор! Раньше я повторял за тобой ночью, тенью. А теперь — сам!"
        }
        (_, true) => "Похоже? Я старался! Поставь на камень два кубика: будет имя — и он вырастет.",
        (_, false) if !is_even => {
            "Построй дома что-нибудь ещё, а я снова повторю! Я всё вижу во сне."
        }
        (Model::Own(Drawing::Dream(_)), false) => "Выросло! Мой сон стоит тут по-настоящему!",
        (_, false) => "Выросло! Теперь и у меня есть уголок, как у тебя дома!",
    };
    line.into()
}

/// Вырос рисунок котёнка: самый первый, следующий и последний.
pub const FIRST_OWN: &str = "Котёнок построил это сам — впервые! А научился у тебя.";
pub const NEXT_OWN: &str = "Ещё один островок котёнка! Слышишь? Весь новый мир поёт и его имя.";
pub const LAST_OWN: &str = "Седьмой островок котёнка! Теперь у него есть свой двор — как у тебя.";

/// Место прочитали, и оно растёт.
pub fn grows(place: &Site) -> String {
    let (shape, name) = named(place);
    format!("Имя прочитано: {shape} «{name}»! Смотри, как тут всё растёт!")
}

/// Имя из стольких кубиков уже носит вот это место.
pub fn taken(place: &Site, laid: usize) -> String {
    let why = namesake(place);
    if laid < 3 {
        format!("{why}. Поставь третий кубик, с другим голосом!")
    } else {
        format!("{why}. Сломай один кубик и поставь другой!")
    }
}

/// Кто его носит.
pub fn namesake(place: &Site) -> String {
    let (shape, name) = named(place);
    format!("Тут уже есть {shape} «{name}»")
}

/// Последнее место без имени выросло.
pub const WHOLE: &str = "Слышишь? Это поёт весь новый мир: теперь тут у всего есть имя!";

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        cradle::drawing::{Corner, NIGHTS},
        echo::song::Shape,
        worldgen::Cell,
    };
    use alloc::{vec, vec::Vec};

    /// Все слова нового мира, какими их увидит игрок.
    pub fn lines() -> Vec<String> {
        let corner = Drawing::Corner(Corner {
            from: Cell { x: 0, y: 0 },
            rows: vec![],
        });
        let dreams = (0..NIGHTS as u8).map(Drawing::Dream);
        let drawings = [corner].into_iter().chain(dreams).map(Model::Own);
        let known = Shape::ALL.into_iter().map(Model::Known);
        let site = |model| Site {
            model,
            notes: vec![6, 7, 6],
        };
        let places: Vec<Site> = known.chain(drawings.clone()).map(site).collect();
        let nameless = drawings.clone().map(|model| Site {
            model,
            notes: vec![],
        });
        let own = nameless.chain(drawings.map(site));
        let own = own.flat_map(|site| [0, 1].map(|turn| drawn(&site, turn)));
        let own: Vec<String> = own.collect();
        let gifts = (0..7).flat_map(|seat| [gift(seat), thanks(seat)]);
        let points = places
            .iter()
            .flat_map(|place| [true, false].map(|side| points(place, side)));
        let grown = places.iter().map(grows);
        let taken = places
            .iter()
            .flat_map(|place| [2, 3].map(|laid| taken(place, laid)));
        let plain = [
            LANDED,
            BACK,
            BACK_TO_DRAWING,
            BUILDER,
            ENDLESS,
            INVITES,
            NO_ROOM,
        ];
        let grew = [WHOLE, FIRST_OWN, NEXT_OWN, LAST_OWN];
        let plain = plain
            .into_iter()
            .chain(grew)
            .chain(MEMORIES)
            .chain(NAMELESS)
            .chain(COMPLETE)
            .chain(BUILT);
        let secret = [0, 1].map(|turn| password("Ля-ми-лу", turn));
        let plain = plain.map(String::from).chain(taken).chain(own);
        let plain = plain.chain(secret);
        gifts.chain(points).chain(grown).chain(plain).collect()
    }

    #[test]
    fn nobody_talks_too_long() {
        for line in lines() {
            assert!(line.chars().count() <= 140, "{line}");
        }
    }
}
