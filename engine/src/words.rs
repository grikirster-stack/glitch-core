//! Первая буква строки: большая в начале предложения и маленькая после «—» и «:».

use alloc::string::String;

/// «слиток» → «Слиток» (`Tr.cap`).
pub(crate) fn capital(words: &str) -> String {
    let mut letters = words.chars();
    let first = letters.next().into_iter().flat_map(char::to_uppercase);
    first.chain(letters).collect()
}

/// «Слиток» → «слиток».
pub(crate) fn small(words: &str) -> String {
    let mut letters = words.chars();
    let first = letters.next().into_iter().flat_map(char::to_lowercase);
    first.chain(letters).collect()
}
