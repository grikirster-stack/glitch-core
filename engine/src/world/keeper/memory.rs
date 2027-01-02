//! Сосед помнит всех (docs/adr/0039-answer-me.md, пятидесятый проход). Мир на сервере живёт и без тебя: кто-то прилетал,
//! кто-то снял котёнка с крыши, ночью набегали тени. Всё это лежит в [хронике](crate::world::Chronicle), но открывают её только
//! по кнопке. А сосед рассказывает сам: гость посидел рядом — и слышит пару историй о прошлых днях. И о себе тоже.
//!
//! Один раз в день каждому и только тому, кто уже знает, [как сосед отозвался](super::recall).

use super::recall::{Part, Saying};
use crate::{
    state::State,
    world::chronicle::{star, Span},
};
use alloc::{borrow::ToOwned, string::String, vec::Vec};

/// Столько имён он называет разом.
const NAMED: usize = 3;
/// Столько последних записей хроники помнит так хорошо, что рассказывает.
const SPANS: usize = 8;

/// О чём он вспоминает. Кто и что — в самой строчке: ник не переводят.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Memory {
    /// С этого он начинает, через день — другими словами.
    Hello,
    Sit,
    Guests,
    Gift,
    YourGift,
    Kitten,
    KittenBy,
    Arrived,
    Left,
    /// Постройка стоит слева от его таблички или справа.
    BuiltLeft,
    BuiltRight,
    Invented,
    Jump(i64),
    YourJump(i64),
    Speed(i64),
    YourSpeed(i64),
    Raid,
    Broken,
    Brew,
    Bones,
    /// Новый гость постучал, и мир запомнил его имя.
    Knocked,
    YourKnock,
    /// Над миром горело слово, с которым пришёл гость.
    Word,
    YourWord,
    /// Ему привезли привет от другого соседа.
    Greet,
    YourGreet,
}

/// Давно ли это было.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum When {
    Yesterday,
    Before,
    Lately,
    Once,
}

impl When {
    pub const ALL: [Self; 4] = [Self::Yesterday, Self::Before, Self::Lately, Self::Once];

    fn ago(days: i64) -> Self {
        match days {
            ..=1 => Self::Yesterday,
            2 => Self::Before,
            3..=6 => Self::Lately,
            _ => Self::Once,
        }
    }

    pub fn word(self) -> &'static str {
        match self {
            Self::Yesterday => "Вчера",
            Self::Before => "Позавчера",
            Self::Lately => "На днях",
            Self::Once => "Как-то раз",
        }
    }
}

impl Memory {
    /// Все истории. Рекорд тут для примера.
    pub const ALL: [Self; 26] = [
        Self::Hello,
        Self::Sit,
        Self::Guests,
        Self::Gift,
        Self::YourGift,
        Self::Kitten,
        Self::KittenBy,
        Self::Arrived,
        Self::Left,
        Self::BuiltLeft,
        Self::BuiltRight,
        Self::Invented,
        Self::Jump(30),
        Self::YourJump(30),
        Self::Speed(60),
        Self::YourSpeed(60),
        Self::Raid,
        Self::Broken,
        Self::Brew,
        Self::Bones,
        Self::Knocked,
        Self::YourKnock,
        Self::Word,
        Self::YourWord,
        Self::Greet,
        Self::YourGreet,
    ];

    /// Слова с местом для вставок. Рода гостя они не называют: какой он, сосед не знает.
    pub fn words(self) -> &'static str {
        match self {
            Self::Hello => "А я тебя помню! Садись, расскажу, что тут было.",
            Self::Sit => "Садись рядом, расскажу, что тут было!",
            Self::Guests => "{when} к нам приходили гости. Вот кто: {nick}!",
            Self::Gift => "{when} мне принесли блоков. Спасибо, {nick}!",
            Self::YourGift => "{when} твои блоки мне очень пригодились. Спасибо!",
            Self::Kitten => "{when} с крыши сняли котёнка по имени {thing}. Теперь он дома!",
            Self::KittenBy => "{when} с крыши сняли котёнка по имени {thing}. Молодчина {nick}!",
            Self::Arrived => "{when} к нам прилетели из мира «{thing}». Вот кто: {nick}!",
            Self::Left => "{when} котолёт улетел от нас в мир «{thing}». Внутри: {nick}!",
            Self::BuiltLeft => "{when} у нас появилась постройка «{thing}». Загляни, она слева!",
            Self::BuiltRight => "{when} у нас появилась постройка «{thing}». Загляни, она справа!",
            Self::Invented => "{when} я сам придумал новую постройку. Поищи её!",
            Self::Jump(_) => "Рекорд прыжка тут {count} м, и держит его {nick}. Побьёшь?",
            Self::YourJump(_) => "Рекорд прыжка тут {count} м, и он твой! Никто пока не побил.",
            Self::Speed(_) => "Рекорд скорости тут {count} км/ч, и держит его {nick}. Догонишь?",
            Self::YourSpeed(_) => {
                "Рекорд скорости тут {count} км/ч, и он твой! Никто пока не догнал."
            }
            Self::Raid => "{when} ночью набежали тени, а мы отбились!",
            Self::Broken => "{when} ночью тут всё поломали. Ничего, я починил!",
            Self::Brew => "{when} тут сварили секретное зелье. Мастер — {nick}!",
            Self::Bones => "{when} под землёй нашли скелет мурозавра. Острый глаз — {nick}!",
            Self::Knocked => "{when} мир запел для нового друга. Теперь в его песне есть {nick}!",
            Self::YourKnock => "{when} мир запомнил твоё имя. Послушай: оно в его песне!",
            Self::Word => "{when} над нами горело слово «{thing}». Его принёс котик {nick}!",
            Self::YourWord => "{when} над нами горело твоё слово «{thing}». Красота!",
            Self::Greet => "{when} мне привезли привет из мира «{thing}». Спасибо, {nick}!",
            Self::YourGreet => "{when} твой привет из мира «{thing}» меня так обрадовал! Спасибо!",
        }
    }

    pub(super) fn count(self) -> Option<i64> {
        match self {
            Self::Jump(count)
            | Self::YourJump(count)
            | Self::Speed(count)
            | Self::YourSpeed(count) => Some(count),
            _ => None,
        }
    }

    /// О котиках он вспоминает раньше, чем о себе и о погоде.
    fn is_about_cats(self) -> bool {
        matches!(
            self,
            Self::Guests
                | Self::Gift
                | Self::YourGift
                | Self::KittenBy
                | Self::Arrived
                | Self::Left
                | Self::YourJump(_)
                | Self::YourSpeed(_)
                | Self::Knocked
                | Self::YourKnock
                | Self::Word
                | Self::YourWord
                | Self::Greet
                | Self::YourGreet
        )
    }
}

/// Одно событие хроники его словами. `me` — ник единственного слушателя, `beside` — с какой стороны от таблички стоит
/// постройка с этим названием.
fn recalled(
    [kind, who, what]: [&str; 3],
    count: i64,
    me: Option<&str>,
    beside: impl Fn(&str) -> Option<Memory>,
) -> Option<(Memory, String, String)> {
    let (is_me, is_known) = (me == Some(who), !who.is_empty());
    let memory = match kind {
        "gift" if is_me => Memory::YourGift,
        "gift" if is_known => Memory::Gift,
        "kitten" if is_known => Memory::KittenBy,
        "kitten" => Memory::Kitten,
        "in" if is_known && !is_me => Memory::Arrived,
        "out" if is_known && !is_me => Memory::Left,
        "lib" => beside(who)?,
        "own" => Memory::Invented,
        "jump" if is_me => Memory::YourJump(count),
        "jump" if is_known => Memory::Jump(count),
        "speed" if is_me => Memory::YourSpeed(count),
        "speed" if is_known => Memory::Speed(count),
        "raid" => Memory::Raid,
        "hit" => Memory::Broken,
        "brew" if is_known => Memory::Brew,
        "muro" if is_known => Memory::Bones,
        "knock" if is_me => Memory::YourKnock,
        "knock" if is_known => Memory::Knocked,
        "word" if is_me => Memory::YourWord,
        "word" if is_known => Memory::Word,
        "greet" if is_me => Memory::YourGreet,
        "greet" if is_known => Memory::Greet,
        _ => return None,
    };
    let (who, what) = match memory {
        Memory::BuiltLeft | Memory::BuiltRight => ("", who.to_owned()),
        Memory::Word | Memory::YourWord => (who, star(what)?),
        _ => (who, what.to_owned()),
    };
    Some((memory, who.to_owned(), what))
}

/// Что он помнит к смене `today` и расскажет котикам с этими никами: строчка о котиках и строчка обо всём остальном. Один
/// слушатель — ему говорят «твои блоки», а нескольких называют по имени: иначе не понять, чьи. О словах `praised` он сегодня
/// уже говорил. Пусто — рассказать нечего.
pub(super) fn memories<'a>(
    past: impl Iterator<Item = &'a Span>,
    today: i64,
    listeners: &[&str],
    praised: &[&str],
    beside: impl Fn(&str) -> Option<Memory>,
) -> Vec<Saying> {
    let me = match listeners {
        &[me] => Some(me),
        _ => None,
    };
    let (mut cats, mut others): (Vec<Saying>, Vec<Saying>) = Default::default();
    for span in past.filter(|span| span.last < today).take(SPANS) {
        let when = When::ago(today - span.last);
        let mut keep = |memory: Memory, nick: String, thing: String| {
            let saying = Saying {
                part: Part::Memory(memory, when),
                nick,
                thing,
            };
            let side = if memory.is_about_cats() {
                &mut cats
            } else {
                &mut others
            };
            if !side.contains(&saying) {
                side.push(saying);
            }
        };
        let guests = span.cats.iter().map(String::as_str);
        let guests = guests.filter(|cat| !listeners.contains(cat)).take(NAMED);
        let guests: Vec<&str> = guests.collect();
        if !guests.is_empty() {
            keep(Memory::Guests, guests.join(", "), String::new());
        }
        for event in &span.events {
            let words @ [kind, who, _] = [&event.kind, &event.who, &event.what].map(String::as_str);
            if kind == "word" && praised.contains(&who) {
                continue;
            }
            if let Some((memory, nick, thing)) = recalled(words, event.count, me, &beside) {
                keep(memory, nick, thing);
            }
        }
    }
    // Каждый день он вспоминает другое, а свежее лежит ближе.
    let turn = today.unsigned_abs() as usize;
    let pick = |side: &mut Vec<Saying>| {
        let near = side.len().min(SPANS / 2);
        (near > 0).then(|| side.swap_remove(turn % near))
    };
    let told = [pick(&mut cats), pick(&mut others)];
    let told: Vec<Saying> = told.into_iter().flatten().collect();
    if told.is_empty() {
        return told;
    }
    let hello = if turn % 2 == 0 {
        Memory::Hello
    } else {
        Memory::Sit
    };
    let hello = Saying::of(Part::Memory(hello, When::Once));
    [hello].into_iter().chain(told).collect()
}
