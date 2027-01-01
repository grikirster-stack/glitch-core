//! Рисунок теней: эхо, рой, тень, копатель и двойник (`_draw_*` из scripts/entities/phantom.gd).
//! Двойник — тот же котик, что и герой, поэтому его рисует [`cat`].

use crate::{
    art::pal::BEAM,
    beams::BLUE,
    body::Space,
    canvas::{Canvas, Draw, Rect},
    cat::{self, patch::Embroidery, Look, Outfit, Pose},
    catalog::Rgba,
    math::{round, sin, Vec2},
    night::Shadow,
    shadow,
    terrain::Biome,
};
use core::f64::consts::{FRAC_PI_2, TAU};

/// Под кого маскируется двойник: вид, поза и вышивка героя.
pub type Double<'a> = (Look, &'a Pose, Option<Embroidery<'a>>);

/// Низ тела пешей тени от его середины.
const FEET: f32 = 11.0;

const DANGER: Rgba = Rgba::rgb(0.94, 0.19, 0.42);
const SPORES: Rgba = Rgba::rgb(0.50, 0.90, 0.82);
/// Ткань тени и ранец эха.
const DARK: Rgba = Rgba::rgb(0.17, 0.13, 0.22);
const WING: Rgba = Rgba::rgb(0.86, 0.80, 0.92).alpha(0.85);
/// Красная и голубая копии силуэта: тень расслаивается.
const RED: Rgba = Rgba::rgb(1.0, 0.2, 0.35).alpha(0.40);
const CYAN: Rgba = Rgba::rgb(0.2, 0.95, 1.0).alpha(0.35);
const FAINT_RED: Rgba = Rgba::rgb(1.0, 0.2, 0.35).alpha(0.22);
const FAINT_CYAN: Rgba = Rgba::rgb(0.2, 0.95, 1.0).alpha(0.18);
/// Оглушённая тень бледнеет.
const STUNNED: Rgba = Rgba::rgb(0.6, 0.85, 1.0);
/// Корка синего маяка, цвета его луча.
const ICE: Rgba = BEAM[BLUE as usize];
const FACE: Rgba = Rgba::rgb(0.05, 0.03, 0.07);
/// Плашка под рыбкой, которую тень несёт из копилки.
const CATCH: Rgba = Rgba {
    r: 0.13,
    g: 0.10,
    b: 0.13,
    a: 0.85,
};
const GLINT: Rgba = Rgba::rgb(1.0, 0.85, 0.9).alpha(0.75);
/// Бур копателя: светлая и тёмная грани и остриё.
const DRILL: [Rgba; 3] = [
    Rgba::rgb(0.72, 0.75, 0.80),
    Rgba::rgb(0.50, 0.53, 0.56),
    Rgba::rgb(0.78, 0.80, 0.84),
];
/// Сегменты копателя от хвоста к голове.
const SEGMENTS: [f32; 4] = [6.0, 9.0, 10.0, 8.0];
/// Откуда от шлема эха отрываются споры.
const SPORE_X: [f32; 4] = [-4.0, -1.0, 2.0, 4.0];
/// Тень эха на земле чуть темнее, чем у котика.
const ECHO_SHADOW: f32 = 0.3;

/// Что видно у тени в этом кадре.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Shade {
    pub kind: Shadow,
    /// Гонится за героем или за постройкой.
    pub chases: bool,
    /// Куда смотрит: 1 — вправо, −1 — влево.
    pub facing: i32,
    /// Перебирает ногами.
    pub walks: bool,
    pub stunned: bool,
    /// Двойник замер под взглядом.
    pub frozen: bool,
    /// Часы рисунка.
    pub phase: f64,
    /// Доля сил, которая осталась.
    pub life: f64,
    /// Идёт перекличка. Двойник на неё не отзовётся, и огонёк у него красный.
    pub called: bool,
    /// Слушает песню у Радужного ядра, закрыв глаза.
    pub listens: bool,
    /// Цвет шарфа, если это лазутчик соседа по ярмарке.
    pub scarf: Option<Rgba>,
}

/// Кусочек края на тени: шапочка — прямоугольники от середины макушки — и цвет спор.
fn style(biome: Biome) -> (&'static [([f32; 4], u32)], Rgba) {
    let spores = Rgba::opaque;
    match biome {
        Biome::Meadow => (&[], SPORES),
        // Снежная шапка с сосульками.
        Biome::Snow => (
            &[
                ([-4.0, -1.0, 8.0, 2.0], 0xF4FAFF),
                ([-2.0, -2.0, 4.0, 1.0], 0xF4FAFF),
                ([-4.0, 1.0, 1.0, 2.0], 0xBFE6F5),
                ([2.0, 1.0, 1.0, 1.0], 0xBFE6F5),
            ],
            spores(0xE6FAFF),
        ),
        Biome::Mushroom => (
            &[
                ([-3.0, -3.0, 6.0, 2.0], 0xE0483E),
                ([-2.0, -4.0, 4.0, 1.0], 0xE0483E),
                ([-2.0, -3.0, 1.0, 1.0], 0xFFF4EA),
                ([1.0, -4.0, 1.0, 1.0], 0xFFF4EA),
                ([-1.0, -1.0, 2.0, 1.0], 0xF4E6D0),
            ],
            spores(0xB5FF6A),
        ),
        // Цилиндр.
        Biome::City => (
            &[
                ([-4.0, -1.0, 8.0, 1.0], 0x1A1620),
                ([-2.0, -5.0, 4.0, 4.0], 0x1A1620),
                ([-2.0, -2.0, 4.0, 1.0], 0xD8283A),
            ],
            spores(0xFFE27A),
        ),
        // Камешек.
        Biome::Mountains => (
            &[
                ([-3.0, -2.0, 6.0, 2.0], 0x8E929C),
                ([-2.0, -3.0, 3.0, 1.0], 0xB8BCC4),
            ],
            spores(0xB8C8D8),
        ),
        // Рожки.
        Biome::Hell => (
            &[
                ([-4.0, -2.0, 1.0, 2.0], 0xFF8A2A),
                ([-5.0, -3.0, 1.0, 1.0], 0xFFE27A),
                ([3.0, -2.0, 1.0, 2.0], 0xFF8A2A),
                ([4.0, -3.0, 1.0, 1.0], 0xFFE27A),
            ],
            spores(0xFF9A5C),
        ),
        // Еловая шишка.
        Biome::Forest => (
            &[
                ([-2.0, -4.0, 4.0, 4.0], 0x9A6A3E),
                ([-1.0, -5.0, 2.0, 1.0], 0x9A6A3E),
                ([-1.0, -3.0, 1.0, 1.0], 0xC8965E),
                ([1.0, -2.0, 1.0, 1.0], 0xC8965E),
            ],
            spores(0x86B65A),
        ),
        // Чалма с хвостиком.
        Biome::Bones => (
            &[
                ([-4.0, -2.0, 8.0, 2.0], 0xE8D2B0),
                ([-3.0, -3.0, 5.0, 1.0], 0xD4B07A),
                ([-6.0, -1.0, 2.0, 3.0], 0xE8D2B0),
            ],
            spores(0xF2B84A),
        ),
    }
}

/// Тень на земле под эхом и двойником. Рисуют её раньше самой тени, в точках мира.
pub fn ground(canvas: &mut Canvas, space: &Space, kind: Shadow, at: Vec2, grounded: bool) {
    let feet = at.offset(0.0, FEET.into());
    match kind {
        Shadow::Echo => {
            shadow::strip(canvas, space, feet, grounded, shadow::CAT, ECHO_SHADOW);
        }
        Shadow::Doppel => shadow::draw(canvas, space, feet, grounded, shadow::CAT),
        Shadow::Swarm | Shadow::Shade | Shadow::Burrower => {}
    }
}

/// Рисует тень вокруг начала координат. `hero` — вид и поза героя, под него маскируется двойник.
pub fn draw(canvas: &mut Canvas, shade: &Shade, biome: Biome, hero: (Look, &Pose)) {
    draw_with_calm(canvas, shade, biome, (hero.0, hero.1, None), false);
}

/// В спокойном режиме расслоение силуэта стоит на месте, как в Phantom._split_d. Двойник повторяет и вышивку героя.
pub fn draw_with_calm(
    canvas: &mut Canvas,
    shade: &Shade,
    biome: Biome,
    hero: Double<'_>,
    calm: bool,
) {
    let mut brush = Brush {
        canvas,
        calm,
        left: shade.facing < 0,
        shade,
        style: style(biome),
    };
    let top = match shade.kind {
        Shadow::Echo => brush.echo(),
        // Рой мелкий, над ним ни сил, ни искр не видно.
        Shadow::Swarm => return brush.swarm(),
        Shadow::Shade => brush.shade(),
        Shadow::Burrower => brush.burrower(),
        Shadow::Doppel => brush.doppel(hero, &Outfit::of(biome)),
    };
    brush.status(top);
}

/// Моргает ли сейчас тень под капюшоном.
fn blinks(phase: f64) -> bool {
    phase % 3.1 >= 2.98
}

/// Шарф лазутчика. Кончик за спиной покачивается.
fn scarf(phase: f64, color: Rgba) -> [([f32; 4], Rgba); 2] {
    let sway = round(sin(phase * 5.0) * 0.5 + 0.5) as f32;
    [
        ([-5.0, -4.0, 10.0, 2.0], color),
        ([-7.0 - sway, -3.0, 3.0, 2.0], color.darkened(0.2)),
    ]
}

/// Что у тени светится и ночью: глаза и шарф лазутчика и рыбка, которую она вытащила из копилки
/// (`_paint_signs`). Прогонишь тень — рыбку бросит. Начало координат — тень, имя соседа пишет клиент.
pub fn signs(canvas: &mut Canvas, shade: &Shade, has_fish: bool) {
    let phase = shade.phase;
    let mut top = -19.0;
    if let Some(color) = shade.scarf {
        let eyes = [[2.0, -7.0, 2.0, 1.0], [-1.0, -7.0, 2.0, 1.0]];
        let eyes = eyes.map(|eye| (eye, color)).into_iter();
        let eyes = eyes.filter(|_| !blinks(phase));
        for ([x, y, w, h], color) in eyes.chain(scarf(phase, color)) {
            let x = if shade.facing < 0 { -(x + w) } else { x };
            canvas.rect(Rect::new(x, y, w, h), color);
        }
        top = -28.0; // Рыбка — над именем.
    }
    if !has_fish {
        return;
    }
    let y = top + round(sin(phase * 4.0)) as f32;
    let mut part = |x, y, w, h, color| canvas.rect(Rect::new(x, y, w, h), color);
    part(-5.0, y - 1.0, 9.0, 5.0, CATCH);
    part(-4.0, y, 5.0, 3.0, Rgba::opaque(0x6FB8E8));
    part(1.0, y - 1.0, 2.0, 5.0, Rgba::opaque(0x4E8FC0));
    part(-3.0, y + 1.0, 1.0, 1.0, Rgba::opaque(0x2A1E24));
}

/// Части рисуются лицом вправо, влево тень отражается целиком.
struct Brush<'a> {
    canvas: &'a mut Canvas,
    calm: bool,
    left: bool,
    shade: &'a Shade,
    style: (&'static [([f32; 4], u32)], Rgba),
}

impl Brush<'_> {
    fn rect(&mut self, rect: Rect, color: Rgba) {
        let x = if self.left { -rect.right() } else { rect.x };
        self.canvas.rect(Rect { x, ..rect }, color);
    }

    fn part(&mut self, [x, y, w, h]: [f32; 4], color: Rgba) {
        self.rect(Rect::new(x, y, w, h), color);
    }

    /// Прямоугольник дважды: красным, сдвинутым назад, и голубым — вперёд. Копии дрожат.
    fn split(&mut self, parts: &[[f32; 4]], rate: f64, colors: [Rgba; 2]) {
        let shift = if self.calm || sin(self.shade.phase * rate) > 0.0 {
            1.0
        } else {
            -1.0
        };
        for (shift, color) in [-shift, shift].into_iter().zip(colors) {
            for &[x, y, w, h] in parts {
                self.part([x + shift, y, w, h], color);
            }
        }
    }

    fn hat(&mut self, middle: f32, top: f32) {
        for &([x, y, w, h], color) in self.style.0 {
            self.part([middle + x, top + y, w, h], Rgba::opaque(color));
        }
    }

    /// Цвет в покое и в погоне. Оглушённая тень бледнеет.
    fn cloth(&self, calm: Rgba, chase: Rgba) -> Rgba {
        let color = if self.shade.chases { chase } else { calm };
        if self.shade.stunned {
            color.lerp(STUNNED, 0.55)
        } else {
            color
        }
    }

    /// Копия скафандра, верх которой распадается спорами.
    fn echo(&mut self) -> f32 {
        let phase = self.shade.phase;
        let base = self.cloth(Rgba::rgb(0.29, 0.23, 0.36), Rgba::rgb(0.46, 0.20, 0.42));
        if self.shade.stunned {
            for part in [
                [-6.0, -10.0, 3.0, 2.0],
                [3.0, -4.0, 3.0, 2.0],
                [-4.0, 6.0, 3.0, 2.0],
            ] {
                self.part(part, ICE);
            }
        }
        let copy = [[-5.0, -9.0, 10.0, 8.0], [-6.0, -1.0, 12.0, 12.0]];
        self.split(&copy, 9.0, [RED, CYAN]);
        self.part([-9.0, -2.0, 3.0, 8.0], DARK);
        self.part([-6.0, -1.0, 12.0, 8.0], base);
        // На ходу одна нога приподнята.
        let step = sin(phase * 12.0) > 0.0;
        let leg = |lifted: bool| if self.shade.walks && lifted { 3.0 } else { 4.0 };
        let legs = [[-5.0, 7.0, 4.0, leg(step)], [1.0, 7.0, 4.0, leg(!step)]];
        for part in legs {
            self.part(part, base.darkened(0.3));
        }
        let helmet = base.lightened(0.12);
        for part in [
            [-5.0, -8.0, 10.0, 7.0],
            [-5.0, -9.0, 2.0, 1.0],
            [-1.0, -9.0, 3.0, 1.0],
            [4.0, -9.0, 1.0, 1.0],
        ] {
            self.part(part, helmet);
        }
        let listens = self.shade.listens;
        let lit = !listens && sin(phase * 17.0) > -0.2;
        if lit {
            self.part([-1.0, -8.0, 7.0, 6.0], DANGER.alpha(0.22));
        }
        let visor = if lit { DANGER } else { DANGER.darkened(0.55) };
        self.part([0.0, -7.0, 5.0, 4.0], visor);
        let glint = if listens {
            [1.0, -5.0, 3.0, 1.0]
        } else {
            [1.0, -6.0, 1.0, 1.0]
        };
        self.part(glint, GLINT);
        for (i, x) in SPORE_X.into_iter().enumerate() {
            let life = (phase * 0.9 + i as f64 * 0.27) % 1.0;
            let x = if life > 0.5 && i % 2 == 0 { x + 1.0 } else { x };
            let size = if i == 1 && life < 0.3 { 2.0 } else { 1.0 };
            let y = -10.0 - (life * 7.0) as i32 as f32;
            self.part([x, y, size, size], self.style.1.alpha(0.9 * (1.0 - life)));
        }
        self.hat(0.0, -9.0);
        -19.0
    }

    /// Пара мотыльков: ведущий машет крыльями, ведомый кружит рядом.
    fn swarm(&mut self) {
        let phase = self.shade.phase;
        let color = self.cloth(Rgba::rgb(0.42, 0.32, 0.50), Rgba::rgb(0.62, 0.30, 0.56));
        self.split(&[[-2.0, -2.0, 4.0, 3.0]], 13.0, [RED, CYAN]);
        let up = sin(phase * 28.0) > 0.0;
        let wing = if up { -4.0 } else { -2.0 };
        self.part([-5.0, wing, 3.0, 2.0], WING);
        self.part([2.0, wing, 3.0, 2.0], WING);
        self.part([-2.0, -2.0, 4.0, 3.0], color);
        let eye = if self.shade.listens { color } else { DANGER };
        self.part([1.0, -2.0, 1.0, 1.0], eye);
        let turn = phase * 4.0 + 1.7;
        let x = (round(cos(turn) * 3.0) - 1) as f32;
        let y = (round(sin(turn) * 2.0) - 6) as f32;
        let wing = if up { y } else { y - 1.0 };
        self.part([x - 2.0, wing, 2.0, 1.0], WING);
        self.part([x + 2.0, wing, 2.0, 1.0], WING);
        self.part([x, y, 2.0, 2.0], color);
        self.part([x + 1.0, y, 1.0, 1.0], eye);
    }

    /// Капюшон с двумя щелями глаз, из подола свисают нити со светящимися кончиками.
    fn shade(&mut self) -> f32 {
        let phase = self.shade.phase;
        let mut color = DARK.alpha(0.94);
        if self.shade.stunned {
            color = color.lerp(STUNNED, 0.45);
        }
        let copy = [[-6.0, -4.0, 12.0, 10.0], [-4.0, -10.0, 8.0, 6.0]];
        self.split(&copy, 5.0, [FAINT_RED, FAINT_CYAN]);
        for part in [
            [-2.0, -11.0, 4.0, 1.0],
            [-4.0, -10.0, 8.0, 3.0],
            [-5.0, -7.0, 10.0, 3.0],
            [-6.0, -4.0, 12.0, 10.0],
        ] {
            self.part(part, color);
        }
        self.part([-2.0, -8.0, 6.0, 4.0], FACE);
        let own = self.shade.scarf;
        if !self.shade.listens && !blinks(phase) {
            let eyes = own.map_or([DANGER, DANGER.alpha(0.6)], |own| [own, own.darkened(0.3)]);
            self.part([2.0, -7.0, 2.0, 1.0], eyes[0]);
            self.part([-1.0, -7.0, 2.0, 1.0], eyes[1]);
        }
        if let Some(own) = own {
            // Лазутчик соседа: ушки и шарф его цвета.
            for x in [-4.0, 2.0] {
                self.part([x, -12.0, 2.0, 2.0], color);
            }
            for (part, color) in scarf(phase, own) {
                self.part(part, color);
            }
        }
        for thread in 0..6 {
            let x = -6.0 + (thread * 2) as f32;
            let sway = sin(phase * 3.0 + f64::from(thread) * 1.3) > 0.3;
            let long = (2 + (thread * 7 + 3) % 3 + i32::from(sway)) as f32;
            self.part([x, 6.0, 1.0, long], color);
            self.part([x, 6.0 + long, 1.0, 1.0], self.style.1.alpha(0.75));
        }
        self.hat(0.0, -11.0);
        if own.is_some() {
            -25.0
        } else {
            -16.0
        }
    }

    /// Личинка с буром. В погоне по телу бежит волна.
    fn burrower(&mut self) -> f32 {
        let phase = self.shade.phase;
        let color = self.cloth(Rgba::rgb(0.54, 0.50, 0.58), Rgba::rgb(0.66, 0.46, 0.60));
        let low = [-9.0, FEET - 6.0, 16.0, 6.0];
        self.split(&[low], 9.0, [RED, CYAN]);
        let wave = if self.shade.chases {
            (phase * 6.0) as usize
        } else {
            0
        };
        for (i, tall) in SEGMENTS.into_iter().enumerate() {
            let raised = wave != 0 && (i + wave).is_multiple_of(2);
            let tall = if raised { tall + 1.0 } else { tall };
            let x = -9.0 + (i * 4) as f32;
            let side = if i % 2 == 0 {
                color
            } else {
                color.darkened(0.18)
            };
            self.part([x, FEET - tall, 4.0, tall], side);
            self.part([x, FEET - tall, 4.0, 1.0], color.lightened(0.2));
            let bump = [x + 1.0, FEET - tall - 1.0, 2.0, 1.0];
            self.part(bump, self.style.1.alpha(0.75));
        }
        self.part([-9.0, FEET - 1.0, 16.0, 1.0], color.darkened(0.4));
        let listens = self.shade.listens;
        let eye = if listens { color.darkened(0.4) } else { DANGER };
        self.part([4.0, FEET - 6.0, 2.0, 1.0], eye);
        // Грани бура меняются местами: он вращается, а под песню молчит и он.
        let spin = if listens {
            0
        } else {
            (phase * 14.0) as usize % 2
        };
        for i in 0..4 {
            let step = i as f32;
            let blade = [7.0 + step, FEET - 8.0 + step, 1.0, 8.0 - 2.0 * step];
            self.part(blade, DRILL[(i + spin) % 2]);
        }
        self.part([11.0, FEET - 5.0, 1.0, 2.0], DRILL[2]);
        self.hat(5.0, FEET - SEGMENTS[3] - 1.0);
        FEET - 14.0
    }

    /// Двойник повторяет позу героя, но смотрит в свою сторону. Выдают его глаза, а под взглядом
    /// он ещё и расслаивается.
    fn doppel(&mut self, (look, pose, stitch): Double<'_>, outfit: &Outfit) -> f32 {
        let Shade {
            phase,
            frozen,
            stunned,
            listens,
            ..
        } = *self.shade;
        self.left = (pose.facing < 0) != self.left;
        if frozen && sin(phase * 7.0) > 0.3 {
            let frame = cat::frame(pose);
            for (shift, color) in [(-1.0, RED), (1.0, CYAN)] {
                let x = frame.x + shift;
                self.rect(Rect { x, ..frame }, color);
            }
        }
        let rate = if frozen { 31.0 } else { 11.0 };
        let mood = cat::Mood {
            hurt: 0.0,
            tint: stunned.then_some((STUNNED, 0.55)),
            impostor: Some(!listens && sin(phase * rate) > 0.1),
        };
        let mut copy = Canvas::default();
        cat::draw_stitched(&mut copy, look, pose, &mood, outfit, stitch);
        if self.shade.called {
            cat::draw_lamp(&mut copy, pose, false);
        }
        for part in copy.list {
            if let Draw::Rect(rect, color) = part {
                self.rect(rect, color);
            }
        }
        -FEET - 16.0
    }

    /// Погоня, оставшиеся силы и искры оглушения. Они не отражаются.
    fn status(&mut self, top: f32) {
        let phase = self.shade.phase;
        self.left = false;
        if self.shade.chases {
            let glow = DANGER.alpha(0.6 + 0.4 * sin(phase * 12.0));
            self.part([-1.5, top - 1.5, 3.0, 3.0], glow);
        }
        let life = self.shade.life;
        if life < 1.0 {
            let back = Rgba::rgb(0.0, 0.0, 0.0).alpha(0.6);
            self.part([-8.0, top - 5.0, 16.0, 2.5], back);
            let left = (16.0 * life) as f32;
            self.part([-8.0, top - 5.0, left, 2.5], Rgba::rgb(0.85, 0.25, 0.35));
        }
        if self.shade.stunned {
            for i in 0..3 {
                let turn = phase * 6.0 + f64::from(i) * TAU / 3.0;
                let x = round(cos(turn) * 11.0) - 1;
                let y = round(f64::from(top) + 2.0 + sin(turn) * 4.0) - 1;
                self.part([x as f32, y as f32, 2.0, 2.0], STUNNED.alpha(0.8));
            }
        }
    }
}

fn cos(angle: f64) -> f64 {
    sin(angle + FRAC_PI_2)
}
