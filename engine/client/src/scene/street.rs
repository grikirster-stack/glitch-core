//! Улица, двор и дикие места в кадре: каждая вещь в своём слое, как в сцене игры. Рядом с
//! табличкой видно её название, а новая ещё и подсказывает, что здесь.
use super::{paint::Gallery, Scene};
use crate::{render::Canvas, text};
use mur_glitch_core::{
    canvas::{self, Rect},
    houses::Moment,
    math::Vec2,
    street::{self, Street, Thing, Wreck},
    worldgen::World,
};

/// С какого расстояния видно название таблички и надписи указателя.
const READ: f64 = 160.;
const READ_BOARDS: f64 = 140.;
const WORDS: u32 = 0xfff2bf;

pub(super) struct Sights {
    pub street: Street,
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
            has_secret: self.world.spire_shines(),
        }
    }

    fn has_yard(&self) -> bool {
        self.world.land.has_yard && self.world.yard_stands()
    }

    // В Godot visible скрывает дощечку и название. Первое сообщение RuinSign
    // всё равно приходит из _process, поэтому Sights::read читает все таблички.
    fn hidden_sign(&self) -> Option<usize> {
        self.sights
            .street
            .volcano_sign
            .filter(|_| !self.world.eruption.alive)
    }

    /// Один слой улицы. За клетками, в самом нижнем, стоят ещё и стойки курорта.
    pub(super) fn draw_street(&self, sketch: &mut canvas::Canvas, layer: i32, frame: Rect) {
        let street = &self.sights.street;
        street.draw(
            sketch,
            layer,
            frame,
            self.moment(),
            self.has_yard(),
            self.hidden_sign(),
        );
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

    /// Канатка и обломок в небе.
    pub(super) fn draw_overhead(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        self.draw_cable(sketch, frame);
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
        let wide = canvas.size.0;
        let mut title = |at: Vec2, up: i32, words: &str| {
            let x = at.x as i32 - left - text::width(words, 1) / 2;
            let x = x.clamp(2, wide - text::width(words, 1) - 2);
            canvas.outlined(x, at.y as i32 - top - up, words, WORDS);
        };
        let Sights { street, wreck, .. } = &self.sights;
        for &(thing, at) in &street.things {
            let away = at.distance_to(hero);
            match thing {
                Thing::Sign(number) if away < READ && Some(number) != self.hidden_sign() => {
                    title(at, 20, &street.signs[number].title);
                }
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
        world::{station, GameWorld, Player},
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
        let (from, _) = scene.world.cable.ropes().next().unwrap();
        let hook = station(from).offset(0., -44.);
        let starts = |draw: &Draw| matches!(draw, Draw::Line { from, .. } if *from == hook);
        assert!(scene.sketch.list.iter().any(starts));
    }

    #[test]
    fn volcano_sign_tracks_the_mountain_even_after_loading() {
        use mur_glitch_core::{catalog::Tile, legacy_save::LegacySave};

        let player = Player {
            hotbar: 10,
            skills: Skills::default(),
            auto_step: false,
        };
        let mut world = [31337, 4242, 12345]
            .into_iter()
            .map(|seed| GameWorld::new(seed, Biome::Hell, player))
            .find(|w| w.land.volcano_sign.is_some())
            .unwrap();
        let v = world.land.volcano.unwrap();
        let summit = |w: &mut GameWorld, tile: Tile| {
            for x in v.x - 16..=v.x + 16 {
                for y in v.peak..v.peak + 10 {
                    w.set_tile(x, y, tile.0);
                }
            }
        };
        summit(&mut world, Tile::AIR);
        let world = GameWorld::open(LegacySave { data: world.save() }, player).unwrap();
        let sign = &world.land.signs[world.land.volcano_sign.unwrap()];
        let cell = (sign.cell.x, sign.cell.y);
        let notice = sign.notice.clone();
        let mut scene = Scene::new(Rc::new(Gallery::new()), world, Look(0), Some(cell));
        // Рядом могут быть и другие таблички. Оставим в кадре только эту.
        let street = &mut scene.sights.street;
        let n = street.volcano_sign.unwrap();
        street.things.retain(|&(thing, _)| thing == Thing::Sign(n));
        let at = street.things[0].1;
        scene.world.hero.teleport(at);
        scene.camera = scene.aim();
        let check = |s: &Scene, visible: bool| {
            let mut sketch = canvas::Canvas::default();
            s.draw_street(&mut sketch, 2, Rect::new(at.x - 1., at.y - 1., 2., 2.));
            assert_eq!(!sketch.list.is_empty(), visible);
            let (w, h) = s.shape.size;
            let mut dots = vec![0; (w * h) as usize];
            s.draw_titles(&mut Canvas::new(&mut dots, (w, h)));
            assert_eq!(dots.iter().any(|&px| px != 0), visible);
        };
        check(&scene, false);
        assert_eq!(scene.sights.read(at), Some(notice));
        summit(&mut scene.world, Tile::STONE);
        scene.world.step_volcano(1., true);
        check(&scene, true);
        assert_eq!(scene.sights.read(at), None);
        summit(&mut scene.world, Tile::AIR);
        scene.world.step_volcano(1., true);
        check(&scene, false);
    }

    #[test]
    fn both_nearby_signs_are_readable() {
        // В городе таблички Мурграда и пекарни стоят рядом, к обеим котик подходит сразу.
        let mut scene = scene(Biome::City, |land| {
            let bakery = land.signs.iter().find(|sign| sign.title == "Пекарня");
            let cell = bakery.unwrap().cell;
            (cell.x, cell.y)
        });
        let mut runs = [("Деревня котиков", 0, 0), ("Пекарня", 0, 0)];
        for _ in 0..60 * 9 {
            scene.step(|_| false, Press::default());
            for (start, steps, longest) in &mut runs {
                if scene.visible_notes().any(|s| s.starts_with(*start)) {
                    *steps += 1;
                    *longest = (*longest).max(*steps);
                } else {
                    *steps = 0;
                }
            }
        }
        // У каждой таблички должно быть время на чтение без перерывов.
        assert!(
            runs.iter().all(|(_, _, longest)| *longest > 100),
            "{runs:?}"
        );
    }
}
