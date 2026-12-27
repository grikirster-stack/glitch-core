//! Что где стоит и в каком слое, как узлы в сцене игры.

use super::{bell, lift, mast, sign, signpost, Fountain, Skeleton};
use crate::{
    art::{Atlas, SIZE},
    canvas::{Canvas, Rect},
    houses::{lamp_post, well_lid, Facade, Moment},
    math::Vec2,
    worldgen::{Cell, Place, Sign, World},
};
use alloc::{borrow::ToOwned, format, string::String, vec::Vec};

/// Номер дома и таблички — их место в списках улицы.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Thing {
    /// Скелет мурозавра в пещере и рёбра на земле над ней.
    Bones,
    Ribs,
    House(usize),
    /// Столбик фонаря, кронштейн смотрит вправо (1) или влево (-1).
    Lamp(i32),
    /// Крышка колодца в нору разведчика.
    Lid,
    /// Мачта городской канатки и башня лифта, их высота.
    Mast(f64),
    Lift(f64),
    Sign(usize),
    Fountain,
    /// Указатель и колокольчик двора. Стоят, пока стоит Большое дерево.
    Signpost,
    Bell,
}

impl Thing {
    /// Слой, как `z_index` в игре. Ниже нуля — за клетками.
    pub fn layer(self) -> i32 {
        match self {
            Self::Bones | Self::Ribs => -1,
            Self::House(_) | Self::Lamp(_) | Self::Lid | Self::Mast(_) | Self::Lift(_) => 1,
            Self::Sign(_) | Self::Fountain | Self::Signpost => 2,
            Self::Bell => 3,
        }
    }
}

/// Дощечка указателя двора: надпись со стрелкой и куда она смотрит.
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Board {
    pub text: String,
    pub to_right: bool,
}

impl Board {
    fn new(name: &str, to_right: bool) -> Self {
        let text = if to_right {
            format!("{name} →")
        } else {
            format!("← {name}")
        };
        Self { text, to_right }
    }
}

/// Дощечки сверху вниз: Мурград и ближнее озеро.
fn boards(land: &World) -> Vec<Board> {
    let post = land.camp.x + SIGNPOST;
    let village = land.village.as_ref().map(|village| {
        // Спрятанную деревню ищут в небе или под землёй.
        let name = match village.place {
            Place::Surface => "Мурград",
            Place::Sky => "Мурград ↑",
            Place::Deep => "Мурград ↓",
        };
        Board::new(name, village.cell.x > post)
    });
    // Лужа двора у самого лагеря, к ней указатель не нужен.
    let lakes = land.lakes.iter().filter(|lake| lake.fish.is_none());
    let lake = lakes
        .map(|lake| lake.x + lake.w / 2)
        .min_by_key(|middle| (middle - post).abs())
        .map(|lake| Board::new("Озеро", lake > post));
    village.into_iter().chain(lake).collect()
}

/// Таблички руин, за ними — деревни, лавок и дорог.
fn signs(land: &World) -> Vec<Sign> {
    let ruins = land.ruins.iter().zip(&land.lore.ruins);
    let ruins = ruins.map(|(ruin, name)| Sign {
        cell: ruin.sign,
        title: name.to_owned(),
        notice: format!("Руина: «{name}»"),
    });
    ruins.chain(land.signs.iter().cloned()).collect()
}

/// Колокольчик и указатель стоят в стольких столбцах от лагеря.
const BELL: i32 = -1;
const SIGNPOST: i32 = 14;

/// Левый верхний угол клетки.
fn corner(cell: Cell) -> Vec2 {
    Vec2::new((cell.x * SIZE).into(), (cell.y * SIZE).into())
}

/// Середина верхнего края клетки: так стоят на земле столбики и мачты.
fn stand(x: i32, ground: i32) -> Vec2 {
    corner(Cell { x, y: ground }).offset((SIZE / 2).into(), 0.)
}

/// Кто поставлен позже, тот рисуется поверх: крыша дома заходит на фонарь.
fn things(land: &World, signs: &[Sign]) -> Vec<(Thing, Vec2)> {
    let mut list = Vec::new();
    if let Some(murosaur) = &land.murosaur {
        let cave = murosaur.cave;
        let floor = Cell {
            x: cave.x + cave.w / 2,
            y: cave.y + cave.h,
        };
        list.push((Thing::Bones, corner(floor)));
        list.push((Thing::Ribs, corner(murosaur.mark)));
    }
    let mut lamps = land.lamps.iter().peekable();
    for number in 0..=land.houses.len() {
        while let Some(lamp) = lamps.next_if(|lamp| lamp.houses == number) {
            list.push((Thing::Lamp(lamp.side), stand(lamp.post.x, lamp.post.y)));
        }
        if let Some(lot) = land.houses.get(number) {
            list.push((Thing::House(number), corner(lot.cell)));
        }
    }
    if let Some(village) = &land.village {
        list.push((Thing::Lid, corner(village.lid())));
        list.push((Thing::Fountain, corner(village.fountain())));
    }
    let cable = land.city.as_ref().and_then(|city| city.cable.as_ref());
    let masts = cable.iter().flat_map(|cable| cable.masts());
    for (is_lift, pylon) in masts.filter(|_| land.has_city_cable) {
        let ground = land.surface[pylon.x as usize].into();
        let height = f64::from((ground - pylon.y - 1) * SIZE);
        let mast = if is_lift {
            Thing::Lift(height)
        } else {
            Thing::Mast(height)
        };
        list.push((mast, stand(pylon.x, ground)));
    }
    for (number, sign) in signs.iter().enumerate() {
        let half = f64::from(SIZE / 2);
        list.push((Thing::Sign(number), corner(sign.cell).offset(half, half)));
    }
    if land.has_yard {
        let place = |dx: i32| stand(land.camp.x + dx, land.camp.y + 1);
        list.push((Thing::Signpost, place(SIGNPOST)));
        list.push((Thing::Bell, place(BELL)));
    }
    list
}

/// Всё, что стоит в мире, вместе с картинками.
pub struct Street {
    pub things: Vec<(Thing, Vec2)>,
    pub signs: Vec<Sign>,
    pub volcano_sign: Option<usize>,
    pub boards: Vec<Board>,
    facades: Vec<Facade>,
    fountain: Fountain,
    skeleton: Skeleton,
}

impl Street {
    pub fn new(land: &World, atlas: &Atlas) -> Self {
        let signs = signs(land);
        let facade = |lot| Facade::new(lot, land.biome, atlas);
        Self {
            things: things(land, &signs),
            // На улице перед дорожными табличками идут ещё и таблички руин.
            volcano_sign: land
                .volcano_sign
                .map(|i| signs.len() - land.signs.len() + i),
            signs,
            boards: boards(land),
            facades: land.houses.iter().map(|lot| facade(&lot.house)).collect(),
            fountain: Fountain::new(),
            skeleton: Skeleton::new(),
        }
    }

    /// Рамка вокруг места вещи, за которую её рисунок не выходит.
    fn bounds(&self, thing: Thing) -> Rect {
        let tower = |side: f32, height: f64| {
            let tall = height as f32 + 1.;
            Rect::new(-side, -tall, 2. * side, tall)
        };
        match thing {
            Thing::Bones => Skeleton::BODY,
            Thing::Ribs => Skeleton::RIBS,
            Thing::House(number) => self.facades[number].bounds(),
            Thing::Lamp(_) => tower(17., 55.),
            Thing::Lid => Rect::new(-1., -1., 34., 6.),
            Thing::Mast(height) | Thing::Lift(height) => tower(13., height),
            Thing::Sign(_) => Rect::new(-7., -9., 14., 17.),
            Thing::Fountain => tower(24., 50.),
            Thing::Signpost => tower(15., 23.),
            Thing::Bell => tower(11., 18.),
        }
    }

    /// Вещи этого слоя, которые видно в кадре. Без Большого дерева (`has_yard`) нет и двора.
    fn seen(
        &self,
        layer: i32,
        frame: Rect,
        has_yard: bool,
    ) -> impl Iterator<Item = (Thing, Vec2)> + '_ {
        let things = self.things.iter().copied();
        things.filter(move |&(thing, at)| {
            let is_yard = matches!(thing, Thing::Signpost | Thing::Bell);
            thing.layer() == layer
                && (has_yard || !is_yard)
                && self.bounds(thing).moved(at).intersects(frame)
        })
    }

    /// Рисует один слой улицы.
    pub fn draw(
        &self,
        canvas: &mut Canvas,
        layer: i32,
        frame: Rect,
        moment: Moment,
        has_yard: bool,
        hidden_sign: Option<usize>,
    ) {
        for (thing, at) in self.seen(layer, frame, has_yard) {
            if matches!(thing, Thing::Sign(i) if Some(i) == hidden_sign) {
                continue;
            }
            canvas.move_to(at);
            match thing {
                Thing::Bones => self.skeleton.draw_body(canvas),
                Thing::Ribs => self.skeleton.draw_ribs(canvas),
                Thing::House(number) => self.facades[number].draw(canvas, moment),
                Thing::Lamp(side) => lamp_post(canvas, side),
                Thing::Lid => well_lid(canvas),
                Thing::Mast(height) => mast(canvas, height),
                Thing::Lift(height) => lift(canvas, height),
                Thing::Sign(_) => sign(canvas),
                // Цветы загаданных желаний придут вместе с желаниями.
                Thing::Fountain => self.fountain.draw(canvas, moment.time, 0),
                Thing::Signpost => signpost(canvas, &self.boards),
                Thing::Bell => bell(canvas),
            }
        }
        canvas.move_to(Vec2::default());
    }

    /// Перила балкончика этого дома, поверх горожанина. Начало координат — угол балкончика.
    pub fn draw_rail(&self, canvas: &mut Canvas, house: usize) {
        self.facades[house].draw_rail(canvas);
    }

    /// Окна, которые горят ночью.
    pub fn draw_lit(&self, canvas: &mut Canvas, frame: Rect, moment: Moment) {
        for (thing, at) in self.seen(1, frame, true) {
            if let Thing::House(number) = thing {
                canvas.move_to(at);
                self.facades[number].draw_lit(canvas, moment);
            }
        }
        canvas.move_to(Vec2::default());
    }
}
