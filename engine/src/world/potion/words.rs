//! Слова игры о зельях — те же, что в scripts/entities/player.gd и scripts/entities/potion_mix.gd.

use super::Potion;
use crate::catalog::{
    balance::{CURE_PARTS, PRANK_TIME},
    Form, Item,
};
use alloc::{borrow::ToOwned, format, string::String};

/// Половинки имени смеси: голова, если она этого зверя, и тело. Вместе — одно слово. В смеси песок —
/// уже не ящерка, а тирекс.
pub fn blend_halves(form: Form) -> (&'static str, &'static str) {
    match form {
        Form::Bird => ("птичко", "птичка"),
        Form::Mouse => ("мышко", "мышка"),
        Form::Salamander => ("саламандро", "саламандра"),
        Form::Penguin => ("пингвино", "пингвин"),
        Form::Mole => ("крото", "крот"),
        Form::Snail => ("улитко", "улитка"),
        Form::Ball => ("мячико", "мячик"),
        Form::Squirrel => ("белко", "белка"),
        Form::Lizard => ("тирекс", "тирекс"),
    }
}

/// Как зовут смесь: «мышкопингвин».
pub fn blend_name(body: Form, head: Form) -> String {
    let ((head, _), (_, body)) = (blend_halves(head), blend_halves(body));
    format!("{head}{body}")
}

/// Кто он теперь: «мышка», а у смеси — «мышкопингвин».
pub fn beast_name(body: Form, head: Option<Form>) -> String {
    match head {
        Some(head) => blend_name(body, head),
        None if body == Form::Lizard => "ящерица".into(),
        None => blend_halves(body).1.into(),
    }
}

/// Что даёт чужая голова. С телом тирекса она не чихает, а рычит.
fn gift(body: Form, head: Form) -> &'static str {
    match head {
        Form::Bird => "",
        Form::Mouse => "Тени тебя не замечают.",
        Form::Salamander if body == Form::Lizard => "Лава тебя не жжёт.",
        Form::Salamander => "Лава тебя не жжёт, а чих поджигает фитили!",
        Form::Penguin if body == Form::Lizard => "Под водой воздух не кончается.",
        Form::Penguin => "Под водой воздух не кончается, а чих морозит воду!",
        Form::Mole => "Чуешь руду сквозь камень.",
        Form::Snail => "Падаешь мягко.",
        Form::Ball => "Прыгаешь выше.",
        Form::Squirrel => "Видишь шишки и грибы издалека.",
        Form::Lizard => "Чуешь кости, а от рыка тени бегут!",
    }
}

fn drunk(form: Form, touch: bool) -> &'static str {
    match form {
        Form::Bird => "",
        Form::Mouse => {
            "Ты мышка! Беги: тени тебя не замечают. Лапки малы — ни копать, ни строить."
        }
        Form::Salamander => {
            "Ты саламандра! Лава не жжётся: ныряй, плавай и копай под ней. Полминуты."
        }
        Form::Penguin => {
            "Ты пингвин! Под водой воздух не кончается, по снегу едешь на пузе. Полминуты."
        }
        Form::Mole => {
            "Ты крот! Руда вокруг видна сквозь камень и темноту — копай к ней. Полминуты."
        }
        Form::Snail => {
            "Ты улитка! Ползи в стену — поползёшь по ней и по потолку. S — отцепиться. Полминуты."
        }
        Form::Ball if touch => {
            "Ты мячик! Скачи: держи «прыжок» — выше, вниз — катиться. Друзья могут пнуть. Полминуты."
        }
        Form::Ball => {
            "Ты мячик! Скачи: держи пробел — выше, S — катиться. Друзья могут пнуть. Полминуты."
        }
        Form::Squirrel => {
            "Ты белка! «Вверх» у ёлки — полезешь по стволу; стой на лапах ели и прыгай с ветки на \
             ветку. Шишки и грибы видно издалека. Полминуты."
        }
        Form::Lizard => {
            "Ты ящерица-песчанка! «Вниз» на песке — нырнёшь и поплывёшь сквозь песок и песчаник. \
             Кости в породе видно издалека. Полминуты."
        }
    }
}

fn stuck(form: Form) -> &'static str {
    match form {
        Form::Salamander => "Зелье кончилось в лаве — всплывай! Пока ты в ней, она не жжётся.",
        Form::Penguin => {
            "Зелье кончилось под водой — всплывай! Пока ты под водой, воздух не кончится."
        }
        Form::Lizard => "Зелье кончилось в песке — выбирайся! Пока ты в песке, ты ящерица.",
        _ => "Зелье кончилось, но котику тут тесно. Выберись на простор — и снова станешь котиком.",
    }
}

/// Кем он стал и что теперь умеет: «ты мышкопингвин! Под водой…»
fn mixed(body: Form, head: Form) -> String {
    let (name, gift) = (blend_name(body, head), gift(body, head));
    format!("ты {name}! {gift}")
}

fn pranked(body: Form, head: Option<Form>, by: &str) -> String {
    match (head, by) {
        (Some(head), "") => format!("Зелья смешались — {}", mixed(body, head)),
        (Some(head), by) => {
            format!("Розыгрыш от {by}: зелья смешались — {}", mixed(body, head))
        }
        (None, by) => {
            let by = if by.is_empty() { "" } else { " от " }.to_owned() + by;
            let name = beast_name(body, None);
            format!("Розыгрыш{by}: брызги зелья — и ты {name}!")
        }
    }
}

/// Порода для «Расколдунчика» посреди фразы.
pub fn cure_name(item: Item) -> &'static str {
    match item {
        Item::CLAY => "глина",
        Item::SAND => "песок",
        Item::SNOW => "снег",
        _ => "камень",
    }
}

impl Potion {
    /// Что сказать котику. `None` — об этом игра молчит. `touch` — он играет пальцем.
    pub fn words(&self, touch: bool) -> Option<String> {
        let words = match *self {
            Self::Drunk(form) => drunk(form, touch),
            Self::Mixed { body, head } => {
                return Some(format!("Зелья смешались — {}", mixed(body, head)));
            }
            Self::Pranked { body, head, ref by } => return Some(pranked(body, head, by)),
            Self::Cursed(cure) => {
                let what = cure_name(cure);
                return Some(format!(
                    "Чтобы расколдоваться, сделай в рюкзаке «Расколдунчик» и съешь. Нужно: {what} \
                     ×{CURE_PARTS}. Само пройдёт через {PRANK_TIME} с"
                ));
            }
            Self::Cured => "Ням! Чары рассеялись!",
            Self::CureWaits => "Сначала выберись из лавы: котику в ней горячо!",
            Self::Same(_) => "Это зелье на тебе уже есть. Возьми другое — смешаются!",
            Self::Tight(_) => "Здесь зелья не смешать: выберись на простор.",
            Self::Feather(_) => "Перо с зельем не смешать: сначала стань котиком.",
            Self::Over(_) => "Зелье кончилось — ты снова котик.",
            Self::Stuck(form) => stuck(form),
            Self::Found(form, count) => {
                return Some(match form {
                    Form::Mole => format!("Крот почуял руду — клеток с рудой на карте: {count}."),
                    Form::Squirrel => {
                        format!("Белка заметила шишки и грибы — мест: {count}.")
                    }
                    _ => format!(
                        "Ящерица почуяла кости — клеток с окаменелостями на карте: {count}."
                    ),
                });
            }
            Self::Smelled(..) => return None,
        };
        Some(words.to_owned())
    }
}
