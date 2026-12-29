//! Base64, каким его пишет и читает Godot (`Marshalls.raw_to_base64`, `Marshalls.base64_to_raw`): одна строка без пробелов.

use alloc::{string::String, vec::Vec};

const DIGITS: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

pub(crate) fn encode(data: &[u8]) -> String {
    let mut text = String::with_capacity(data.len().div_ceil(3) * 4);
    for chunk in data.chunks(3) {
        let mut group = [0; 4];
        group[1..=chunk.len()].copy_from_slice(chunk);
        let bits = u32::from_be_bytes(group);
        for i in 0..4 {
            let digit = ((bits >> (18 - 6 * i)) & 63) as usize;
            text.push(if i > chunk.len() {
                '='
            } else {
                DIGITS[digit] as char
            });
        }
    }
    text
}

fn digit(c: u8) -> Option<u8> {
    match c {
        b'A'..=b'Z' => Some(c - b'A'),
        b'a'..=b'z' => Some(c - b'a' + 26),
        b'0'..=b'9' => Some(c - b'0' + 52),
        b'+' => Some(62),
        b'/' => Some(63),
        _ => None,
    }
}

/// `None` — так Base64 не пишут.
pub(crate) fn decode(text: &str) -> Option<Vec<u8>> {
    if text.is_empty() || !text.len().is_multiple_of(4) {
        return None;
    }
    let (groups, _) = text.as_bytes().as_chunks::<4>();
    let mut bytes = Vec::with_capacity(groups.len() * 3);
    for (i, &[a, b, c, d]) in groups.iter().enumerate() {
        let (a, b) = (digit(a)?, digit(b)?);
        bytes.push((a << 2) | (b >> 4));
        let last = i + 1 == groups.len();
        if last && c == b'=' && d == b'=' {
            break;
        }
        let c = digit(c)?;
        bytes.push((b << 4) | (c >> 2));
        if last && d == b'=' {
            break;
        }
        bytes.push((c << 6) | digit(d)?);
    }
    Some(bytes)
}
