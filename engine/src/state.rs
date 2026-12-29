//! Мир целиком байтами: всё, что меняется, до последнего бита. Файл сохранения помнит не всё — тени
//! в нём снова ждут у вентиляции, вещи лежат, случай другой. А тот, кто входит в сетевую игру, должен
//! получить ровно тот мир, в котором уже играют.
//!
//! Каждый тип мира несёт `#[derive(State)]` (engine/derive). Добавили поле — оно уже в снимке.

pub use mur_glitch_derive::State;

use alloc::{
    boxed::Box,
    collections::{BTreeMap, BTreeSet, VecDeque},
    string::String,
    sync::Arc,
    vec::Vec,
};
use core::cmp::Ordering;

pub trait State: Sized {
    fn write(&self, out: &mut Vec<u8>);
    /// Прочесть своё и сдвинуть `input` дальше. `None` — байты не от этого типа.
    fn read(input: &mut &[u8]) -> Option<Self>;

    /// Список без длины. Карты мира — сотни тысяч байт, и те пишутся и читаются разом.
    fn write_list(list: &[Self], out: &mut Vec<u8>) {
        list.iter().for_each(|item| item.write(out));
    }

    fn read_list(count: usize, input: &mut &[u8]) -> Option<Vec<Self>> {
        (0..count).map(|_| Self::read(input)).collect()
    }
}

/// Список не длиннее оставшихся байт: испорченная длина не должна просить гигабайты.
fn count(input: &mut &[u8]) -> Option<usize> {
    let count = u32::read(input)? as usize;
    (count <= input.len()).then_some(count)
}

fn write_all<'a, T: State + 'a>(
    count: usize,
    list: impl Iterator<Item = &'a T>,
    out: &mut Vec<u8>,
) {
    (count as u32).write(out);
    list.for_each(|item| item.write(out));
}

fn read_all<T: State, L: FromIterator<T>>(input: &mut &[u8]) -> Option<L> {
    let count = count(input)?;
    (0..count).map(|_| T::read(input)).collect()
}

impl State for u8 {
    fn write(&self, out: &mut Vec<u8>) {
        out.push(*self);
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        let (&byte, rest) = input.split_first()?;
        *input = rest;
        Some(byte)
    }

    fn write_list(list: &[Self], out: &mut Vec<u8>) {
        out.extend_from_slice(list);
    }

    fn read_list(count: usize, input: &mut &[u8]) -> Option<Vec<Self>> {
        let (list, rest) = input.split_at_checked(count)?;
        *input = rest;
        Some(list.to_vec())
    }
}

macro_rules! numbers {
    ($($number:ty)*) => {$(
        impl State for $number {
            fn write(&self, out: &mut Vec<u8>) {
                out.extend(self.to_le_bytes());
            }

            fn read(input: &mut &[u8]) -> Option<Self> {
                let (bytes, rest) = input.split_first_chunk()?;
                *input = rest;
                Some(Self::from_le_bytes(*bytes))
            }
        }
    )*};
}

numbers!(i8 u16 i16 u32 i32 u64 i64 f32 f64);

impl State for usize {
    fn write(&self, out: &mut Vec<u8>) {
        (*self as u64).write(out);
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        u64::read(input)?.try_into().ok()
    }
}

impl State for bool {
    fn write(&self, out: &mut Vec<u8>) {
        out.push((*self).into());
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        match u8::read(input)? {
            0 => Some(false),
            1 => Some(true),
            _ => None,
        }
    }
}

impl State for Ordering {
    fn write(&self, out: &mut Vec<u8>) {
        (*self as i8).write(out);
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        Some(match i8::read(input)? {
            -1 => Self::Less,
            0 => Self::Equal,
            1 => Self::Greater,
            _ => return None,
        })
    }
}

impl State for String {
    fn write(&self, out: &mut Vec<u8>) {
        (self.len() as u32).write(out);
        out.extend(self.as_bytes());
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        let count = count(input)?;
        let (words, rest) = input.split_at(count);
        *input = rest;
        core::str::from_utf8(words).ok().map(Into::into)
    }
}

impl<T: State> State for Option<T> {
    fn write(&self, out: &mut Vec<u8>) {
        self.is_some().write(out);
        if let Some(value) = self {
            value.write(out);
        }
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        Some(if bool::read(input)? {
            Some(T::read(input)?)
        } else {
            None
        })
    }
}

impl<T: State> State for Box<T> {
    fn write(&self, out: &mut Vec<u8>) {
        T::write(self, out);
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        T::read(input).map(Self::new)
    }
}

impl<T: State> State for Arc<T> {
    fn write(&self, out: &mut Vec<u8>) {
        T::write(self, out);
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        T::read(input).map(Self::new)
    }
}

impl<T: State, const N: usize> State for [T; N] {
    fn write(&self, out: &mut Vec<u8>) {
        T::write_list(self, out);
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        T::read_list(N, input)?.try_into().ok()
    }
}

macro_rules! lists {
    ($($list:ty)*) => {$(
        impl<T: State> State for $list {
            fn write(&self, out: &mut Vec<u8>) {
                (self.len() as u32).write(out);
                T::write_list(self, out);
            }

            fn read(input: &mut &[u8]) -> Option<Self> {
                let count = count(input)?;
                T::read_list(count, input).map(Into::into)
            }
        }
    )*};
}

lists!(Vec<T> Box<[T]>);

impl<T: State> State for VecDeque<T> {
    fn write(&self, out: &mut Vec<u8>) {
        write_all(self.len(), self.iter(), out);
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        read_all(input)
    }
}

impl<T: State + Ord> State for BTreeSet<T> {
    fn write(&self, out: &mut Vec<u8>) {
        write_all(self.len(), self.iter(), out);
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        read_all(input)
    }
}

impl<K: State + Ord, V: State> State for BTreeMap<K, V> {
    fn write(&self, out: &mut Vec<u8>) {
        (self.len() as u32).write(out);
        for (key, value) in self {
            key.write(out);
            value.write(out);
        }
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        read_all::<(K, V), _>(input)
    }
}

macro_rules! tuples {
    ($(($($name:ident)*))*) => {$(
        impl<$($name: State),*> State for ($($name,)*) {
            fn write(&self, out: &mut Vec<u8>) {
                #[allow(non_snake_case)]
                let ($($name,)*) = self;
                $($name.write(out);)*
            }

            fn read(input: &mut &[u8]) -> Option<Self> {
                Some(($($name::read(input)?,)*))
            }
        }
    )*};
}

tuples!((A)(A B)(A B C)(A B C D)(A B C D E));
