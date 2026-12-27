//! Слова игры о зельях — те же, что в scripts/entities/player.gd и scripts/entities/potion_mix.gd.

use super::Potion;
use crate::catalog::Form;
use alloc::{borrow::ToOwned, format, string::String};

/// Половинки имени смеси: голова, если она этого зверя, и тело. Вместе — одно слово. В смеси песок —
/// уже не ящерка, а тирекс.
fn halves(form: Form) -> (&'static str, &'static str) {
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
    let ((head, _), (_, body)) = (halves(head), halves(body));
    format!("{head}{body}")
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
        _ => {
            "Зелье кончилось, но котику тут тесно. Выберись на простор — и снова станешь котиком."
        }
    }
}

impl Potion {
    /// Что сказать котику. `None` — об этом игра молчит. `touch` — он играет пальцем.
    pub fn words(self, touch: bool) -> Option<String> {
        let words = match self {
            Self::Drunk(form) => drunk(form, touch),
            Self::Mixed { body, head } => {
                let (name, gift) = (blend_name(body, head), gift(body, head));
                return Some(format!("Зелья смешались — ты {name}! {gift}"));
            }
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
