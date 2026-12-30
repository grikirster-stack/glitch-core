//! Арифметика, которой нет в core, с теми же ответами, что у Godot на любом
//! процессоре: в правилах игры системной libm не пользуемся.

use crate::state::State;
use crate::terrain::wave;
use core::{
    f64::consts::{FRAC_PI_2, FRAC_PI_4, LN_2, PI, SQRT_2, TAU},
    ops::{Add, Div, Mul, Sub},
};

/// Вектор Godot. Составляющие — f32, а выражения с ними GDScript считает в f64
/// и округляет, только когда кладёт результат обратно в вектор.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Vec2 {
    pub x: f32,
    pub y: f32,
}

impl Vec2 {
    /// Vector2(x, y) из чисел GDScript.
    pub fn new(x: f64, y: f64) -> Self {
        Self {
            x: x as f32,
            y: y as f32,
        }
    }

    /// Сложение векторов идёт в f32.
    pub fn offset(self, x: f64, y: f64) -> Self {
        self + Self::new(x, y)
    }

    pub fn length(self) -> f64 {
        self.span().into()
    }

    fn span(self) -> f32 {
        sqrt((self.x * self.x + self.y * self.y).into()) as f32
    }

    pub fn distance_to(self, other: Self) -> f64 {
        (other - self).length()
    }

    /// Квадрат расстояния: по нему игра решает, кто ближе.
    pub fn distance_squared_to(self, other: Self) -> f64 {
        let Self { x, y } = other - self;
        (x * x + y * y).into()
    }

    /// Точка на доле пути до другой, `Vector2.lerp`.
    pub fn lerp(self, to: Self, share: f64) -> Self {
        self + (to - self) * share
    }

    /// Ближайшая целая точка.
    pub fn rounded(self) -> Self {
        Self::new(round(self.x()).into(), round(self.y()).into())
    }

    /// Угол к оси x, `Vector2.angle`.
    pub fn angle(self) -> f64 {
        f64::from(atan2(self.y(), self.x()) as f32)
    }

    /// Направление под таким углом, `Vector2.from_angle`.
    pub fn from_angle(angle: f64) -> Self {
        let angle = f64::from(angle as f32);
        Self::new(cos(angle), sin(angle))
    }

    /// Повернуть вокруг начала координат, `Vector2.rotated`.
    pub fn rotated(self, angle: f64) -> Self {
        let Self { x: cos, y: sin } = Self::from_angle(angle);
        Self {
            x: self.x * cos - self.y * sin,
            y: self.x * sin + self.y * cos,
        }
    }

    /// Скалярное произведение, `Vector2.dot`.
    pub fn dot(self, other: Self) -> f64 {
        (self.x * other.x + self.y * other.y).into()
    }

    /// Направление длиной в единицу. У нулевого вектора его нет.
    pub fn normalized(self) -> Self {
        let length = self.span();
        if length == 0. {
            return self;
        }
        Self {
            x: self.x / length,
            y: self.y / length,
        }
    }

    /// Тот же вектор, но не длиннее limit.
    pub fn limit_length(self, limit: f64) -> Self {
        let (length, limit) = (self.span(), limit as f32);
        if limit >= length {
            return self;
        }
        Self {
            x: self.x / length * limit,
            y: self.y / length * limit,
        }
    }

    /// Приближает вектор к другому не больше чем на step.
    pub fn move_toward(self, to: Self, step: f64) -> Self {
        const CLOSE: f32 = 0.00001;
        let way = to - self;
        let (length, step) = (way.span(), step as f32);
        if length <= step || length < CLOSE {
            return to;
        }
        let part = |way: f32| way / length * step;
        self + Self {
            x: part(way.x),
            y: part(way.y),
        }
    }

    pub fn x(self) -> f64 {
        self.x.into()
    }

    pub fn y(self) -> f64 {
        self.y.into()
    }
}

impl Add for Vec2 {
    type Output = Self;

    fn add(self, other: Self) -> Self {
        Self {
            x: self.x + other.x,
            y: self.y + other.y,
        }
    }
}

impl Sub for Vec2 {
    type Output = Self;

    fn sub(self, other: Self) -> Self {
        Self {
            x: self.x - other.x,
            y: self.y - other.y,
        }
    }
}

/// Vector2 * float считается в f32.
impl Mul<f64> for Vec2 {
    type Output = Self;

    fn mul(self, by: f64) -> Self {
        Self {
            x: self.x * by as f32,
            y: self.y * by as f32,
        }
    }
}

/// Vector2 / float — тоже в f32.
impl Div<f64> for Vec2 {
    type Output = Self;

    fn div(self, by: f64) -> Self {
        Self {
            x: self.x / by as f32,
            y: self.y / by as f32,
        }
    }
}

/// Наибольшее целое не больше x. Для координат мира и его клеток.
pub fn floor(x: f64) -> i32 {
    let whole = x as i32;
    whole - i32::from(f64::from(whole) > x)
}

/// Наименьшее целое не меньше x.
pub fn ceil(x: f64) -> i32 {
    -floor(-x)
}

/// Ближайшее целое, половина округляется от нуля.
pub fn round(x: f64) -> i32 {
    let half = if x < 0. { -0.5 } else { 0.5 };
    (x + half) as i32
}

/// Корень берёт сам процессор. IEEE 754 обещает у него верный последний бит, поэтому он одинаков на любом.
/// Больше из std брать нечего: остальные функции у каждой системы отвечают по-своему.
mod processor {
    extern crate std;

    pub fn root(x: f64) -> f64 {
        x.sqrt()
    }
}

/// Корень с правильным округлением до последнего бита.
pub fn sqrt(x: f64) -> f64 {
    // Правилам игры хватает обычных положительных чисел.
    if x < f64::MIN_POSITIVE && x != 0. {
        return f64::NAN;
    }
    processor::root(x)
}

/// Синус. Последний бит может не совпасть с `sin()` из Godot, до него считает `fine_sin`.
pub fn sin(angle: f64) -> f64 {
    if angle < 0. {
        -wave(-angle)
    } else {
        wave(angle)
    }
}

/// Синус угла от нуля до π с ответами `sin()` из Godot. Он медленнее обычного и нужен там, где
/// последний бит решает, наберётся ли целое.
pub fn fine_sin(angle: f64) -> f64 {
    let x = if angle > FRAC_PI_2 {
        Fine::sum(PI - angle, PI_TAIL)
    } else {
        Fine(angle, 0.)
    };
    let square = x * x;
    let mut sum = Fine(1., 0.);
    for n in (1..=12).rev() {
        let Fine(whole, rest) = square * sum / f64::from(2 * n * (2 * n + 1));
        let Fine(one, left) = Fine::sum(1., -whole);
        sum = Fine(one, left - rest);
    }
    (x * sum).0
}

/// Хвост числа π, который не поместился в f64.
pub(crate) const PI_TAIL: f64 = 1.224_646_799_147_353_2e-16;

/// Число из двух слагаемых: второе — то, что не поместилось в первое.
#[derive(Clone, Copy)]
struct Fine(f64, f64);

impl Fine {
    fn sum(a: f64, b: f64) -> Self {
        let whole = a + b;
        let part = whole - a;
        Self(whole, (a - (whole - part)) + (b - part))
    }
}

impl Mul for Fine {
    type Output = Self;

    fn mul(self, by: Self) -> Self {
        // Половины мантисс перемножаются без округления.
        let halves = |x: f64| {
            let top = f64::from_bits(x.to_bits() & !0x07FF_FFFF);
            (top, x - top)
        };
        let ((a, b), (c, d)) = (halves(self.0), halves(by.0));
        let whole = self.0 * by.0;
        let rest = (a * c - whole) + a * d + b * c + b * d;
        Self::sum(whole, rest + (self.0 * by.1 + self.1 * by.0))
    }
}

impl Div<f64> for Fine {
    type Output = Self;

    fn div(self, by: f64) -> Self {
        let whole = self.0 / by;
        let Self(back, rest) = Self(whole, 0.) * Self(by, 0.);
        Self::sum(whole, (self.0 - back - rest + self.1) / by)
    }
}

/// Косинус. Последние биты могут не совпасть с `cos()` из Godot: он нужен рисункам.
pub fn cos(angle: f64) -> f64 {
    sin(angle + FRAC_PI_2)
}

/// Угол вектора `(x, y)` от −π до π, вниз — плюс. Последние биты могут не совпасть
/// с `atan2()` из Godot: он нужен рисункам.
pub fn atan2(y: f64, x: f64) -> f64 {
    let (near, far) = (x.abs().min(y.abs()), x.abs().max(y.abs()));
    if far == 0. {
        return 0.;
    }
    // Арктангенс доли до единицы. Дальше tan(π/8) вычитаем восьмую оборота, и ряд сходится быстро.
    let share = near / far;
    let (turn, rest) = if share > SQRT_2 - 1. {
        (FRAC_PI_4, (share - 1.) / (share + 1.))
    } else {
        (0., share)
    };
    let square = -rest * rest;
    let mut sum = 0.;
    for n in (0..22).rev() {
        sum = sum * square + 1. / f64::from(2 * n + 1);
    }
    let sharp = turn + rest * sum;
    let steep = if y.abs() > x.abs() {
        FRAC_PI_2 - sharp
    } else {
        sharp
    };
    let angle = if x < 0. { PI - steep } else { steep };
    if y < 0. {
        -angle
    } else {
        angle
    }
}

/// Положительное число или ноль в степени от нуля и выше.
pub fn pow(base: f64, power: f64) -> f64 {
    if power == 0. {
        1.
    } else if base == 0. {
        0.
    } else {
        exp(power * ln(base))
    }
}

/// Натуральный логарифм обычного положительного числа с точностью до последних битов.
fn ln(x: f64) -> f64 {
    // x = m · 2^k, где m от √½ до √2. Ряд по s = (m − 1) / (m + 1) сходится за дюжину членов.
    let bits = x.to_bits();
    let mut k = (bits >> 52) as i32 - 1023;
    let mut m = f64::from_bits(bits & ((1 << 52) - 1) | 1023 << 52);
    if m > SQRT_2 {
        m *= 0.5;
        k += 1;
    }
    let s = (m - 1.) / (m + 1.);
    let square = s * s;
    let mut sum = 0.;
    for n in (0..12).rev() {
        sum = sum * square + 1. / f64::from(2 * n + 1);
    }
    2. * s * sum + f64::from(k) * LN_2
}

/// Экспонента с точностью до последних битов: затухания, громкость и степени.
pub fn exp(x: f64) -> f64 {
    // e^x = 2^k · e^rest, где rest не больше половины ln 2 и ряд сходится за дюжину членов.
    let k = round(x / LN_2);
    if k < -1022 {
        return 0.;
    }
    let rest = x - f64::from(k) * LN_2;
    let mut sum = 1.;
    for n in (1..=13).rev() {
        sum = 1. + sum * rest / f64::from(n);
    }
    sum * f64::from_bits(((1023 + k) as u64) << 52)
}

/// Плавная ступень от нуля до единицы, `smoothstep` из GDScript.
pub fn smoothstep(from: f64, to: f64, value: f64) -> f64 {
    let share = ((value - from) / (to - from)).clamp(0., 1.);
    share * share * (3. - 2. * share)
}

/// То же для шейдеров.
pub fn smooth(from: f32, to: f32, value: f32) -> f32 {
    let share = ((value - from) / (to - from)).clamp(0., 1.);
    share * share * (3. - 2. * share)
}

/// Быстро вначале, плавно в конце (`Motion.ease_out`).
pub fn ease_out(share: f64) -> f64 {
    let left = 1. - share.clamp(0., 1.);
    1. - left * left * left
}

/// Угол от нуля до полного круга (`fposmod(angle, TAU)`).
pub fn turn(angle: f64) -> f64 {
    let rest = angle % TAU;
    if rest < 0. {
        rest + TAU
    } else {
        rest
    }
}

/// Доля пути от угла к углу по короткой дуге (`lerp_angle`).
pub fn lerp_angle(from: f64, to: f64, share: f64) -> f64 {
    let way = (to - from) % TAU;
    let short = 2. * way % TAU - way;
    from + short * share
}

/// Приближает from к to не больше чем на step.
pub fn move_toward(from: f64, to: f64, step: f64) -> f64 {
    if (to - from).abs() <= step {
        to
    } else {
        from + (to - from).signum() * step
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Корень из обычного положительного числа одними целыми: так видно, что процессор округлил верно.
    fn root_by_integers(x: f64) -> f64 {
        const FRACTION: u32 = 52;
        let bits = x.to_bits();
        let exponent = (bits >> FRACTION) as i32 - 1023;
        // x = mantissa · 2^(exponent − 52). Чётная степень выносится из-под корня,
        // а мантисса сдвигается так, чтобы у целого корня было 54 бита.
        let mantissa = u128::from(bits & ((1 << FRACTION) - 1) | 1 << FRACTION);
        let odd = exponent & 1;
        let root = (mantissa << (FRACTION as i32 + 2 + odd)).isqrt() as u64;
        // Лишний бит округляем вверх: ровно половины у корня из 53-битного числа не бывает.
        let rounded = (root + 1) >> 1;
        let half = (exponent - odd) / 2;
        rounded as f64 * f64::from_bits(((1023 + half - FRACTION as i32) as u64) << FRACTION)
    }

    #[test]
    fn the_processor_rounds_the_root_to_the_last_bit() {
        let mut bits = 0x3ff0_0000_0000_0000_u64;
        for i in 0..200_000_u64 {
            let x = f64::from_bits(bits);
            assert_eq!(sqrt(x).to_bits(), root_by_integers(x).to_bits(), "{x:e}");
            // Мантиссы и степени без видимого порядка, от 2^-500 до 2^500.
            bits = (i.wrapping_mul(0x9e37_79b9_7f4a_7c15) >> 12) | (523 + i % 1000) << 52;
        }
        assert_eq!(
            [sqrt(0.), sqrt(1.), sqrt(144.), sqrt(2.25)],
            [0., 1., 12., 1.5]
        );
        assert!([-1., f64::NAN, f64::MIN_POSITIVE / 2.]
            .iter()
            .all(|&x| sqrt(x).is_nan()));
    }

    #[test]
    fn power_matches_the_library() {
        for i in 0..=1000 {
            let x = f64::from(i) / 500.;
            for power in [0., 0.5, 1., 1.25, 1.3, 2.75] {
                let (ours, theirs) = (pow(x, power), x.powf(power));
                assert!(
                    (ours - theirs).abs() < 1e-14,
                    "{x}^{power}: {ours} {theirs}"
                );
            }
        }
    }

    #[test]
    fn angle_matches_the_library() {
        for i in 0..2000 {
            let turn = f64::from(i) * 0.013;
            let (y, x) = (turn.sin() * (1. + turn), turn.cos() * (1. + turn));
            assert!((atan2(y, x) - y.atan2(x)).abs() < 1e-14, "{y} {x}");
        }
        assert_eq!(
            [atan2(0., 1.), atan2(1., 0.), atan2(0., 0.)],
            [0., FRAC_PI_2, 0.]
        );
        assert_eq!(atan2(0., -1.), PI);
    }

    /// Биты посчитал сам Godot. Обычный синус на половине этих углов промахивается.
    #[test]
    fn fine_sine_matches_godot_to_the_last_bit() {
        let godot = [
            (1, 6, 0x3fdf_ffff_ffff_ffff),
            (2, 6, 0x3feb_b67a_e858_4caa),
            (3, 6, 0x3ff0_0000_0000_0000),
            (4, 6, 0x3feb_b67a_e858_4cab),
            (5, 6, 0x3fdf_ffff_ffff_ffff),
            (7, 37, 0x3fe1_eb50_3e21_7547),
            (9, 37, 0x3fe6_245c_fba2_df8f),
            (14, 37, 0x3fed_b144_5451_c8c7),
            (19, 37, 0x3fef_f89e_652a_20e7),
            (21, 37, 0x3fef_4821_ecaa_0a78),
            (34, 37, 0x3fd0_2068_973d_5994),
        ];
        for (part, whole, bits) in godot {
            let angle = PI * f64::from(part) / f64::from(whole);
            assert_eq!(fine_sin(angle).to_bits(), bits, "π · {part} / {whole}");
        }
    }

    #[test]
    fn cells_left_of_zero_round_down() {
        assert_eq!([-0.1, 0., 0.9, 16., -16.].map(floor), [-1, 0, 0, 16, -16]);
        assert_eq!([6.5, 6.49, -6.5].map(round), [7, 6, -7]);
    }
}
