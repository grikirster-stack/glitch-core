//! Звери из котла на экране: что о них говорят лента и плашка, метки белки и рисунок вместо котика.
//! Правила — engine/src/world/potion.rs и engine/src/hero/form.rs, сам рисунок — engine/src/beast.rs.
use super::{paint::Shown, react::draw_dig, words::potions as words, Scene, SIZE};
use mur_glitch_core::{
    beast::Beast,
    canvas::{Canvas, Rect},
    catalog::{balance::MIX_LAVA_HOLD, Form, Item, Place, Rgba, Tile},
    math::{round, sin, Vec2},
};
use std::f64::consts::TAU;

/// Цвет белки: им обведены её метки.
const FUR: Rgba = Rgba::rgb(0.86, 0.52, 0.26);
const PLATE: Rgba = Rgba::rgb(0.12, 0.08, 0.1).alpha(0.72);
/// Метка стоит не ближе к краю кадра: за ним на это место показывает стрелка.
const EDGE: f32 = 11.;
/// Сторона значка над местом и у стрелки.
const ICON: f64 = 12.;
const FAR_ICON: f64 = 10.;

impl Scene {
    /// Что вышло с зельем на этом шаге.
    pub(super) fn potion_news(&self) -> impl Iterator<Item = String> + '_ {
        let touch = self.by_touch();
        let potions = self.world.potions.iter();
        potions.filter_map(move |potion| potion.words(touch))
    }

    /// Заколдованному плашка говорит, как расколдоваться. Смесь она зовёт по имени, а о теле молчит.
    fn beast_line(&self, form: Form) -> String {
        if let Some(words) = self.curse_words() {
            return words;
        }
        let shape = &self.world.hero.shape;
        match (shape.body, shape.head) {
            (Some(body), Some(head)) => words::blend(body, head, shape.left),
            _ => words::beast(form, shape.left, self.by_touch()),
        }
    }

    /// Лап у мышки, улитки и мячика нет: двери и вещи молчат, а плашка считает секунды.
    pub(super) fn pawless_words(&self) -> Option<String> {
        let hero = &self.world.hero;
        let form = hero.shape.body.filter(|_| hero.is_shaped())?;
        Some(if hero.shape.left > 0. {
            self.beast_line(form)
        } else {
            words::stuck(form).into()
        })
    }

    /// Зверь в своей стихии: пингвин в воде, саламандра в лаве, ящерица в песке. Постройка под
    /// прицелом говорит о себе.
    pub(super) fn dive_words(&self) -> Option<String> {
        if self.pointed().is_some() {
            return None;
        }
        let (hero, space) = (&self.world.hero, self.space());
        let left = hero.shape.left;
        let swims = space.tile_at(hero.position) == Tile::WATER;
        if hero.breathes_water() && swims {
            let is_over = left <= 0.;
            let stuck = || words::stuck(Form::Penguin).into();
            return Some(if is_over {
                stuck()
            } else {
                self.beast_line(Form::Penguin)
            });
        }
        if hero.is_fireproof() && hero.touches_lava(&space) {
            // С чужой головой превращение ждёт берега, а счёт стоит на последних секундах.
            let is_over = left <= MIX_LAVA_HOLD;
            let stuck = || words::stuck(Form::Salamander).into();
            return Some(if is_over {
                stuck()
            } else {
                self.beast_line(Form::Salamander)
            });
        }
        (hero.is(Form::Lizard) && hero.in_sand(&space)).then(|| {
            if left > 0. {
                words::sand(left)
            } else {
                words::stuck(Form::Lizard).into()
            }
        })
    }

    /// А когда сказать больше нечего — кто котик сейчас и сколько ему ещё осталось.
    pub(super) fn beast_words(&self) -> Option<String> {
        let shape = &self.world.hero.shape;
        let form = shape.body?;
        let speaks = matches!(form, Form::Mole | Form::Squirrel | Form::Lizard);
        if form == Form::Lizard && shape.left <= 0. {
            return Some(words::stuck(form).into());
        }
        (speaks || shape.head.is_some()).then(|| self.beast_line(form))
    }

    /// В лапе зелье.
    pub(super) fn drink_words(&self) -> Option<String> {
        let held = self.world.bag.selected_stack().item;
        match self.world.catalog.item(held).place {
            Place::Wave(form) if form != Form::Bird => Some(words::drink(form, self.by_touch())),
            _ => None,
        }
    }

    /// Рисует зверя вместо котика. `false` — сейчас это котик, хотя бы и на миг: зелье вот-вот
    /// кончится, и рисунок мигает.
    pub(super) fn draw_beast(&self, sketch: &mut Canvas, cat: &Shown) -> bool {
        let (hero, space) = (cat.hero, self.space());
        let Some(beast) = Beast::of(hero, &space, cat.gait) else {
            return false;
        };
        let beast = Beast {
            calm: self.less_glitch,
            ..beast
        };
        beast.draw_shadow(sketch, &space, hero.position, hero.on_ground);
        beast.draw(sketch, hero.position, cat.look);
        if let Some(paw) = beast.paw() {
            // Лапы у зверя заняты, только если его заколдовали.
            draw_dig(sketch, &cat.gear, hero.position, paw);
        }
        true
    }

    /// Что белка заметила: над местом в кадре покачивается значок, а за край кадра показывает по
    /// стрелке — к ближним шишкам и к ближним грибам. Туман их не закрывает.
    pub(super) fn draw_squirrel_marks(&self, sketch: &mut Canvas, frame: Rect) {
        let inner = frame.grow(-EDGE);
        let bob = round(sin(self.world.clock.seconds * 4.) * 1.5);
        let mut far: Vec<Item> = Vec::new();
        for (at, food) in self.world.squirrel_marks() {
            if inner.contains(at.x, at.y) {
                self.draw_food(sketch, at.offset(0., bob.into()), food, ICON);
            } else if !far.contains(&food) {
                far.push(food);
                self.draw_arrow(sketch, at, food, inner);
            }
        }
    }

    /// Значок плода на тёмном кружке.
    fn draw_food(&self, sketch: &mut Canvas, at: Vec2, food: Item, side: f64) {
        let round = side * 0.64;
        sketch.disk(at, round, PLATE);
        sketch.arc(at, round, (0., TAU), 18, 1., FUR);
        let (half, tile) = ((side * 0.5) as f32, SIZE as f32);
        let to = Rect::new(at.x - half, at.y - half, side as f32, side as f32);
        let whole = Rect::new(0., 0., tile, tile);
        let icon = self.gallery.album.icon(food);
        sketch.region(icon, to, whole, Rgba::WHITE);
    }

    /// Стрелка у края кадра к месту за ним, а перед стрелкой — значок.
    fn draw_arrow(&self, sketch: &mut Canvas, to: Vec2, food: Item, inner: Rect) {
        let half = Vec2::new(f64::from(inner.w) * 0.5, f64::from(inner.h) * 0.5);
        let middle = Vec2 {
            x: inner.x,
            y: inner.y,
        } + half;
        let way = (to - middle).normalized();
        let reach = |half: f32, way: f32| f64::from(half) / f64::from(way.abs()).max(0.001);
        let edge = middle + way * reach(half.x, way.x).min(reach(half.y, way.y));
        let corner = |turn: f64| edge + way.rotated(turn) * 4.5;
        sketch.triangle([edge + way * 5., corner(2.4), corner(-2.4)], FUR);
        self.draw_food(sketch, edge - way * 7., food, FAR_ICON);
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::tests::{live, terrace},
        *,
    };
    use crate::{screen::Device, worlds, Press};
    use mur_glitch_core::{
        canvas::Draw, godot::ConfigFile, inventory::Stack, profile::Profile, terrain::Biome,
        world::GameWorld, worldgen::PlantKind,
    };
    use std::rc::Rc;

    fn plate(scene: &Scene) -> String {
        let words = scene.plate_words().map(|(lines, _)| lines.join("; "));
        words.unwrap_or_default()
    }

    fn hold(scene: &mut Scene, item: Item) {
        scene.world.bag.selected = 1;
        scene.world.bag.slots[1] = Stack::new(item, 3);
    }

    fn drink(scene: &mut Scene, item: Item) {
        hold(scene, item);
        let press = Press {
            second: true,
            ..Press::default()
        };
        scene.step(|_| false, press);
        scene.step(|_| false, Press::default());
    }

    fn said(scene: &Scene, words: &str) -> bool {
        let mut notes = scene.notes.notes().iter();
        notes.any(|note| note.text.contains(words))
    }

    #[test]
    fn plate_tells_what_a_potion_gives_and_counts_the_seconds() {
        let mut scene = terrace();
        live(&mut scene, 0.2);
        hold(&mut scene, Item::MOUSE_POTION);
        assert_eq!(plate(&scene), "ПКМ — выпить зелье: побегаешь мышкой");
        drink(&mut scene, Item::MOUSE_POTION);
        assert_eq!(plate(&scene), "Ты мышка — беги! Ещё 30 с");
        assert!(said(&scene, "Ты мышка!") && !said(&scene, "не работает"));
        live(&mut scene, 3.1);
        assert_eq!(plate(&scene), "Ты мышка — беги! Ещё 27 с");

        scene.world.rig_mix(Some(0));
        drink(&mut scene, Item::ICE_POTION);
        assert_eq!(plate(&scene), "Ты пингвиномышка! Ещё 30 с");
        assert!(said(&scene, "Зелья смешались"));
        // Зверь с лапами говорит о себе, только когда больше не о чем.
        scene.world.rig_mix(Some(1));
        drink(&mut scene, Item::MOUNTAIN_POTION);
        assert!(plate(&scene).starts_with("ПКМ — выпить зелье"));
        scene.world.bag.selected = 5;
        assert_eq!(plate(&scene), "Ты пингвинокрот! Ещё 30 с");
        scene.world.hero.shape.left = 0.01;
        live(&mut scene, 0.1);
        assert!(said(&scene, "ты снова котик"));
        assert_ne!(plate(&scene), "Ты пингвинокрот! Ещё 30 с");
    }

    #[test]
    fn plate_follows_a_beast_into_its_element() {
        let words = [
            (
                Item::ICE_POTION,
                Tile::WATER,
                "Ты пингвин — под водой воздух не кончается! Ещё 30 с",
                "Зелье кончилось — всплывай, воздуха хватит",
            ),
            (
                Item::FIRE_POTION,
                Tile::LAVA,
                "Ты саламандра — лава не жжётся! Ещё 30 с",
                "Зелье кончилось — всплывай из лавы",
            ),
            (
                Item::SAND_POTION,
                Tile::SAND,
                "Ты в песке: плыви. У поверхности прыгни. 30 с",
                "Зелье кончилось — выбирайся из песка!",
            ),
        ];
        for (potion, tile, swims, stuck) in words {
            let mut scene = terrace();
            live(&mut scene, 0.2);
            drink(&mut scene, potion);
            for x in 96..106 {
                for y in 10..14 {
                    scene.world.set_tile(x, y, tile.0);
                }
            }
            scene.step(|_| false, Press::default());
            assert_eq!(plate(&scene), swims);
            scene.world.hero.shape.left = 0.01;
            live(&mut scene, 0.05);
            assert_eq!(plate(&scene), stuck);
        }
    }

    #[test]
    fn a_beast_is_drawn_instead_of_the_cat_and_blinks_at_the_end() {
        let mut scene = terrace();
        live(&mut scene, 0.2);
        let drawn = |scene: &Scene| {
            let mut sketch = Canvas::default();
            scene.draw_hero(&mut sketch, |_, _| {});
            sketch.list
        };
        let cat = drawn(&scene);
        drink(&mut scene, Item::MOUSE_POTION);
        let mouse = drawn(&scene);
        assert!(mouse.len() < cat.len() / 2);
        // Последние секунды рисунок мигает, а лапки котика стоят на том же полу.
        scene.world.hero.shape.left = 2.;
        let floor = |list: &[Draw]| {
            list.iter()
                .map(|draw| draw.bounds().bottom())
                .fold(0., f32::max)
        };
        let (mut cats, mut mice) = (0, 0);
        for _ in 0..60 {
            scene.step(|_| false, Press::default());
            let now = drawn(&scene);
            assert!((floor(&now) - floor(&mouse)).abs() < 0.05);
            if now.len() > cat.len() / 2 {
                cats += 1;
            } else {
                mice += 1;
            }
        }
        assert!(cats > 20 && mice > 20, "{cats} и {mice}");
    }

    #[test]
    fn a_squirrel_marks_the_cones_in_the_frame_and_points_at_the_far_ones() {
        let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
        let world = GameWorld::new(31337, Biome::Forest, player);
        let gallery = Rc::new(super::super::Gallery::new());
        let mut scene = Scene::new(gallery, world, mur_glitch_core::cat::Look(0), None);
        let seconds = scene.world.clock.seconds;
        let mut firs = scene.world.plants.iter();
        let fir = firs.find(|plant| plant.kind == PlantKind::Spruce && plant.is_grown(seconds));
        let root = fir.unwrap().root;
        scene.world.hero.teleport(root.offset(0., -12.));
        live(&mut scene, 0.5);
        let marks = |scene: &Scene| {
            let mut sketch = Canvas::default();
            scene.draw_squirrel_marks(&mut sketch, scene.frame());
            let count =
                |kind: fn(&Draw) -> bool| sketch.list.iter().filter(|draw| kind(draw)).count();
            let icons = count(|draw| matches!(draw, Draw::Picture { .. }));
            (icons, count(|draw| matches!(draw, Draw::Triangle(..))))
        };
        assert_eq!(marks(&scene), (0, 0));
        drink(&mut scene, Item::FOREST_POTION);
        live(&mut scene, 0.5);
        let seen = scene.world.squirrel_marks().count();
        let (icons, arrows) = marks(&scene);
        assert!(icons > 0 && icons <= seen, "{icons} из {seen}");
        assert!(
            arrows <= 2 && arrows < icons,
            "стрелка — не больше одной на плод"
        );
    }
}
