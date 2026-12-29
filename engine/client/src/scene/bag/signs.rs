//! Замок со значками в окне сундука (`InventoryPanel` и `LockSigns`): гость угадывает три значка, хозяин ставит их,
//! меняет и снимает. Что из этого выходит — engine/src/world/owners.rs.
#[cfg(test)]
mod tests;

use super::{
    draw::{CHEST, DIM, EDGE, PAPER, TEXT, WARN},
    Area, Scene, Spot,
};
use crate::{render::Canvas, text, title};
use mur_glitch_core::{
    world::{Command, LockNews, Sign, Signs, LOCKS},
    worldgen::Cell,
};

/// Сторона рисунка значка.
const SIZE: usize = 11;
/// Рисунки значков (`LockSigns.ART`) в порядке [`Sign::ALL`].
const ART: [[&str; SIZE]; 4] = [
    [
        "...##.##...",
        "...##.##...",
        "##.##.##.##",
        "##.......##",
        "##..###..##",
        "...#####...",
        "..#######..",
        "..#######..",
        "..#######..",
        "...##.##...",
        "...........",
    ],
    [
        "...........",
        "....###....",
        "..######..#",
        ".########.#",
        "##.########",
        "###########",
        ".########.#",
        "..######..#",
        "....###....",
        "...........",
        "...........",
    ],
    [
        ".....#.....",
        ".....#.....",
        "....###....",
        "....###....",
        "###########",
        ".#########.",
        "..#######..",
        "...#####...",
        "..###.###..",
        "..##...##..",
        ".##.....##.",
    ],
    [
        "....####...",
        "..####.....",
        ".####......",
        ".###.......",
        "####.......",
        "####.......",
        "####......#",
        ".####....##",
        ".##########",
        "..########.",
        "....####...",
    ],
];
const COLORS: [u32; 4] = [0xf4e9cd, 0x7cc4f2, 0xffd84a, 0xc3a6f5];
/// Бумага и рамка кнопки «Значки», когда замок висит.
const HUNG: (u32, u32) = (0x3a3320, 0xffc94a);
/// Дольше секунды сервер ждёт между попытками, и ещё немного идёт ответ.
const CLICK: f64 = 1.1;

/// Что набрано на замке открытого сундука. С новым окном всё начинается заново.
#[derive(Default)]
pub(super) struct Picker {
    signs: Signs,
    /// Хозяин открыл значки, чтобы поставить или сменить замок.
    is_editing: bool,
    /// Гость: какие значки ждут ответа и какие уже не подошли.
    asked: Option<Signs>,
    wrong: Vec<Signs>,
    /// Сколько секунд замок ещё щёлкает.
    pub(super) click: f64,
}

/// Значки, с которых хозяин начинает: у соседних сундуков они разные.
fn first_signs(Cell { x, y }: Cell) -> Signs {
    let sign = |n: i32| Sign::ALL[n.rem_euclid(4) as usize];
    [sign(x), sign(x / 4 + 1), sign(x + y + 2)]
}

impl Scene {
    /// Стоят ли в окне значки вместо кнопок сундука.
    pub(super) fn shows_signs(&self) -> bool {
        self.world.must_guess() || self.window.signs.is_editing && self.world.can_hang_signs()
    }

    /// Три значка, кнопка дела и — у хозяина — «передумал».
    pub(super) fn sign_spots(&self) -> Vec<(Spot, Area)> {
        let (sign, go, back) = if self.phone {
            (
                Area(470, 128, 50, 50),
                Area(470, 184, 118, 40),
                Area(592, 184, 40, 40),
            )
        } else {
            (
                Area(62, 130, 25, 27),
                Area(142, 130, 76, 27),
                Area(220, 130, 24, 27),
            )
        };
        let step = sign.2 + if self.phone { 6 } else { 1 };
        let place = |n: usize| Area(sign.0 + n as i32 * step, sign.1, sign.2, sign.3);
        let mut spots: Vec<_> = (0..3).map(|n| (Spot::Sign(n), place(n))).collect();
        if self.world.must_guess() {
            // Гостю передумывать не о чем: кнопка шире.
            spots.push((
                Spot::TrySigns,
                Area(go.0, go.1, back.0 + back.2 - go.0, go.3),
            ));
        } else {
            spots.extend([(Spot::HangSigns, go), (Spot::KeepSigns, back)]);
        }
        spots
    }

    /// Кнопка «Значки» хозяина делит место с меткой базы.
    pub(super) fn beside_mark(&self, mark: Area) -> (Area, Area) {
        let (room, gap) = if self.phone { (60, 4) } else { (62, 2) };
        let Area(x, y, wide, tall) = mark;
        (
            Area(x, y, wide - room - gap, tall),
            Area(x + wide - room, y, room, tall),
        )
    }

    pub(super) fn press_signs(&mut self, spot: Spot, back: bool) {
        let known = self.world.known_signs();
        let must_guess = self.world.must_guess();
        let cell = self.world.opened().map(|i| self.world.buildings[i].cell);
        let picker = &mut self.window.signs;
        match spot {
            Spot::Sign(n) => picker.signs[n] = picker.signs[n].next(back),
            Spot::Signs => {
                picker.is_editing = true;
                picker.signs = known.or(cell.map(first_signs)).unwrap_or_default();
            }
            Spot::KeepSigns => picker.is_editing = false,
            Spot::HangSigns => {
                picker.is_editing = false;
                // Те же значки ещё раз — это «снять».
                let signs = Some(picker.signs).filter(|_| known != Some(picker.signs));
                self.ask(Command::HangSigns(signs));
            }
            Spot::TrySigns if must_guess && self.can_try() => {
                let picker = &mut self.window.signs;
                (picker.asked, picker.click) = (Some(picker.signs), CLICK);
                let signs = picker.signs;
                self.ask(Command::TrySigns(signs));
            }
            _ => {}
        }
    }

    /// Не пробовали ли таких значков и не щёлкает ли ещё замок.
    fn can_try(&self) -> bool {
        let picker = &self.window.signs;
        picker.click <= 0. && !picker.wrong.contains(&picker.signs)
    }

    /// Мир ответил про замок.
    pub(super) fn heed_signs(&mut self, news: LockNews) {
        let picker = &mut self.window.signs;
        let asked = picker.asked.take();
        if news == LockNews::Wrong {
            picker.wrong.extend(asked);
        }
        self.touched |= matches!(news, LockNews::Hung | LockNews::Removed);
    }

    pub(super) fn draw_signs_spot(&self, canvas: &mut Canvas, spot: Spot, area: Area, hot: bool) {
        let Area(x, y, wide, tall) = area;
        let picker = &self.window.signs;
        match spot {
            Spot::Sign(n) => {
                let sign = picker.signs[n];
                title::control(canvas, (x, y, wide, tall), hot);
                canvas.border(x, y, wide, tall, COLORS[sign as usize]);
                draw_sign(canvas, sign, area);
            }
            Spot::Signs => {
                let hung = self.world.known_signs();
                let (paper, edge) = hung.map_or((PAPER, EDGE), |_| HUNG);
                title::panel(canvas, (x, y, wide, tall), edge, paper);
                if hot {
                    title::control(canvas, (x, y, wide, tall), true);
                }
                let Some(signs) = hung else {
                    let words = self.lang.text("Значки");
                    let big = if self.phone && text::width(words, 2) <= wide - 4 {
                        2
                    } else {
                        1
                    };
                    canvas.centred(area, big, words, TEXT);
                    return;
                };
                let step = (wide - 4) / 3;
                for (n, sign) in signs.into_iter().enumerate() {
                    let place = Area(x + 2 + n as i32 * step, y, step, tall);
                    draw_sign(canvas, sign, place);
                }
            }
            Spot::KeepSigns => {
                title::control(canvas, (x, y, wide, tall), hot);
                canvas.centred(area, self.plan().big, "×", TEXT);
            }
            _ => {
                let live = spot == Spot::HangSigns || self.can_try();
                if live {
                    title::control(canvas, (x, y, wide, tall), hot);
                } else {
                    title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
                }
                let color = if live { TEXT } else { DIM };
                let fits = |words: &str, big| text::width(words, big) <= wide - 4;
                let big = self.plan().big;
                let words = self.lang.text(self.signs_deed(spot));
                canvas.centred(area, if fits(words, big) { big } else { 1 }, words, color);
            }
        }
    }

    /// Подпись кнопки дела.
    fn signs_deed(&self, spot: Spot) -> &'static str {
        let picker = &self.window.signs;
        match spot {
            Spot::TrySigns if picker.wrong.contains(&picker.signs) => "Уже было",
            Spot::TrySigns => "Открыть",
            _ if self.world.known_signs() == Some(picker.signs) => "Снять замок",
            _ => "Запереть",
        }
    }

    /// Что рассказать о значке или кнопке под мышью.
    pub(super) fn signs_tip(&self, spot: Spot) -> Vec<(String, u32)> {
        let picker = &self.window.signs;
        match spot {
            Spot::Sign(n) => vec![
                (picker.signs[n].name().into(), TEXT),
                ("Нажми — следующий значок".into(), CHEST),
            ],
            Spot::TrySigns => vec![
                (
                    format!(
                        "Три места, на каждом один из четырёх значков: всего {LOCKS} варианта. \
                         Ошибка ничего не стоит."
                    ),
                    TEXT,
                ),
                (format!("Проверено: {}", picker.wrong.len()), DIM),
            ],
            Spot::Signs => {
                let Some(signs) = self.world.known_signs() else {
                    let words = "Сейчас сундук открыт всем. Поставь три значка — откроет его тот, \
                                 кто их угадает.";
                    return vec![(words.into(), TEXT)];
                };
                let names = signs.map(|sign| self.lang.text(sign.name())).join(", ");
                let hung = self.lang.fill(
                    "Замок: {signs}. Скажи эти слова другу — или пусть угадывает.",
                    &[("signs", &names)],
                );
                let mut lines = vec![(hung, TEXT)];
                let solvers = self.world.solvers().join(", ");
                if !solvers.is_empty() {
                    let words = "Угадали: {who}. Сменишь значки — угадывать заново.";
                    lines.push((self.lang.fill(words, &[("who", &solvers)]), WARN));
                }
                lines
            }
            _ => Vec::new(),
        }
    }
}

/// Значок посередине клетки, целым увеличением.
fn draw_sign(canvas: &mut Canvas, sign: Sign, Area(x, y, wide, tall): Area) {
    let big = ((wide.min(tall) - 2) / SIZE as i32).max(1);
    let side = SIZE as i32 * big;
    let (left, top) = (x + (wide - side) / 2, y + (tall - side) / 2);
    let color = COLORS[sign as usize];
    for (v, row) in ART[sign as usize].iter().enumerate() {
        for (u, dot) in row.bytes().enumerate() {
            if dot == b'#' {
                let (u, v) = (u as i32 * big, v as i32 * big);
                canvas.rect(left + u, top + v, big, big, color);
            }
        }
    }
}
