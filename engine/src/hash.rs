//! hash() из Godot 4.7.2 (core/templates/hashfuncs.h): MurmurHash3 с начальным значением движка.
//! Игра берёт от него сиды и рисунок пород, поэтому числа должны совпасть до бита.

const SEED: u32 = 0x07f0_7c65;
/// Номер типа Array в Variant.
const ARRAY: u32 = 28;

/// hash(n) для целого числа.
pub fn int(n: i64) -> u32 {
    let mut v = n as u64;
    v = (!v).wrapping_add(v << 18);
    v ^= v >> 31;
    v = v.wrapping_mul(21);
    v ^= v >> 11;
    v = v.wrapping_add(v << 6);
    v ^= v >> 22;
    v as u32
}

/// hash([…]) для массива целых чисел.
pub fn ints(numbers: &[i64]) -> u32 {
    list(numbers.iter().map(|&n| int(n)))
}

/// hash([…]), когда в массиве не только числа: хэши его значений по порядку.
pub fn list(parts: impl IntoIterator<Item = u32>) -> u32 {
    finish(parts.into_iter().fold(mix(SEED, ARRAY), mix))
}

/// hash(Vector2i(x, y)).
pub fn vector2i(x: i32, y: i32) -> u32 {
    finish([x as u32, y as u32].into_iter().fold(SEED, mix))
}

/// hash(Vector3i(x, y, z)). Из z Godot берёт младшие 32 бита, поэтому сид можно отдавать целиком.
pub fn vector3i(x: i32, y: i32, z: i64) -> u32 {
    finish([x as u32, y as u32, z as u32].into_iter().fold(SEED, mix))
}

/// `String.hash()` и hash(строка).
pub fn text(line: &str) -> u32 {
    line.chars()
        .fold(5381, |h: u32, c| h.wrapping_mul(33).wrapping_add(c.into()))
}

fn mix(h: u32, word: u32) -> u32 {
    let part = word
        .wrapping_mul(0xcc9e_2d51)
        .rotate_left(15)
        .wrapping_mul(0x1b87_3593);
    (h ^ part)
        .rotate_left(13)
        .wrapping_mul(5)
        .wrapping_add(0xe654_6b64)
}

fn finish(h: u32) -> u32 {
    let h = (h ^ (h >> 16)).wrapping_mul(0x85eb_ca6b);
    let h = (h ^ (h >> 13)).wrapping_mul(0xc2b2_ae35);
    h ^ (h >> 16)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Ответы hash() в Godot 4.7.2.
    #[test]
    fn numbers_match_godot() {
        assert_eq!(
            [0, 1, -1, 31337, i64::MAX].map(int),
            [720020139, 357654460, 532412650, 179464685, 2317618108]
        );
        assert_eq!(ints(&[]), 4100093049);
        assert_eq!(ints(&[31337, 0x534b_5946, 1]), 2781196115);
        assert_eq!(ints(&[-5, 7]), 3198511689);
        assert_eq!(vector3i(-3, 7, 31337), 4044569236);
        assert_eq!(vector3i(1, 2, (3 << 32) + 5), 973972738);
    }
}
