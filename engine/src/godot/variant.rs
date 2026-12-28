//! Двоичный Variant — то, что в Godot пишет `var_to_bytes` и читает `bytes_to_var`.
//! Номера типов, флаги и выравнивание — `core/io/marshalls.cpp` Godot 4.7.2.

use crate::state::State;
use alloc::{string::String, vec::Vec};

/// Число записано в восьми байтах вместо четырёх.
const WIDE: u32 = 1 << 16;
/// Вложенность данных игры меньше десяти. Предел бережёт стек от испорченного файла.
pub(super) const DEPTH_MAX: usize = 100;

/// Значение Godot. Типов трёхмерной графики и ссылок на объекты в данных игры нет,
/// их чтение заканчивается отказом.
#[derive(Clone, Debug, PartialEq, State)]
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
#[derive(Clone, Debug, Default, PartialEq, State)]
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

    /// `var_to_bytes`: те же байты, что пишет Godot. Объявленных типов у массивов здесь нет.
    pub fn encode(&self) -> Vec<u8> {
        let mut writer = Writer(Vec::new());
        writer.value(self);
        writer.0
    }

    /// То же значение, а поля словарей в нём по порядку имён: так их пишет в текст Godot.
    pub fn sorted(self) -> Self {
        match self {
            Self::Array(items) => Self::Array(items.into_iter().map(Self::sorted).collect()),
            Self::Dictionary(Dictionary(fields)) => {
                let fields = fields.into_iter().map(|(key, value)| (key, value.sorted()));
                let mut fields: Vec<_> = fields.collect();
                fields.sort_by(|(a, _), (b, _)| a.as_str().cmp(&b.as_str()));
                Self::Dictionary(Dictionary(fields))
            }
            value => value,
        }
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

    /// Записать поле словаря. Прежнее меняется на своём месте, новое встаёт последним.
    /// Любое другое значение сначала становится пустым словарём.
    pub fn set(&mut self, key: &str, value: impl Into<Self>) {
        let value = value.into();
        if let Some(field) = self.get_mut(key) {
            *field = value;
            return;
        }
        if !matches!(self, Self::Dictionary(_)) {
            *self = Self::Dictionary(Dictionary::default());
        }
        if let Self::Dictionary(fields) = self {
            fields.0.push((key.into(), value));
        }
    }

    /// Поле, которое пишут, только когда в нём что-то есть. `None` убирает его.
    pub fn set_or_drop(&mut self, key: &str, value: Option<impl Into<Self>>) {
        match value {
            Some(value) => self.set(key, value),
            None => {
                if let Self::Dictionary(fields) = self {
                    fields.0.retain(|(name, _)| name.as_str() != Some(key));
                }
            }
        }
    }

    /// Забрать поле, на его месте останется `Nil`. Отсутствующее — тоже `Nil`.
    pub fn take(&mut self, key: &str) -> Self {
        let field = self.get_mut(key);
        field.map_or(Self::Nil, |value| core::mem::replace(value, Self::Nil))
    }
}

macro_rules! variant_from {
    ($($kind:ident($from:ty)),*) => {$(
        impl From<$from> for Variant {
            fn from(value: $from) -> Self {
                Self::$kind(value.into())
            }
        }
    )*};
}

variant_from!(
    Bool(bool),
    Int(u8),
    Int(u16),
    Int(i32),
    Int(u32),
    Int(i64),
    Float(f64),
    String(&str),
    Array(Vec<Self>),
    PackedByteArray(&[u8]),
    PackedByteArray(Vec<u8>),
    PackedInt32Array(Vec<i32>),
    Vector2i([i32; 2]),
    Vector2([f32; 2])
);

/// Массив из чего угодно, что превращается в значения.
impl<T: Into<Variant>> FromIterator<T> for Variant {
    fn from_iter<I: IntoIterator<Item = T>>(items: I) -> Self {
        Self::Array(items.into_iter().map(Into::into).collect())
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

struct Writer(Vec<u8>);

impl Writer {
    fn value(&mut self, value: &Variant) {
        match value {
            Variant::Nil => self.word(0),
            Variant::Bool(yes) => {
                self.word(1);
                self.word(u32::from(*yes));
            }
            Variant::Int(value) => match i32::try_from(*value) {
                Ok(short) => {
                    self.word(2);
                    self.ints(&[short]);
                }
                Err(_) => {
                    self.word(WIDE_INT);
                    self.0.extend(value.to_le_bytes());
                }
            },
            // Короткая запись — для чисел, которые она хранит точно.
            Variant::Float(value) if f64::from(*value as f32) == *value => {
                self.word(3);
                self.floats(&[*value as f32]);
            }
            Variant::Float(value) => {
                self.word(WIDE_FLOAT);
                self.0.extend(value.to_le_bytes());
            }
            Variant::String(text) => {
                self.word(4);
                self.bytes(text.as_bytes());
            }
            Variant::Vector2(point) => {
                self.word(5);
                self.floats(point);
            }
            Variant::Vector2i(cell) => {
                self.word(6);
                self.ints(cell);
            }
            Variant::Rect2(rect) => {
                self.word(7);
                self.floats(rect);
            }
            Variant::Rect2i(rect) => {
                self.word(8);
                self.ints(rect);
            }
            Variant::Vector3i(cell) => {
                self.word(10);
                self.ints(cell);
            }
            Variant::Color(color) => {
                self.word(20);
                self.floats(color);
            }
            Variant::StringName(text) => {
                self.word(21);
                self.bytes(text.as_bytes());
            }
            Variant::Dictionary(fields) => {
                self.list(27, &fields.0, |writer, (key, value)| {
                    writer.value(key);
                    writer.value(value);
                });
            }
            Variant::Array(items) => self.list(28, items, Self::value),
            Variant::PackedByteArray(bytes) => {
                self.word(29);
                self.bytes(bytes);
            }
            Variant::PackedInt32Array(numbers) => {
                self.list(30, numbers, |writer, number| writer.ints(&[*number]));
            }
            Variant::PackedInt64Array(numbers) => {
                self.list(31, numbers, |writer, number| {
                    writer.0.extend(number.to_le_bytes());
                });
            }
            Variant::PackedFloat32Array(numbers) => {
                self.list(32, numbers, |writer, number| writer.floats(&[*number]));
            }
            Variant::PackedFloat64Array(numbers) => {
                self.list(33, numbers, |writer, number| {
                    writer.0.extend(number.to_le_bytes());
                });
            }
            Variant::PackedStringArray(texts) => self.list(34, texts, |writer, text| {
                let mut text = text.as_bytes().to_vec();
                text.push(0);
                writer.bytes(&text);
            }),
            Variant::PackedVector2Array(points) => {
                self.list(35, points, |writer, point| writer.floats(point));
            }
            Variant::PackedColorArray(colors) => {
                self.list(37, colors, |writer, color| writer.floats(color));
            }
        }
    }

    fn word(&mut self, value: u32) {
        self.0.extend(value.to_le_bytes());
    }

    fn ints(&mut self, values: &[i32]) {
        values.iter().for_each(|&value| self.word(value as u32));
    }

    fn floats(&mut self, values: &[f32]) {
        values.iter().for_each(|value| self.word(value.to_bits()));
    }

    /// Длина и байты, дополненные нулями до четырёх.
    fn bytes(&mut self, bytes: &[u8]) {
        self.word(bytes.len() as u32);
        self.0.extend_from_slice(bytes);
        self.0.resize(self.0.len().next_multiple_of(4), 0);
    }

    fn list<T>(&mut self, kind: u32, items: &[T], write: impl Fn(&mut Self, &T)) {
        self.word(kind);
        self.word(items.len() as u32);
        items.iter().for_each(|item| write(self, item));
    }
}

const WIDE_INT: u32 = 2 | WIDE;
const WIDE_FLOAT: u32 = 3 | WIDE;
