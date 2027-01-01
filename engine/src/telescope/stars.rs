//! Звёзды вокруг Мурры в линзе: та, что стучит и ждёт имени, и звёзды-друзья. А пока линза смотрит на звезду, Мурра —
//! клубочек внизу слева. Любую можно тронуть пальцем и мышью. В Godot к звёздам не летали, и этот рисунок свой.

use super::{
    ears, fly_over, frame, nearest_land, newborn_at, ring, spark, Beacon, Globe, Lens, View, STAR,
};
use crate::{
    canvas::Canvas,
    math::{sin, Vec2},
    terrain::Biome,
};
use core::f64::consts::PI;

/// Сколько звёзд помещается вокруг Мурры.
pub const SEATS: usize = 8;
/// Где они стоят, в градусах: между ушками, справа, а последние — слева. Снизу лежит хвост, а левее всего горит круг
/// Первой семёрки.
const PLACES: [f64; SEATS] = [-78.0, -98.0, -36.0, -20.0, -4.0, 12.0, -146.0, -163.0];
/// На сколько радиусов линзы отодвинуты звёзды.
const AWAY: f64 = 0.87;
/// Где Мурра, пока смотрят на звезду, и какой у неё радиус.
const CLEW: Vec2 = Vec2 { x: -0.6, y: 0.6 };
pub(super) const CLEW_SIZE: f64 = 0.11;
/// Палец может промахнуться мимо звезды на столько.
const THUMB: f64 = 21.0;

/// Звезда вдалеке.
#[derive(Clone, Copy, Debug)]
pub struct Speck {
    pub star: Beacon,
    /// На неё сейчас смотрят.
    pub is_chosen: bool,
    /// К ней полетит котолёт.
    pub is_target: bool,
}

/// Что в линзе под пальцем.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Near {
    Land(Biome),
    /// Новый мир котёнка, если туда есть дорога.
    Cradle,
    /// Звезда вдалеке: номер её места.
    Star(usize),
    /// Та, на которую смотрят.
    Close,
    /// Мурра издалека.
    Murra,
    /// Её ушко: левое — ноль, правое — один.
    Ear(usize),
}

fn seat(lens: Lens, i: usize) -> Vec2 {
    lens.center + Vec2::from_angle(PLACES[i] / 180.0 * PI) * (AWAY * lens.radius)
}

pub(super) fn clew(lens: Lens) -> Vec2 {
    (lens.center + CLEW * lens.radius).rounded()
}

/// До чего палец ближе. Пока линза смотрит на звезду, краёв под ним нет.
pub fn near(lens: Lens, view: &View, at: Vec2) -> Option<Near> {
    let away = |place: Vec2, reach: f64| place.distance_to(at) / reach;
    let seats = view.specks.iter().enumerate();
    let stars = seats.filter(|(_, speck)| speck.is_some());
    let stars = stars.map(|(i, _)| (Near::Star(i), away(seat(lens, i), THUMB)));
    let under = if view.star.is_some() {
        let close = (Near::Close, away(lens.center, STAR * lens.radius));
        [Some(close), Some((Near::Murra, away(clew(lens), THUMB)))]
    } else {
        let (land, away) = nearest_land(lens, view, at);
        let ear = ears::nearest(lens, view, at).map(|(ear, away)| (Near::Ear(ear), away));
        [Some((Near::Land(land), away)), ear]
    };
    let cradle = view
        .cradle
        .map(|_| (Near::Cradle, away(newborn_at(lens), THUMB)));
    let all = stars.chain(under.into_iter().flatten()).chain(cradle);
    let nearest = all.min_by(|(_, a), (_, b)| a.total_cmp(b));
    nearest
        .filter(|&(_, away)| away < 1.0)
        .map(|(near, _)| near)
}

/// Звёзды. Та, что ждёт имени, вспыхивает вместе со своим стуком.
pub(super) fn draw(canvas: &mut Canvas, lens: Lens, view: &View) {
    for (i, speck) in view.specks.iter().enumerate() {
        let Some(Speck {
            star, is_chosen, ..
        }) = speck
        else {
            continue;
        };
        let (at, tone) = (seat(lens, i).rounded(), star.tone());
        let beat = if view.is_calm {
            0.5
        } else {
            0.5 + 0.5 * sin(view.time * 1.6 + i as f64 * 2.1)
        };
        let glow = star.light;
        for (radius, alpha) in [(9.5, 0.10), (6.5, 0.16), (4.0, 0.22)] {
            let halo = tone.alpha(alpha + 0.12 * glow);
            canvas.disk(at, radius + beat + 0.6 * radius * glow, halo);
        }
        spark(canvas, at, tone, 4.4 + 0.9 * beat + 2.6 * glow);
        if *is_chosen {
            frame(canvas, at, 12.0);
        }
    }
}

/// Котолёт летит к звезде: кольцо вокруг неё и он сам на пути от своего края.
pub(super) fn course(canvas: &mut Canvas, lens: Lens, globe: Globe, view: &View) {
    let is_target = |speck: &Option<Speck>| speck.is_some_and(|speck| speck.is_target);
    let Some(i) = view.specks.iter().position(is_target) else {
        return;
    };
    let at = seat(lens, i).rounded();
    ring(canvas, at, 9.0, view.time);
    if let Some(here) = view.here.filter(|_| view.star.is_none()) {
        fly_over(canvas, globe, (globe.land(here as usize), at), view.time);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        globe::ear_at,
        telescope::{in_choir, land_near, Choir, News},
    };

    /// Линзы окна на телефоне и на компьютере.
    const LENSES: [Lens; 2] = [
        Lens {
            center: Vec2 { x: 140.0, y: 180.0 },
            radius: 128.0,
        },
        Lens {
            center: Vec2 { x: 176.0, y: 180.0 },
            radius: 142.0,
        },
    ];

    fn night(star: Option<Beacon>, seats: usize) -> View {
        let speck = Speck {
            star: Beacon {
                color: 2,
                light: 0.0,
            },
            is_chosen: false,
            is_target: false,
        };
        View {
            time: 0.0,
            is_night: true,
            here: Some(Biome::Meadow),
            target: None,
            chosen: star.is_none().then_some(Biome::Meadow),
            star,
            specks: core::array::from_fn(|i| (i < seats).then_some(speck)),
            visited: [true; 8],
            known: [true; 8],
            open: [true; 8],
            news: News::default(),
            choir: Choir::default(),
            cradle: None,
            is_calm: false,
            shot: None,
            flick: None,
        }
    }

    /// Вокруг Мурры полно звёзд, и каждую находит палец. До середин краёв они не достают, друг друга и круга семерых
    /// не закрывают и за край линзы не вылезают.
    #[test]
    fn every_star_has_a_place_of_its_own() {
        for lens in LENSES {
            let view = night(None, SEATS);
            for i in 0..SEATS {
                let at = seat(lens, i);
                assert_eq!(near(lens, &view, at), Some(Near::Star(i)));
                assert!(at.distance_to(lens.center) + 12.0 < lens.radius);
                assert_eq!(land_near(lens, &view, at), None, "место {i} — на Мурре");
                assert!(!in_choir(lens, at));
                let others = (0..SEATS).filter(|&other| other != i);
                let gap = others.map(|other| seat(lens, other).distance_to(at));
                assert!(gap.fold(f64::INFINITY, f64::min) > 30.0);
            }
            let globe = Globe::new(lens, view.time, view.news);
            for (i, land) in Biome::ALL.into_iter().enumerate() {
                assert_eq!(near(lens, &view, globe.land(i)), Some(Near::Land(land)));
            }
            // Пустое место звезды молчит.
            let view = night(None, 1);
            assert_eq!(near(lens, &view, seat(lens, 5)), None);
        }
    }

    /// Письма прочитаны, и у Мурры видны ушки: палец находит оба, а звёзды и края рядом остаются на своих местах.
    #[test]
    fn a_finger_finds_her_ears() {
        for lens in LENSES {
            let mut view = night(None, SEATS);
            let ears = |view: &View| {
                let globe = Globe::new(lens, view.time, view.news);
                [0, 1].map(|ear| near(lens, view, globe.center + ear_at(ear) * globe.radius))
            };
            assert!(ears(&view)
                .iter()
                .all(|under| !matches!(under, Some(Near::Ear(_)))));
            view.news.is_cat = true;
            assert_eq!(ears(&view), [Some(Near::Ear(0)), Some(Near::Ear(1))]);
            for i in 0..SEATS {
                assert_eq!(near(lens, &view, seat(lens, i)), Some(Near::Star(i)));
            }
            let globe = Globe::new(lens, view.time, view.news);
            for (i, land) in Biome::ALL.into_iter().enumerate() {
                assert_eq!(near(lens, &view, globe.land(i)), Some(Near::Land(land)));
            }
            // Смотрят на звезду — и ушек под пальцем нет.
            let star = Beacon {
                color: 2,
                light: 0.0,
            };
            view.star = Some(star);
            assert!(ears(&view)
                .iter()
                .all(|under| !matches!(under, Some(Near::Ear(_)))));
        }
    }

    /// Смотрят на звезду — краёв под пальцем нет, а клубочек Мурры ведёт обратно.
    #[test]
    fn a_star_close_by_hides_the_lands() {
        let star = Beacon {
            color: 0,
            light: 0.0,
        };
        for lens in LENSES {
            let view = night(Some(star), 1);
            assert_eq!(near(lens, &view, lens.center), Some(Near::Close));
            assert_eq!(near(lens, &view, clew(lens)), Some(Near::Murra));
            assert!(!in_choir(lens, clew(lens)));
            assert_eq!(near(lens, &view, seat(lens, 0)), Some(Near::Star(0)));
        }
    }
}
