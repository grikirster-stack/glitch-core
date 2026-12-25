//! Двоичный Variant — то, что в Godot пишет `var_to_bytes` и читает `bytes_to_var`.
//! Номера типов, флаги и выравнивание — `core/io/marshalls.cpp` Godot 4.7.2.

use alloc::{string::String, vec::Vec};

/// Число записано в восьми байтах вместо четырёх.
const WIDE: u32 = 1 << 16;
/// Вложенность данных игры меньше десяти. Предел бережёт стек от испорченного файла.
pub(super) const DEPTH_MAX: usize = 100;

/// Значение Godot. Типов трёхмерной графики и ссылок на объекты в данных игры нет,
/// их чтение заканчивается отказом.
#[derive(Clone, Debug, PartialEq)]
pub enum Variant {
    Nil,
    Bool(bool),
    Int(i64),
    Float(f64),
    String(String),
    Vector2([f32; 2]),
    Vector2i([i32; 2]),
    /// Угол и размер.
    Rect2([f32; 4]),
    Rect2i([i32; 4]),
    Vector3i([i32; 3]),
    Color([f32; 4]),
    StringName(String),
    Dictionary(Dictionary),
    /// Объявленный тип элементов (`Array[int]`) не храним: значения несут свой.
    Array(Vec<Variant>),
    PackedByteArray(Vec<u8>),
    PackedInt32Array(Vec<i32>),
    PackedInt64Array(Vec<i64>),
    PackedFloat32Array(Vec<f32>),
    PackedFloat64Array(Vec<f64>),
    PackedStringArray(Vec<String>),
    PackedVector2Array(Vec<[f32; 2]>),
    PackedColorArray(Vec<[f32; 4]>),
}

/// Пары в том порядке, в котором их записала игра.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Dictionary(pub Vec<(Variant, Variant)>);

impl Dictionary {
    pub fn get(&self, key: &str) -> Option<&Variant> {
        let found = self.0.iter().find(|(name, _)| name.as_str() == Some(key));
        found.map(|(_, value)| value)
    }
}

impl Variant {
    /// `bytes_to_var`: байты после значения не читаются. `None` — данные повреждены.
    pub fn decode(bytes: &[u8]) -> Option<Self> {
        Reader(bytes).value(0)
    }

    /// Поле словаря по имени.
    pub fn get(&self, key: &str) -> Option<&Self> {
        self.as_dictionary()?.get(key)
    }

    pub fn as_dictionary(&self) -> Option<&Dictionary> {
        match self {
            Self::Dictionary(fields) => Some(fields),
            _ => None,
        }
    }

    /// Строка и имя (`StringName`) для словаря Godot — один и тот же ключ.
    pub fn as_str(&self) -> Option<&str> {
        match self {
            Self::String(text) | Self::StringName(text) => Some(text),
            _ => None,
        }
    }

    /// Число, как его понимает `int(…)`: дробная часть отбрасывается, `true` — единица.
    pub fn as_int(&self) -> Option<i64> {
        match *self {
            Self::Int(value) => Some(value),
            Self::Float(value) => Some(value as i64),
            Self::Bool(value) => Some(i64::from(value)),
            _ => None,
        }
    }

    pub fn as_float(&self) -> Option<f64> {
        match *self {
            Self::Float(value) => Some(value),
            _ => self.as_int().map(|value| value as f64),
        }
    }

    pub fn as_bytes(&self) -> Option<&[u8]> {
        match self {
            Self::PackedByteArray(bytes) => Some(bytes),
            _ => None,
        }
    }

    pub fn as_array(&self) -> Option<&[Self]> {
        match self {
            Self::Array(items) => Some(items),
            _ => None,
        }
    }

    /// Поле словаря, приведённое к числу: `int(d.get(key, default))`.
    pub fn int(&self, key: &str, default: i64) -> i64 {
        self.get(key).and_then(Self::as_int).unwrap_or(default)
    }

    pub fn float(&self, key: &str, default: f64) -> f64 {
        self.get(key).and_then(Self::as_float).unwrap_or(default)
    }

    /// `bool(d.get(key, default))`: любое число, кроме нуля, — да.
    pub fn flag(&self, key: &str, default: bool) -> bool {
        let value = self.get(key).and_then(Self::as_float);
        value.map_or(default, |value| value != 0.0)
    }

    pub fn text<'a>(&'a self, key: &str, default: &'a str) -> &'a str {
        self.get(key).and_then(Self::as_str).unwrap_or(default)
    }

    /// Массив словаря. Поля нет или в нём другое — пусто.
    pub fn list(&self, key: &str) -> &[Self] {
        self.get(key).and_then(Self::as_array).unwrap_or_default()
    }

    pub fn get_mut(&mut self, key: &str) -> Option<&mut Self> {
        let Self::Dictionary(fields) = self else {
            return None;
        };
        let mut fields = fields.0.iter_mut();
        let found = fields.find(|(name, _)| name.as_str() == Some(key));
        found.map(|(_, value)| value)
    }

    /// Забрать поле, на его месте останется `Nil`. Отсутствующее — тоже `Nil`.
    pub fn take(&mut self, key: &str) -> Self {
        let field = self.get_mut(key);
        field.map_or(Self::Nil, |value| core::mem::replace(value, Self::Nil))
    }
}

struct Reader<'a>(&'a [u8]);

impl<'a> Reader<'a> {
    fn value(&mut self, depth: usize) -> Option<Variant> {
        if depth > DEPTH_MAX {
            return None;
        }
        let header = self.word()?;
        Some(match header {
            0 => Variant::Nil,
            1 => Variant::Bool(self.word()? != 0),
            2 => Variant::Int(i64::from(self.word()? as i32)),
            WIDE_INT => Variant::Int(i64::from_le_bytes(self.array()?)),
            3 => Variant::Float(f64::from(f32::from_le_bytes(self.array()?))),
            WIDE_FLOAT => Variant::Float(f64::from_le_bytes(self.array()?)),
            4 => Variant::String(self.text()?),
            5 => Variant::Vector2(self.floats()?),
            6 => Variant::Vector2i(self.ints()?),
            7 => Variant::Rect2(self.floats()?),
            8 => Variant::Rect2i(self.ints()?),
            10 => Variant::Vector3i(self.ints()?),
            20 => Variant::Color(self.floats()?),
            21 => Variant::StringName(self.text()?),
            29 => {
                let count = self.count()?;
                Variant::PackedByteArray(self.padded(count)?.to_vec())
            }
            30 => Variant::PackedInt32Array(self.numbers(i32::from_le_bytes)?),
            31 => Variant::PackedInt64Array(self.numbers(i64::from_le_bytes)?),
            32 => Variant::PackedFloat32Array(self.numbers(f32::from_le_bytes)?),
            33 => Variant::PackedFloat64Array(self.numbers(f64::from_le_bytes)?),
            34 => Variant::PackedStringArray(self.list(Self::text)?),
            35 => Variant::PackedVector2Array(self.list(Self::floats)?),
            37 => Variant::PackedColorArray(self.list(Self::floats)?),
            _ => return self.container(header, depth),
        })
    }

    /// Словарь или массив. Старшие биты заголовка говорят, объявлен ли тип элементов.
    fn container(&mut self, header: u32, depth: usize) -> Option<Variant> {
        let declared = header >> 16;
        match header & 0xffff {
            27 if declared < 16 => {
                self.element_type(declared & 3)?;
                self.element_type(declared >> 2)?;
                let pair = |r: &mut Self| Some((r.value(depth + 1)?, r.value(depth + 1)?));
                Some(Variant::Dictionary(Dictionary(self.list(pair)?)))
            }
            28 if declared < 4 => {
                self.element_type(declared)?;
                Some(Variant::Array(self.list(|r| r.value(depth + 1))?))
            }
            _ => None,
        }
    }

    /// Пропустить объявленный тип: номер встроенного или имя класса.
    fn element_type(&mut self, kind: u32) -> Option<()> {
        match kind {
            0 => Some(()),
            1 => self.word().map(drop),
            _ => self.text().map(drop),
        }
    }

    fn take(&mut self, count: usize) -> Option<&'a [u8]> {
        let (head, tail) = self.0.split_at_checked(count)?;
        self.0 = tail;
        Some(head)
    }

    /// Байты и строки дополнены нулями до четырёх байт.
    fn padded(&mut self, count: usize) -> Option<&'a [u8]> {
        let bytes = self.take(count)?;
        self.take(count.wrapping_neg() % 4)?;
        Some(bytes)
    }

    fn array<const N: usize>(&mut self) -> Option<[u8; N]> {
        self.take(N)?.try_into().ok()
    }

    fn word(&mut self) -> Option<u32> {
        self.array().map(u32::from_le_bytes)
    }

    fn count(&mut self) -> Option<usize> {
        self.word()?.try_into().ok()
    }

    /// У строк внутри `PackedStringArray` в длину входит нулевой байт.
    fn text(&mut self) -> Option<String> {
        let count = self.count()?;
        let bytes = self.padded(count)?.split(|&b| b == 0).next()?;
        core::str::from_utf8(bytes).ok().map(String::from)
    }

    fn ints<const N: usize>(&mut self) -> Option<[i32; N]> {
        let mut out = [0; N];
        for value in &mut out {
            *value = self.word()? as i32;
        }
        Some(out)
    }

    fn floats<const N: usize>(&mut self) -> Option<[f32; N]> {
        Some(self.ints()?.map(|bits| f32::from_bits(bits as u32)))
    }

    /// Числа подряд. Длину сверяем с остатком данных до выделения памяти.
    fn numbers<T, const N: usize>(&mut self, convert: fn([u8; N]) -> T) -> Option<Vec<T>> {
        let count = self.count()?;
        let bytes = self.take(count.checked_mul(N)?)?;
        Some(bytes.as_chunks().0.iter().map(|&v| convert(v)).collect())
    }

    fn list<T>(&mut self, mut item: impl FnMut(&mut Self) -> Option<T>) -> Option<Vec<T>> {
        let count = self.count()?;
        let mut out = Vec::new();
        for _ in 0..count {
            out.push(item(self)?);
        }
        Some(out)
    }
}

const WIDE_INT: u32 = 2 | WIDE;
const WIDE_FLOAT: u32 = 3 | WIDE;
