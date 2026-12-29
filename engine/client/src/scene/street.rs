//! Улица, двор и дикие места в кадре: каждая вещь в своём слое, как в сцене игры. Рядом с
//! табличкой видно её название, а новая ещё и подсказывает, что здесь.
use super::{paint::Gallery, Scene};
use crate::{render::Canvas, text, tr::Lang};
use mur_glitch_core::{
    canvas::{self, Rect},
    houses::Moment,
    lore::Lore,
    math::Vec2,
    street::{self, Street, Thing, Wreck},
    world::{GameWorld, Omen},
    worldgen::World,
    yard,
    yard_sign::{self, Fade},
};

/// С какого расстояния видно название таблички.
const READ: f64 = 160.;
const WORDS: u32 = 0xfff2bf;

pub(super) struct Sights {
    pub street: Street,
    boards: Fade,
    pub(super) marker: &'static str,
    marker_t: f64,
    stands: Option<bool>,
    yard_notice: Option<&'static str>,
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
            boards: Fade::default(),
            marker: "",
            marker_t: 0.,
            stands: None,
            yard_notice: None,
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

    /// В мастерской смотрим из центра кадра, на прогулке — от котика (UI.eye).
    pub(super) fn step_yard(&mut self, world: &GameWorld, eye: Vec2, dt: f64) {
        let camp = world.land.camp;
        let stands = yard::visible(world);
        self.boards.step(dt, eye, yard_sign::position(camp), stands);
        self.street.swing.step(dt);
        self.street.chimes.step(dt);
        self.step_fountain(world, dt);
        if world.land.has_yard && self.stands.replace(stands).is_some_and(|was| was != stands) {
            self.yard_notice = Some(if stands { yard::BACK } else { yard::GONE });
        }
        if stands {
            self.marker_t -= dt;
            if self.marker_t <= 0. {
                self.marker = world.neighbour_marker();
                self.marker_t = 0.25;
            }
        }
    }

    /// Фонтан показывает струю, брызги и радугу для любого котика, который к нему подошёл.
    fn step_fountain(&mut self, world: &GameWorld, dt: f64) {
        let fountain = &mut self.street.fountain;
        fountain.step(dt);
        fountain.flowers = world.fountain_flowers.into();
        for omen in &world.omens {
            if let Omen::Fountain(wish) = *omen {
                fountain.play(wish, world.clock.seconds);
            }
        }
    }

    /// Подсказка таблички или обломка, к которым котик подошёл впервые.
    pub fn read(&mut self, hero: Vec2) -> Option<String> {
        if let Some(words) = self.yard_notice.take() {
            return Some(words.into());
        }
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
        let yard = yard_sign::visible(&self.world);
        let street = &self.sights.street;
        street.draw(
            sketch,
            layer,
            frame,
            self.moment(),
            yard,
            self.hidden_sign(),
        );
        if layer == Thing::Signpost.layer() && yard && self.sights.boards.readable() {
            self.draw_boards(sketch, frame);
        }
        self.draw_knock_gift(sketch, layer);
        self.draw_star_bells(sketch, layer, frame);
        if let Some(resort) = self.world.land.resort.as_ref().filter(|_| layer < 0) {
            let (space, cells) = (self.space(), &self.world.cells);
            let solid = |x, y| space.def(x, y).solid;
            street::ski_posts(sketch, resort, frame, |x, y| cells.tile(x, y), solid);
        }
    }

    /// Текст и подложка в слое указателя масштабируются вместе с ним. Слова дощечек — на языке игрока:
    /// «← Озеро» — «← Lake», стрелки остаются.
    fn draw_boards(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        let post = yard_sign::position(self.world.land.camp);
        let boards = &self.sights.street.boards;
        let alpha = self.sights.boards.alpha();
        let lang = self.lang;
        sketch.move_to(post);
        for (row, board) in boards.iter().enumerate() {
            let words: Vec<&str> = board.text.split(' ').map(|word| lang.text(word)).collect();
            let words = words.join(" ");
            let width = text::width(&words, 1) as f32;
            let (paper, bg, baseline, ink) =
                yard_sign::board_label(row, boards.len(), width, alpha);
            if paper.moved(post).intersects(frame) {
                sketch.rect(paper, bg);
                let top = (baseline.x as i32, baseline.y as i32 - 7);
                text::write_in(sketch, lang, top, &words, ink);
            }
        }
        sketch.move_to(Vec2::default());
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

    /// Названия рядом с котиком у табличек и обломка.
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
                    title(at, 20, &self.sign_title(&street.signs[number].title));
                }
                _ => (),
            }
        }
        if let Some(wreck) = wreck.as_ref().filter(|_| self.sights.is_at_wreck) {
            title(wreck.recorder(), 14, &self.sign_title(&wreck.title));
        }
    }

    /// Название таблички на языке игрока: руина — именем мастерской семёрки на нём же, обломок — как в Godot,
    /// «Небесный чердак» и «Первой семёрки» по отдельности, остальное — по словарю.
    fn sign_title(&self, title: &str) -> String {
        let lang = self.lang;
        if lang == Lang::default() {
            return title.into();
        }
        let world = &self.world;
        if let Some(i) = world.land.lore.ruins.iter().position(|ruin| ruin == title) {
            let there = Lore::generate_in(world.home, world.land.seed, lang.tongue());
            return there.ruins[i].clone();
        }
        if let Some(place) = title.strip_suffix(" Первой семёрки") {
            return format!("{} {}", lang.text(place), lang.text("Первой семёрки"));
        }
        lang.shown(title).into_owned()
    }
}

#[cfg(test)]
mod tests {
    use super::{super::Press, *};
    use mur_glitch_core::{
        canvas::Draw,
        cat::Look,
        skills::Skills,
        street::Fountain,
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
    fn yard_bell_wakes_the_neighbour_and_hides_with_the_tree() {
        use crate::Action;
        use mur_glitch_core::world::Reply;
        let mut s = scene(Biome::Meadow, |land| (land.camp.x - 1, land.camp.y));
        let at = yard::bell_center(s.world.land.camp);
        s.world.hero.teleport(at.offset(0., -5.));
        let tick = |s: &mut Scene, held| s.step(|a| held && a == Action::Use, Press::default());
        let visible = |s: &Scene| {
            let pos = s.world.neighbour.pos;
            let f = Rect::new(pos.x - 200., pos.y - 200., 400., 400.);
            let mut sketch = canvas::Canvas::default();
            s.draw_neighbour(&mut sketch, f);
            let cat = !sketch.list.is_empty();
            sketch.list.clear();
            s.draw_neighbour_speech(&mut sketch, f);
            (cat, !sketch.list.is_empty())
        };
        assert_eq!(visible(&s), (true, false));
        assert!(!s.world.neighbour.awake);
        tick(&mut s, true);
        assert_eq!(s.world.reply, Some(Reply::Rang(true)));
        assert!(s.world.neighbour.awake);
        assert_eq!(s.world.neighbour.say, yard::BELL_WAKE);
        assert_eq!(visible(&s), (true, true));
        let first = s.sights.street.swing.remaining();
        tick(&mut s, true);
        assert!(s.sights.street.swing.remaining() < first);
        tick(&mut s, false);
        tick(&mut s, true);
        assert_eq!(s.sights.street.swing.remaining(), first);
        assert_eq!(s.world.neighbour.rings, 2);
        let left = s.world.neighbour.say_t;
        assert!(left < 8.);
        s.world.land.has_yard = false;
        tick(&mut s, false);
        assert_eq!(visible(&s), (false, false));
        assert_eq!(s.world.neighbour.say_t, left);
        assert!(s.sights.street.swing.remaining() < first);
        s.world.land.has_yard = true;
        tick(&mut s, false);
        assert_eq!(visible(&s), (true, true));
    }

    /// Пушок, его имя, дощечки двора и названия табличек — на языке игрока.
    #[test]
    fn the_yard_and_the_signs_speak_the_players_language() {
        use crate::{tr::Lang, Action};
        let russian = |words: &&String| words.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
        for code in ["en", "es", "pt", "id", "tr"] {
            let mut s = scene(Biome::Meadow, |land| (land.camp.x - 1, land.camp.y));
            s.lang = Lang::from_code(code);
            let at = yard::bell_center(s.world.land.camp);
            s.world.hero.teleport(at.offset(0., -5.));
            s.step(|a| a == Action::Use, Press::default());
            // Облачко сперва растёт, буквы в нём — с восьми десятых роста.
            for _ in 0..30 {
                s.step(|_| false, Press::default());
            }
            s.world.neighbour.show_name = true;
            let everywhere = Rect::new(-1e6, -1e6, 2e6, 2e6);
            let drawn = text::shown(|| {
                let mut sketch = canvas::Canvas::default();
                s.draw_neighbour(&mut sketch, everywhere);
                s.draw_neighbour_speech(&mut sketch, everywhere);
                s.draw_boards(&mut sketch, everywhere);
            });
            let boards = s.sights.street.boards.len();
            assert!(boards > 0 && drawn.len() >= boards + 2, "{code}: {drawn:?}");
            let signs = s.sights.street.signs.iter().map(|sign| &sign.title);
            let wreck = s.sights.wreck.iter().map(|wreck| &wreck.title);
            let titles: Vec<String> = signs
                .chain(wreck)
                .map(|title| s.sign_title(title))
                .collect();
            assert!(!titles.is_empty());
            let left: Vec<_> = drawn.iter().chain(&titles).filter(russian).collect();
            assert!(left.is_empty(), "{code}: {left:?}");
        }
    }

    #[test]
    fn yard_boards_follow_the_eye_and_pause_without_the_tree() {
        let player = Player {
            hotbar: 10,
            skills: Skills::default(),
            auto_step: false,
        };
        let mut world = GameWorld::new_workshop(31337, Biome::Meadow, player, 1);
        let post = yard_sign::position(world.land.camp);
        let mut camera = world.open_editor_camera(Vec2::new(640., 360.)).unwrap();
        camera.jump_to(post);
        world.save_editor_camera(&camera);
        let mut s = Scene::new(Rc::new(Gallery::new()), world, Look(0), None);
        assert!(s.world.hero.position.distance_to(post) > 140.);
        assert!(!s.sights.street.boards.is_empty());
        assert!(s.toggle_editor());
        let tick = |s: &mut Scene| s.step(|_| false, Press::default());
        let painted = |s: &Scene| {
            // В кадре только полоса текста над деревяшкой, сам столбик за нижним краем.
            let mut sketch = canvas::Canvas::default();
            let frame = Rect::new(post.x - 48., post.y - 47., 96., 22.);
            s.draw_street(&mut sketch, 2, frame);
            let ink = |d: &Draw| matches!(d,Draw::Rect(r,_) if r.h==9.);
            sketch.list.iter().filter(|d| ink(d)).count()
        };
        s.sights
            .street
            .things
            .retain(|&(t, _)| t == Thing::Signpost);
        assert_eq!(painted(&s), 0);
        tick(&mut s);
        let first = s.sights.boards.alpha();
        assert!((first - 0.05).abs() < 1e-8);
        assert_eq!(painted(&s), s.sights.street.boards.len());
        s.world.land.has_yard = false;
        tick(&mut s);
        assert_eq!(s.sights.boards.alpha(), first);
        assert_eq!(painted(&s), 0);
        s.world.land.has_yard = true;
        for _ in 0..21 {
            tick(&mut s);
        }
        assert_eq!(s.sights.boards.alpha(), 1.);
        assert!(s.toggle_editor());
        s.world.hero.teleport(post.offset(-224., 0.));
        tick(&mut s);
        assert!(s.sights.boards.alpha() < 1.);
        assert!(painted(&s) > 0);
        for _ in 0..21 {
            tick(&mut s);
        }
        assert_eq!(painted(&s), 0);
        s.world.hero.teleport(post.offset(0., -13.));
        tick(&mut s);
        assert_eq!(painted(&s), s.sights.street.boards.len());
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
    fn a_fountain_quenches_thirst_and_grants_wishes() {
        use crate::{
            screen::{Device, STAGE},
            Action,
        };
        use mur_glitch_core::{catalog::Item, inventory::Stack};

        let mut scene = scene(Biome::Meadow, |land| {
            let fountain = land.village.as_ref().unwrap().fountain();
            (fountain.x + 1, fountain.y - 1)
        });
        let plate = |scene: &Scene| {
            let words = scene.plate_words().map(|(lines, _)| lines.join("; "));
            words.unwrap_or_default()
        };
        let hold = |scene: &mut Scene, flowers| {
            scene.world.bag.selected = 1;
            scene.world.bag.slots[1] = Stack::new(Item::FLOWER, flowers);
        };
        let said = |scene: &Scene, words: &str| {
            let mut notes = scene.notes.notes().iter();
            notes.any(|note| note.original().contains(words))
        };
        // Нажать E. Ответ — появились ли над чашей брызги или радуга.
        let press = |scene: &mut Scene| {
            let calm = Fountain::new().bounds();
            scene.sights.street.fountain = Fountain::new();
            for held in [false, true] {
                scene.step(|a| held && a == Action::Use, Press::default());
            }
            scene.sights.street.fountain.bounds() != calm
        };

        scene.step(|_| false, Press::default());
        let hint = "E - попить из фонтана · с цветком в руке — желание";
        assert_eq!(plate(&scene), hint);
        assert!(press(&mut scene) && said(&scene, "Котик попил из фонтана"));
        assert!(press(&mut scene) && said(&scene, "Котик сунул лапку в воду"));

        hold(&mut scene, 2);
        let hint = "E - бросить цветок в фонтан и загадать желание";
        assert_eq!(plate(&scene), hint);
        assert!(press(&mut scene) && said(&scene, "Крылатая кошка"));
        assert_eq!(scene.sights.street.fountain.flowers, 1);
        assert!(press(&mut scene) && said(&scene, "Сегодня желание уже загадано"));

        scene.fit(STAGE, Device::Touch);
        assert_eq!(plate(&scene), "E - бросить цветок: желание");
        hold(&mut scene, 0);
        assert_eq!(plate(&scene), "E - попить · с цветком — желание");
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
