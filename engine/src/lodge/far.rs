//! Дальняя почта: почтальон Снега везёт письма друзьям в остальные края, те дают ему по флажку, а флажки вешают под крышу почты.
//! Когда на месте все шесть, друзья прилетают сюда на вечер и сидят на крыше. Что уже отвезли, знает мир —
//! [`crate::world::Lodge`].

use super::{pair, Pair, Voice};
use crate::{
    campaign::{scenery::beacon_bulb, sketch::Pen},
    catalog::Rgba,
    globe::emblem,
    math::sin,
    state::State,
    terrain::Biome,
};

const LETTERS: usize = 6;

/// В какой край письмо и кому из двоих оно.
pub const FAR: [(Biome, Voice); LETTERS] = [
    (Biome::Mushroom, Voice::Second),
    (Biome::City, Voice::Second),
    (Biome::Mountains, Voice::Second),
    (Biome::Hell, Voice::Second),
    (Biome::Forest, Voice::First),
    (Biome::Bones, Voice::Second),
];

/// Сколько сценок играют за вечер друзей и сколько их всего.
pub(crate) const TALES: u8 = 3;
pub(crate) const GATHERS: i64 = 6;

/// Что уже отвезли. Здесь всё только прибавляется, поэтому края одной вселенной сводят это через «или».
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct FarMail(u16);

impl FarMail {
    /// Из записи: флажок бывает только за письмо, а письмо — только из сумки.
    pub(crate) fn read(saved: i64) -> Self {
        let lands = (1 << LETTERS) - 1;
        let is_taken = saved & 1;
        let given = (saved >> 1) & (lands * is_taken);
        let hung = saved >> (1 + LETTERS) & given;
        Self((is_taken | given << 1 | hung << (1 + LETTERS)) as u16)
    }

    pub(crate) fn number(self) -> i64 {
        self.0.into()
    }

    pub(crate) fn with(self, other: Self) -> Self {
        Self(self.0 | other.0)
    }

    /// Сумка с письмами у котика.
    pub fn is_taken(self) -> bool {
        self.0 & 1 == 1
    }

    /// Отдали ли письмо под этим номером и висит ли уже флажок за него.
    pub fn is_given(self, letter: usize) -> bool {
        self.0 >> (1 + letter) & 1 == 1
    }

    pub fn is_hung(self, letter: usize) -> bool {
        self.0 >> (1 + LETTERS + letter) & 1 == 1
    }

    pub(crate) fn take(self) -> Self {
        Self(self.0 | 1)
    }

    pub(crate) fn give(self, letter: usize) -> Self {
        Self(self.0 | 1 << (1 + letter))
    }

    pub(crate) fn hang(self, letter: usize) -> Self {
        Self(self.0 | 1 << (1 + LETTERS + letter))
    }

    /// Сколько писем уже отдали.
    pub(crate) fn given(self) -> i64 {
        (0..LETTERS).filter(|&letter| self.is_given(letter)).count() as i64
    }

    /// Первый флажок, который привезли и ещё не повесили.
    pub(crate) fn brought(self) -> Option<usize> {
        (0..LETTERS).find(|&letter| self.is_given(letter) && !self.is_hung(letter))
    }

    /// Все шесть на месте.
    pub fn is_done(self) -> bool {
        (0..LETTERS).all(|letter| self.is_hung(letter))
    }
}

/// Что с маяком Снега: лампа его обычного цвета, а когда приехала гирлянда из Ёлочного леса — красная, жёлтая и зелёная по
/// очереди. Цвета переходят друг в друга, а с «Меньше глитча» не меняются.
pub(super) fn beacon_lamp(has_garland: bool, age: f64, calm: bool) -> Rgba {
    const USUAL: Rgba = Rgba::opaque(0xFFE08A);
    const TURN: f64 = 2.0;
    if !has_garland || calm {
        return USUAL;
    }
    let colors = [BULBS[0], BULBS[1], BULBS[2]];
    let (number, share) = ((age / TURN) as usize, age / TURN % 1.0);
    let [now, next] = [number, number + 1].map(|number| colors[number % colors.len()]);
    now.lerp(next, ((share - 0.7) / 0.3).max(0.0))
}

/// Приехала ли гирлянда для маяка: её шлют вместе с флажком Ёлочного леса.
pub(super) fn has_garland(far: FarMail) -> bool {
    let letter = FAR.iter().position(|(land, _)| *land == Biome::Forest);
    letter.is_some_and(|letter| far.is_hung(letter))
}

/// Лампочки гирлянды на башне маяка, от его подножия.
pub(super) fn draw_beacon_bulbs(pen: &mut Pen, age: f64) {
    for number in 0..18 {
        let (x, y) = beacon_bulb(number);
        let bulb = BULBS[number % BULBS.len()];
        let breath = 0.5 + 0.5 * sin(age * 1.7 + number as f64 * 1.3);
        pen.rect(
            (x - 2.5, y - 2.5, 5.0, 5.0),
            bulb.alpha(0.16 + 0.2 * breath),
        );
        pen.rect((x - 1.0, y - 1.0, 2.0, 2.0), bulb);
    }
}

/// Откуда этот гость и кто он там.
pub(super) fn guest(number: u8) -> Option<(&'static Pair, Voice)> {
    let (land, _) = FAR.get(usize::from(number / 2))?;
    Some((pair(*land)?, Voice::BOTH[usize::from(number % 2)]))
}

// ---------------------------------------------------------------------- РИСУНОК

/// Где на крыше сидят гости: от угла дома на земле. Конёк ровный, у труб теплее, а кому места не хватило — те на скатах.
pub(super) const ROOF: [(f64, f64); 2 * LETTERS] = [
    (14.0, -87.0),
    (29.0, -96.0),
    (46.0, -105.0),
    (60.0, -105.0),
    (84.0, -105.0),
    (97.0, -105.0),
    (126.0, -105.0),
    (139.0, -105.0),
    (164.0, -105.0),
    (178.0, -105.0),
    (195.0, -96.0),
    (210.0, -87.0),
];
/// А это места для тех, кто играет: первое — посередине, остальные — на трубах, где теплее всего, и на краях крыши.
pub(super) const FREE: [(f64, f64); 5] = [
    (111.5, -105.0),
    (71.7, -123.0),
    (152.3, -123.0),
    (-2.0, -78.0),
    (226.0, -78.0),
];
/// Верёвка под карнизом: откуда и докуда она тянется, и через сколько точек на ней флажки.
const ROPE: (f64, f64, f64) = (6.0, 218.0, -70.0);
const FIRST: f64 = 22.0;
const APART: f64 = 36.0;
/// Сторона значка края и флажка вокруг него.
const MARK: f64 = 7.0;
const FLAG: f64 = 11.0;
/// Лампочки гирлянд.
const BULBS: [Rgba; 4] = [
    Rgba::opaque(0xFF6B5E),
    Rgba::opaque(0xFFD75E),
    Rgba::opaque(0x7FE08A),
    Rgba::opaque(0x7FB9EE),
];
const CORD: Rgba = Rgba::opaque(0xC9B79A);
const CLOTH: Rgba = Rgba::opaque(0xFFF8EA);
const HEM: Rgba = Rgba::opaque(0x3A2620);

/// Верёвка с флажками. Пока сумку не взяли, её нет, а потом видно и пустые места.
pub(super) fn draw_flags(pen: &mut Pen, far: FarMail) {
    if !far.is_taken() {
        return;
    }
    let (left, right, y) = ROPE;
    pen.rect((left, y, right - left, 1.0), CORD);
    for (letter, (land, _)) in FAR.iter().enumerate() {
        let middle = FIRST + APART * letter as f64;
        if far.is_hung(letter) {
            draw_flag(pen, *land, (middle - FLAG * 0.5, y));
        } else {
            pen.rect((middle - 1.0, y, 2.0, 3.0), CORD);
        }
    }
}

/// Флажок края: белый лоскут с его значком.
fn draw_flag(pen: &mut Pen, land: Biome, (left, top): (f64, f64)) {
    let (color, rows) = emblem(land);
    let color = Rgba::opaque(color);
    pen.rect((left - 1.0, top, FLAG + 2.0, FLAG + 1.0), HEM);
    pen.rect((left, top + 1.0, FLAG, FLAG - 1.0), CLOTH);
    pen.rect((left - 1.0, top, FLAG + 2.0, 1.0), color);
    let corner = (left + (FLAG - MARK) * 0.5, top + 2.0);
    for (y, row) in (0u8..).zip(rows.split(' ')) {
        for (x, dot) in (0u8..).zip(row.chars()) {
            let ink = match dot {
                '#' => color.lerp(HEM, 0.12),
                '+' => color.lerp(HEM, 0.4),
                '*' => color.lerp(HEM, 0.25),
                _ => continue,
            };
            let at = (corner.0 + f64::from(x), corner.1 + f64::from(y));
            pen.rect((at.0, at.1, 1.0, 1.0), ink);
        }
    }
}

/// Гирлянда под карнизом: висит, пока идёт вечер друзей. `glows` — одни огоньки: их рисуют там, где темнота не гасит.
pub(super) fn draw_garland(pen: &mut Pen, age: f64, glows: bool) {
    const COUNT: usize = 22;
    let (left, right) = (-8.0, 232.0);
    let place = |i: usize| {
        let share = i as f64 / (COUNT - 1) as f64;
        // Между гвоздиками провод провисает.
        let sag = if i % 3 == 0 { 0.0 } else { 3.0 };
        (left + (right - left) * share, -75.0 + sag)
    };
    for i in 0..COUNT {
        let (x, y) = place(i);
        let bulb = BULBS[i % BULBS.len()];
        if glows {
            let breath = 0.5 + 0.5 * sin(age * 1.7 + i as f64 * 1.3);
            pen.rect(
                (x - 3.0, y - 2.0, 7.0, 7.0),
                bulb.alpha(0.14 + 0.16 * breath),
            );
            pen.rect((x - 1.0, y, 3.0, 3.0), bulb);
        } else if i + 1 < COUNT {
            pen.line((x, y), place(i + 1), 1.0, HEM);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::canvas::Canvas;
    use alloc::vec::Vec;

    /// Письма — во все края, кроме дома и самой почты, и по одному. А гости — все, кому они писаны, и их соседи по домику.
    #[test]
    fn every_other_land_gets_a_letter() {
        let lands: Vec<Biome> = FAR.iter().map(|(land, _)| *land).collect();
        let others = Biome::ALL.into_iter();
        let others = others.filter(|land| !matches!(land, Biome::Meadow | Biome::Snow));
        assert_eq!(lands.len(), others.clone().count());
        assert!(others.clone().all(|land| lands.contains(&land)));
        let names = (0..2 * LETTERS as u8).map(|number| {
            let (pair, who) = guest(number).unwrap();
            pair.name(who)
        });
        let names: Vec<&str> = names.collect();
        for (number, (land, to)) in FAR.iter().enumerate() {
            let pair = pair(*land).unwrap();
            assert!(names[2 * number..][..2].contains(&pair.name(*to)));
        }
        assert!(guest(2 * LETTERS as u8).is_none());
    }

    /// Запись читается такой, какой была, а испорченная — без флажков за письма, которых не отдавали.
    #[test]
    fn a_torn_save_has_no_flags_without_letters() {
        let far = FarMail::default().take().give(0).give(3).hang(3);
        assert_eq!(FarMail::read(far.number()), far);
        assert_eq!(far.brought(), Some(0));
        assert!(far.is_given(3) && far.is_hung(3) && !far.is_done());
        assert_eq!(FarMail::read(far.number() & !1), FarMail::default());
        let hung = FarMail::default().take().hang(2);
        assert_eq!(FarMail::read(hung.number()), FarMail::default().take());
        assert_eq!(FarMail::read(-1).number(), (1 << 13) - 1);
        assert!(FarMail::read(-1).is_done() && FarMail::read(-1).brought().is_none());
        assert_eq!(far.with(FarMail::default().take().give(1)), far.give(1));
    }

    /// Сумку взяли — верёвка натянута, повесили флажок — на ней прибавилось, и на трубы с окнами он не заходит.
    #[test]
    fn flags_fill_the_rope() {
        let drawn = |far: FarMail| {
            let mut canvas = Canvas::default();
            draw_flags(&mut Pen(&mut canvas), far);
            canvas.list.len()
        };
        let mut far = FarMail::default();
        assert_eq!(drawn(far), 0);
        far = far.take();
        for letter in 0..LETTERS {
            let before = drawn(far);
            far = far.give(letter);
            assert_eq!(drawn(far), before, "письмо отдали, а флажок ещё в сумке");
            far = far.hang(letter);
            assert!(drawn(far) > before);
        }
        let (left, right, y) = ROPE;
        assert!(FIRST - FLAG > left && FIRST + APART * 5.0 + FLAG < right);
        // Окна начинаются на четырнадцать точек ниже карниза, а он — в семидесяти двух от земли.
        assert!(y + FLAG < -58.0);
    }

    /// Гости сидят порознь и на трубы не садятся, а для каждого игрока есть своё место.
    #[test]
    fn everybody_finds_a_place_on_the_roof() {
        let mut all: Vec<(f64, f64)> = ROOF.into_iter().chain(FREE).collect();
        all.sort_by(|a, b| a.0.total_cmp(&b.0));
        for pair in all.windows(2) {
            let gap = (pair[1].0 - pair[0].0).max((pair[1].1 - pair[0].1).abs());
            assert!(gap >= 13.0, "{pair:?}");
        }
        for (x, _) in ROOF {
            for chimney in [0.32, 0.68] {
                let middle = 224.0 * chimney;
                assert!(f64::abs(x - middle) > 11.0, "{x}: труба {middle}");
            }
        }
    }
}
