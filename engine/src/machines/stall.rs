//! Рисунок прилавка (`Stall._draw`): навес, который богатеет со звёздами, продавец за стойкой, очередь с
//! заказами и прогноз на завтра.

use super::{
    plates::{self, PLATE},
    work::{act, figure, APPLE, FISH, FISH_D, GOLD, OAK, OAK_D, OAK_HI, OUTLINE, RED as STRIPE},
    Album, Pen,
};
use crate::{
    canvas::Rect,
    cat::{self, Look, Mood, Outfit, Pose, Stance},
    catalog::{
        balance::{STALL_GREEN, STALL_LEAVE},
        Item, Rgba,
    },
    hero,
    math::{round, Vec2},
    terrain::Biome,
    worker::{self, Act, Worker},
    world::{
        work::{self, Duty, Guest, Job, Stall, Step, Workplace, STARS},
        GameWorld,
    },
};
use alloc::format;

const CLOTH: Rgba = Rgba::opaque(0xF4EAD8);
const STAR_OFF: Rgba = Rgba {
    a: 0.85,
    ..Rgba::rgb(0.16, 0.13, 0.17)
};
const HEART: Rgba = Rgba::opaque(0xFF6A8A);
const GREEN: Rgba = Rgba::opaque(0x5CC870);
const YELLOW: Rgba = Rgba::opaque(0xF2C84A);
const LATE: Rgba = Rgba::opaque(0xE8704A);
const DOTS: Rgba = Rgba {
    a: 0.95,
    ..Rgba::rgb(0.78, 0.78, 0.84)
};
/// Свёрток, о котором ничего не известно.
const PARCEL: Rgba = Rgba::opaque(0xD8A66C);
/// Заказ сдвинут от прилавка: звёзды и серию он не закроет. В тесной очереди каждый второй выше.
const ASIDE: f64 = 8.;
const LIFT: f64 = 22.;
/// Рост котика вместе с ушками.
const TALL: f64 = 31.;
/// Быстро ли котик перебирает лапками.
const PACE: f64 = 12.;

/// Вид покупателя: шёрстка, голова, одёжка и что за спиной — от номера. Одёжка — ещё и по краю, как у
/// жителей (`Farm.look_of`).
fn look(who: u8, biome: Biome) -> Look {
    const COATS: [u16; 16] = [2, 4, 6, 7, 8, 9, 10, 11, 13, 14, 0, 3, 5, 12, 2, 8];
    const WEAR: [u16; 8] = [1, 2, 0, 2, 1, 3, 2, 0];
    const PACKS: [u16; 4] = [3, 1, 3, 0];
    let k = usize::from(who) % COATS.len();
    let wear = match biome {
        Biome::Snow => 0,
        Biome::Mushroom => 4,
        _ => WEAR[k % 8],
    };
    Look(COATS[k] | (4 + k as u16 % 4) << 4 | wear << 8 | PACKS[k % 4] << 12)
}

impl Pen<'_> {
    /// Прилавок, за ним продавец, сбоку очередь.
    pub(super) fn shop(&mut self, world: &GameWorld, album: &Album, i: usize, place: &Workplace) {
        let Job::Stall(stall) = &place.job else {
            return;
        };
        let works = place.duty == Duty::Works;
        let parcel = |item| world.catalog.item(item).color;
        let seller = figure(place).map(|cat| Worker {
            act: if works { Act::Stands } else { act(place) },
            cargo: works.then(|| stall.parcel().map_or(PARCEL, parcel)),
            ..cat
        });
        self.worker(world, i, place.feet(), seller);
        let stars = work::stars(stall.hearts);
        self.stall(stars as u8, world.clock.is_night(), false);
        if let Some((area, words)) = flag(place, stall) {
            self.canvas.rect(area, PLATE);
            plates::write(self.canvas, (area.x + 2., area.y + 2.), words, GOLD);
        }
        let is_seen = self.guests(world, album, stall);
        if !is_seen && !stall.forecast.is_empty() {
            self.forecast(album, &stall.forecast, board(stall));
        }
    }

    /// Очередь. Возвращает, видно ли хоть кого-то.
    fn guests(&mut self, world: &GameWorld, album: &Album, stall: &Stall) -> bool {
        let mut is_seen = false;
        let mut rank = 0;
        for (guest, spot) in stall.guests() {
            let turn = rank;
            rank += usize::from(guest.is_queued());
            if spot.is_shown {
                let is_high = stall.is_tight() && turn % 2 == 1;
                let lift = if is_high { LIFT } else { 0. };
                self.guest(world, album, stall.side, guest, spot.at, lift);
                is_seen = true;
                continue;
            }
            // За краем дорожки котика не видно: там дымок, а заказ того, кто ждёт, — выше остальных.
            if spot.is_smoke {
                worker::smoke(self.canvas, spot.edge, self.time);
                is_seen = true;
            }
            if guest.step == Step::Waits {
                self.order(album, stall.side, guest, spot.edge, LIFT * turn as f64);
                is_seen = true;
            }
        }
        is_seen
    }

    /// Покупатель лицом к прилавку, а над ним заказ. Уходит он с рыбкой и сердечком или ни с чем.
    fn guest(
        &mut self,
        world: &GameWorld,
        album: &Album,
        side: i32,
        guest: &Guest,
        at: Vec2,
        lift: f64,
    ) {
        let leaves = !guest.is_queued();
        let walks = leaves || guest.step == Step::Comes;
        let breath = self.time + f64::from(guest.who);
        let pose = Pose {
            facing: if leaves { side } else { -side },
            walk: if walks { self.time * PACE } else { 0. },
            breath,
            speed: if walks { 1. } else { 0. },
            air: false,
            work: false,
            crouch: false,
            stance: Stance::Free,
        };
        let biome = world.land.biome;
        let middle = at.offset(0., hero::SIZE.y() * -0.5).rounded();
        self.canvas.aside(middle, |canvas| {
            worker::shadow(canvas);
            let outfit = Outfit::of(biome);
            cat::draw(
                canvas,
                look(guest.who, biome),
                &pose,
                &Mood::default(),
                &outfit,
            );
        });
        if !leaves {
            return self.order(album, side, guest, at, lift);
        }
        let x = at.x();
        let y = f64::from(round(at.y() - TALL - (STALL_LEAVE - guest.timer) * 5.));
        if guest.step == Step::Upset {
            for k in 0..3 {
                self.rect(x - 5. + f64::from(k) * 4., y - 2., 2., 2., DOTS);
            }
            return;
        }
        let words = format!("+{}", guest.paid);
        let wide = f64::from(plates::width(&words));
        let left = f64::from(round(x - (wide + 11.) * 0.5));
        self.rect(left - 2., y - 12., wide + 15., 14., PLATE);
        plates::write(self.canvas, (left as f32, (y - 10.) as f32), &words, GOLD);
        self.rect(left + wide + 3., y - 7., 5., 4., FISH);
        self.rect(left + wide + 8., y - 9., 2., 8., FISH_D);
        if guest.step == Step::Pleased {
            let (x, y) = (x - 3., y - 20.);
            self.rect(x, y, 2., 2., HEART);
            self.rect(x + 4., y, 2., 2., HEART);
            self.rect(x, y + 2., 6., 1., HEART);
            self.rect(x + 1., y + 3., 4., 1., HEART);
            self.rect(x + 2., y + 4., 2., 1., HEART);
        }
    }

    /// Облачко над лапками в точке `at`: что просят и сколько, над ним — терпение.
    fn order(&mut self, album: &Album, side: i32, guest: &Guest, at: Vec2, lift: f64) {
        let words = format!("{}", guest.ware.count);
        let wide = 21. + f64::from(plates::width(&words));
        let left = f64::from(round(at.x() + f64::from(side) * ASIDE - wide * 0.5));
        let top = f64::from(round(at.y() - TALL - 20. - lift));
        self.rect(left - 1., top - 1., wide + 2., 20., OUTLINE);
        self.rect(left, top, wide, 18., CLOTH);
        self.rect(at.x() - 1., top + 19., 3., 1., OUTLINE);
        self.rect(at.x(), top + 20., 1., 1. + lift, OUTLINE);
        self.icon(album, guest.ware.item, left + 1., top + 1.);
        let (x, y) = ((left + 18.) as f32, (top + 4.) as f32);
        plates::write(self.canvas, (x, y), &words, OUTLINE);
        let share = guest.share();
        let color = match share {
            _ if share > STALL_GREEN => GREEN,
            _ if share > 0.2 => YELLOW,
            _ => LATE,
        };
        self.rect(left - 1., top - 5., wide + 2., 4., OUTLINE);
        let bar = f64::from(round(wide * share)).max(1.);
        self.rect(left, top - 4., bar, 2., color);
    }

    /// Что спросят завтра: до трёх значков, слева восходит солнце.
    fn forecast(&mut self, album: &Album, items: &[Item], area: Rect) {
        self.canvas.rect(area.grow(1.), OUTLINE);
        self.canvas.rect(area, CLOTH);
        let (left, top) = (f64::from(area.x), f64::from(area.y));
        let (x, y) = (left + 2., top + 6.);
        for [dx, dy, w, h] in [
            [4., 0., 1., 1.],
            [1., 1., 1., 1.],
            [7., 1., 1., 1.],
            [3., 2., 3., 1.],
            [2., 3., 5., 2.],
            [0., 4., 1., 1.],
            [8., 4., 1., 1.],
        ] {
            self.rect(x + dx, y + dy, w, h, GOLD);
        }
        self.rect(x, y + 6., 9., 1., OAK_D);
        self.rect(left + 12., top + 2., 1., 16., CLOTH.darkened(0.2));
        for (k, &item) in items.iter().enumerate() {
            self.icon(album, item, left + 15. + k as f64 * 18., top + 2.);
        }
    }

    fn icon(&mut self, album: &Album, item: Item, x: f64, y: f64) {
        let place = Rect::new(x as f32, y as f32, 16., 16.);
        let whole = Rect::new(0., 0., 16., 16.);
        self.canvas
            .region(album.icon(item), place, whole, Rgba::WHITE);
    }

    /// Стойка с товаром и навес. Со звёздами он красивее: полоски, вывеска с рыбкой, фонарики, золотая
    /// кайма.
    pub fn stall(&mut self, stars: u8, night: bool, icon: bool) {
        self.parts(&[
            (OAK_D, [-7, -6, 1, 7]),
            (OAK_D, [6, -6, 1, 7]),
            (OAK_D, [-8, 1, 16, 7]),
            (OAK, [-7, 2, 14, 5]),
            (OAK_D, [-3, 2, 1, 5]),
            (OAK_D, [1, 2, 1, 5]),
            (OAK_D, [5, 2, 1, 5]),
            (OAK_HI, [-8, 0, 16, 2]),
            (APPLE, [-5, -2, 2, 2]),
            (FISH, [-1, -2, 3, 2]),
            (FISH_D, [2, -3, 1, 3]),
            (GOLD, [4, -3, 2, 3]),
            (CLOTH, [-8, -8, 16, 3]),
            (CLOTH.darkened(0.18), [-8, -6, 16, 1]),
        ]);
        if stars >= 2 {
            for x in [-8, -4, 0, 4] {
                self.parts(&[
                    (STRIPE, [x, -8, 2, 3]),
                    (STRIPE.darkened(0.2), [x, -5, 2, 1]),
                ]);
            }
        }
        if stars >= 5 {
            self.part([-8, -8, 16, 1], GOLD);
        }
        if icon {
            return;
        }
        if stars >= 3 {
            self.parts(&[
                (OAK_D, [-5, -14, 10, 6]),
                (if stars >= 5 { GOLD } else { OAK_HI }, [-4, -13, 8, 4]),
                (FISH, [-2, -12, 3, 2]),
                (FISH_D, [1, -13, 1, 4]),
            ]);
        }
        if stars >= 4 {
            let glow = if night { 1.0 } else { 0.75 };
            for (x, light) in [(-5, GOLD), (-1, HEART), (3, FISH)] {
                self.part([x, -5, 2, 2], light.alpha(glow));
            }
        }
        let y = stars_top(stars.into()) as i8;
        for k in 0..STARS as i8 {
            let color = if k < stars as i8 { GOLD } else { STAR_OFF };
            let x = -14 + k * 6;
            self.parts(&[
                (color, [x + 2, y, 1, 1]),
                (color, [x + 1, y + 1, 3, 1]),
                (color, [x, y + 2, 5, 1]),
                (color, [x + 1, y + 3, 3, 1]),
                (color, [x + 1, y + 4, 1, 1]),
                (color, [x + 3, y + 4, 1, 1]),
            ]);
        }
    }
}

/// Верх звёзд: над навесом, а с вывеской — над ней.
fn stars_top(stars: usize) -> f64 {
    if stars >= 3 {
        -21.
    } else {
        -15.
    }
}

/// Флажок серии над звёздами: во сколько раз больше платят. С продавцом — не больше, чем в полтора.
fn flag(place: &Workplace, stall: &Stall) -> Option<(Rect, &'static str)> {
    let on_duty = matches!(place.duty, Duty::Idle | Duty::Works | Duty::Comes);
    let has_seller = place.worker.is_some() && on_duty;
    let words = match work::halves(stall.streak, has_seller) {
        4 => "×2",
        3 => "×1,5",
        _ => return None,
    };
    let wide = plates::width(words);
    let top = stars_top(work::stars(stall.hearts)) as f32 - 16.;
    Some((Rect::new(-wide * 0.5 - 2., top, wide + 4., 14.), words))
}

/// Табличка прогноза над звёздами и флажком.
fn board(stall: &Stall) -> Rect {
    let wide = stall.forecast.len() as f32 * 18. + 15.;
    let flag = f64::from(work::halves(stall.streak, false) > 2);
    let top = stars_top(work::stars(stall.hearts)) - 23. - 16. * flag;
    let left = -round(f64::from(wide) * 0.5) as f32;
    Rect::new(left, top as f32, wide, 20.)
}

/// Что висит над прилавком: звёзды, флажок и прогноз. Табличка продавца и клавиша E встают выше.
pub fn stall_signs(place: &Workplace) -> impl Iterator<Item = Rect> {
    let stall = match &place.job {
        Job::Stall(stall) => Some(stall),
        _ => None,
    };
    let signs = stall.map(|stall| {
        let top = stars_top(work::stars(stall.hearts)) as f32;
        let shows = stall.queue.is_empty() && !stall.forecast.is_empty();
        let board = shows.then(|| board(stall).grow(1.));
        let flag = flag(place, stall).map(|(area, _)| area);
        [Some(Rect::new(-14., top, 29., 5.)), flag, board]
    });
    signs.into_iter().flatten().flatten()
}
