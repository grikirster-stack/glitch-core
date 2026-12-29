//! Ручной червь на экране: кличка над норой, звёздочки роста, сердечко и «ШШ!», а у спящего и ждущего —
//! знак (`WormBurrow.draw_plate`). Самого червя рисует нора.
use super::{crew, Scene};
use crate::{text, tr::Lang};
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::Vec2,
    world::{
        worm::{Lack, Mood},
        Burrow, Worm,
    },
};

/// Табличка с кличкой не поднимется над норой выше: оторвалась бы от неё.
const HIGHEST: f32 = 48.;

const PLATE: Rgba = Rgba::rgb(0.12, 0.09, 0.14);
const INK: Rgba = Rgba::opaque(0xFFF2D8);
const STAR: Rgba = Rgba::opaque(0xFFD84A);
const HEART: Rgba = Rgba::opaque(0xFF6A8A);
const HISS: Rgba = Rgba::opaque(0xC8323C);
const CLOUD: Rgba = Rgba::rgb(1., 0.97, 0.9);
const DREAM: Rgba = Rgba::rgb(0.85, 0.9, 1.);

/// На столько точек подросший червь высовывается выше.
fn rise(worm: &Worm) -> i32 {
    (i32::from(worm.level()) - 1) * 2
}

/// Табличка с кличкой от середины норы. У подросшего червя под ней звёздочки.
fn plate(worm: &Worm, lang: Lang) -> Rect {
    let wide = text::width(lang.text(worm.nick()), 1);
    let stars = if worm.level() > 1 { 4 } else { 0 };
    let (left, top) = (-wide / 2 - 3, -27 - rise(worm));
    Rect::new(
        left as f32,
        top as f32,
        (wide + 5) as f32,
        (11 + stars) as f32,
    )
}

impl Scene {
    /// Подписать норы, где черви дома. Соседние таблички встают лесенкой: `placed` — всё, что уже подписано.
    pub(super) fn draw_worms(
        &self,
        sketch: &mut Canvas,
        mut homes: Vec<(Vec2, &Burrow)>,
        placed: &mut Vec<Rect>,
    ) {
        // Нижние и левые стоят на месте, остальные встают над ними.
        homes.sort_by(|(a, _), (b, _)| b.y.total_cmp(&a.y).then(a.x.total_cmp(&b.x)));
        for (middle, home) in homes {
            let Some(worm) = home.worm.as_ref().filter(|worm| !worm.is_away()) else {
                continue;
            };
            sketch.move_to(middle);
            self.draw_worm_sign(sketch, home, worm);
            let area = plate(worm, self.lang);
            let up = crew::lift(area.moved(middle), placed, HIGHEST);
            let area = area.moved(Vec2::new(0., f64::from(-up)));
            placed.push(area.moved(middle));
            draw_plate(sketch, self.lang, area, home, worm);
        }
        sketch.move_to(Vec2::default());
    }

    /// Спящий сопит, а тот, кому нужна лапа хозяина, ждёт со знаком вопроса.
    fn draw_worm_sign(&self, sketch: &mut Canvas, home: &Burrow, worm: &Worm) {
        let is_hissing = home.hiss > 0.;
        if worm.mood == Mood::Sleeps && !is_hissing {
            let phase = self.world.clock.seconds * 0.5 % 1.;
            let up = (phase * 6.).round() as i32;
            text::write(sketch, (7, -12 - up), "z", DREAM.alpha(1. - phase));
        } else if worm.mood == Mood::Waits && worm.lack != Some(Lack::Nothing) {
            let rise = rise(worm) + if is_hissing { 3 } else { 0 };
            text::write(sketch, (7, -13 - rise), "?", STAR);
        }
    }
}

/// Кличка и «ШШ!» — на языке игрока.
fn draw_plate(sketch: &mut Canvas, lang: Lang, area: Rect, home: &Burrow, worm: &Worm) {
    let (left, top) = (area.x as i32, area.y as i32);
    sketch.rect(area, PLATE.alpha(0.75));
    text::write_in(
        sketch,
        lang,
        (left + 3, top + 2),
        lang.text(worm.nick()),
        INK,
    );
    let level = i32::from(worm.level());
    if level > 1 {
        for k in 0..level {
            let star = Rect::new((4 * k - 2 * level) as f32, (top + 11) as f32, 2., 2.);
            sketch.rect(star, STAR);
        }
    }
    if home.hug > 0. {
        let up = ((1. - home.hug / 1.6) * 8.).round() as i32;
        heart(sketch, top - 9 - up);
    }
    if home.hiss > 0. {
        let words = lang.text("ШШ!");
        let wide = text::width(words, 1);
        let cloud = Rect::new(
            (-wide / 2 - 3) as f32,
            (top - 13) as f32,
            (wide + 5) as f32,
            11.,
        );
        sketch.rect(cloud, CLOUD);
        text::write_in(sketch, lang, (-wide / 2, top - 11), words, HISS);
    }
}

/// Сердечко, `top` — его верхний край.
fn heart(sketch: &mut Canvas, top: i32) {
    let rows = [
        (-3, 0, 2, 1),
        (0, 0, 2, 1),
        (-4, 1, 7, 2),
        (-3, 3, 5, 1),
        (-2, 4, 3, 1),
        (-1, 5, 1, 1),
    ];
    for (x, y, wide, tall) in rows {
        let row = [x, top + y, wide, tall].map(|n| n as f32);
        sketch.rect(Rect::new(row[0], row[1], row[2], row[3]), HEART);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::crew::tests::{at, dent, look, yard},
        screen::Device,
        Action,
    };
    use mur_glitch_core::{
        canvas::Draw,
        catalog::{Item, Machine},
        inventory::Stack,
        world::Work,
    };

    /// Котик у нор. О каждой: сколько клеток вправо, номер клички, рейсы червя и чем он занят.
    fn homes(worms: &[(i32, u8, i64, Mood)]) -> Scene {
        let burrows = worms.iter().map(|worm| (Machine::WormBurrow, worm.0));
        let mut scene = yard(&burrows.collect::<Vec<_>>());
        for &(right, name, trips, mood) in worms {
            let mut worm = Worm::new(name);
            (worm.trips, worm.mood) = (trips, mood);
            home(&mut scene, right).worm = Some(worm);
        }
        scene
    }

    fn home(scene: &mut Scene, right: i32) -> &mut Burrow {
        let i = scene.world.building_at(at(right)).unwrap();
        match &mut scene.world.buildings[i].work {
            Work::Burrow(home) => home,
            _ => panic!("это нора"),
        }
    }

    /// Прямоугольники этого цвета на подписях двора.
    fn rects(scene: &Scene, color: Rgba) -> Vec<Rect> {
        let mut sketch = Canvas::default();
        scene.draw_tags(&mut sketch, scene.frame());
        let rects = sketch.list.iter().filter_map(|draw| match draw {
            Draw::Rect(rect, paint) if *paint == color => Some(*rect),
            _ => None,
        });
        rects.collect()
    }

    fn words(scene: &Scene) -> Vec<String> {
        scene.plate_words().unwrap().0
    }

    #[test]
    fn nicks_stand_in_a_ladder_and_only_over_worms_at_home() {
        let mut scene = homes(&[
            (-2, 14, 0, Mood::Home),
            (0, 15, 20, Mood::Sleeps),
            (2, 12, 60, Mood::Waits),
            (5, 3, 60, Mood::Away),
        ]);
        let plates = rects(&scene, PLATE.alpha(0.75));
        assert_eq!(plates.len(), 3, "кто в рейсе, тот без таблички");
        for (i, plate) in plates.iter().enumerate() {
            let mut others = plates.iter().skip(i + 1);
            assert!(others.all(|other| !other.intersects(*plate)), "{plates:?}");
        }
        let stars = rects(&scene, STAR).into_iter();
        let stars = stars.filter(|star| (star.w, star.h) == (2., 2.));
        assert_eq!(stars.count(), 5, "две звёздочки и три");
        dent(&mut scene, 0);
        let left = rects(&scene, PLATE.alpha(0.75)).len();
        assert_eq!(left, 2, "над помятой норой облачко, а не кличка");
    }

    #[test]
    fn an_empty_burrow_calls_a_worm_and_a_lodger_keeps_his() {
        let empty = "E - нора пуста: приручи или позови червя";
        let mut scene = yard(&[(Machine::WormBurrow, 2)]);
        look(&mut scene, 2, 0.1, &[]);
        assert_eq!(words(&scene), [format!("{empty} · X - забрать")]);
        scene.fit(scene.shape, Device::Touch);
        assert_eq!(words(&scene), [format!("Забрать нору · {empty}")]);
        assert!(scene.takeable().is_some());

        let mut scene = homes(&[(2, 5, 0, Mood::Home)]);
        look(&mut scene, 2, 0.1, &[]);
        for device in [Device::Keys, Device::Touch] {
            scene.fit(scene.shape, device);
            assert_eq!(words(&scene), ["E - погладить: Шуршик · рейсов: 0"]);
            assert!(scene.takeable().is_none(), "червя из дома не выгоняют");
        }
        let mut scene = homes(&[(5, 5, 0, Mood::Home)]);
        look(&mut scene, 5, 0.1, &[]);
        assert_eq!(
            words(&scene),
            ["Мур! Шуршик доволен. Рейсов: 0, до роста: 20."]
        );
    }

    #[test]
    fn a_petted_worm_shows_a_heart_and_hisses_over_his_nick() {
        let mut scene = homes(&[(2, 5, 0, Mood::Home)]);
        look(&mut scene, 2, 0.1, &[]);
        assert!(rects(&scene, HEART).is_empty());
        look(&mut scene, 2, 0.05, &[Action::Use]);
        assert_eq!(rects(&scene, HEART).len(), 6);
        assert!(rects(&scene, CLOUD).is_empty());
        home(&mut scene, 2).hiss = 1.;
        assert_eq!(rects(&scene, CLOUD).len(), 1);
    }

    #[test]
    fn the_feeder_takes_a_treat_from_the_paw() {
        let mut scene = yard(&[(Machine::WormBurrow, 4), (Machine::WormFeeder, 2)]);
        let selected = scene.world.bag.selected;
        scene.world.bag.slots[selected] = Stack::new(Item::APPLE, 3);
        look(&mut scene, 2, 0.1, &[]);
        let ask = "E - положить лакомство в кормушку: 0 из 8";
        assert_eq!(words(&scene), [format!("{ask} · X - забрать")]);
        scene.fit(scene.shape, Device::Touch);
        assert_eq!(words(&scene), [format!("Забрать кормушку · {ask}")]);
        look(&mut scene, 2, 0.05, &[Action::Use]);
        assert_eq!(scene.world.bag.slots[selected].count, 0);
        assert!(words(&scene)[0].contains("3 из 8"));
    }
}
