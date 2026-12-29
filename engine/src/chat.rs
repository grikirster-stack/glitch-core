//! Чат в общем мире (docs/chat.md): готовые фразы и свой текст, из которого фильтр убирает грубое и личное.

mod filter;
mod lists;
mod rules;

pub use filter::{clean, clean_digits, digits_in, is_name, purr, tidy, Clean, LONGEST, PURRS};
pub use rules::{Line, Mode, Note, Talker, Words, PHRASES};
