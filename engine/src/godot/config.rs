//! Текстовый ConfigFile: `profile.cfg`, `saves.cfg`, `sketches.cfg`.
//! Разбор — `core/io/config_file.cpp` и `core/variant/variant_parser.cpp` Godot 4.7.2.
//! Дробь с длинной записью Rust читает точно, а сам Godot ошибается в последнем знаке.

use super::{variant::DEPTH_MAX, Dictionary, Variant};
use alloc::{borrow::ToOwned, format, string::String, vec::Vec};

#[derive(Clone, Debug, Default, PartialEq)]
pub struct ConfigFile {
    /// Раздел, поле и значение в порядке файла.
    pub values: Vec<(String, String, Variant)>,
}

impl ConfigFile {
    /// Ошибка несёт поля до испорченного места: игра продолжает с ними, а не с пустым файлом.
    pub fn parse(text: &[u8]) -> Result<Self, Self> {
        let mut config = Self::default();
        match config.read(Parser(text)) {
            Some(()) => Ok(config),
            None => Err(config),
        }
    }

    pub fn get(&self, section: &str, key: &str) -> Option<&Variant> {
        let found = self.values.iter().find(|v| v.0 == section && v.1 == key);
        found.map(|(_, _, value)| value)
    }

    fn read(&mut self, mut parser: Parser) -> Option<()> {
        let mut section = String::new();
        let mut key = Vec::new();
        while let Some(c) = parser.byte() {
            match c {
                b';' => parser.comment(),
                b'[' if key.is_empty() => {
                    let name = parser.section()?;
                    if !name.is_empty() {
                        section = name;
                    }
                }
                b'"' => key = parser.string()?.into_bytes(),
                b'=' => {
                    let value = parser.value(0)?;
                    let name = String::from_utf8_lossy(&key).into_owned();
                    key.clear();
                    self.set(&section, name, value);
                }
                0..=b' ' => {}
                _ => key.push(c),
            }
        }
        Some(())
    }

    /// Пустое значение в Godot удаляет поле.
    pub fn set(&mut self, section: &str, key: impl Into<String>, value: Variant) {
        let key = key.into();
        let found = self
            .values
            .iter()
            .position(|v| v.0 == section && v.1 == key);
        match (found, value) {
            (Some(at), Variant::Nil) => drop(self.values.remove(at)),
            (Some(at), value) => self.values[at].2 = value,
            (None, Variant::Nil) => {}
            (None, _) if key.is_empty() => {}
            (None, value) => self.values.push((section.to_owned(), key, value)),
        }
    }

    /// Поля другого файла ложатся поверх своих.
    pub fn cover(&mut self, over: Self) {
        for (section, key, value) in over.values {
            self.set(&section, key, value);
        }
    }

    /// Файл, каким его записал бы Godot. Умеет то, из чего состоят настройки: числа, «да»
    /// и «нет», строки, их списки и словари. Поле другого вида при чтении пропадёт.
    pub fn text(&self) -> String {
        self.write_text(false)
    }

    /// В альбоме схемы значений известны. Разрешаем координаты и массивы,
    /// а в настройках по-прежнему отказываемся переписывать незнакомые поля.
    pub(crate) fn album_text(&self) -> String {
        self.write_text(true)
    }

    fn write_text(&self, album: bool) -> String {
        let mut text = String::new();
        let mut written: Vec<&str> = Vec::new();
        for (section, ..) in &self.values {
            if written.contains(&section.as_str()) {
                continue;
            }
            let gap = if written.is_empty() { "" } else { "\n" };
            text += &format!("{gap}[{section}]\n\n");
            for (_, key, value) in self.values.iter().filter(|v| v.0 == *section) {
                text += &format!("{key}={}\n", literal(value, album));
            }
            written.push(section);
        }
        text
    }
}

impl Variant {
    /// Значение из JSON: в ConfigFile оно записано так же.
    pub fn from_json(text: &str) -> Option<Self> {
        Self::parse_json(text).ok()
    }

    /// То же, а `Err` — номер строки, на которой разбор споткнулся. Сама ошибка бывает и чуть выше: незакрытую кавычку
    /// видно только на следующей.
    pub fn parse_json(text: &str) -> Result<Self, usize> {
        let mut parser = Parser(text.as_bytes());
        let value = parser.value(0);
        let is_whole = parser.0.iter().all(|&c| c <= b' ');
        value.filter(|_| is_whole).ok_or_else(|| {
            let read = &text.as_bytes()[..text.len() - parser.0.len()];
            1 + read.iter().filter(|&&c| c == b'\n').count()
        })
    }

    /// Значение одной строкой JSON. Чего в нём не бывает — точек, цветов, упакованных списков, — то `null`.
    pub fn to_json(&self) -> String {
        match self {
            Self::Bool(value) => format!("{value}"),
            Self::Int(value) => format!("{value}"),
            Self::Float(value) if value.is_finite() => format!("{value:?}"),
            Self::String(text) | Self::StringName(text) => escaped(text),
            Self::Array(items) => {
                let items: Vec<_> = items.iter().map(Self::to_json).collect();
                format!("[{}]", items.join(","))
            }
            Self::Dictionary(Dictionary(fields)) => {
                let fields = fields.iter().map(|(name, value)| {
                    // Имя поля в JSON — всегда строка, а в словаре Godot бывает и числом.
                    let name = name
                        .as_str()
                        .map_or_else(|| escaped(&name.to_json()), escaped);
                    format!("{name}:{}", value.to_json())
                });
                format!("{{{}}}", fields.collect::<Vec<_>>().join(","))
            }
            _ => "null".into(),
        }
    }
}

/// Строка JSON: управляющие знаки в ней пишут кодом.
fn escaped(text: &str) -> String {
    let mut out = String::from("\"");
    for c in text.chars() {
        match c {
            '"' | '\\' => out.extend(['\\', c]),
            '\n' => out.push_str("\\n"),
            c if c < ' ' => out += &format!("\\u{:04x}", u32::from(c)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

/// Строка в кавычках, как её пишут и ConfigFile, и JSON.
pub(crate) fn quoted(text: &str) -> String {
    let text = text.replace('\\', "\\\\").replace('"', "\\\"");
    format!("\"{text}\"")
}

fn numbers<T: core::fmt::Debug>(name: &str, values: &[T]) -> String {
    use core::fmt::Write;
    let mut out = format!("{name}(");
    for (i, value) in values.iter().enumerate() {
        if i > 0 {
            out.push_str(", ");
        }
        write!(out, "{value:?}").unwrap();
    }
    out.push(')');
    out
}

fn literal(value: &Variant, album: bool) -> String {
    match value {
        Variant::Bool(value) => format!("{value}"),
        Variant::Int(value) => format!("{value}"),
        Variant::Float(value) if value.is_nan() => "nan".into(),
        Variant::Float(value) => format!("{value:?}"),
        Variant::String(text) => quoted(text),
        Variant::PackedStringArray(v) => format!(
            "PackedStringArray({})",
            v.iter().map(|s| quoted(s)).collect::<Vec<_>>().join(", ")
        ),
        _ if !album && !matches!(value, Variant::Dictionary(_) | Variant::Array(_)) => {
            "null".into()
        }
        Variant::StringName(text) => format!("&{}", quoted(text)),
        Variant::Array(items) => format!(
            "[{}]",
            items
                .iter()
                .map(|item| literal(item, album))
                .collect::<Vec<_>>()
                .join(", ")
        ),
        Variant::Vector2i(v) => numbers("Vector2i", v),
        Variant::Vector2(v) => numbers("Vector2", v),
        Variant::Vector3i(v) => numbers("Vector3i", v),
        Variant::Rect2(v) => numbers("Rect2", v),
        Variant::Rect2i(v) => numbers("Rect2i", v),
        Variant::Color(v) => numbers("Color", v),
        Variant::PackedByteArray(v) => numbers("PackedByteArray", v),
        Variant::PackedInt32Array(v) => numbers("PackedInt32Array", v),
        Variant::PackedInt64Array(v) => numbers("PackedInt64Array", v),
        Variant::PackedFloat32Array(v) => numbers("PackedFloat32Array", v),
        Variant::PackedFloat64Array(v) => numbers("PackedFloat64Array", v),
        Variant::PackedVector2Array(v) => numbers("PackedVector2Array", v.as_flattened()),
        Variant::PackedColorArray(v) => numbers("PackedColorArray", v.as_flattened()),
        Variant::Dictionary(Dictionary(fields)) if fields.is_empty() => "{}".into(),
        Variant::Dictionary(Dictionary(fields)) => {
            let fields = fields.iter();
            let fields = fields
                .map(|(key, value)| format!("{}: {}", literal(key, album), literal(value, album)));
            let mut fields: Vec<_> = fields.collect();
            if !album {
                fields.sort();
            }
            format!("{{\n{}\n}}", fields.join(",\n"))
        }
        Variant::Nil => "null".into(),
    }
}

enum Token {
    Sign(u8),
    Word(String),
    Text(String),
    Name(String),
    Int(i64),
    Float(f64),
}

struct Parser<'a>(&'a [u8]);

impl Parser<'_> {
    fn byte(&mut self) -> Option<u8> {
        let (&first, rest) = self.0.split_first()?;
        self.0 = rest;
        Some(first)
    }

    fn comment(&mut self) {
        while self.byte().is_some_and(|c| c != b'\n') {}
    }

    /// Имя раздела до закрывающей скобки. Скобку внутри имени Godot пишет как `\]`.
    fn section(&mut self) -> Option<String> {
        let mut name = Vec::new();
        loop {
            match self.byte()? {
                b']' if name.last() == Some(&b'\\') => {
                    name.pop();
                    name.push(b']');
                }
                b']' => break,
                c => name.push(c),
            }
        }
        Some(
            String::from_utf8_lossy(&name)
                .trim_matches(|c| c <= ' ')
                .to_owned(),
        )
    }

    /// Строка после открывающей кавычки. Переносы и табуляции внутри неё лежат как есть.
    fn string(&mut self) -> Option<String> {
        let mut bytes = Vec::new();
        loop {
            let byte = match self.byte()? {
                b'"' => return Some(String::from_utf8_lossy(&bytes).into_owned()),
                b'\\' => match self.byte()? {
                    b'b' => 8,
                    b't' => b'\t',
                    b'n' => b'\n',
                    b'f' => 12,
                    b'r' => b'\r',
                    // Сам Godot кодов символов не пишет, но в JSON от другой программы они бывают.
                    b'u' => {
                        let mut room = [0; 4];
                        bytes.extend(self.unicode()?.encode_utf8(&mut room).bytes());
                        continue;
                    }
                    b'U' => return None,
                    c => c,
                },
                c => c,
            };
            bytes.push(byte);
        }
    }

    /// Четыре шестнадцатеричные цифры после `\u`.
    fn half(&mut self) -> Option<u16> {
        let (digits, rest) = self.0.split_first_chunk::<4>()?;
        self.0 = rest;
        u16::from_str_radix(core::str::from_utf8(digits).ok()?, 16).ok()
    }

    /// Символ по коду. Из двух половин он состоит, если в шестнадцать бит не влез.
    fn unicode(&mut self) -> Option<char> {
        let first = self.half()?;
        if !(0xD800..0xDC00).contains(&first) {
            return char::from_u32(first.into());
        }
        self.0 = self.0.strip_prefix(b"\\u")?;
        let pair = [first, self.half()?];
        char::decode_utf16(pair).next()?.ok()
    }

    fn token(&mut self) -> Option<Token> {
        loop {
            return Some(match self.byte()? {
                b';' => {
                    self.comment();
                    continue;
                }
                1..=b' ' => continue,
                b'"' => Token::Text(self.string()?),
                b'&' if self.byte()? == b'"' => Token::Name(self.string()?),
                c @ (b'[' | b']' | b'{' | b'}' | b'(' | b')' | b',' | b':') => Token::Sign(c),
                c if inside_word(c) => self.word(c)?,
                _ => return None,
            });
        }
    }

    /// Число или имя: `-1.5e-7`, `true`, `-inf`, `PackedByteArray`.
    fn word(&mut self, first: u8) -> Option<Token> {
        let end = self.0.iter().position(|&c| !inside_word(c));
        let (rest, tail) = self.0.split_at(end.unwrap_or(self.0.len()));
        self.0 = tail;
        let mut word = String::from(char::from(first));
        word.push_str(core::str::from_utf8(rest).ok()?);
        let digits = word.trim_start_matches('-');
        if !digits.starts_with(|c: char| c.is_ascii_digit()) {
            return Some(Token::Word(word));
        }
        if digits.contains(['.', 'e', 'E']) {
            return word.parse().ok().map(Token::Float);
        }
        word.parse().ok().map(Token::Int)
    }

    fn sign(&mut self, expected: u8) -> Option<()> {
        matches!(self.token()?, Token::Sign(c) if c == expected).then_some(())
    }

    fn value(&mut self, depth: usize) -> Option<Variant> {
        let token = self.token()?;
        self.value_from(token, depth)
    }

    fn value_from(&mut self, token: Token, depth: usize) -> Option<Variant> {
        if depth > DEPTH_MAX {
            return None;
        }
        Some(match token {
            Token::Int(value) => Variant::Int(value),
            Token::Float(value) => Variant::Float(value),
            Token::Text(text) => Variant::String(text),
            Token::Name(text) => Variant::StringName(text),
            Token::Sign(b'[') => {
                Variant::Array(self.list(b']', |p, token| p.value_from(token, depth + 1))?)
            }
            Token::Sign(b'{') => Variant::Dictionary(Dictionary(self.list(b'}', |p, token| {
                let key = p.value_from(token, depth + 1)?;
                p.sign(b':')?;
                Some((key, p.value(depth + 1)?))
            })?)),
            Token::Sign(_) => return None,
            Token::Word(name) => match name.as_str() {
                "true" => Variant::Bool(true),
                "false" => Variant::Bool(false),
                "null" => Variant::Nil,
                "Vector2" => Variant::Vector2(self.floats()?.try_into().ok()?),
                "Vector2i" => Variant::Vector2i(self.ints()?.try_into().ok()?),
                "Rect2" => Variant::Rect2(self.floats()?.try_into().ok()?),
                "Rect2i" => Variant::Rect2i(self.ints()?.try_into().ok()?),
                "Vector3i" => Variant::Vector3i(self.ints()?.try_into().ok()?),
                "Color" => Variant::Color(self.floats()?.try_into().ok()?),
                "PackedByteArray" => {
                    let bytes = self.numbers()?.into_iter().map(|v| int(v) as u8);
                    Variant::PackedByteArray(bytes.collect())
                }
                "PackedInt32Array" => Variant::PackedInt32Array(self.ints()?),
                "PackedInt64Array" => {
                    Variant::PackedInt64Array(self.numbers()?.into_iter().map(int).collect())
                }
                "PackedFloat32Array" => Variant::PackedFloat32Array(self.floats()?),
                "PackedFloat64Array" => {
                    Variant::PackedFloat64Array(self.numbers()?.into_iter().map(float).collect())
                }
                "PackedStringArray" => {
                    Variant::PackedStringArray(self.arguments(|token| match token {
                        Token::Text(text) => Some(text),
                        _ => None,
                    })?)
                }
                "PackedVector2Array" => {
                    Variant::PackedVector2Array(self.floats()?.as_chunks().0.to_vec())
                }
                "PackedColorArray" => {
                    Variant::PackedColorArray(self.floats()?.as_chunks().0.to_vec())
                }
                // `Array[int]([1, 2])` — объявленный тип пропускаем, как в двоичном виде.
                "Array" | "Dictionary" => {
                    self.sign(b'[')?;
                    while !matches!(self.token()?, Token::Sign(b']')) {}
                    self.sign(b'(')?;
                    let value = self.value(depth + 1)?;
                    self.sign(b')')?;
                    value
                }
                name => Variant::Float(special(name)?),
            },
        })
    }

    /// Элементы через запятую до закрывающей скобки.
    fn list<T>(
        &mut self,
        close: u8,
        mut item: impl FnMut(&mut Self, Token) -> Option<T>,
    ) -> Option<Vec<T>> {
        let mut out = Vec::new();
        loop {
            match self.token()? {
                Token::Sign(c) if c == close => return Some(out),
                Token::Sign(b',') if !out.is_empty() => {
                    let token = self.token()?;
                    if matches!(token, Token::Sign(c) if c == close) {
                        return Some(out);
                    }
                    out.push(item(self, token)?);
                }
                token if out.is_empty() => out.push(item(self, token)?),
                _ => return None,
            }
        }
    }

    fn arguments<T>(&mut self, item: impl Fn(Token) -> Option<T>) -> Option<Vec<T>> {
        self.sign(b'(')?;
        self.list(b')', |_, token| item(token))
    }

    fn numbers(&mut self) -> Option<Vec<Variant>> {
        self.arguments(|token| match token {
            Token::Int(value) => Some(Variant::Int(value)),
            Token::Float(value) => Some(Variant::Float(value)),
            Token::Word(name) => special(&name).map(Variant::Float),
            _ => None,
        })
    }

    fn ints(&mut self) -> Option<Vec<i32>> {
        Some(self.numbers()?.into_iter().map(|v| int(v) as i32).collect())
    }

    fn floats(&mut self) -> Option<Vec<f32>> {
        Some(
            self.numbers()?
                .into_iter()
                .map(|v| float(v) as f32)
                .collect(),
        )
    }
}

fn inside_word(c: u8) -> bool {
    c.is_ascii_alphanumeric() || matches!(c, b'_' | b'.' | b'+' | b'-')
}

fn special(name: &str) -> Option<f64> {
    match name {
        "inf" => Some(f64::INFINITY),
        "-inf" | "inf_neg" => Some(f64::NEG_INFINITY),
        "nan" => Some(f64::NAN),
        _ => None,
    }
}

fn int(value: Variant) -> i64 {
    value.as_int().unwrap_or_default()
}

fn float(value: Variant) -> f64 {
    value.as_float().unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::vec;

    #[test]
    fn config_keeps_typed_fields_inside_machine_arrays() {
        let data = Variant::Array(vec![
            Variant::StringName("Карта".into()),
            Variant::Vector2i([4, -2]),
            Variant::Vector2([0.0, -0.5]),
            Variant::Rect2i([1, 2, 3, 4]),
            Variant::Rect2([0.5, 0.0, 0.0, 1.0]),
            Variant::Vector3i([-4, 3, 0]),
            Variant::Color([0.4, 1.0, 0.0, 0.6]),
            Variant::PackedByteArray(vec![1, 255, 0]),
            Variant::PackedInt32Array(vec![-1, 0, 1]),
            Variant::PackedInt64Array(vec![i64::MAX, i64::MIN]),
            Variant::PackedFloat32Array(vec![0.01, -2.0]),
            Variant::PackedFloat64Array(vec![0.0, -0.01, 3.125]),
            Variant::PackedStringArray(vec!["Кот".into(), "Усы".into()]),
            Variant::PackedVector2Array(vec![[1.5, -1.0], [0.0, 0.5]]),
            Variant::PackedColorArray(vec![[0.0, 1.0, 0.2, 0.7]]),
            Variant::Array(Vec::new()),
        ]);
        let mut machine = Variant::Nil;
        machine.set("fields", data);
        let mut file = ConfigFile::default();
        file.set("sketches", "list", Variant::Array(vec![machine]));
        assert_eq!(
            ConfigFile::parse(file.album_text().as_bytes()).unwrap(),
            file
        );
    }
    #[test]
    fn json_is_read_like_a_config_value() {
        let text = r#" {"t":"Дверь \"раз\" \u043c\u044f\u0443 \ud83d\ude3a","c":[[0,-1,1.5],[]],"b":true,"n":null} "#;
        let json = Variant::from_json(text).unwrap();
        assert_eq!(json.text("t", ""), "Дверь \"раз\" мяу 😺");
        let numbers = Variant::Array(vec![0.into(), (-1).into(), 1.5.into()]);
        assert_eq!(json.list("c"), [numbers, Variant::Array(Vec::new())]);
        assert!(json.flag("b", false) && json.get("n") == Some(&Variant::Nil));
        let deep = "[".repeat(1 << 16);
        for bad in ["", "{", "[1,2] 3", r#""\ud83d""#, r#""\u12""#, &deep] {
            assert_eq!(Variant::from_json(bad), None, "{bad:.9}");
        }
        let text = r#"{"t":"Дверь \"раз\"\n\\ \u0007мяу","c":[[0,-1,1.5],[]],"b":true,"n":null}"#;
        assert_eq!(Variant::from_json(text).unwrap().to_json(), text);
        let odd = Variant::Array(vec![f64::NAN.into(), Variant::Vector2i([1, 2])]);
        assert_eq!(odd.to_json(), "[null,null]");
    }
}
