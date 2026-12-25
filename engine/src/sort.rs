//! Сортировка Array.sort_custom из Godot 4.7.2 (core/templates/sort_array.h).
//! Она нестабильна: порядок равных элементов зависит от шагов алгоритма.
//! Игра на него опирается, например когда выбирает, какая лава застынет первой,
//! поэтому `sort_by` из Rust здесь даёт другой результат.

// SortArray © участники Godot Engine, лицензия MIT в engine/THIRD_PARTY.txt.

use alloc::vec::Vec;

/// Отрезки короче досортировываются вставками, без перестановки равных.
const THRESHOLD: usize = 16;

/// Сортирует как `array.sort_custom(less)` в GDScript.
pub fn sort_custom<T: Copy>(items: &mut [T], less: impl Fn(&T, &T) -> bool) {
    if items.is_empty() {
        return;
    }
    introsort(items, &less, 2 * items.len().ilog2());
    for last in 1..items.len() {
        let mut at = last;
        while at > 0 && less(&items[at], &items[at - 1]) {
            items.swap(at, at - 1);
            at -= 1;
        }
    }
}

fn introsort<T: Copy>(mut items: &mut [T], less: &impl Fn(&T, &T) -> bool, mut depth: u32) {
    while items.len() > THRESHOLD {
        if depth == 0 {
            heapsort(items, less);
            return;
        }
        depth -= 1;
        let cut = partition(items, less);
        let (left, right) = items.split_at_mut(cut);
        introsort(right, less, depth);
        items = left;
    }
}

fn partition<T: Copy>(items: &mut [T], less: &impl Fn(&T, &T) -> bool) -> usize {
    let mut pivot = median(items, less);
    let mut first = 0;
    let mut last = items.len();
    loop {
        while first != pivot && less(&items[first], &items[pivot]) {
            first += 1;
        }
        last -= 1;
        while last != pivot && less(&items[pivot], &items[last]) {
            last -= 1;
        }
        if first >= last {
            return first;
        }
        // Опорный элемент переезжает вместе с обменом, следим за его местом.
        if pivot == first {
            pivot = last;
        } else if pivot == last {
            pivot = first;
        }
        items.swap(first, last);
        first += 1;
    }
}

/// Место среднего из первого, срединного и последнего элементов.
fn median<T>(items: &[T], less: &impl Fn(&T, &T) -> bool) -> usize {
    let (a, b, c) = (0, items.len() / 2, items.len() - 1);
    let below = |i: usize, j: usize| less(&items[i], &items[j]);
    if below(a, b) {
        if below(b, c) {
            b
        } else if below(a, c) {
            c
        } else {
            a
        }
    } else if below(a, c) {
        a
    } else if below(b, c) {
        c
    } else {
        b
    }
}

fn heapsort<T: Copy>(items: &mut [T], less: &impl Fn(&T, &T) -> bool) {
    for parent in (0..items.len() / 2).rev() {
        sift(items, parent, less);
    }
    for last in (1..items.len()).rev() {
        items.swap(0, last);
        sift(&mut items[..last], 0, less);
    }
}

/// adjust_heap: дыра спускается до листа, затем значение поднимается к своему месту.
fn sift<T: Copy>(items: &mut [T], top: usize, less: &impl Fn(&T, &T) -> bool) {
    let value = items[top];
    let mut hole = top;
    let mut child = 2 * hole + 2;
    while child < items.len() {
        if less(&items[child], &items[child - 1]) {
            child -= 1;
        }
        items[hole] = items[child];
        hole = child;
        child = 2 * (child + 1);
    }
    if child == items.len() {
        items[hole] = items[child - 1];
        hole = child - 1;
    }
    items[hole] = value;
    raise(items, hole, top, less);
}

/// push_heap: элемент поднимается к своему месту, но не выше top.
pub(crate) fn raise<T: Copy>(
    items: &mut [T],
    mut hole: usize,
    top: usize,
    less: &impl Fn(&T, &T) -> bool,
) {
    let value = items[hole];
    while hole > top {
        let parent = (hole - 1) / 2;
        if !less(&items[parent], &value) {
            break;
        }
        items[hole] = items[parent];
        hole = parent;
    }
    items[hole] = value;
}

/// pop_heap: вершина кучи уходит, порядок остальных — как в движке.
pub(crate) fn pop<T: Copy>(heap: &mut Vec<T>, less: &impl Fn(&T, &T) -> bool) -> Option<T> {
    let last = heap.len().checked_sub(1)?;
    heap.swap(0, last);
    let best = heap.pop();
    if last > 1 {
        sift(heap, 0, less);
    }
    best
}
