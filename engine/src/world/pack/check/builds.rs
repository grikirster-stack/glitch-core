//! Постройки файла мира (раздел `structures`): рисунок рядами, пояснения к его знакам и машины с настройками
//! (`WorldPack._parse_structures`, `_machine_spec`).

use super::{
    super::{cut, Names, Variant},
    is_object, number, tape_words, Review,
};
use crate::{
    catalog::{Item, Place, Tile},
    clockwork::{Flaw, Tape},
    worldgen::town::{BUILDS, CHEST, DRAWN, MACHINES, NAME, SETTINGS, TALL, WIDE},
};
use alloc::{format, string::String, vec::Vec};

/// Чисел в списке настройки.
const NUMBERS: usize = 32;
/// Эти поля машина ведёт сама.
const RESERVED: [&str; 5] = ["kind", "cell", "permanent", "hp", "max_hp"];

/// Постройка без ошибок. Разделы ниже зовут её по имени, а сосед строит своё из её блоков.
pub(super) struct Known {
    pub name: String,
    pub blocks: Vec<Tile>,
}

/// Вещи, которые можно нарисовать в постройке машиной.
pub(super) fn drawn_items() -> impl Iterator<Item = Item> {
    let is_drawn =
        |item: &Item| matches!(item.place(), Place::Machine(kind) if DRAWN.contains(&kind));
    let items = (1..Item::COUNT as u16).map(Item);
    items.filter(|item| !item.is_legacy()).filter(is_drawn)
}

/// Имя настройки: латиница, цифры и «_», но не с цифры и не служебное.
fn is_setting(name: &str) -> bool {
    let fits = |sign: char| sign.is_ascii_alphanumeric() || sign == '_';
    let first = name.chars().next();
    first.is_some_and(|sign| sign.is_ascii_alphabetic())
        && name.chars().all(fits)
        && !RESERVED.contains(&name)
}

impl Review {
    pub(super) fn read_builds(&mut self, list: &[Variant], names: Names) -> Vec<Known> {
        let mut known = Vec::new();
        for saved in list {
            if known.len() == BUILDS {
                self.mended(format!("structures: не больше {BUILDS} — лишние пропущены"));
                break;
            } else if !is_object(saved) {
                self.wrong(
                    "structures: постройка — {\"name\": …, \"rows\": [рисунок рядами], \"legend\": {…}}",
                );
                continue;
            }
            let unnamed = format!("постройка {}", known.len() + 1);
            let name = cut(saved.text("name", &unnamed), NAME);
            known.extend(self.read_build(saved, name, names));
        }
        known
    }

    fn read_build(&mut self, saved: &Variant, name: String, names: Names) -> Option<Known> {
        let place = format!("structures «{name}»");
        let rows = saved.list("rows").iter().map(Variant::as_str);
        let rows: Vec<&str> = rows.collect::<Option<_>>().unwrap_or_default();
        if !(1..=TALL).contains(&rows.len()) {
            self.wrong(format!("{place}: rows — 1..{TALL} строк"));
            return None;
        } else if rows.iter().any(|row| row.chars().count() > WIDE) {
            self.wrong(format!("{place}: строка длиннее {WIDE} символов"));
            return None;
        }
        let legend = saved.get("legend").and_then(Variant::as_dictionary);
        let (mut signs, mut machines, mut blocks) = (Vec::new(), Vec::new(), Vec::new());
        for (sign, spec) in legend.map_or(&[][..], |legend| &legend.0) {
            let sign = sign.as_str().unwrap_or_default();
            let mut letters = sign.chars();
            let (Some(letter), None) = (letters.next(), letters.next()) else {
                self.wrong(format!("{place}: в legend ключ «{sign}» — один символ"));
                continue;
            };
            let key = spec.as_str().unwrap_or_default();
            if is_object(spec) {
                if self.read_machine(spec, names, &format!("{place}: legend «{sign}»")) {
                    signs.push(letter);
                    machines.push(letter);
                }
            } else if matches!(key, "keep" | "chest") {
                signs.push(letter);
            } else if let Some(tile) = names.tile(key) {
                signs.push(letter);
                blocks.push(tile);
            } else {
                self.wrong(format!(
                    "{place}: legend «{sign}» = «{key}» — нет такого блока"
                ));
            }
        }
        let mut unknown: Vec<char> = Vec::new();
        for sign in rows.iter().flat_map(|row| row.chars()) {
            if ![' ', '.'].contains(&sign) && !signs.contains(&sign) && !unknown.contains(&sign) {
                unknown.push(sign);
            }
        }
        if !unknown.is_empty() {
            let unknown: String = unknown.into_iter().collect();
            self.wrong(format!("{place}: символы без legend: {unknown}"));
            return None;
        }
        let drawn = rows.iter().flat_map(|row| row.chars());
        let drawn = drawn.filter(|sign| machines.contains(sign)).count();
        if drawn > MACHINES {
            self.wrong(format!(
                "{place}: машин в рисунке {drawn} — не больше {MACHINES}"
            ));
            return None;
        }
        let stand = saved.text("place", "ground");
        if !["ground", "sky", "underground"].contains(&stand) {
            self.mended(format!(
                "{place}: place «{stand}» — можно ground, sky, underground"
            ));
        }
        let balls = [Item::BALL, Item::BASKETBALL].map(Item::key);
        if saved.get("ball").is_some() && !balls.contains(&saved.text("ball", "")) {
            let balls = balls.join(", ");
            self.wrong(format!("{place}: ball — мяч площадки: {balls}"));
        }
        self.read_items(saved.list("chest"), CHEST, names, &format!("{place}.chest"));
        Some(Known { name, blocks })
    }

    /// Машина в рисунке: `{"item": "EMBER", "dir": 0, "state": {…}}`. `false` — так её не поставить.
    fn read_machine(&mut self, spec: &Variant, names: Names, place: &str) -> bool {
        let key = spec.text("item", "");
        let item = Item::from_key(key);
        if !item.is_some_and(|item| drawn_items().any(|drawn| drawn == item)) {
            let known: Vec<&str> = drawn_items().map(Item::key).collect();
            let known = known.join(", ");
            self.wrong(format!(
                "{place} — «{key}» нельзя нарисовать в постройке (можно предметы: {known})"
            ));
            return false;
        }
        let state = spec.get("state").unwrap_or(&Variant::Nil);
        let Some(state) = state.as_dictionary() else {
            let is_absent = *state == Variant::Nil;
            if !is_absent {
                self.wrong(format!("{place} — state: нужен объект {{ключ: значение}}"));
            }
            return is_absent;
        };
        for (i, (name, value)) in state.0.iter().enumerate() {
            let name = name.as_str().unwrap_or_default();
            if i >= SETTINGS || !is_setting(name) {
                self.wrong(format!("{place} — ключ состояния «{name}» не годится"));
                return false;
            }
            if let Err(why) = setting(name, value, names) {
                self.wrong(format!("{place} — {why}"));
                return false;
            }
        }
        true
    }
}

/// Годится ли значение настройки. `Err` — чем оно плохо.
fn setting(name: &str, value: &Variant, names: Names) -> Result<(), String> {
    match (name, value) {
        ("tape", Variant::String(words)) => {
            let tape = Tape::read_words(words);
            _ = tape.map_err(|flaw: Flaw| format!("лента: {}", tape_words(flaw)))?;
        }
        ("want", Variant::String(key)) => {
            let item = names.item(key).filter(|item| !item.is_rented());
            if item.is_none() {
                return Err(format!("образец груза: нет предмета «{key}»"));
            }
        }
        (_, Variant::Array(list)) => {
            if list.len() > NUMBERS || list.iter().any(|count| number(count).is_none()) {
                return Err(format!("«{name}»: список — до {NUMBERS} чисел"));
            }
        }
        (_, Variant::Bool(_) | Variant::Int(_) | Variant::Float(_) | Variant::String(_)) => (),
        _ => {
            return Err(format!(
                "«{name}»: значение — число, да/нет, строка или список чисел"
            ))
        }
    }
    Ok(())
}
