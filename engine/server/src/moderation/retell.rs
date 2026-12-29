//! Пересказ по-кошачьи (ADR-014, § 3.11; scripts/core/cat_retell.gd). Про грубую реплику, в которой есть дело, служба
//! присылает ещё и пересказ: «отвали от моего дома» → «отойди от моего дома, мяу». Обида ушла, дело осталось.
//!
//! Модель не должна сказать за ребёнка ничего своего, поэтому пересказ — это реплика, из которой слова вычеркнуты: они
//! стоят в прежнем порядке, новых нет, а отрицание не вычеркнуто отдельно от соседей. «Не трогай» не станет «трогай»,
//! «руды тут нет» — «руды тут». Те же правила у службы (tools/server/moderator.py, `retell`), и таблица случаев у них
//! одна: tools/server/retell_cases.json.

use mur_glitch_core::chat::{clean, LONGEST, PURRS};
use std::{collections::BTreeSet, mem::take};

/// Пересказывают только грубость. В травле обидно само дело, а не слово, остальное не пересказывают никогда.
pub(super) const RUDE: &str = "rude";
/// Мягкие слова взамен грубых. Других новых слов, кроме кошачьих звуков, в пересказе быть не может.
const SOFT: [&str; 3] = ["отойди", "тише", "хватит"];
/// Частицы стоят перед своим словом и в сверке склеены с ним. Отрицания-слова стоят сами по себе.
const PARTICLES: [&str; 2] = ["не", "ни"];
const DENIALS: [&str; 3] = ["нет", "нету", "нельзя"];
/// По кошачьему звуку в конце видно, что это пересказ, а не слова игрока.
const TAIL: &str = ", мяу";
const EDGE: &str = " ,.!?-—:;";
/// Знак между словами делит реплику на куски. Дефис — тоже, если он не внутри слова.
const BREAKS: &str = ",.!?;:—";

/// Кусок реплики: слово вместе со своим «не».
struct Piece {
    word: String,
    denies: bool,
    /// Перед ним знак препинания: через него соседей нет.
    is_fresh: bool,
}

/// Пересказ `say` реплики `line`, каким его услышат. `None` — не годится, и реплика прозвучит мурчанием.
pub(super) fn fix(line: &str, say: &str, category: &str) -> Option<String> {
    let text: Vec<&str> = say
        .split([' ', '\t', '\r', '\n'])
        .filter(|word| !word.is_empty())
        .collect();
    let text = text.join(" ");
    let text = text.trim_matches(|ch| EDGE.contains(ch));
    let is_plain = |&ch: &char| is_word(ch) || EDGE.contains(ch);
    if category != RUDE || !lowered(text).iter().all(is_plain) {
        return None;
    }
    let (was, now) = (words(line), words(text));
    let is_cat = |word: &str| PURRS.contains(&word);
    let kept = pieces(text).into_iter().map(|piece| piece.word);
    let kept: Vec<String> = kept
        .filter(|word| !is_cat(word) && !SOFT.contains(&&**word))
        .collect();
    // Осталось дело: хотя бы одно слово реплики длиннее предлога. И что-то убрано или уже заменено фильтром.
    let stays = now.iter().any(|word| {
        let is_own = was.contains(word) && !is_cat(word) && !PARTICLES.contains(&&**word);
        is_own && word.chars().count() >= 3
    });
    let is_softer = was.iter().any(|word| !now.contains(word) || is_cat(word));
    if !stays || !is_softer || !is_cut_from(&pieces(line), &kept) {
        return None;
    }
    let tail = if is_cat(now.last()?) { "" } else { TAIL };
    let text = format!("{text}{tail}");
    (text.chars().count() <= LONGEST && clean(&text, LONGEST).hits == 0).then_some(text)
}

/// Строчные, «ё» — как «е».
fn lowered(text: &str) -> Vec<char> {
    let low = text.chars().flat_map(char::to_lowercase);
    low.map(|ch| if ch == 'ё' { 'е' } else { ch }).collect()
}

fn is_word(ch: char) -> bool {
    matches!(ch, '0'..='9' | 'a'..='z' | 'а'..='я')
}

fn words(text: &str) -> Vec<String> {
    let low = lowered(text);
    let words = low.split(|&ch| !is_word(ch));
    words
        .filter(|word| !word.is_empty())
        .map(|word| word.iter().collect())
        .collect()
}

fn pieces(text: &str) -> Vec<Piece> {
    let low = lowered(text);
    let mut pieces = Vec::new();
    let mut word = String::new();
    // Частицы, которые ждут своего слова, и открывают ли они кусок.
    let (mut held, mut held_fresh) = (Vec::<String>::new(), false);
    let mut is_fresh = true;
    for i in 0..=low.len() {
        if let Some(&ch) = low.get(i).filter(|&&ch| is_word(ch)) {
            word.push(ch);
            continue;
        }
        if !word.is_empty() {
            let word = take(&mut word);
            if PARTICLES.contains(&&*word) {
                if held.is_empty() {
                    held_fresh = is_fresh;
                }
                held.push(word);
            } else if held.is_empty() {
                let denies = DENIALS.contains(&&*word);
                pieces.push(Piece {
                    word,
                    denies,
                    is_fresh,
                });
            } else {
                held.push(word);
                pieces.push(denial(&mut held, held_fresh));
            }
            is_fresh = false;
        }
        if breaks(&low, i) || i == low.len() {
            if !held.is_empty() {
                pieces.push(denial(&mut held, held_fresh));
            }
            is_fresh = true;
        }
    }
    pieces
}

fn denial(held: &mut Vec<String>, is_fresh: bool) -> Piece {
    Piece {
        word: take(held).join(" "),
        denies: true,
        is_fresh,
    }
}

fn breaks(low: &[char], i: usize) -> bool {
    match low.get(i) {
        Some('-') => {
            let is_inside = |i: usize| low.get(i).is_some_and(|&ch| is_word(ch));
            !(i > 0 && is_inside(i - 1) && is_inside(i + 1))
        }
        Some(&ch) => BREAKS.contains(ch),
        None => false,
    }
}

/// Получается ли пересказ из реплики одним вычёркиванием. Слово в ней может стоять дважды, поэтому перебираем, какое
/// из них осталось: сколько кусков пересказа уже нашлось, остался ли сосед слева и надо ли вычеркнуть следующий.
fn is_cut_from(line: &[Piece], kept: &[String]) -> bool {
    let mut states = BTreeSet::from([(0, false, false)]);
    for piece in line {
        let mut after = BTreeSet::new();
        for (found, left_stays, must_drop) in states {
            let (left_stays, must_drop) =
                (left_stays && !piece.is_fresh, must_drop && !piece.is_fresh);
            if !must_drop && kept.get(found) == Some(&piece.word) {
                after.insert((found + 1, true, false));
            }
            if !(piece.denies && left_stays) {
                after.insert((found, false, piece.denies));
            }
        }
        states = after;
    }
    states.iter().any(|&(found, ..)| found == kept.len())
}

#[test]
fn the_table_of_cases_is_the_same_for_the_service_and_the_server() {
    use mur_glitch_core::godot::Variant;
    let table = include_str!("../../../../tools/server/retell_cases.json");
    let table = Variant::from_json(table).unwrap();
    let cases = table.as_array().unwrap();
    assert!(cases.len() >= 50);
    for case in cases {
        let field = |key: &str| case.text(key, "").to_owned();
        let said = fix(&field("line"), &field("say"), &field("category"));
        assert_eq!(said.unwrap_or_default(), field("out"), "{}", field("about"));
    }
}
