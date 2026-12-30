//! Двумерные OpenSimplex2 и OpenSimplex2S с настройками FBm из World._noise.
//! Порт используемой в Godot 4.7.2 части FastNoiseLite 1.1.0.
//! [Исходный алгоритм](https://github.com/Auburn/FastNoiseLite/blob/f7af54b56518aa659e1cf9fb103c0b6e36a833d9/Cpp/FastNoiseLite.h)
//! и [обёртка Godot](https://github.com/godotengine/godot/blob/4.7.2-stable/modules/noise/fastnoise_lite.cpp).

// FastNoiseLite © 2023 Jordan Peck и участники, лицензия MIT в engine/THIRD_PARTY.txt.

const SQRT_3: f32 = 1.732_050_8;
const SKEW: f32 = (SQRT_3 - 1.0) * 0.5;
const G: f32 = (3.0 - SQRT_3) / 6.0;
const DIAGONAL: f32 = 1.0 - 2.0 * G;

pub(crate) struct Noise {
    seed: i32,
    frequency: f32,
    octaves: u8,
    smooth: bool,
    amplitude: f32,
}

impl Noise {
    pub(crate) fn new(seed: i32, frequency: f32, octaves: u8, smooth: bool) -> Self {
        let mut total = 1.0;
        let mut gain = 0.5;
        for _ in 1..octaves {
            total += gain;
            gain *= 0.5;
        }
        Self {
            seed,
            frequency,
            octaves,
            smooth,
            amplitude: 1.0 / total,
        }
    }

    pub(crate) fn line(&self, x: f32) -> f32 {
        self.at(x, 0.0)
    }

    pub(crate) fn at(&self, x: f32, y: f32) -> f32 {
        // FastNoiseLite преобразует координаты один раз, до сложения октав.
        let mut x = x * self.frequency;
        let mut y = y * self.frequency;
        let skew = (x + y) * SKEW;
        x += skew;
        y += skew;
        let mut sum = 0.0;
        let mut amplitude = self.amplitude;
        for octave in 0..self.octaves {
            let seed = self.seed.wrapping_add(i32::from(octave));
            sum += sample(seed, x, y, self.smooth) * amplitude;
            x *= 2.0;
            y *= 2.0;
            amplitude *= 0.5;
        }
        sum
    }
}

/// Шум из случайных чисел в узлах сетки, `TYPE_VALUE` с частотой 1 и без октав.
pub(crate) struct Value {
    seed: i32,
}

impl Value {
    pub(crate) fn new(seed: i32) -> Self {
        Self { seed }
    }

    pub(crate) fn at(&self, x: f64, y: f64) -> f64 {
        let (x, y) = (x as f32, y as f32);
        let (i, j) = (fast_floor(x), fast_floor(y));
        let ease = |t: f32| t * t * (3.0 - 2.0 * t);
        let (across, down) = (ease(x - i as f32), ease(y - j as f32));
        let knot = |i, j| {
            let hash = corner(self.seed, i, j);
            let hash = hash.wrapping_mul(hash);
            (hash ^ (hash << 19)) as f32 * (1.0 / 2_147_483_648.0)
        };
        let row = |j| {
            let (left, right) = (knot(i, j), knot(i + 1, j));
            left + across * (right - left)
        };
        let (top, bottom) = (row(j), row(j + 1));
        f64::from(top + down * (bottom - top))
    }
}

fn corner(seed: i32, i: i32, j: i32) -> i32 {
    (seed ^ i.wrapping_mul(501_125_321) ^ j.wrapping_mul(1_136_930_381)).wrapping_mul(0x27d4_eb2d)
}

// В таблице FastNoiseLite пять раз повторяются 24 направления с шагом
// 15°, затем идут восемь с шагом 45°. Косинус сдвинут на четверть оборота.
const SINE: [f32; 24] = {
    let [a, b, c, d, e, f] = [
        0.130_526_19,
        0.382_683_43,
        0.608_761_4,
        0.793_353_3,
        0.923_879_5,
        0.991_444_9,
    ];
    [
        a, b, c, d, e, f, f, e, d, c, b, a, -a, -b, -c, -d, -e, -f, -f, -e, -d, -c, -b, -a,
    ]
};

fn gradient(seed: i32, i: i32, j: i32, x: f32, y: f32) -> f32 {
    let hash = corner(seed, i, j);
    let index = (((hash ^ (hash >> 15)) >> 1) & 127) as usize;
    let dir = if index < 120 {
        index % 24
    } else {
        1 + 3 * (index - 120)
    };
    x * SINE[dir] + y * SINE[(dir + 6) % 24]
}

// Повторяем FastFloor даже на отрицательных целых координатах.
fn fast_floor(x: f32) -> i32 {
    x as i32 - i32::from(x < 0.0)
}

fn sample(seed: i32, x: f32, y: f32, smooth: bool) -> f32 {
    let i = fast_floor(x);
    let j = fast_floor(y);
    let u = x - i as f32;
    let v = y - j as f32;
    let t = (u + v) * G;
    let x = u - t;
    let y = v - t;
    let radius = if smooth { 2.0 / 3.0 } else { 0.5 };

    // Сохраняем порядок операций f32 в весах двух диагональных вершин.
    // Другая группировка меняет отдельные тайлы вблизи порога генерации.
    let a = radius - x * x - y * y;
    let b = (2.0 * DIAGONAL * (1.0 / G - 2.0)) * t + (-2.0 * DIAGONAL * DIAGONAL + a);
    let first = if smooth || a > 0.0 {
        (a * a) * (a * a) * gradient(seed, i, j, x, y)
    } else {
        0.0
    };
    let opposite = if smooth || b > 0.0 {
        (b * b) * (b * b) * gradient(seed, i + 1, j + 1, x - DIAGONAL, y - DIAGONAL)
    } else {
        0.0
    };

    let neighbor = |dx: i32, dy: i32| {
        let shift = (dx + dy) as f32 * G;
        let vx = x + (shift - dx as f32);
        let vy = y + (shift - dy as f32);
        let r = radius - vx * vx - vy * vy;
        if r > 0.0 {
            (r * r) * (r * r) * gradient(seed, i + dx, j + dy, vx, vy)
        } else {
            0.0
        }
    };
    if !smooth {
        let middle = if y > x {
            neighbor(0, 1)
        } else {
            neighbor(1, 0)
        };
        return (first + middle + opposite) * 99.836_85;
    }

    let mut value = first + opposite;
    let diff = u - v;
    if t > G {
        value += if u + diff > 1.0 {
            neighbor(2, 1)
        } else {
            neighbor(0, 1)
        };
        value += if v - diff > 1.0 {
            neighbor(1, 2)
        } else {
            neighbor(1, 0)
        };
    } else {
        value += if u + diff < 0.0 {
            neighbor(-1, 0)
        } else {
            neighbor(1, 0)
        };
        value += if v < diff {
            neighbor(0, -1)
        } else {
            neighbor(0, 1)
        };
    }
    value * 18.241_962
}

#[cfg(test)]
mod tests {
    use super::Noise;

    // Биты f32 из get_noise_1d и get_noise_2d в Godot 4.7.2 при сиде мира 31337.
    #[test]
    fn godot_height_and_hills() {
        let height = Noise::new(31337, 0.0065, 4, true);
        let hills = Noise::new(31337 + 11, 0.021, 2, false);
        assert_eq!(height.line(1.0).to_bits(), 0xbc7f_024a);
        assert_eq!(height.line(639.0).to_bits(), 0x3d6b_273c);
        assert_eq!(hills.line(113.0).to_bits(), 0xbdf5_bc61);
        assert_eq!(hills.line(639.0).to_bits(), 0xbe51_ae6e);
    }

    #[test]
    fn godot_caves_and_coal() {
        let cave = Noise::new(31337 + 23, 0.042, 3, true);
        let detail = Noise::new(31337 + 37, 0.075, 2, false);
        let coal = Noise::new(31337 + 71, 0.13, 2, false);
        assert_eq!(cave.at(204.0, 46.5).to_bits(), 0x3ef1_94b7);
        assert_eq!(detail.at(158.6, 124.465).to_bits(), 0x3e8a_78fc);
        assert_eq!(coal.at(71.0, 142.0).to_bits(), 0xbf16_5023);
    }
}
