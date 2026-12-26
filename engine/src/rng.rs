//! Последовательность RandomNumberGenerator из Godot 4.7.2.
//! Правила выборки — `core/math/random_pcg.{h,cpp}` Godot,
//! алгоритм [PCG32 XSH-RR](https://www.pcg-random.org/) — M. E. O’Neill.

const MULTIPLIER: u64 = 6_364_136_223_846_793_005;
// Godot передаёт PCG_DEFAULT_INC_64 как номер потока, а не готовое приращение.
const INCREMENT: u64 = (1_442_695_040_888_963_407 << 1) | 1;

#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Rng(u64);

impl Default for Rng {
    /// Случай, которому сида не дали: у RandomNumberGenerator он всегда один.
    fn default() -> Self {
        Self::new(12_047_754_176_567_800_795_u64 as i64)
    }
}

impl Rng {
    pub(crate) fn new(seed: i64) -> Self {
        // Первый шаг из нуля даёт INCREMENT. После прибавления сида нужен ещё шаг.
        let mut rng = Self(INCREMENT.wrapping_add(seed as u64));
        rng.word();
        rng
    }

    /// Продолжить последовательность с места, где её оставил прошлый этап.
    pub(crate) fn resume(state: i64) -> Self {
        Self(state as u64)
    }

    pub(crate) fn state(&self) -> i64 {
        self.0 as i64
    }

    /// `rng.randf() < share` в GDScript, где сравнение идёт в f64.
    pub(crate) fn chance(&mut self, share: f64) -> bool {
        f64::from(self.randf()) < share
    }

    /// `randf_range`, результат которого в GDScript сразу становится f64.
    pub(crate) fn between(&mut self, from: f32, to: f32) -> f64 {
        f64::from(self.range(from, to))
    }

    /// То же для пары из баланса.
    pub(crate) fn span(&mut self, [from, to]: [f64; 2]) -> f64 {
        self.between(from as f32, to as f32)
    }

    /// Номер варианта из count, как `rng.randi() % count` в GDScript.
    pub(crate) fn pick(&mut self, count: usize) -> usize {
        self.word() as usize % count
    }

    /// Перемешивание Фишера — Йетса с конца, как в Lore._shuffle и тайниках руин.
    pub(crate) fn shuffle<T>(&mut self, list: &mut [T]) {
        for i in (1..list.len()).rev() {
            list.swap(i, self.int(0, i as i32) as usize);
        }
    }

    pub(crate) fn word(&mut self) -> u32 {
        let old = self.0;
        self.0 = old.wrapping_mul(MULTIPLIER).wrapping_add(INCREMENT);
        let x = ((old ^ (old >> 18)) >> 27) as u32;
        x.rotate_right((old >> 59) as u32)
    }

    pub(crate) fn randf(&mut self) -> f32 {
        let zeros = self.word().leading_zeros();
        if zeros == 32 {
            return 0.0; // Второе слово в этом случае не расходуется.
        }
        // Аналог ldexp без libm. Степень двойки от -32 до -63 точно представима в f32.
        let scale = f32::from_bits((127 - 32 - zeros) << 23);
        (self.word() | 0x8000_0001) as f32 * scale
    }

    pub(crate) fn range(&mut self, from: f32, to: f32) -> f32 {
        self.randf() * (to - from) + from
    }

    pub(crate) fn int(&mut self, from: i32, to: i32) -> i32 {
        let offset = match from.abs_diff(to) {
            0 => return from,
            u32::MAX => self.word(),
            diff => {
                let count = diff + 1;
                // Отбрасываем первые 2^32 % count значений, чтобы все остатки
                // встречались поровну и следующий вызов шёл с того же шага, что в Godot.
                let skip = count.wrapping_neg() % count;
                loop {
                    let value = self.word();
                    if value >= skip {
                        break value % count;
                    }
                }
            }
        };
        from.min(to).wrapping_add_unsigned(offset)
    }
}

#[cfg(test)]
mod tests {
    use super::Rng;

    #[test]
    fn godot_472_world_seeds() {
        // Godot 4.7.2 ed1daf0bf. Вещественные результаты сняты через
        // PackedByteArray.encode_float и decode_u32 без округления при выводе.
        let cases = [
            (
                31337,
                -3143920029255928569,
                0x3f04a48b,
                6,
                0xbf7e2756,
                2782247187534954734,
            ),
            (
                4242,
                748695878776107324,
                0x3e1d7357,
                13,
                0x4069f6a8,
                5338188415499125839,
            ),
            (
                12345,
                -7751912382566491497,
                0x3e810ba3,
                -6,
                0x3fef4834,
                5288669666918256702,
            ),
            (
                i64::MIN + 31337,
                6079452007598847239,
                0x3f0bcb05,
                0,
                0xbeb059f0,
                -6441124849319821074,
            ),
        ];
        for (seed, start, unit, int, range, end) in cases {
            let mut rng = Rng::new(seed);
            assert_eq!(rng.state(), start);
            assert_eq!(rng.randf().to_bits(), unit);
            assert_eq!(rng.int(18, -7), int);
            assert_eq!(rng.range(-1.25, 4.75).to_bits(), range);
            assert_eq!(rng.state(), end);
        }
    }

    #[test]
    fn godot_472_bounds() {
        let mut rng = Rng::new(31337);
        assert_eq!(rng.int(3, 3), 3);
        assert_eq!(rng.range(9.5, 9.5), 9.5);
        assert_eq!(rng.int(i32::MIN, 0), -1349051764);
        assert_eq!(rng.int(i32::MAX, i32::MIN), 1027153256);
        assert_eq!(rng.state(), -1715312395392254347);

        let mut zero = Rng(0);
        assert_eq!(zero.randf(), 0.0);
        assert_eq!(zero.state(), 2885390081777926815);
    }
}
