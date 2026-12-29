//! Мячик, ворота и кольцо на экране: что о них говорит плашка, как катится мячик и какой счёт висит над
//! воротами (`_draw` из scripts/machines/toy_goal.gd и toy_hoop.gd). Правила — engine/src/world/ball.rs,
//! рисунок мячика — engine/src/ball.rs.
use super::{words::balls as words, Scene};
use crate::{text, tr::Lang};
use mur_glitch_core::{
    ball,
    canvas::{Canvas, Rect},
    catalog::{Item, Place, Rgba, Throw},
    math::Vec2,
    world::{Deed, Work},
};

/// Верх ворот и щита кольца от середины их клетки: над ним и висит счёт.
const GOAL_TOP: i32 = -40;
const HOOP_TOP: i32 = -56;
const PLATE: Rgba = Rgba::rgb(0.11, 0.14, 0.19).alpha(0.85);
const SCORE: Rgba = Rgba::opaque(0xFFD86E);
const GOAL: Rgba = Rgba::opaque(0xFF7A6E);
const HIT: Rgba = Rgba::opaque(0xFF9A4E);

impl Scene {
    /// Мячик в лапе: как его бросить.
    pub(super) fn throw_ball_words(&self) -> Option<&'static str> {
        let held = self.world.bag.selected_stack().item;
        let is_ball = self.world.catalog.item(held).place == Place::Throw(Throw::Ball);
        is_ball.then(|| words::throw(held == Item::BASKETBALL, self.by_touch()))
    }

    /// Мячик под лапами: его заберёт клавиша E.
    pub(super) fn take_ball_words(&self) -> Option<String> {
        let ball = &self.world.balls.list[self.near_ball()?];
        Some(words::take(ball.item() == Item::BASKETBALL).into())
    }

    /// Мячик, на который смотрит клавиша E.
    pub(super) fn near_ball(&self) -> Option<usize> {
        let is_aimed = self.target()?.deed == Deed::Ball;
        self.world.ball_beside().filter(|_| is_aimed)
    }

    pub(super) fn draw_balls(&self, sketch: &mut Canvas, frame: Rect) {
        let near = frame.grow(ball::RADIUS as f32 + 1.);
        for ball in &self.world.balls.list {
            if near.contains(ball.position.x, ball.position.y) {
                ball::draw(sketch, ball.position, ball.spin, ball.skin);
            }
        }
        sketch.move_to(Vec2::default());
    }
}

/// Счёт над воротами и кольцом. После попадания вместо него мигает возглас на языке игрока.
pub(super) fn draw_score(sketch: &mut Canvas, lang: Lang, work: &Work) {
    let (score, top, shout, color) = match work {
        Work::Goal(score) => (score, GOAL_TOP, lang.text("ГОЛ!"), GOAL),
        Work::Hoop(score) => (score, HOOP_TOP, lang.text("ПОПАЛ!"), HIT),
        _ => return,
    };
    let (label, ink) = if score.flash <= 0. {
        (score.count.to_string(), SCORE)
    } else if (score.flash * 8.) as i64 % 2 == 0 {
        (shout.into(), color)
    } else {
        (shout.into(), SCORE)
    };
    let wide = text::width(&label, 1) - 1;
    let (left, low) = (-wide / 2, top - 2);
    let plate = Rect::new((left - 3) as f32, (low - 12) as f32, (wide + 6) as f32, 12.);
    sketch.rect(plate, PLATE);
    text::write_in(sketch, lang, (left, low - 9), &label, ink);
}

#[cfg(test)]
mod tests {
    use super::{
        super::{
            tests::{live, terrace},
            Press,
        },
        *,
    };
    use crate::{
        screen::{Device, STAGE},
        Action,
    };
    use mur_glitch_core::{
        body::{cell_of, center},
        canvas::Draw,
        catalog::{Machine, Tile},
        inventory::Stack,
        world::Score,
        worldgen::Cell,
    };

    fn plate(scene: &Scene) -> String {
        let words = scene.plate_words().map(|(lines, _)| lines.join("; "));
        words.unwrap_or_default()
    }

    fn said(scene: &Scene, words: &str) -> bool {
        let mut notes = scene.notes.notes().iter();
        notes.any(|note| note.original().contains(words))
    }

    fn hold(scene: &mut Scene, item: Item) {
        scene.world.bag.selected = 1;
        scene.world.bag.slots[1] = Stack::new(item, 1);
    }

    /// Правая кнопка в этой точке мира, один раз.
    fn throw(scene: &mut Scene, to: Vec2) {
        let (left, top) = scene.corner();
        let press = Press {
            at: (to.x as i32 - left, to.y as i32 - top),
            second: true,
            ..Press::default()
        };
        scene.step(|_| false, press);
        scene.step(|_| false, Press::default());
    }

    fn drawn(scene: &Scene) -> usize {
        let mut sketch = Canvas::default();
        scene.draw_balls(&mut sketch, scene.frame());
        sketch.list.len()
    }

    #[test]
    fn a_ball_is_thrown_found_and_taken_back() {
        let mut scene = terrace();
        live(&mut scene, 0.2);
        hold(&mut scene, Item::BASKETBALL);
        assert_eq!(
            plate(&scene),
            "ПКМ — бросить мяч дугой: целься прямо в кольцо"
        );
        hold(&mut scene, Item::BALL);
        assert_eq!(plate(&scene), "ПКМ — бросить мячик");
        let ahead = scene.world.hero.position.offset(60., 0.);
        throw(&mut scene, ahead);
        assert_eq!((scene.world.balls.list.len(), drawn(&scene) > 0), (1, true));
        assert!(!said(&scene, "не работает"));

        live(&mut scene, 6.);
        assert_ne!(plate(&scene), "E - забрать мячик", "он ещё далеко");
        scene.world.hero.position.x = scene.world.balls.list[0].position.x - 10.;
        live(&mut scene, 0.1);
        assert_eq!(plate(&scene), "E - забрать мячик");
        // Буква стоит над мячиком, а не над его клеткой.
        let (_, (x, y)) = scene.marked().unwrap();
        let ball = scene.world.balls.list[0].position.rounded();
        let (left, top) = scene.corner();
        assert_eq!((x + 8 + left, y + 24 + top), (ball.x as i32, ball.y as i32));

        let full = scene.world.bag.slots;
        scene.world.bag.slots.fill(Stack::new(Item::STONE, 50));
        let take = |scene: &mut Scene| {
            scene.step(|action| action == Action::Use, Press::default());
            scene.step(|_| false, Press::default());
        };
        take(&mut scene);
        assert!(said(&scene, "Рюкзак полон"));
        scene.world.bag.slots = full;
        take(&mut scene);
        assert_eq!(scene.world.bag.count_of(Item::BALL), 1);
        assert_eq!((scene.world.balls.list.len(), drawn(&scene)), (0, 0));

        scene.fit(STAGE, Device::Touch);
        for (item, words) in [
            (Item::BALL, "Тапни — бросить мячик"),
            (Item::BASKETBALL, "Тапни — бросить мяч · целься в кольцо"),
        ] {
            hold(&mut scene, item);
            assert_eq!(plate(&scene), words);
        }
    }

    #[test]
    fn a_goal_tells_its_score_and_shoots_a_salute() {
        let mut scene = terrace();
        let goal = Cell { x: 95, y: 13 };
        scene.world.build(Machine::Goal, goal).unwrap();
        live(&mut scene, 0.2);
        let at = center((goal.x, goal.y));
        hold(&mut scene, Item::BALL);
        throw(&mut scene, at);
        live(&mut scene, 1.);
        assert!(said(&scene, "Гол!") && !scene.fireworks.is_over());

        scene.world.hero.position.x = at.x + 20.;
        live(&mut scene, 0.1);
        let (left, top) = scene.corner();
        scene.pointer = (at.x as i32 - left, at.y as i32 - top);
        assert_eq!(
            plate(&scene),
            "Ворота · забито 1; E - обнулить счёт, X - забрать"
        );
        let at = scene.pointer;
        let press = Press {
            at,
            ..Press::default()
        };
        scene.step(|action| action == Action::Use, press);
        assert!(said(&scene, "Счёт этих ворот обнулён"));
        assert!(plate(&scene).starts_with("Ворота · забито 0"));
    }

    #[test]
    fn a_cramped_hoop_says_what_it_lacks() {
        let mut scene = terrace();
        live(&mut scene, 0.2);
        for (item, words) in [
            (Item::GOAL, "Воротам нужно место"),
            (Item::HOOP, "Кольцу нужно место"),
        ] {
            hold(&mut scene, item);
            let hero = scene.world.hero.position;
            let (x, y) = cell_of(hero.offset(48., 0.));
            scene.world.set_tile(x, y - 2, Tile::STEEL.0);
            throw(&mut scene, center((x, y)));
            assert!(said(&scene, words), "{words}");
            scene.world.set_tile(x, y - 2, Tile::AIR.0);
            throw(&mut scene, center((x, y)));
            let cell = Cell { x, y };
            assert!(scene.world.building_at(cell).is_some(), "{item:?} встало");
            scene.world.hero.position.x += 64.;
            live(&mut scene, 0.2);
        }

        // С другой стороны щита блок: кольцу не перекинуться.
        let hoop = scene.world.buildings.last().unwrap().cell;
        scene.world.hero.position.x = center((hoop.x, hoop.y)).x + 40.;
        let step = if scene.world.beams.placed().last().unwrap().dir == 0 {
            -1
        } else {
            1
        };
        let up = (hoop.x + step, hoop.y - 2);
        scene.world.set_tile(up.0, up.1, Tile::STEEL.0);
        scene.world.bag.selected = 5;
        live(&mut scene, 0.2);
        throw(&mut scene, center((hoop.x, hoop.y)));
        assert!(said(&scene, words::STUCK));
    }

    #[test]
    fn a_fresh_goal_blinks_over_the_mouth() {
        let label = |work: &Work| {
            let mut sketch = Canvas::default();
            draw_score(&mut sketch, Lang::default(), work);
            let mut dots = sketch.list.into_iter().map(|draw| match draw {
                Draw::Rect(rect, color) => (rect, color),
                draw => panic!("{draw:?}"),
            });
            let (plate, _) = dots.next().unwrap();
            let dots: Vec<_> = dots.collect();
            assert!(dots.iter().all(|&(dot, _)| plate.encloses(dot)));
            (plate, dots[0].1)
        };
        let score = |count, flash| {
            let mut score = Score::default();
            (score.count, score.flash) = (count, flash);
            score
        };
        let calm = label(&Work::Goal(score(7, 0.)));
        assert_eq!(calm, (Rect::new(-5., -54., 11., 12.), SCORE));
        assert!(label(&Work::Goal(score(42, 0.))).0.w > calm.0.w);
        let shout = [1.8, 1.7].map(|flash| label(&Work::Goal(score(7, flash))).1);
        assert_eq!(shout, [GOAL, SCORE]);
        let hoop = label(&Work::Hoop(score(7, 1.5)));
        assert_eq!((hoop.0.y, hoop.1), (-70., HIT));
    }
}
