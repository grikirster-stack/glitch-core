//! Что говорит котёнок звезды: чем зовёт, чего ждёт от гостя и как радуется новому другу. Когда он это говорит — в
//! [`crate::world`]. Род игрока реплики не называют, и ни одна не торопит.

use super::{tales::Tale, Keepsake, Temper};
use alloc::{format, string::String, vec, vec::Vec};

/// Столько раз проказник убегает, прежде чем даст себя догнать.
pub const RUNS: usize = 3;

/// Что проказник кричит на бегу.
const RUNAWAY: [&str; RUNS] = [
    "Хи-хи! Не поймаешь!",
    "Шаг вперёд, два назад! Догоняй!",
    "Ой, лапки устали… Но ещё разок!",
];

/// С чем он прощается, пока гость не улетел, и встречает, когда тот прилетает снова.
const AGAIN: [&str; 2] = [
    "Прилетай ещё! Я постучу — а ты услышишь.",
    "Гляди, вон тот клубочек на небе — это твоя Мурра!",
];

impl Temper {
    /// Чем он зовёт гостя, которого услышал рядом, и что повторяет, пока не подружились.
    pub fn plea(self) -> &'static str {
        match self {
            Self::Digger => "Тук-тук! Я тут, под землёй! Копай ко мне!",
            Self::Climber => "Э-ге-гей! Я тут, наверху! Залезай по спирали!",
            Self::Rascal => "Хи-хи! А догони!",
            Self::Sweet => "Хрум… Ой, кончилось. А у тебя не найдётся чего-нибудь вкусного?",
            Self::Homebody => "Коробка у меня есть, а крыши нет. Положи что-нибудь сверху!",
            Self::Singer => "Мур-мур-мур… Песенка есть, а имени в ней нет. Как меня зовут? Спой!",
            Self::Silent => "…",
        }
    }

    /// Чего он ждёт — для карточки «Сейчас» и для того, кто не понял облачка.
    pub fn wish(self) -> &'static str {
        match self {
            Self::Digger => "Он под землёй: копай на стук",
            Self::Climber => "Он наверху: прыгай по спирали когтеточки",
            Self::Rascal => "Он играет в догонялки: убежит три раза",
            Self::Sweet => "Угости его: гостинцы — в сундуке у котолёта",
            Self::Homebody => "Построй ему крышу: положи блоки над коробкой",
            Self::Singer => "Спой ему имя его звезды",
            Self::Silent => "Он боится темноты: поставь рядом лампу",
        }
    }

    /// Первые слова друга.
    pub fn joy(self) -> &'static str {
        match self {
            Self::Digger => "Ой, свет! А я копал-копал и думал, что я тут один!",
            Self::Climber => "Ух ты! Сюда ещё никто не забирался. Гляди, как далеко видно!",
            Self::Rascal => "Уф… Поймали! Со мной ещё никто так долго не играл.",
            Self::Sweet => "Ням! Давай пополам: дружить — это когда пополам!",
            Self::Homebody => "Крыша! Теперь это дом. Всерьёз и надолго! Заходи в гости!",
            Self::Singer => "Это я! Это моё имя! Какое красивое!",
            Self::Silent => "Светло… Я молчал, потому что было страшно. А теперь не страшно!",
        }
    }

    /// Чем он встречает друга, который прилетел снова.
    pub fn greeting(self) -> &'static str {
        match self {
            Self::Digger => "А я ещё одну норку выкопал! Самая уютная — твоя.",
            Self::Climber => "Залезай! Сегодня отсюда видно даже твой дом!",
            Self::Rascal => "Догоняй! …Шучу. Как хорошо, что ты здесь!",
            Self::Sweet => "Я тебе кусочек оставил! Ну… почти оставил.",
            Self::Homebody => "Закрыто на обед! А, это ты? Тогда заходи!",
            Self::Singer => "Я своё имя каждый вечер пою. Слышно тебе?",
            Self::Silent => "Твой огонёк не гаснет. Я его берегу!",
        }
    }
}

/// Что он кричит, убегая в `run`-й раз, считая от нуля.
pub fn runaway(run: usize) -> &'static str {
    RUNAWAY[run.min(RUNS - 1)]
}

/// Что он скажет дальше, если поговорить с ним ещё раз: `asked` — сколько раз уже спросили.
pub fn chat(temper: Temper, asked: usize) -> &'static str {
    match asked % (AGAIN.len() + 1) {
        0 => temper.greeting(),
        next => AGAIN[next - 1],
    }
}

/// Всё, что он говорит в день знакомства, облачко за облачком: радуется, рассказывает свою строчку сказки, дарит
/// колокольчик и выдаёт, кто живёт по соседству. `seat` — его место в хороводе, от нуля.
pub fn meeting(
    temper: Temper,
    keepsake: Keepsake,
    (tale, seat): (&Tale, usize),
    next: Temper,
) -> Vec<String> {
    let intro = if seat == 0 {
        "Мы, звёзды, сочиняем одну сказку на всех: у каждой по строчке. Вот моя!"
    } else {
        "А вот моя строчка нашей сказки!"
    };
    vec![
        temper.joy().into(),
        intro.into(),
        tale.lines[seat].into(),
        gift_words(keepsake),
        next.rumour().into(),
    ]
}

/// Он дарит свой колокольчик.
fn gift_words(keepsake: Keepsake) -> String {
    format!(
        "Возьми мой колокольчик, на нём {}. Повесь на своё дерево — и я буду звенеть тебе вечером!",
        keepsake.name()
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::afar::{tales::tale, ROUND};

    #[test]
    fn every_line_is_short_enough_for_a_child_to_read() {
        let own = |temper: Temper| [temper.plea(), temper.greeting()];
        let calls = RUNAWAY.into_iter().chain(AGAIN);
        let calls = calls.chain(Temper::ALL.into_iter().flat_map(own));
        let mut lines: Vec<String> = calls.map(String::from).collect();
        for (seat, temper) in Temper::ALL.into_iter().enumerate() {
            let told = (tale(0), seat);
            lines.extend(meeting(temper, Keepsake::ALL[seat], told, temper));
        }
        assert_eq!(Temper::ALL.len(), ROUND);
        for line in lines {
            assert!(line.chars().count() <= 110, "длинно: {line}");
        }
        assert!(Temper::ALL
            .iter()
            .all(|temper| temper.wish().chars().count() <= 60));
    }

    #[test]
    fn he_says_something_new_each_time() {
        let said: Vec<&str> = (0..3).map(|asked| chat(Temper::Sweet, asked)).collect();
        assert_eq!(said[0], Temper::Sweet.greeting());
        assert!(said[1] != said[2] && said[0] != said[1]);
        assert_eq!(chat(Temper::Sweet, 3), said[0]);
    }
}
