//! Короткие реакции котика на то, что случилось: шёрстка дыбом от импульса, звёздочки от удара,
//! капли после купания, ноты у пианино и сердечко за рыбку. А когда ничего не случилось, он моргает
//! (scripts/core/cat_reactions.gd, cat_static.gd и cat_mood.gd). Отсчёт идёт на экране: на правила игры
//! он не влияет, и в сохранении его нет.
//!
//! Остальное придумано уже здесь. По шортсам «Робототехника с котиками»: к вещи, которую котик трогает,
//! тянется лапка, от удачи он подскакивает и машет обеими, а испугался — хватается за щёки. По просьбе
//! игрока: упал с высоты или врезался с разгона — звёздочки кружат вокруг головы, и глаза за ними.
//! И значки над головой не гаснут ночью.

use crate::{
    canvas::{Canvas, Rect},
    cat::{self, Gesture, Look, Pose, EYE, HURT, OUTLINE, PINK},
    catalog::Rgba,
    hero::{Feats, Hero, Landing},
    math::{cos, floor, round, sin, Vec2},
};
use core::f64::consts::{PI, TAU};

/// Сколько секунд длится каждая.
const CHARGE: f64 = 0.88;
const DIZZY: f64 = 0.84;
const WET: f64 = 1.30;
const MUSIC: f64 = 0.93;
const JOY: f64 = 1.05;
const REACH: f64 = 0.26;
const CHEER: f64 = 1.08;
const GASP: f64 = 0.72;
/// Голова кружится хотя бы столько, за каждую единицу урона — ещё чуть-чуть, но не дольше второго числа. А от
/// высоты, когда упал на мягкое, — недолго.
const WHIRL: (f64, f64) = (1.6, 3.);
const PER_HURT: f64 = 0.016;
const LIGHT: f64 = 1.2;
/// Сколько звёздочек кружит и сколько кругов в секунду делает каждая.
const RING: u8 = 4;
const TURNS: f64 = 0.85;
/// Середина их круга над верхом головы, его ширина и высота, а раскрывается он за столько секунд.
const RING_UP: f64 = 7.;
const RING_SIZE: Vec2 = Vec2 { x: 13., y: 3.5 };
const OPENS: f64 = 0.2;
/// Сперва котик жмурится от удара, а потом глаза бегут по кругу: столько шагов в секунду.
const WINCES: f64 = 0.35;
const EYES_RUN: f64 = 13.;
/// Один подскок от радости и вздрог от испуга.
const BOUNCE: f64 = 0.36;
const START: f64 = 0.2;
/// Лапка вытягивается и прячется за столько секунд. Короче её не видно, а дальше она не достаёт.
const STRETCH: f64 = 0.06;
const TUCK: f64 = 0.08;
const ARM: (f64, f64) = (6., 10.);
/// Кто пробыл в воде меньше, выходит сухим.
const SOAKS: f64 = 0.15;
/// Без повода котик моргает раз в столько секунд, и вот на сколько.
const BLINKS: f64 = 3.4;
const BLINK: f64 = 0.11;

pub(crate) const GOLD: Rgba = Rgba::opaque(0xFFE45C);
const ICE: Rgba = Rgba::opaque(0x87DFFF);
const LOVE: Rgba = Rgba::opaque(0xFF8597);
const SPECK: Rgba = Rgba::opaque(0xFFE7A0);
const DROP: Rgba = Rgba::opaque(0x5099D2);
const DROP_HI: Rgba = Rgba::opaque(0xC8F0FF);
const ALARM: Rgba = Rgba::opaque(0xFF7A5C);

pub(crate) const STAR: [&str; 5] = ["...#...", "..###..", "#######", ".#####.", ".##.##."];
const NOTE: [&str; 6] = ["..###", "..#.#", "..#..", ".##..", "###..", ".#..."];
const HEART: [&str; 6] = [
    ".##.##.", "#######", "#######", ".#####.", "..###..", "...#...",
];
const STARLET: [&str; 4] = ["..#..", "#####", ".###.", ".#.#."];
const SPARK: [&str; 3] = [".#.", "###", ".#."];
const BANG: [&str; 7] = ["##", "##", "##", "##", "..", "##", "##"];

/// Корень прядки и куда она торчит, лицом вправо. Первые [`CHEEKS`] растут от верха головы,
/// остальные от верха тела. Макушка свободна для ушек и шапок.
const TUFTS: [[f32; 4]; 8] = [
    [-7., 3., -1., -1.],
    [6., 3., 1., -1.],
    [-7., 7., -1., 0.],
    [7., 7., 1., 0.],
    [-9., 2., -1., 0.],
    [-8., 4., -1., 1.],
    [-4., 8., -1., 1.],
    [3., 8., 1., 1.],
];
const CHEEKS: usize = 4;

/// Восемь мест зрачка по краю белка: доли его ширины и высоты.
const ORBIT: [(f64, f64); 8] = [
    (0., 0.),
    (0.5, 0.),
    (1., 0.),
    (1., 0.5),
    (1., 1.),
    (0.5, 1.),
    (0., 1.),
    (0., 0.5),
];

/// Что у котика на мордочке.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Face {
    Blink,
    Happy,
    /// Глаза круглые, рот приоткрыт.
    Wow,
    /// Зажмурился от удара.
    Squint,
    Shine,
    Sing,
    /// Голова кружится: зрачки бегут по кругу. Число — на котором они из восьми мест.
    Dizzy(u8),
}

/// Сколько секунд ещё длится каждая реакция и сколько котик уже в воде.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Reactions {
    charge: f64,
    stars: f64,
    wet: f64,
    music: f64,
    joy: f64,
    bath: f64,
    paw: f64,
    cheer: f64,
    fright: f64,
    /// Сколько ещё кружится голова и сколько уже.
    whirl: f64,
    spun: f64,
    /// Игрок просил поменьше глитча: звёздочки над головой стоят, а прочих реакций нет.
    calm: bool,
    /// Где от середины тела то, к чему тянется лапка.
    way: Vec2,
    stands: bool,
}

impl Reactions {
    /// Зовём после каждого шага героя. `swims` — вокруг него вода, `calm` — игрок просил поменьше
    /// глитча. Спящему и зверю из котла реагировать нечем.
    pub fn step(&mut self, hero: &Hero, swims: bool, calm: bool, dt: f64) {
        if hero.is_dead() || hero.nap.is_some() || hero.is_transformed() {
            *self = Self::default();
            return;
        }
        let feats = &hero.feats;
        self.whirl = whirl(feats).unwrap_or(self.whirl);
        self.whirl = (self.whirl - dt).max(0.);
        self.spun = if self.whirl > 0. { self.spun + dt } else { 0. };
        self.calm = calm;
        if calm {
            *self = Self {
                whirl: self.whirl,
                spun: self.spun,
                calm,
                ..Self::default()
            };
            return;
        }
        if feats.pulsed {
            self.charge = CHARGE;
        }
        if feats.struck {
            self.stars = DIZZY;
        }
        if feats.sang {
            (self.music, self.joy) = (MUSIC, 0.);
        }
        if feats.fished {
            (self.music, self.joy) = (0., JOY);
        }
        if let Some(way) = feats.reached {
            // Лапка, которая уже вытянута, вытянутой и остаётся: стену ставят блок за блоком.
            let is_out = self.paw > 0.;
            self.paw = if is_out { REACH - STRETCH } else { REACH };
            self.way = way;
        }
        if feats.cheered {
            self.cheer = CHEER;
        }
        if feats.startled {
            self.fright = GASP;
        }
        self.stands = hero.on_ground;
        for left in [
            &mut self.charge,
            &mut self.stars,
            &mut self.music,
            &mut self.joy,
            &mut self.wet,
            &mut self.paw,
            &mut self.cheer,
            &mut self.fright,
        ] {
            *left = (*left - dt).max(0.);
        }
        if swims {
            self.bath += dt;
            self.wet = 0.;
        } else {
            if self.bath >= SOAKS {
                self.wet = WET;
            }
            self.bath = 0.;
        }
    }

    /// Кружится ли голова: упал с высоты или врезался с разгона.
    pub fn is_dizzy(&self) -> bool {
        self.whirl > 0.
    }

    fn face(&self) -> Option<Face> {
        let winces = self.is_dizzy() && (self.calm || self.spun < WINCES);
        Some(if self.stars > 0. || winces {
            Face::Squint
        } else if self.is_dizzy() {
            Face::Dizzy(floor(self.spun * EYES_RUN) as u8 % 8)
        } else if self.charge > 0.28 || self.fright > 0. {
            Face::Wow
        } else if self.cheer > 0.35 {
            Face::Shine
        } else if self.cheer > 0. {
            Face::Happy
        } else if self.music > 0.54 {
            Face::Sing
        } else if self.music > 0. {
            Face::Happy
        } else if self.joy > 0.5 {
            Face::Shine
        } else if self.joy > 0. {
            Face::Happy
        } else if self.wet > WET - 0.29 {
            Face::Blink
        } else {
            return None;
        })
    }

    /// Подскок от радости, от нуля до единицы.
    fn bounce(&self) -> f64 {
        sin(PI * (CHEER - self.cheer) / BOUNCE).abs()
    }

    /// Вздрог от испуга, от нуля до единицы.
    fn jolt(&self) -> f64 {
        sin(PI * ((GASP - self.fright) / START).min(1.))
    }

    /// На сколько точек он сейчас подскочил. В воздухе и в воде не от чего оттолкнуться.
    pub(crate) fn hop(&self) -> f64 {
        let height = if !self.stands {
            0.
        } else if self.fright > 0. {
            4. * self.jolt()
        } else if self.cheer > 0. {
            3. * self.bounce()
        } else {
            0.
        };
        round(height).into()
    }

    /// Чем заняты лапки в этой позе.
    pub(crate) fn gesture(&self, pose: &Pose) -> Gesture {
        if self.fright > 0. {
            Gesture::Gasp
        } else if self.cheer > 0. {
            Gesture::Cheer(if self.bounce() > 0.5 { 1. } else { 0. })
        } else if self.paw > 0. {
            self.reach(pose)
        } else {
            Gesture::None
        }
    }

    fn reach(&self, pose: &Pose) -> Gesture {
        let (_, body) = cat::tops(pose);
        let thing = Vec2::new(self.way.x() * f64::from(pose.facing), self.way.y());
        let is_behind = thing.x() < -6.;
        let shoulder = if is_behind { -5. } else { 4. };
        let from = Vec2::new(shoulder, f64::from(body) + 2.);
        let mut aim = thing - from;
        // Круто вверх лапка закрыла бы мордочку.
        let least = (aim.y() * -1.2).max(1.);
        let across = if is_behind {
            aim.x().min(-least)
        } else {
            aim.x().max(least)
        };
        aim = Vec2::new(across, aim.y());
        let grown = ((REACH - self.paw) / STRETCH).min(self.paw / TUCK);
        let long = aim.length().clamp(ARM.0, ARM.1) * grown.clamp(0., 1.);
        let to = (from + aim.normalized() * long).rounded();
        Gesture::Reach { from, to }
    }

    /// Насколько шёрстка дыбом, от нуля до единицы.
    fn puff(&self) -> f64 {
        let share = (self.charge / 0.64).clamp(0., 1.);
        share * share * (3. - 2. * share)
    }

    /// Звёздочки вокруг головы. Ближние кружат перед ушками, дальние — за ними, и они мельче.
    fn draw_ring(&self, canvas: &mut Canvas, pose: &Pose, is_near: bool) {
        if !self.is_dizzy() {
            return;
        }
        let (head, _) = cat::tops(pose);
        let middle = Vec2::new(0., f64::from(head) - RING_UP);
        let (turned, open) = if self.calm {
            (0., 1.)
        } else {
            (self.spun * TURNS, (self.spun / OPENS).min(1.))
        };
        for i in 0..RING {
            let turn = TAU * (turned + f64::from(i) / f64::from(RING));
            let depth = sin(turn);
            if (depth >= 0.) != is_near {
                continue;
            }
            let (star, color) = match depth {
                0.4.. => (&STAR[..], GOLD),
                -0.4.. => (&STARLET[..], GOLD),
                _ => (&SPARK[..], GOLD.darkened(0.2)),
            };
            let across = cos(turn) * RING_SIZE.x();
            let at = middle + Vec2::new(across, depth * RING_SIZE.y()) * open;
            draw_sign(canvas, star, at, color, self.whirl * 4.);
        }
    }

    /// Прядки и дальние звёздочки за котиком. Рисуем до него.
    pub(crate) fn draw_behind(&self, canvas: &mut Canvas, look: Look, pose: &Pose) {
        self.draw_ring(canvas, pose, false);
        let puff = self.puff();
        if puff < 0.375 {
            return;
        }
        let tops = cat::tops(pose);
        let left = pose.facing < 0;
        let tick = floor((CHARGE - self.charge) * 12.);
        for (i, [x, y, dx, dy]) in (0..).zip(TUFTS) {
            // На каждом такте чуть длиннее только часть прядок.
            let long = if (tick + i * 3) % 5 < 2 { 4. } else { 3. };
            let length = round(puff * long) as f32;
            if length < 2. {
                continue;
            }
            let (x, dx) = if left { (-x - 1., -dx) } else { (x, dx) };
            let y = y + top_of(tops, i as usize);
            // Две ступеньки с общим контуром и острым кончиком.
            let from = if dx > 0. { x } else { x - length + 2. };
            let root = Rect::new(from, y, length - 1., 2.);
            let tip = Rect::new(x + dx * (length - 1.), y + dy, 1., 1.);
            canvas.rect(root.grow(1.), OUTLINE);
            canvas.rect(tip.grow(1.), OUTLINE);
            canvas.rect(root, look.fur());
            canvas.rect(tip, look.fur());
        }
    }

    /// Мордочка, капли и искры поверх котика. `hurt` — его краснота после ушиба, `masked` — он в
    /// респираторе, и видны одни глаза.
    pub(crate) fn draw_front(
        &self,
        canvas: &mut Canvas,
        look: Look,
        pose: &Pose,
        (hurt, masked): (f64, bool),
    ) {
        // У каждого котика моргание начинается в свой миг.
        let shift = 0.33 * f64::from(look.0 % 9);
        let blinks = (pose.breath + shift) % BLINKS < BLINK && pose.breath > 0.2;
        if let Some(face) = self.face().or(blinks.then_some(Face::Blink)) {
            let fur = look.fur().lerp(HURT, hurt * 0.6);
            draw_face(canvas, face, pose, fur, masked);
        }
        if self.wet > 0. {
            draw_drops(canvas, f64::from(pose.facing), WET - self.wet);
        }
        if self.charge > 0. {
            self.draw_crackle(canvas, pose);
        }
    }

    /// Значки вокруг котика, поверх всего. Лазутчик крадётся в темноте, поэтому «!» светится.
    pub(crate) fn draw_signs(&self, canvas: &mut Canvas, pose: &Pose) {
        let side = f64::from(pose.facing);
        if self.is_dizzy() {
            self.draw_ring(canvas, pose, true);
        } else if self.stars > 0. {
            let age = DIZZY - self.stars;
            for i in 0..3 {
                let turn = age * TAU * 1.1 + TAU * f64::from(i) / 3.;
                let at = Vec2::new(cos(turn) * 10., -26. + sin(turn) * 3.);
                draw_sign(canvas, &STAR, at, GOLD, self.stars * 5.);
            }
        } else if self.fright > 0. {
            let at = Vec2::new(0., -27. - 2. * self.jolt());
            draw_sign(canvas, &BANG, at, ALARM, self.fright * 6.);
        } else if self.cheer > 0. {
            self.draw_sparks(canvas);
        } else if self.music > 0. {
            for (i, color) in [GOLD, ICE].into_iter().enumerate() {
                let share = (MUSIC - self.music - i as f64 * 0.22) / 0.71;
                if (0. ..1.).contains(&share) {
                    let x = side * (11. + 5. * sin(share * PI) + share * 4.);
                    let at = Vec2::new(x, -6. - share * 24.);
                    draw_sign(canvas, &NOTE, at, color, (1. - share) * 4.);
                }
            }
        } else if self.joy > 0. {
            let share = 1. - self.joy / JOY;
            let y = -22. - 11. * share - 3. * sin(PI * share);
            draw_sign(canvas, &HEART, Vec2::new(side * 6., y), LOVE, self.joy * 4.);
        }
    }

    /// С каждым подскоком от лапок разлетается пара искорок.
    fn draw_sparks(&self, canvas: &mut Canvas) {
        for i in 0..3 {
            let share = (CHEER - self.cheer - f64::from(i) * BOUNCE) / 0.5;
            if !(0. ..1.).contains(&share) {
                continue;
            }
            let (away, up) = (12. + 8. * share, 13. + 14. * share - 8. * share * share);
            for side in [-1., 1.] {
                let at = Vec2::new(side * away, -up);
                draw_sign(canvas, &SPARK, at, GOLD, (1. - share) * 3.);
            }
        }
    }

    /// Искры на кончиках прядок: на пике две с разных сторон, потом одна и та гаснет.
    fn draw_crackle(&self, canvas: &mut Canvas, pose: &Pose) {
        let puff = self.puff();
        if puff <= 0.3 {
            return;
        }
        let tops = cat::tops(pose);
        let tick = floor((CHARGE - self.charge) * 14.) as usize;
        let cheek = tick % CHEEKS;
        let flank = if cheek % 2 == 0 { 7 } else { 4 + tick % 3 };
        let glow = SPECK.alpha((puff * 1.6).min(1.));
        let count = if puff > 0.65 { 2 } else { 1 };
        for i in [cheek, flank].into_iter().take(count) {
            let [x, y, dx, dy] = TUFTS[i];
            let x = x + dx * round(4. + 2. * puff) as f32;
            let x = if pose.facing < 0 { -x - 1. } else { x };
            let y = top_of(tops, i) + y + dy * 2.;
            canvas.rect(Rect::new(x - 1., y, 3., 1.), glow);
            canvas.rect(Rect::new(x, y - 1., 1., 3.), glow);
            canvas.rect(Rect::new(x, y, 1., 1.), Rgba::WHITE);
        }
    }
}

/// На сколько секунд закружится голова от того, что случилось за шаг.
fn whirl(feats: &Feats) -> Option<f64> {
    let hurt = match feats.landed {
        Some(Landing::Hurt(_, hurt) | Landing::Softened(_, hurt, _)) => hurt,
        Some(_) => return Some(LIGHT),
        None if feats.crashed => 0,
        None => return None,
    };
    let (least, most) = WHIRL;
    Some((least + f64::from(hurt) * PER_HURT).min(most))
}

/// От чего отмеряна прядка: от верха головы или от верха тела.
fn top_of((head, body): (f32, f32), tuft: usize) -> f32 {
    if tuft < CHEEKS {
        head
    } else {
        body
    }
}

/// Мимика поверх мордочки. На лоб не заходим: там шапка, усики и очки.
pub(crate) fn draw_face(canvas: &mut Canvas, face: Face, pose: &Pose, fur: Rgba, masked: bool) {
    let (head, _) = cat::tops(pose);
    draw_face_at(canvas, face, (head, pose.facing < 0), fur, masked);
}

/// То же на голове, верх которой здесь. `left` — мордочкой влево.
pub(crate) fn draw_face_at(
    canvas: &mut Canvas,
    face: Face,
    (head, left): (f32, bool),
    fur: Rgba,
    masked: bool,
) {
    let mut dot = |x: f32, y: f32, w: f32, h: f32, color| {
        let x = if left { -(x + w) } else { x };
        canvas.rect(Rect::new(x, y, w, h), color);
    };
    // У чёрных котиков сомкнутые веки видны светлой кромкой.
    let lid = if fur.luminance() < 0.1 {
        fur.lightened(0.65)
    } else {
        EYE
    };
    for (eye, is_near) in cat::eyes_under(head).into_iter().zip([false, true]) {
        let Rect { x, y, .. } = eye;
        let w = eye.w + 1.;
        // Верх фильтра прячет нижний ряд ближнего глаза.
        let h = if masked && is_near { eye.h - 1. } else { eye.h };
        match face {
            Face::Blink | Face::Happy | Face::Sing => {
                let (edge, middle) = if face == Face::Blink {
                    (y + 1., y + 2.)
                } else {
                    (y + 2., y + 1.)
                };
                dot(x, y, eye.w, h, fur);
                dot(x, edge, 1., 1., lid);
                dot(x + 1., middle, w - 2., 1., lid);
                dot(x + w - 1., edge, 1., 1., lid);
            }
            Face::Wow => {
                dot(x, y, w, h, EYE);
                dot(x - 1., y + 1., w + 2., h - 2., EYE);
                dot(x, y + 1., w, h - 2., Rgba::WHITE);
                dot(x + w - 2., y + 1., 1., h - 2., EYE);
            }
            Face::Squint => {
                // Из-под века выглядывает родная радужка.
                dot(x, y, eye.w, 2., fur);
                dot(x, y + 2., w, 1., lid);
            }
            Face::Dizzy(at) => {
                // Белок в тёмной обводке, а зрачки бегут по его краю навстречу друг другу.
                dot(x, y, w, h, EYE);
                dot(x - 1., y + 1., w + 2., h - 2., EYE);
                dot(x, y + 1., w, h - 2., Rgba::WHITE);
                let (across, down) = ORBIT[usize::from(if is_near { at } else { 7 - at })];
                let across = round(across * f64::from(w - 1.)) as f32;
                let down = round(down * f64::from(h - 3.)) as f32;
                dot(x + across, y + 1. + down, 1., 1., EYE);
            }
            Face::Shine => {
                dot(x, y, w, h, EYE);
                dot(x, y, 2., 2., Rgba::WHITE);
                dot(x + w - 1., y + h - 1., 1., 1., Rgba::WHITE);
            }
        }
    }
    if masked {
        return;
    }
    let Rect { x, y, .. } = cat::mouth_under(head);
    match face {
        Face::Happy | Face::Shine => {
            dot(-3., y - 1., 2., 1., PINK);
            dot(2., y - 1., 2., 1., PINK);
            dot(x - 2., y - 1., 1., 1., EYE);
            dot(x - 1., y, 2., 1., EYE);
        }
        Face::Wow => dot(x - 1., y - 1., 2., 2., EYE),
        Face::Sing => {
            dot(x - 2., y - 1., 3., 3., EYE);
            dot(x - 1., y + 1., 2., 1., PINK);
        }
        Face::Dizzy(_) => {
            // Рот волной.
            for i in 0..4 {
                let i = i as f32;
                dot(x - i, y + i % 2., 1., 1., EYE);
            }
        }
        Face::Blink | Face::Squint => {}
    }
}

/// Дорожка из пяти капель: сначала разлетаются в стороны, потом падают.
fn draw_drops(canvas: &mut Canvas, side: f64, age: f64) {
    for i in 0..5 {
        let share = (age - 0.13 * f64::from(i)) / 0.78;
        if !(0. ..1.).contains(&share) {
            continue;
        }
        let side = if i % 2 == 0 { side } else { -side };
        let x = side * (6. + share * f64::from(10 - i));
        let y = -7. + f64::from(i % 3) + 31. * share * share - 12. * share;
        let Vec2 { x, y } = Vec2::new(x, y).rounded();
        canvas.rect(Rect::new(x, y, 2., 2.), DROP);
        canvas.rect(Rect::new(x, y - 1., 1., 2.), DROP_HI);
    }
}

/// Значок с контуром в точку: он виден и на снегу, и над лавой. Им подписан и заводной котик.
pub(crate) fn draw_sign(canvas: &mut Canvas, rows: &[&str], at: Vec2, color: Rgba, opacity: f64) {
    let alpha = opacity.clamp(0., 1.);
    let half = Vec2::new(rows[0].len() as f64 * 0.5, rows.len() as f64 * 0.5);
    let corner = (at - half).rounded();
    for (border, color) in [(1., OUTLINE), (0., color)] {
        for (y, row) in (0..).zip(rows) {
            let mut x = 0;
            for run in row.as_bytes().chunk_by(|a, b| a == b) {
                if run[0] == b'#' {
                    let run = Rect::new(x as f32, y as f32, run.len() as f32, 1.);
                    canvas.rect(run.moved(corner).grow(border), color.alpha(alpha));
                }
                x += run.len();
            }
        }
    }
}
