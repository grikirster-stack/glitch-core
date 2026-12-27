//! Снимок мира — это мегабайт, в котором почти всё повторяется. В дороге он вдесятеро меньше: вместо повтора
//! пишем, откуда и сколько взять.

use crate::code::{read_whole, whole};

/// Повтор короче дешевле послать как есть.
const SHORTEST: usize = 6;
/// Больше снимков не бывает. Испорченная длина не должна просить гигабайты.
const LARGEST: usize = 1 << 26;

pub(crate) fn squeeze(data: &[u8]) -> Vec<u8> {
    const SLOTS: u32 = 16;
    // Где в последний раз встретились такие четыре байта. Ноль — нигде.
    let mut seen = vec![0; 1 << SLOTS];
    let mut out = Vec::new();
    whole(data.len() as u64, &mut out);
    let (mut plain, mut at) = (0, 0);
    while let Some(head) = data.get(at..at + 4) {
        let head = u32::from_le_bytes(head.try_into().unwrap());
        let slot = head.wrapping_mul(0x9E37_79B1) >> (32 - SLOTS);
        let earlier = std::mem::replace(&mut seen[slot as usize], at + 1);
        let same = match earlier {
            0 => 0,
            earlier => {
                let pairs = data[at..].iter().zip(&data[earlier - 1..]);
                pairs.take_while(|(here, there)| here == there).count()
            }
        };
        if same < SHORTEST {
            at += 1;
            continue;
        }
        whole((at - plain) as u64, &mut out);
        out.extend(&data[plain..at]);
        whole(same as u64, &mut out);
        whole((at + 1 - earlier) as u64, &mut out);
        at += same;
        plain = at;
    }
    whole((data.len() - plain) as u64, &mut out);
    out.extend(&data[plain..]);
    out
}

/// `None` — данные испорчены.
pub(crate) fn unsqueeze(mut data: &[u8]) -> Option<Vec<u8>> {
    let input = &mut data;
    let size = usize::try_from(read_whole(input)?).ok();
    let size = size.filter(|&size| size <= LARGEST)?;
    let mut out = Vec::with_capacity(size);
    loop {
        let plain = usize::try_from(read_whole(input)?).ok()?;
        let (bytes, rest) = input.split_at_checked(plain)?;
        out.extend(bytes);
        *input = rest;
        if out.len() >= size {
            return (out.len() == size && input.is_empty()).then_some(out);
        }
        let same = usize::try_from(read_whole(input)?).ok()?;
        let back = usize::try_from(read_whole(input)?).ok()?;
        let from = out.len().checked_sub(back).filter(|_| back > 0)?;
        if same > size - out.len() {
            return None;
        }
        // Повтор может заходить на самого себя.
        for i in from..from + same {
            out.push(out[i]);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn everything_comes_back_and_repeats_take_no_room() {
        let mut dice = 7_u32;
        let mut noise = |count: usize| -> Vec<u8> {
            let bytes = (0..count).map(|_| {
                dice = dice.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                (dice >> 24) as u8
            });
            bytes.collect()
        };
        let word = noise(40);
        for data in [
            Vec::new(),
            vec![1],
            vec![7; 100_000],
            noise(5000),
            word.repeat(300),
            [noise(9), vec![0; 40], word.clone(), noise(3), word].concat(),
        ] {
            let packed = squeeze(&data);
            assert!(unsqueeze(&packed).as_ref() == Some(&data));
            assert!(unsqueeze(&packed[..packed.len() - 1]).is_none());
        }
        assert!(squeeze(&vec![7; 100_000]).len() < 16);
    }

    #[test]
    fn spoiled_data_is_refused() {
        // Длина на гигабайты, повтор дальше начала и длиннее целого.
        assert!(unsqueeze(&[255, 255, 255, 255, 127, 0]).is_none());
        assert!(unsqueeze(&[9, 1, 5, 8, 2, 0]).is_none());
        assert!(unsqueeze(&[9, 1, 5, 8, 0, 0]).is_none());
        assert!(unsqueeze(&[9, 1, 5, 9, 1, 0]).is_none());
        assert_eq!(unsqueeze(&[9, 1, 5, 8, 1, 0]), Some(vec![5; 9]));
    }
}
