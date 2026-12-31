//! Дачи друзей со звёзд (docs/adr/0039-answer-me.md, глава 5, «Новоселье»). Друг слетает с неба и просит домик по своему нраву:
//! копуша — норку, верхолаз — домик на стволе, молчун — маячок. Стены по пунктиру кладёт котик, из любых блоков, а внутри друг
//! всё достраивает сам. Живёт он у своей звезды, а сюда прилетает на дачу.
//!
//! Здесь планы домиков и слова. Где дачи стоят, решает `worldgen::cradle`, а правила — в `world::cradle`.

use super::cube;
use crate::{
    afar::{Name, Temper, ROUND},
    body::TILE,
    catalog::Tile,
    godot::Variant,
    math::Vec2,
    state::State,
    terrain::WIDTH,
    worldgen::Cell,
};
use alloc::{format, string::String};

/// Сколько клеток в ширину любая дача и сколько рядов над травой в самой высокой.
pub const WIDE: i32 = 8;
pub const TALL: i32 = 8;
/// В этом столбце от двери друг стоит, когда дача готова.
const HEARTH: i32 = 5;
/// То, чего ещё не было, было очень давно.
const LONG_AGO: f64 = 1e6;

/// Клетка плана.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Part {
    /// Стена или крыша: её кладёт котик, из любых блоков.
    Wall,
    /// Комната, дверь или погреб: здесь пусто, а позади дощатая стена.
    Room,
    /// То, что друг ставит сам.
    Own(Tile),
    /// Кубик с этим по счёту слогом его имени.
    Note(u8),
}

impl Part {
    fn read(sign: u8) -> Option<Self> {
        Some(match sign {
            b'w' => Self::Wall,
            b'p' => Self::Room,
            b'o' => Self::Own(Tile::LIGHT_CRYSTAL),
            b't' => Self::Own(Tile::TREE),
            b'r' => Self::Own(Tile::RUBBER),
            b'"' => Self::Own(Tile::GARLAND),
            b'1'..=b'3' => Self::Note(sign - b'1'),
            _ => return None,
        })
    }

    /// Какой блок друг тут поставит. `None` — никакого.
    pub fn tile(self, name: Name) -> Option<Tile> {
        match self {
            Self::Wall | Self::Room => None,
            Self::Own(tile) => Some(tile),
            Self::Note(slot) => Some(cube(name.notes()[usize::from(slot)])),
        }
    }
}

/// План дачи, ряд за рядом сверху вниз и дверью влево, а ещё — сколько его нижних рядов уходит в землю.
///
/// `w` — стена, её кладёт котик. Остальное друг ставит сам: `p` — комната, `o` — фонарь, `t` — ствол, `r` — прыгучая крыша,
/// `"` — гирлянда, `1`–`3` — кубики его имени на пороге. Точка — ничего.
fn plan(temper: Temper) -> (&'static [&'static str], i32) {
    let rows: &[&str] = match temper {
        Temper::Digger => &[
            "..wwww..", ".wpoppw.", "pppppppw", "pppppppw", "...pp...", "..pppo..",
        ],
        Temper::Climber => &[
            "..wwww..", ".wpoppw.", ".pppppw.", ".pppppw.", "wwwwwwww", "...tt...", "...tt...",
            "...tt...",
        ],
        Temper::Rascal => &["rrrrrrrr", "wwwwwwww", "wppooppw", "pppppppw", "pppppppw"],
        Temper::Sweet => &[
            ".....w..", ".....w..", "..wwww..", ".wppppw.", "wppopppw", "pppppppw", "pppppppw",
        ],
        Temper::Homebody => &[
            "...ww...", "..wppw..", ".wppppw.", "wwwwwwww", ".wpoppw.", ".pppppw.", ".pppppw.",
        ],
        Temper::Singer => &[
            "...ww...",
            "..wppw..",
            r#".w"pp"w."#,
            "wppopppw",
            "pppppppw",
            "pppppppw",
            "123.....",
        ],
        Temper::Silent => &[
            "...oo...", "..wwww..", "..wppw..", "..wppw..", ".wwwwww.", ".wpoppw.", ".pppppw.",
            ".pppppw.",
        ],
    };
    let sunk = match temper {
        Temper::Digger => 2,
        Temper::Singer => 1,
        _ => 0,
    };
    (rows, sunk)
}

/// Дача: чья она, где стоит и достроена ли.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Home {
    /// Имя звезды друга. Оно же и его.
    pub name: Name,
    pub temper: Temper,
    /// Левая клетка над травой.
    pub cell: Cell,
    pub is_built: bool,
    /// Сколько секунд назад друг слетел сюда и сколько назад обрадовался.
    pub landed: f64,
    pub cheer: f64,
}

impl Home {
    pub fn new(name: Name, temper: Temper, cell: Cell) -> Self {
        Self {
            name,
            temper,
            cell,
            is_built: false,
            landed: 0.0,
            cheer: LONG_AGO,
        }
    }

    /// Дача из файла. `None` — такой эта сборка не знает.
    pub fn read(saved: &Variant) -> Option<Self> {
        let Some(&Variant::Vector2i([x, y])) = saved.get("cell") else {
            return None;
        };
        let temper = usize::try_from(saved.int("temper", -1)).ok()?;
        Some(Self {
            is_built: saved.flag("built", false),
            landed: LONG_AGO,
            ..Self::new(
                Name::numbered(saved.int("name", -1))?,
                *Temper::ALL.get(temper)?,
                Cell { x, y },
            )
        })
    }

    pub fn save(&self) -> Variant {
        let mut file = Variant::Nil;
        file.set("name", self.name.number());
        file.set("temper", self.temper as i64);
        file.set("cell", self.cell);
        file.set("built", self.is_built);
        file
    }

    /// «Дача «Мур-ви-лу»».
    pub fn title(&self) -> String {
        format!("Дача «{}»", self.name.title())
    }

    /// Дача стоит дверью к поляне: слева от неё всё наоборот.
    fn column(&self, from_door: i32) -> i32 {
        let aside = if self.cell.x * 2 < WIDTH as i32 {
            WIDE - 1 - from_door
        } else {
            from_door
        };
        self.cell.x + aside
    }

    /// Из чего она сложена и где.
    pub fn parts(&self) -> impl Iterator<Item = (Cell, Part)> + '_ {
        let (rows, sunk) = plan(self.temper);
        let top = self.cell.y + 1 + sunk - rows.len() as i32;
        (top..).zip(rows).flat_map(move |(y, row)| {
            let signs = (0..).zip(row.bytes());
            signs.filter_map(move |(from_door, sign)| {
                let x = self.column(from_door);
                Some((Cell { x, y }, Part::read(sign)?))
            })
        })
    }

    /// Середина крыши по верхнему краю, точка мира: над ней пишут имя.
    pub fn roof(&self) -> Vec2 {
        let top = self.parts().map(|(cell, _)| cell.y).min();
        let middle = f64::from(self.cell.x) + f64::from(WIDE) * 0.5;
        Vec2::new(middle * TILE, f64::from(top.unwrap_or(self.cell.y)) * TILE)
    }

    /// Верх трубы, точка мира: из неё идёт дымок. Есть она у того, кто печёт.
    pub fn chimney(&self) -> Option<Vec2> {
        let top = self.walls().min_by_key(|cell| cell.y)?;
        let side = |cell: i32| f64::from(cell) * TILE;
        let at = Vec2::new(side(top.x) + TILE * 0.5, side(top.y));
        (self.is_built && self.temper == Temper::Sweet).then_some(at)
    }

    /// Клетки, которые кладёт котик.
    pub fn walls(&self) -> impl Iterator<Item = Cell> + '_ {
        let walls = self.parts().filter(|(_, part)| *part == Part::Wall);
        walls.map(|(cell, _)| cell)
    }

    /// Где стоит друг: пока дачи нет — у будущей двери, а потом в комнате.
    pub fn seat(&self) -> Cell {
        let Cell { y, .. } = self.cell;
        if !self.is_built {
            return Cell {
                x: self.column(-1),
                y,
            };
        }
        let x = self.column(HEARTH);
        let rooms = self
            .parts()
            .filter(|&(cell, part)| part == Part::Room && cell.x == x && cell.y <= y);
        let floor = rooms.map(|(cell, _)| cell.y).max();
        Cell {
            x,
            y: floor.unwrap_or(y),
        }
    }
}

// ---------------------------------------------------------------------- СЛОВА

/// Друг слетел с неба.
pub fn arrives(name: Name) -> String {
    format!(
        "С неба падает звёздочка: это «{}»! Он хочет дачу здесь, в новом мире. Построй ему домик!",
        name.title()
    )
}

impl Temper {
    /// Какой домик он просит.
    pub fn dream_home(self) -> &'static str {
        match self {
            Self::Digger => {
                "Тук-тук! А мне — норку! Сверху горка из блоков, а погреб я выкопаю сам."
            }
            Self::Climber => {
                "Э-ге-гей! Мне — домик повыше! Ствол я уже принёс, а домик на нём построй ты."
            }
            Self::Rascal => {
                "Хи-хи! Мне — домик, чтобы прыгать! Крышу — плоскую, а прыгучей я сделаю её сам."
            }
            Self::Sweet => {
                "Хрум! Мне — домик с трубой! Где труба, там печка. А где печка, там пирожки!"
            }
            Self::Homebody => {
                "Коробка у меня уже была. А теперь хочу настоящий дом: с крышей и чердаком!"
            }
            Self::Singer => {
                "Мур-мур! Построй мне домик, а порог я сделаю поющий: наступишь — споёт моё имя!"
            }
            Self::Silent => "…Мне бы маячок. Чтобы светил тем, кому темно.",
        }
    }

    /// Дача готова.
    pub fn moves_in(self) -> &'static str {
        match self {
            Self::Digger => "Вот это норка! Спускайся в погреб: там светло и пахнет землёй!",
            Self::Climber => "Ух, как высоко! Отсюда видно все островки. И тебя!",
            Self::Rascal => "А теперь — прыг на крышу! Она подкидывает!",
            Self::Sweet => "Печка топится, пирожки в печке. Заходи, угощаю!",
            Self::Homebody => {
                "Дом! Мой собственный! И дверь, и чердак. Чур, ты — мой первый гость!"
            }
            Self::Singer => {
                "Наступи на порог. Слышишь? Это я! Теперь дом сам говорит, кто в нём живёт."
            }
            Self::Silent => "Горит! Теперь всем видно, где я. И мне видно всех.",
        }
    }

    /// Что о нём расскажет сосед.
    fn gossip(self) -> &'static str {
        match self {
            Self::Digger => "Копуша прорыл ко мне ход. Говорит, так в гости ближе!",
            Self::Climber => "Верхолаз машет мне сверху. Помаши ему и ты!",
            Self::Rascal => "Проказник всё утро скачет на крыше. Хи-хи — на весь мир!",
            Self::Sweet => "Чуешь, чем пахнет? Это сластёна опять печёт!",
            Self::Homebody => "Домосед зовёт всех на чай. Сам он ни шагу из дома!",
            Self::Singer => "Когда певун мурлычет, кубики у него на пороге подпевают.",
            Self::Silent => "Молчун мигнул мне два раза. Это значит «доброе утро»!",
        }
    }
}

/// Как строить и сколько осталось.
pub fn advice(left: usize) -> String {
    match left {
        1 => "Остался один блок! Клади его на пунктир — и готово.".into(),
        left => format!("Видишь пунктир? Клади на него любые блоки. Осталось: {left}."),
    }
}

/// Стены стоят, и друг берётся за дело.
pub fn finishes(name: Name) -> String {
    format!(
        "Стены стоят! Гляди, «{}» достраивает дачу сам.",
        name.title()
    )
}

/// Дача достроена.
pub fn settled(name: Name) -> String {
    format!(
        "Новоселье! Теперь у «{}» есть дача. Она останется тут навсегда.",
        name.title()
    )
}

/// Дачи есть у всех семерых.
pub const HOUSEWARMING: &str =
    "Новоселье у всех семерых! Слышишь? Друзья поют свои имена, и весь новый мир подпевает.";

/// Что друг говорит на даче, если спросить его ещё раз. `neighbours` — нравы остальных дачников.
pub fn chat(neighbours: &[Temper], turn: usize) -> &'static str {
    const OWN: [&str; 3] = [
        "Живу я у своей звезды, а сюда прилетаю на дачу. Спасибо за домик!",
        "Слышишь стук? Это котёнок. Теперь он стучит просто так, от радости!",
        "Заходи без стука! А хочешь — постучи: я этот стук узнаю из тысячи.",
    ];
    match neighbours {
        [] => OWN[turn % OWN.len()],
        _ if turn.is_multiple_of(2) => OWN[turn / 2 % OWN.len()],
        _ => neighbours[turn / 2 % neighbours.len()].gossip(),
    }
}

/// Котёнок рад соседям. `homes` — сколько у них дач.
pub fn kitten(homes: usize, turn: usize) -> &'static str {
    const FEW: [&str; 2] = [
        "У меня теперь есть сосед! Прилетел со звезды и остался.",
        "Раньше тут был только я. А теперь есть кому сказать «доброе утро»!",
    ];
    const ALL: [&str; 2] = [
        "Знаешь, почему я стучал? Одному было темно и скучно. А теперь гляди, сколько соседей!",
        "Семь дач, и в каждой друг! Мы с тобой всех сюда позвали.",
    ];
    if homes < ROUND {
        FEW[turn % FEW.len()]
    } else {
        ALL[turn % ALL.len()]
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::{collections::BTreeSet, vec::Vec};

    fn home(temper: Temper, x: i32) -> Home {
        let name = Name::numbered(17).unwrap();
        Home::new(name, temper, Cell { x, y: 90 })
    }

    #[test]
    fn a_house_is_small_and_its_door_is_open() {
        let mut outlines = BTreeSet::new();
        for temper in Temper::ALL {
            let (rows, sunk) = plan(temper);
            assert!(
                rows.iter().all(|row| row.len() == WIDE as usize),
                "{temper:?}"
            );
            assert!(rows.len() as i32 - sunk <= TALL, "{temper:?}");
            let signs = rows.iter().flat_map(|row| row.bytes());
            let mut unknown = signs.filter(|&sign| sign != b'.' && Part::read(sign).is_none());
            assert_eq!(unknown.next(), None, "{temper:?}");

            let home = home(temper, 700);
            let walls: BTreeSet<_> = home.walls().map(|Cell { x, y }| (x, y)).collect();
            assert!(
                (8..=18).contains(&walls.len()),
                "{temper:?}: {}",
                walls.len()
            );
            assert!(
                walls.iter().all(|&(_, y)| y <= home.cell.y),
                "стены — над землёй"
            );
            outlines.insert(
                walls
                    .iter()
                    .map(|&(x, y)| (x - 700, y - 90))
                    .collect::<Vec<_>>(),
            );

            // От двери до друга можно дойти: клетка пола и клетка над ней свободны.
            let built = Home {
                is_built: true,
                ..home
            };
            let seat = built.seat();
            let open: BTreeSet<_> = built
                .parts()
                .filter(|(_, part)| *part == Part::Room)
                .map(|(Cell { x, y }, _)| (x, y))
                .collect();
            let door = open
                .iter()
                .filter(|&&(_, y)| y == seat.y)
                .map(|&(x, _)| x)
                .min();
            for x in door.unwrap()..=seat.x {
                assert!(
                    open.contains(&(x, seat.y)) && open.contains(&(x, seat.y - 1)),
                    "{temper:?}"
                );
            }
            assert!(door.unwrap() <= 701, "{temper:?}: дверь снаружи");
        }
        assert_eq!(outlines.len(), ROUND, "у каждого нрава свой домик");
    }

    #[test]
    fn a_house_to_the_left_of_the_glade_opens_to_it() {
        let (right, left) = (home(Temper::Sweet, 700), home(Temper::Sweet, 20));
        let columns = |home: &Home| {
            let walls = home.walls().map(|cell| (cell.x - home.cell.x, cell.y));
            walls.collect::<BTreeSet<_>>()
        };
        let mirrored = columns(&right).into_iter().map(|(x, y)| (WIDE - 1 - x, y));
        assert_eq!(columns(&left), mirrored.collect());
        assert_eq!((right.seat().x, left.seat().x), (699, 28));
    }

    #[test]
    fn a_house_lives_in_the_file() {
        for (i, temper) in Temper::ALL.into_iter().enumerate() {
            let known = Home {
                is_built: i % 2 == 0,
                landed: LONG_AGO,
                ..home(temper, 300)
            };
            assert_eq!(Home::read(&known.save()), Some(known));
        }
        let mut strange = home(Temper::Sweet, 300).save();
        strange.set("temper", 7);
        assert_eq!(Home::read(&strange), None);
    }

    /// Всё, что говорят о дачах, какими это увидит игрок.
    pub fn lines() -> Vec<String> {
        let name = Name::numbered(17).unwrap();
        let own = Temper::ALL.into_iter().flat_map(|temper| {
            let chat = (0..6).map(move |turn| chat(&[temper], turn));
            chat.chain([temper.dream_home(), temper.moves_in()])
        });
        let kitten = [1, ROUND]
            .into_iter()
            .flat_map(|homes| [0, 1].map(|turn| kitten(homes, turn)));
        let plain = own.chain(kitten).chain([HOUSEWARMING]).map(String::from);
        let named = [
            arrives(name),
            finishes(name),
            settled(name),
            advice(1),
            advice(12),
        ];
        plain.chain(named).collect()
    }

    #[test]
    fn nobody_talks_too_long() {
        for line in lines() {
            assert!(line.chars().count() <= 120, "{line}");
        }
        let said: BTreeSet<_> = (0..6)
            .map(|turn| chat(&[Temper::Sweet, Temper::Silent], turn))
            .collect();
        assert_eq!(said.len(), 5, "три своих и про двух соседей");
    }
}
