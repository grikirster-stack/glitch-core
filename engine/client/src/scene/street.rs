//! Улица, двор и дикие места в кадре: каждая вещь в своём слое, как в сцене игры. Рядом с
//! табличкой видно её название, а новая ещё и подсказывает, что здесь.
use super::{paint::Gallery, Scene, FRAME};
use crate::{render::Canvas, text};
use mur_glitch_core::{
    art::SIZE,
    canvas::{self, Rect},
    catalog::Machine,
    houses::Moment,
    math::Vec2,
    street::{self, Street, Thing, Wreck},
    worldgen::{Cell, World},
};

/// С какого расстояния видно название таблички и надписи указателя.
const READ: f64 = 160.;
const READ_BOARDS: f64 = 140.;
const WORDS: u32 = 0xfff2bf;

pub(super) struct Sights {
    street: Street,
    /// Подсказки каких табличек уже сказаны.
    told: Vec<bool>,
    wreck: Option<Wreck>,
    /// Котик у обломка, и про обломок уже сказано.
    is_at_wreck: bool,
    has_told_wreck: bool,
}

impl Sights {
    pub fn new(gallery: &Gallery, land: &World) -> Self {
        let street = gallery.street(land);
        Self {
            told: vec![false; street.signs.len()],
            street,
            wreck: land.sky_cache.as_ref().map(Wreck::new),
            is_at_wreck: false,
            has_told_wreck: false,
        }
    }

    /// Обломок в небе проступает рядом с котиком и темнеет без него.
    pub fn step(&mut self, hero: Vec2, dt: f64) {
        let wreck = self.wreck.as_mut();
        self.is_at_wreck = wreck.is_some_and(|wreck| wreck.step(hero, dt));
    }

    /// Подсказка таблички или обломка, к которым котик подошёл впервые.
    pub fn read(&mut self, hero: Vec2) -> Option<String> {
        if self.is_at_wreck && !self.has_told_wreck {
            self.has_told_wreck = true;
            let title = &self.wreck.as_ref()?.title;
            return Some(format!("Небесный тайник: {title}"));
        }
        let number = self
            .street
            .things
            .iter()
            .find_map(|&(thing, at)| match thing {
                Thing::Sign(number) if !self.told[number] && at.distance_to(hero) < READ => {
                    Some(number)
                }
                _ => None,
            })?;
        self.told[number] = true;
        Some(self.street.signs[number].notice.clone())
    }
}

impl Scene {
    fn moment(&self) -> Moment {
        Moment {
            time: self.world.clock.seconds,
            day: self.world.clock.time,
            // Секретики придут вместе с профилем игрока.
            has_secret: false,
        }
    }

    fn has_yard(&self) -> bool {
        self.world.land.has_yard && self.world.yard_stands()
    }

    /// Один слой улицы. За клетками, в самом нижнем, стоят ещё и стойки курорта.
    pub(super) fn draw_street(&self, sketch: &mut canvas::Canvas, layer: i32, frame: Rect) {
        let street = &self.sights.street;
        street.draw(sketch, layer, frame, self.moment(), self.has_yard());
        if let Some(resort) = self.world.land.resort.as_ref().filter(|_| layer < 0) {
            let (space, cells) = (self.space(), &self.world.cells);
            let solid = |x, y| space.def(x, y).solid;
            street::ski_posts(sketch, resort, frame, |x, y| cells.tile(x, y), solid);
        }
    }

    /// Окна, которые горят ночью.
    pub(super) fn draw_lit_windows(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        let street = &self.sights.street;
        street.draw_lit(sketch, frame, self.moment());
    }

    /// Тросы, гондолы на своих станциях и обломок в небе. Опору сняли — троса нет.
    pub(super) fn draw_overhead(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        let land = &self.world.land;
        let is_pylon = |cell: Cell| {
            let built = self.world.building_at(cell);
            built.is_some_and(|i| self.world.buildings[i].kind == Machine::Pylon)
        };
        sketch.move_to(Vec2::default());
        let ropes = land.cables.iter();
        for &(from, to) in ropes.filter(|(from, to)| is_pylon(*from) && is_pylon(*to)) {
            street::rope(sketch, from, to);
        }
        for &pylon in land.cabins.iter().filter(|&&pylon| is_pylon(pylon)) {
            let floor = street::station(pylon);
            if frame.grow(3. * SIZE as f32).contains(floor.x, floor.y) {
                sketch.move_to(floor);
                street::cabin(sketch, false);
            }
        }
        if let Some(wreck) = &self.sights.wreck {
            if wreck.area.intersects(frame) {
                sketch.move_to(Vec2 {
                    x: wreck.area.x,
                    y: wreck.area.y,
                });
                wreck.draw(sketch);
            }
        }
        sketch.move_to(Vec2::default());
    }

    /// Названия рядом с котиком: у табличек, у обломка и на дощечках указателя.
    pub(super) fn draw_titles(&self, canvas: &mut Canvas) {
        let hero = self.world.hero.position;
        let (left, top) = self.corner();
        let mut title = |at: Vec2, up: i32, words: &str| {
            let x = at.x as i32 - left - text::width(words, 1) / 2;
            let x = x.clamp(2, FRAME.0 - text::width(words, 1) - 2);
            canvas.outlined(x, at.y as i32 - top - up, words, WORDS);
        };
        let Sights { street, wreck, .. } = &self.sights;
        for &(thing, at) in &street.things {
            let away = at.distance_to(hero);
            match thing {
                Thing::Sign(number) if away < READ => title(at, 20, &street.signs[number].title),
                Thing::Signpost if away < READ_BOARDS && self.has_yard() => {
                    for (row, board) in (0..).zip(street.boards.iter().rev()) {
                        title(at, 36 + row * 10, &board.text);
                    }
                }
                _ => (),
            }
        }
        if let Some(wreck) = wreck.as_ref().filter(|_| self.sights.is_at_wreck) {
            title(wreck.recorder(), 14, &wreck.title);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{super::Press, *};
    use mur_glitch_core::{
        canvas::Draw,
        cat::Look,
        skills::Skills,
        terrain::Biome,
        world::{GameWorld, Player},
    };
    use std::rc::Rc;

    fn scene(biome: Biome, cell: impl Fn(&World) -> (i32, i32)) -> Scene {
        let player = Player {
            hotbar: 10,
            skills: Skills::default(),
            auto_step: false,
        };
        let world = GameWorld::new(31337, biome, player);
        let cell = cell(&world.land);
        Scene::new(Rc::new(Gallery::new()), world, Look(0), Some(cell))
    }

    #[test]
    fn rope_hangs_from_its_pylon() {
        // Прокат рядом с опорой рисуется раньше троса, и место проката на тросе не остаётся.
        let mut scene = scene(Biome::Snow, |land| {
            let resort = land.resort.unwrap();
            (resort.x + 6, resort.floor - 1)
        });
        scene.settle();
        let foot = scene.world.land.cables[0].0;
        let hook = street::station(foot).offset(0., -44.);
        let starts = |draw: &Draw| matches!(draw, Draw::Line { from, .. } if *from == hook);
        assert!(scene.sketch.list.iter().any(starts));
    }

    #[test]
    fn signs_speak_in_turn() {
        // В городе таблички Мурграда и пекарни стоят рядом, к обеим котик подходит сразу.
        let mut scene = scene(Biome::City, |land| {
            let bakery = land.signs.iter().find(|sign| sign.title == "Пекарня");
            let cell = bakery.unwrap().cell;
            (cell.x, cell.y)
        });
        let mut said: Vec<(String, u32)> = Vec::new();
        for _ in 0..60 * 9 {
            scene.step(|_| false, Press::default());
            let words = &scene.notice.0;
            match said.last_mut() {
                Some((last, steps)) if last == words => *steps += 1,
                _ => said.push((words.clone(), 1)),
            }
        }
        // Каждую успеваем прочесть: не меньше двух секунд.
        let read = |start: &str| {
            let line = said.iter().find(|(words, _)| words.starts_with(start));
            line.is_some_and(|(_, steps)| *steps > 120)
        };
        assert!(read("Деревня котиков") && read("Пекарня"), "{said:?}");
    }
}
