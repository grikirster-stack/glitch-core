//! Котик-герой: как он ходит, прыгает, лезет, плывёт и ушибается
//! (_physics_process и _integrate из scripts/entities/player.gd).
//!
//! Здесь тело и здоровье, а уступы домов, лианы, гондола канатки, лыжи, элитры, перо и ход по
//! комнате — в [`ledges`], [`liana`], [`ride`], [`ski`], [`glide`], [`bird`] и [`room`]. Превращения
//! от зелий — в [`form`].

pub mod ball;
mod bird;
mod fly;
mod form;
mod glide;
mod ground;
pub(crate) mod ledges;
mod liana;
mod lizard;
mod ride;
mod room;
mod ski;
mod snail;
mod squirrel;

pub use bird::Plume;
pub(crate) use form::{blinks, MOUSE};
pub use form::{Ending, Shape, Voice};
pub use glide::Glide;
pub use ground::{Ground, Soft};
pub use ledges::Footing;
pub use snail::Side;

use ledges::{Catch, Climber};
use ski::Rider;

use crate::body::{cell_of, overlap, Space, Walker, TILE};
use crate::catalog::{balance::*, Form, Item, Tile};
use crate::math::{floor, move_toward, round, sqrt, Vec2};
use crate::state::State;

/// Коробка тела котика. Середина коробки — положение героя. Мышка ниже: [`Hero::size`].
pub const SIZE: Vec2 = Vec2 { x: 12., y: 22. };
pub const SPEED: f64 = 168.;
pub const SPRINT_SPEED: f64 = 248.;
pub const MAX_HP: f64 = 100.;
/// Секунды под водой до первого урона.
pub const MAX_AIR: f64 = 10.;

const ACCEL: f64 = 1500.;
const FRICTION: f64 = 1900.;
const JUMP: f64 = 305.;
/// Подъём по стене на присосках и по лиане. Закопался глубже прыжка — вылезешь сам.
const CLIMB_SPEED: f64 = 84.;
/// Быстрее этого в колодце шириной в клетку котик не падает: распирает стенки лапками. А с зажатым «вниз» — быстрее.
const BRACE_SPEED: f64 = 220.;
const BRACE_FAST: f64 = 400.;
const GRAVITY: f64 = 900.;
const MAX_FALL: f64 = 520.;
/// Сколько после схода с края ещё можно прыгнуть.
const COYOTE_TIME: f64 = 0.10;
/// Сколько нажатие прыжка ждёт приземления.
const JUMP_BUFFER: f64 = 0.12;
/// Сколько после удара герой не слушается.
const HIT_STUN: f64 = 0.12;
const HIT_INVULN: f64 = 0.6;
/// Быстрее этого стена на пути — уже удар. Бегом так не разогнаться, только на крыльях и на санках.
const CRASHES: f64 = 260.;
/// Столько секунд после взрыва котик летит сам: ни трение, ни руль назад его не гасят.
const BLAST_FLY: f64 = 0.3;
/// Столько секунд неуязвим тот, кто проснулся дома после гибели.
const HOME_INVULN: f64 = 2.;
/// Дальше стольких пикселей за шаг герой не падал, а переместился.
const TELEPORT: f64 = 96.;
/// Шум шага, бега и прыжка. По нему котика слышат тени.
const NOISE_WALK: f64 = 14.;
const NOISE_RUN: f64 = 40.;
const NOISE_JUMP: f64 = 20.;
/// Насколько за секунду шаг становится громче, а тишина наступает.
const NOISE_RAMP: f64 = 70.;
const NOISE_FADE: f64 = 40.;
/// Медленнее стольких пикселей в секунду котик стоит.
const STANDS: f64 = 12.;
const ICE_GRIP: f64 = 0.12;

const SWIM_SPEED_K: f64 = 0.62;
const SWIM_UP: f64 = 120.;
const SWIM_DOWN: f64 = 110.;
const SWIM_SINK: f64 = 28.;
const SWIM_ACCEL: f64 = 520.;
const AIR_REFILL: f64 = 4.;
const DROWN_DMG: f64 = 6.;

const CAP_JUMP_K: f64 = 1.45;
const CAP_BOUNCE_MIN: f64 = 200.;
const CAP_BOUNCE_K: f64 = 0.78;
const CAP_BOUNCE_MAX: f64 = 600.;

/// Герой в блоках, если в них тело без каймы в столько пикселей.
const BURIED_INSET: f64 = 3.;
const BURIED_CHECK: f64 = 0.25;
/// Столько терпим, прежде чем переставить его на свободное место.
const BURIED_WAIT: f64 = 1.5;
pub(crate) const BURIED_RADIUS: i32 = 48;

/// На ступеньку котик сам запрыгивает на столько пикселей.
const AUTO_STEP_RISE: f64 = 23.;
/// Столько клеток за ступенькой проверяются на лаву и обрыв.
const AUTO_STEP_LAND: i32 = 3;

/// Что игрок держит нажатым на этом шаге.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Keys {
    pub left: bool,
    pub right: bool,
    pub up: bool,
    pub down: bool,
    pub jump: bool,
    pub sprint: bool,
}

/// Навыки, подарки и правила мира. Единица — обычный котик в обычном мире.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Traits {
    pub speed: f64,
    pub jump: f64,
    pub swim: f64,
    pub air: f64,
    pub lava: f64,
    /// Копка: навык «Острые коготки».
    pub dig: f64,
    /// Шанс второй руды: навык «Котячья удача».
    pub luck: f64,
    /// Насколько сильнее лечит еда.
    pub food: f64,
    /// Насколько дальше тянутся вещи: подарок «Магнитный хвост».
    pub magnet: f64,
    /// Насколько дольше ждать следующего импульса: навык «Заряд Зелёнчика».
    pub pulse: f64,
    /// Насколько быстрее копится усталость: навык «Бодрый котик».
    pub weariness: f64,
    pub max_hp: f64,
    /// С какой высоты в клетках падение не ушибает.
    pub safe_fall: f64,
    /// На сколько клеток дальше видно под землёй.
    pub sight: i32,
    pub world_gravity: f64,
    pub world_jump: f64,
    pub world_fall_damage: f64,
    /// Запрыгивать на ступеньки самому.
    pub auto_step: bool,
    /// Очень устал: бега нет, шаг медленнее.
    pub exhausted: bool,
    /// Подарок «Девять жизней»: раз в день смертельный удар оставляет котика на лапах. В ходе
    /// котика это значит, что сегодня он их ещё не тратил.
    pub lives: bool,
    /// Санки, лыжи или доска, которые он держит в лапе.
    pub gear: Option<Item>,
    /// Элитры в рюкзаке.
    pub wings: bool,
    /// В колодец шириной в клетку котик не падает камнем, а съезжает, распирая стенки лапками. В Godot новичок, копая вниз,
    /// разбивался в своей же шахте, а потом ещё раз — на пути к мешку.
    pub braces: bool,
}

impl Default for Traits {
    fn default() -> Self {
        Self {
            speed: 1.,
            jump: 1.,
            swim: 1.,
            air: 1.,
            lava: 1.,
            dig: 1.,
            luck: 0.,
            food: 1.,
            magnet: 1.,
            pulse: 1.,
            weariness: 1.,
            max_hp: MAX_HP,
            safe_fall: FALL_SAFE_TILES,
            sight: 0,
            world_gravity: 1.,
            world_jump: 1.,
            world_fall_damage: 1.,
            auto_step: false,
            exhausted: false,
            lives: false,
            gear: None,
            wings: false,
            braces: false,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Hurt {
    Fall,
    Drown,
    Lava,
    /// Ударила тень.
    Shadow,
    /// Попала звёздочка ниндзя.
    Ninja,
    /// Укусил дикий червь.
    Worm,
    /// Обиделся Большой Мур.
    Giant,
}

/// Что случилось с телом за шаг: по этому играет звук и летят брызги.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Feats {
    /// Полез по стене.
    pub climbed: bool,
    /// Отскочил от шляпки гриба.
    pub sprang: bool,
    /// Отскочил от резины под лапами, сила от нуля до единицы.
    pub bounced: Option<f64>,
    /// Отскочил от резиновой стены и от резинового потолка.
    pub off_wall: bool,
    pub off_ceiling: bool,
    /// Ушибся, когда упал. `true` — резина смягчила.
    pub fell: Option<bool>,
    /// Чем кончилось падение камнем, если котику есть что о нём сказать.
    pub landed: Option<Landing>,
    /// Котик в лаве, и она его жжёт.
    pub scorched: bool,
    /// Серия прыжков с резины кончилась: лучший прыжок в клетках и была ли резина тоньше самой толстой.
    pub tramp: Option<(i32, bool)>,
    /// Горка подбросила лыжника.
    pub launched: bool,
    /// Сел на склон по ходу и не ушибся, хотя упал с такой высоты, клетки.
    pub eased: Option<i32>,
    /// Его подбросил взрыв, а потом волна опустила мягко с такой высоты.
    pub tossed: bool,
    pub cushioned: Option<i32>,
    /// Прыжок лыжника кончился: сколько клеток он пролетел и разбился ли.
    pub leapt: Option<(f64, bool)>,
    /// Заезд кончился: лучшая скорость, пиксели в секунду.
    pub raced: Option<f64>,
    /// Раскрыл крылья и сложил их.
    pub unfurled: bool,
    pub folded: bool,
    /// Взмахнул пером или оно погасло.
    pub plume: Option<Plume>,
    /// Мячик подпрыгнул с силой от нуля до единицы. Столько раз он ударился о стену и потолок: в углу
    /// выходит дважды.
    pub hopped: Option<f64>,
    pub bumped: u8,
    /// Ящерица нырнула в песок.
    pub dived: bool,
    /// Выпустил импульс, получил удар, поймал рыбку и сыграл на пианино: мордочка отвечает на
    /// каждое по-своему.
    pub pulsed: bool,
    pub struck: bool,
    pub fished: bool,
    pub sang: bool,
    /// Врезался в стену с разгона: на крыльях или на санках.
    pub crashed: bool,
    /// Тронул вещь или поставил блок: где они от середины тела. Туда тянется лапка.
    pub reached: Option<Vec2>,
    /// Вышло, чего он добивался: поручение сдано, котёнок дома, мячик в воротах, схема собрана, сигнал ушёл.
    pub cheered: bool,
    /// Вздрогнул: к копилке крадётся лазутчик.
    pub startled: bool,
}

/// Чем кончилось падение камнем (`_land` из player.gd). Клетки — целые, как их видит игрок: «12 клеток:
/// −36» сходится в уме. Урон — целый, отброшена дробь.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Landing {
    /// Без подарка «Мягкие подушечки» с такой высоты котик ушибся бы.
    Pads(i32),
    /// Резина приняла целиком.
    Rubber(i32),
    /// Резина смягчила: клетки, урон и урон без неё.
    Softened(i32, i32, i32),
    /// Шляпка гриба.
    Cap,
    /// Съехал лапками по стенкам узкого колодца.
    Shaft(i32),
    /// Мох Мурграда или листва под Большим деревом.
    Soft(Soft),
    /// Ушибся: клетки и урон.
    Hurt(i32, i32),
}

/// Серия прыжков с резины: от первого отскока до того, как котик встал (`_tramp_*` из player.gd).
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
struct Tramp {
    /// Где был последний отскок и самая высокая точка после него, y.
    from: f64,
    top: f64,
    /// Лучший прыжок серии, точки, и самая толстая резина в ней.
    best: f64,
    layers: u8,
}

/// Где котик спит: на лежанке или там, где свалился с ног.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Nap {
    Bed,
    Floor,
}

#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Hero {
    pub position: Vec2,
    pub velocity: Vec2,
    pub on_ground: bool,
    /// Висит или летит: в мастерской или птичкой. В мастерской после загрузки снова идёт пешком.
    pub flying: bool,
    /// Сколько секунд он ещё птичка, 0 — котик.
    pub bird: f64,
    /// Перо погасло в небе: до земли котик опускается на пёрышке.
    pub floats: bool,
    /// Через сколько секунд птичка снова уронит каплю и сколько ещё поджата после прошлой.
    pub reload: f64,
    pub tuck: f64,
    /// Кто он от зелья и сколько секунд ещё рычит.
    pub shape: Shape,
    pub roar: f64,
    /// Зелье кончилось на стене, на ели или в прыжке: котик сядет мягко.
    soft: bool,
    /// Планирует на элитрах. После загрузки они сложены.
    pub glide: Option<Glide>,
    /// Лезет по стене или держится за лиану.
    pub climbing: bool,
    pub on_liana: bool,
    /// Уступ дома под лапами.
    pub ledge: Option<Footing>,
    /// Номер гондолы, в которой он едет.
    pub ride: Option<i64>,
    /// В гостях: ходит по карте комнаты, а на улице его нет.
    pub indoors: bool,
    /// Санки, лыжи или доска под лапами: котик на них едет или летит со снега.
    pub gear: Option<Item>,
    /// Куда смотрит: 1 — вправо, −1 — влево.
    pub facing: i32,
    pub hp: f64,
    pub air: f64,
    /// Столько секунд удары не проходят.
    pub invuln: f64,
    /// От чего ушибся в последний раз.
    pub hurt: Option<Hurt>,
    /// Секунды с последнего лечения.
    pub regen: f64,
    /// Что было с телом на последнем шаге.
    pub feats: Feats,
    /// Через сколько секунд котик снова ударит когтями и даст импульс.
    pub claws: f64,
    pub pulse: f64,
    /// Как громко он шумит.
    pub noise: f64,
    /// Усталость от 0 до 100.
    pub fatigue: f64,
    /// Спит. Удар его будит.
    pub nap: Option<Nap>,
    /// Удар только что разбудил.
    pub(crate) startled: bool,
    /// Удары не проходят совсем: в мастерской котику ничего не грозит.
    pub safe: bool,
    /// Столько рассветов котик в этом мире ещё новенький: тени, ниндзя и дикие черви его не замечают.
    pub quiet: u8,
    steps: f64,
    stun: f64,
    coyote: f64,
    jump_buffer: f64,
    jump_held: bool,
    space_held: bool,
    /// Сколько секунд ещё можно нажать прыжок второй раз.
    fly_tap: f64,
    climber: Climber,
    rider: Rider,
    /// Столько секунд после выхода гондола его не ловит.
    catch_pause: f64,
    /// Отлетел от резиновой стены и ещё не слушается руля.
    wall_fly: f64,
    wall_side: i32,
    wall_pause: f64,
    /// Столько секунд после взрыва он садится мягко с любой высоты.
    cushion: f64,
    /// Высота, с которой герой падает камнем.
    fall_from: Option<f64>,
    /// А с этой он съезжает, распирая лапками стенки узкого колодца.
    slid_from: Option<f64>,
    /// В воздухе после отскока: «и ни царапинки» второй раз подряд не говорим.
    bounce_air: bool,
    tramp: Option<Tramp>,
    drown: f64,
    burn: f64,
    buried_check: f64,
    buried: f64,
}

impl Hero {
    pub fn new(position: Vec2) -> Self {
        Self {
            position,
            velocity: Vec2::default(),
            on_ground: false,
            flying: false,
            bird: 0.,
            floats: false,
            reload: 0.,
            tuck: 0.,
            shape: Shape::default(),
            roar: 0.,
            soft: false,
            glide: None,
            climbing: false,
            on_liana: false,
            ledge: None,
            ride: None,
            indoors: false,
            gear: None,
            facing: 1,
            hp: MAX_HP,
            air: MAX_AIR,
            invuln: 0.,
            hurt: None,
            regen: 0.,
            feats: Feats::default(),
            claws: 0.,
            pulse: 0.,
            noise: 0.,
            fatigue: 0.,
            nap: None,
            startled: false,
            safe: false,
            quiet: 0,
            steps: 0.,
            stun: 0.,
            coyote: 0.,
            jump_buffer: 0.,
            jump_held: false,
            space_held: false,
            fly_tap: 0.,
            climber: Climber::new(),
            rider: Rider::default(),
            catch_pause: 0.,
            wall_fly: 0.,
            wall_side: 0,
            wall_pause: 0.,
            cushion: 0.,
            fall_from: None,
            slid_from: None,
            bounce_air: false,
            tramp: None,
            drown: 0.,
            // Лава обжигает сразу, как в неё ступил.
            burn: LAVA_BITE_GAP,
            buried_check: 0.,
            buried: 0.,
        }
    }

    pub fn is_dead(&self) -> bool {
        self.hp <= 0.
    }

    /// Съедает плод и возвращает, сколько он вылечил. Плод ещё и бодрит — снимает до `cheer`
    /// усталости. None — котик сыт и бодр.
    pub fn eat(&mut self, food: f64, cheer: f64, traits: &Traits) -> Option<f64> {
        let cheer = cheer.min(self.fatigue);
        if self.hp >= traits.max_hp && cheer < 1. {
            return None;
        }
        let heal = traits.max_hp.min(self.hp + food * traits.food) - self.hp;
        self.hp += heal;
        self.fatigue -= cheer;
        Some(heal)
    }

    /// Задевает ли тело квадрат со стороной side. corner — его левый верхний угол.
    pub fn touches(&self, corner: Vec2, side: f32) -> bool {
        let size = self.size();
        let body = self.position.offset(-size.x() * 0.5, -size.y() * 0.5);
        overlap((body, size), (corner, Vec2 { x: side, y: side }))
    }

    /// Один шаг игры длиной dt секунд. ground отвечает за постройки, лианы и уступы домов.
    pub fn step(
        &mut self,
        space: &Space,
        ground: &impl Ground,
        traits: &Traits,
        keys: Keys,
        dt: f64,
    ) {
        self.feats = Feats::default();
        self.recover(traits, dt);
        self.hold_feather(space, dt);
        if !self.is_dead() {
            self.go(space, ground, traits, keys, dt);
            self.rustle(keys.sprint && !traits.exhausted, dt);
        }
    }

    /// Первая половина шага: проходят оглушение и неуязвимость, здоровье понемногу растёт. Что с ним
    /// было на прошлом шаге, забывает мир, ещё до ворот и гондол: гол радует котика раньше его хода.
    pub fn recover(&mut self, traits: &Traits, dt: f64) {
        if self.is_dead() {
            return;
        }
        for timer in [
            &mut self.invuln,
            &mut self.cushion,
            &mut self.stun,
            &mut self.claws,
            &mut self.pulse,
            &mut self.reload,
            &mut self.tuck,
            &mut self.roar,
        ] {
            *timer = (*timer - dt).max(0.);
        }
        self.noise = (self.noise - dt * NOISE_FADE).max(0.);
        self.regen += dt;
        if self.regen > 6. && self.hp < traits.max_hp {
            self.regen = 0.;
            self.hp = (self.hp + 6.).min(traits.max_hp);
        }
    }

    /// Вторая половина: котик идёт или едет в гондоле, а если спит — лежит.
    pub fn go(
        &mut self,
        space: &Space,
        ground: &impl Ground,
        traits: &Traits,
        keys: Keys,
        dt: f64,
    ) {
        if self.is_dead() {
            return;
        }
        let traits = &Traits {
            gear: self.rides_on(traits.gear),
            ..*traits
        };
        let sprint = keys.sprint && !traits.exhausted;
        match (self.nap, ground.room(), self.ride) {
            (Some(nap), ..) => self.lie(space, ground, traits, nap, dt),
            (None, Some(room), _) => self.stroll(room, keys, sprint, dt),
            (None, None, Some(cabin)) => self.sit(ground.seat(cabin), keys, dt),
            (None, None, None) => {
                self.walk(space, ground, traits, keys, dt);
                self.drop_in(ground, dt);
            }
        }
        self.dig_out(space, ground, dt);
        self.breathe(space, traits, dt);
        self.fall(space, ground, traits);
        self.follow_tramp(space);
        self.track(space, traits.gear, self.is_lost(traits), dt);
        self.touch_lava(space, traits, dt);
        self.gear = if self.is_lost(traits) {
            // Быстрый ряд уже в мешке.
            None
        } else {
            self.mount(space, traits.gear)
        };
    }

    /// Погиб, и «Девять жизней» его не спасут.
    fn is_lost(&self, traits: &Traits) -> bool {
        self.is_dead() && !traits.lives
    }

    /// Шум шагов нарастает, пока котик идёт, и быстро стихает, когда он встал или погиб.
    pub(crate) fn rustle(&mut self, runs: bool, dt: f64) {
        let level = match self.velocity.x().abs() > STANDS {
            true if runs => NOISE_RUN,
            true => NOISE_WALK,
            false => 0.,
        };
        self.steps = move_toward(self.steps, level, NOISE_RAMP * dt);
        self.noise = if level > 0. {
            self.noise.max(self.steps)
        } else {
            (self.noise - dt * NOISE_RAMP).max(0.)
        };
    }

    /// Котик чем-то громко занят.
    pub fn make_noise(&mut self, level: f64) {
        self.noise = self.noise.max(level);
    }

    /// Удар со стороны: ранит, толкает и сбивает шаг. `false` — сейчас он не прошёл.
    pub fn strike(&mut self, amount: f64, push: Vec2, cause: Hurt) -> bool {
        if self.safe || self.invuln > 0. || self.is_dead() {
            return false;
        }
        self.velocity = self.velocity + push;
        self.hit(amount, cause);
        true
    }

    /// Сколько секунд ещё он садится мягко. Выросло — только что накрыла волна (`blast_soft`).
    pub(crate) fn cushion(&self) -> f64 {
        self.cushion
    }

    /// Взрыв в точке `at` достаёт на `reach` пикселей: ближе котик садится мягко.
    pub(crate) fn soften(&mut self, at: Vec2, reach: f64, seconds: f64) {
        if !self.is_dead() && self.position.distance_to(at) <= reach {
            self.cushion = seconds;
        }
    }

    /// Та же волна подбрасывает вверх и прочь от взрыва, у самого центра сильнее. В полёте, в гондоле
    /// и в гостях она не сбивает.
    pub(crate) fn toss(&mut self, at: Vec2, reach: f64, power: f64) {
        let holds = self.flying || self.ride.is_some() || self.indoors || self.nap.is_some();
        let way = self.position - at;
        let far = way.length();
        if holds || self.is_dead() || far > reach {
            return;
        }
        let away = if far > 1. {
            way / far
        } else {
            Vec2::new(0., -1.)
        };
        let up = away.y().min(0.) * 0.6 - 0.8;
        let share = 0.4 + 0.6 * (1. - far / reach);
        let push = Vec2::new(away.x() * 0.8, up).normalized() * power * share;
        self.velocity = self.velocity + push;
        (self.on_ground, self.coyote) = (false, 0.);
        self.wall_fly = BLAST_FLY;
        self.wall_side = if away.x() > 0. { -1 } else { 1 };
        self.feats.tossed = true;
    }

    /// Оказался в другом месте и стоит. Это не падение и не прыжок с батута.
    pub fn teleport(&mut self, to: Vec2) {
        self.position = to;
        self.velocity = Vec2::default();
        (self.fall_from, self.slid_from) = (None, None);
        self.tramp = None;
    }

    /// Встаёт дома: здоров, бодр и какое-то время неуязвим.
    pub(crate) fn revive(&mut self, home: Vec2, traits: &Traits) {
        if home.distance_to(self.position) > TELEPORT {
            self.fall_from = None;
        }
        self.tramp = None;
        self.position = home;
        self.velocity = Vec2::default();
        self.hp = traits.max_hp;
        self.invuln = HOME_INVULN;
        (self.fatigue, self.nap, self.glide) = (0., None, None);
        (self.stun, self.regen) = (0., 0.);
    }

    /// Спящего держит лежанка, а на земле — только земля. Уснул на карнизе — на нём и лежит.
    fn lie(&mut self, space: &Space, ground: &impl Ground, traits: &Traits, nap: Nap, dt: f64) {
        if nap == Nap::Bed {
            self.velocity = Vec2::default();
            return;
        }
        self.velocity.x = move_toward(self.velocity.x(), 0., FRICTION * dt) as f32;
        let down = self.velocity.y() + GRAVITY * traits.world_gravity * dt;
        self.velocity.y = down.min(MAX_FALL) as f32;
        let motion = self.velocity * dt;
        let mut moved = space.move_hero(self.position, motion, self.size(), self.on_ground);
        self.land_on_ledge(space, ground.ledges(), motion, &mut moved, Catch::ANY);
        self.position = moved.position;
        if moved.hit_y {
            self.on_ground |= self.velocity.y > 0.;
            self.velocity.y = 0.;
        } else {
            self.on_ground = false;
        }
        if moved.hit_x {
            self.velocity.x = 0.;
        }
    }

    /// Ляжет и уснёт. Ничего другого он до пробуждения не делает.
    pub fn sleep(&mut self, nap: Nap) {
        self.set_flying(false);
        self.nap = Some(nap);
        self.velocity = Vec2::default();
    }

    fn walk(&mut self, space: &Space, ground: &impl Ground, traits: &Traits, keys: Keys, dt: f64) {
        let held = keys.jump || keys.up;
        let fresh = held && !self.jump_held;
        self.jump_held = held;
        let leap = !core::mem::replace(&mut self.space_held, keys.jump) && keys.jump;
        if fresh {
            self.jump_buffer = JUMP_BUFFER;
        }
        for timer in [
            &mut self.jump_buffer,
            &mut self.wall_fly,
            &mut self.wall_pause,
        ] {
            *timer = (*timer - dt).max(0.);
        }
        let free = self.stun <= 0.;
        let way = if free {
            i32::from(keys.right) - i32::from(keys.left)
        } else {
            0
        };
        if self.fly_input(ground.is_workshop(), leap, dt) {
            self.fly(space, keys, way, keys.sprint && !traits.exhausted, dt);
            return;
        }
        if self.glide.is_some() && !leap && self.can_glide(space) {
            self.glide_on(space, keys, way, dt);
            return;
        }
        let folds = self.fold_wings();
        self.feats.folded |= folds;
        if self.burrows(space, way, keys.down) {
            self.ledge = None;
            self.swim_in_sand(space, keys, way, (held, fresh), dt);
            return;
        }
        self.shape.digs = false;
        let swimming = self.in_tile(space, Tile::WATER);
        let in_lava = self.in_tile(space, Tile::LAVA);

        let had_ground = self.on_ground;
        self.cool(dt);
        let is_dry = !swimming && !in_lava;
        let gear = traits.gear.filter(|_| free && is_dry);
        let gear = self.slides(space, gear);
        let climb = match gear {
            Some(gear) => self.slide(space, gear, way, keys.down, dt),
            None => {
                self.run(space, traits, way, keys.sprint, swimming, in_lava, dt);
                0.
            }
        };
        let lip = gear.filter(|_| climb >= SKI_LAUNCH_MIN);
        let lip = lip.map(|gear| climb * gear.launch);

        let wades = swimming && ground.wades();
        // Вода держит на плаву и в луже в клетку глубиной: дна под лапами нет, а берег — перед носом. Кто уже
        // выпрыгивает, второй раз не отталкивается.
        let floats = wades && !keys.down && self.velocity.y() >= 0. && !self.head_in_water(space);
        let hop = if self.jump_buffer <= 0. && (is_dry || wades) && gear.is_none() {
            self.hop_speed(space, traits, way, floats)
        } else {
            0.
        };
        let jumps = free && (self.jump_buffer > 0. || hop > 0.);
        let has_legs = !self.is(Form::Snail) && !self.is(Form::Ball);
        let stands = self.on_ground || self.coyote > 0. || hop > 0.;
        let mut jumped = jumps && has_legs && stands;
        if jumped {
            // С прыгучей шляпки гриба и с резины прыжок выше. Подарок «Пружинные
            // лапки» к ним не добавляется, иначе посадка рядом стала бы ушибом.
            let spring = self.spring(space, ground);
            let gift = if spring <= 1. { traits.jump } else { 1. };
            self.velocity.y = (-JUMP * traits.world_jump * spring * gift) as f32;
            if self.is(Form::Squirrel) {
                self.velocity.y = (self.velocity.y() * SQUIRREL_JUMP_K) as f32;
            }
            if self.shape.head == Some(Form::Ball) && spring <= 1. {
                self.velocity.y = (self.velocity.y() * MIX_BALL_K) as f32;
            }
            if hop > 0. {
                self.velocity.y = -hop as f32;
            }
            if spring > 1. {
                // Прыгнул с батута сам: «и ни царапинки» при посадке на него же ни к чему.
                self.bounce_air = true;
                let pad = self.rubber_layers(space, ground);
                if pad > 0 {
                    self.start_tramp(pad);
                }
            }
            if let Some(lip) = lip {
                // Прыжок с горки вверх — ещё и подброс трамплина: выше, чем с места.
                self.launch(lip + JUMP * 0.4);
            }
            self.on_ground = false;
            self.coyote = 0.;
            self.jump_buffer = 0.;
            self.make_noise(NOISE_JUMP);
        }
        if self.is(Form::Ball) && self.on_ground && free && is_dry && !keys.down {
            self.hop_off(held);
            jumped = true;
        }

        // Нажатие, которое только что сложило крылья, их не раскроет, а на лиане «вверх» — это лезть.
        let falls = !jumped && !self.on_ground && self.coyote <= 0. && !self.climbing;
        let opens = traits.wings && fresh && !folds && falls && !self.liana_at(ground, 0.);
        if opens && self.can_glide(space) {
            self.open_wings();
            self.feats.unfurled = true;
            self.glide_on(space, keys, way, dt);
            return;
        }

        let on_liana = self.grab_liana(space, ground, keys, leap);
        let trunk = if on_liana {
            None
        } else {
            self.grab_trunk(space, ground, traits, keys, leap)
        };
        let hangs = on_liana || trunk.is_some();
        let mut down = self.velocity.y();
        if let Some(fir) = &trunk {
            self.climb_trunk(fir, keys, dt);
            down = self.velocity.y();
        } else if on_liana {
            self.climb_liana(space, ground, keys, dt);
            down = self.velocity.y();
        } else if swimming {
            down = self.swim(space, traits, held, fresh, keys.down, dt);
        } else if in_lava && self.is_fireproof() {
            down = self.swim_in_lava(space, held, fresh, keys.down, dt);
        } else if in_lava {
            // Лава вязкая: в ней медленно тонешь, а выбираешься прыжком.
            if fresh {
                self.velocity.y = (-JUMP * 0.55) as f32;
                down = self.velocity.y();
            }
            down = (down + GRAVITY * 0.3 * dt).min(45.);
        } else {
            let gravity = traits.world_gravity;
            down = (down + GRAVITY * gravity * dt).min(MAX_FALL * sqrt(gravity));
            if self.floats {
                down = down.min(FEATHER_FALL);
            }
        }
        self.velocity.y = down as f32;

        // Присоски: в воздухе у стены с зажатым прыжком лезем вверх.
        let is_free = !hangs && !swimming && !self.on_ground && !self.is(Form::Ball);
        let on_wall = is_free && held && way != 0 && self.touches_wall(space, way);
        if on_wall {
            self.velocity.y = self.velocity.y().min(-CLIMB_SPEED) as f32;
        }
        let limit = if keys.down { BRACE_FAST } else { BRACE_SPEED };
        let braces = traits.braces && is_free && !in_lava && self.velocity.y() > limit;
        let braces = braces && self.in_shaft(space);
        if braces {
            self.velocity.y = limit as f32;
        }
        let from = self.slid_from.or(self.fall_from);
        self.slid_from = braces.then(|| from.unwrap_or(self.position.y()));
        let was_climbing = core::mem::replace(&mut self.climbing, hangs || on_wall || braces);
        if self.is(Form::Snail) && !on_liana && is_dry {
            self.crawl(space, keys, way, held);
        }
        self.feats.climbed = self.climbing && !was_climbing;

        // На санках «вниз» — тормоз, с крыши съезжают со свеса.
        self.drop_from_ledge(keys.down, jumped, gear.is_some(), dt);
        self.advance(space, ground, traits, keys, jumped, dt);
        if let Some(lip) = lip.filter(|_| had_ground && !self.on_ground && !jumped) {
            self.launch(lip);
        }
        self.soar(had_ground, traits.gear.is_some(), dt);

        self.coyote = if self.on_ground {
            COYOTE_TIME
        } else {
            (self.coyote - dt).max(0.)
        };
    }

    /// Разгон и торможение по горизонтали.
    #[allow(clippy::too_many_arguments)]
    fn run(
        &mut self,
        space: &Space,
        traits: &Traits,
        way: i32,
        sprint: bool,
        swimming: bool,
        in_lava: bool,
        dt: f64,
    ) {
        let sprint = sprint && !traits.exhausted;
        let tired = if traits.exhausted { FATIGUE_SLOW } else { 1. };
        let mut target = if sprint { SPRINT_SPEED } else { SPEED } * tired * traits.speed;
        if let Some(slope) = self.ledge.and_then(|ledge| ledge.slope) {
            // На скате крыши скорость — вдоль ската: по крутому медленнее.
            if self.on_ground {
                target /= sqrt(1. + slope * slope);
            }
        }
        if self.is(Form::Mouse) && self.shape.left > 0. {
            target *= POTION_SPEED_K;
        }
        if swimming {
            target *= if self.breathes_water() {
                PENGUIN_SWIM_K
            } else {
                (SWIM_SPEED_K * traits.swim).min(1.)
            };
        }
        if in_lava {
            // Саламандра в лаве почти не теряет шага.
            target *= if self.is_fireproof() {
                SALAMANDER_LAVA_K
            } else {
                0.35
            };
        }
        if self.is(Form::Penguin) && !swimming && !in_lava {
            target *= PENGUIN_WALK_K;
        }
        let bounces = self.is(Form::Ball);
        if bounces {
            target *= BALL_CAT_SPEED_K;
        }
        let ice = self.on_ground && space.def_at(self.feet(0.)).slippery;
        let grip = if ice { ICE_GRIP } else { 1. };
        let vx = self.velocity.x();
        // Мячик в воздухе летит сам: трения нет, а руль разгон не гасит.
        let sails = bounces && !self.on_ground;
        if self.wall_fly > 0. && way * self.wall_side >= 0 {
            // Летит от резиновой стены сам, руль обратно к ней не действует.
        } else if way != 0 {
            if !sails || vx * f64::from(way) <= target {
                let step = ACCEL * dt * grip.max(0.35);
                self.velocity.x = move_toward(vx, f64::from(way) * target, step) as f32;
            }
            self.facing = way;
        } else if !sails {
            self.velocity.x = move_toward(vx, 0., FRICTION * dt * grip) as f32;
        }
    }

    fn advance(
        &mut self,
        space: &Space,
        ground: &impl Ground,
        traits: &Traits,
        keys: Keys,
        jumped: bool,
        dt: f64,
    ) {
        let (soft, held) = (keys.down, keys.jump || keys.up);
        let motion = self.velocity * dt;
        let grounded = self.on_ground && !jumped;
        let mut moved = space.move_hero(self.position, motion, self.size(), grounded);
        // Мячик садится на любой уступ.
        let catches_all = keys.up && self.stun <= 0. || self.is(Form::Ball);
        let catch = self.climber.catch(catches_all);
        let ledge = self.land_on_ledge(space, ground.ledges(), motion, &mut moved, catch);
        self.land_on_bough(space, ground, motion, &mut moved);
        self.position = moved.position;
        let impact = self.velocity.y();
        if moved.hit_y {
            self.on_ground |= impact > 0. || moved.on_ground;
            self.velocity.y = 0.;
            if moved.on_ground {
                // Под лапами пол, а не потолок над головой.
            } else if impact <= -RUBBER_CEIL_MIN && self.under_rubber(space) {
                self.velocity.y = (-impact * RUBBER_CEIL_K) as f32;
                self.feats.off_ceiling = true;
            } else {
                self.bounce_off_roof(impact);
            }
        }
        if moved.hit_x {
            let vx = self.velocity.x();
            let side = if vx > 0. { 1 } else { -1 };
            let up = self.size().y() * 0.4;
            let head = self.position.offset(f64::from(side) * 8., -up);
            if vx.abs() >= RUBBER_WALL_MIN && self.wall_pause <= 0. && space.def_at(head).rubber {
                self.bounce_off_wall(side, held && !soft);
            } else if !self.bounce_off_side(side) {
                self.feats.crashed |= self.gear.is_some() && vx.abs() > CRASHES;
                self.velocity.x = 0.;
            }
        }
        if !moved.hit_y {
            self.on_ground = false;
        } else if impact > 0. && self.on_ground {
            if self.is(Form::Ball) {
                self.bounce_off_floor(impact, held, soft);
            } else if !soft {
                self.bounce_up(space, ground, traits, impact, held);
            }
        }
        self.stand_on(ledge);
    }

    fn feet(&self, dx: f64) -> Vec2 {
        self.position.offset(dx, self.size().y() * 0.5 + 2.)
    }

    /// Точки под серединой и под краями ступней.
    fn soles(&self) -> [Vec2; 3] {
        let edge = SIZE.x() * 0.35;
        [0., -edge, edge].map(|dx| self.feet(dx))
    }

    fn in_tile(&self, space: &Space, tile: Tile) -> bool {
        space.tile_at(self.position) == tile
    }

    /// Вокруг котика вода.
    pub fn is_in_water(&self, space: &Space) -> bool {
        self.in_tile(space, Tile::WATER)
    }

    pub fn head_in_water(&self, space: &Space) -> bool {
        self.head_in(space, Tile::WATER)
    }

    fn head_in(&self, space: &Space, tile: Tile) -> bool {
        space.tile_at(self.position.offset(0., -self.size().y() * 0.4)) == tile
    }

    /// Стена вплотную сбоку, у головы или у самых ног.
    fn touches_wall(&self, space: &Space, side: i32) -> bool {
        let x = self.position.x() + f64::from(side) * (SIZE.x() * 0.5 + 1.);
        let tall = self.size().y();
        [-tall * 0.4, tall * 0.5 - 1.]
            .iter()
            .any(|dy| space.def_at(Vec2::new(x, self.position.y() + dy)).solid)
    }

    /// Колодец шириной в клетку: лапки достают до обеих стенок.
    fn in_shaft(&self, space: &Space) -> bool {
        let (x, y) = cell_of(self.position);
        [x - 1, x + 1].iter().all(|&x| space.def(x, y).solid)
    }

    /// Съезжает по узкому колодцу, распирая стенки лапками.
    pub fn is_braced(&self) -> bool {
        self.slid_from.is_some() && self.climbing && !self.on_ground
    }

    /// Под лапами шляпка гриба или резина, и она пружинит.
    fn on_cap(&self, space: &Space, ground: &impl Ground) -> bool {
        let springs = |p: Vec2| {
            let (x, y) = cell_of(p);
            space.def(x, y).bouncy && !ground.is_pressed(x, y)
        };
        self.soles().into_iter().any(springs)
    }

    /// Слоёв резины под лапами, 0 — под ними не резина или она не пружинит.
    fn rubber_layers(&self, space: &Space, ground: &impl Ground) -> usize {
        let layers = |p: Vec2| {
            let (x, y) = cell_of(p);
            let layers = (0..RUBBER_LAYERS).take_while(|&k| space.def(x, y + k).rubber);
            if ground.is_pressed(x, y) {
                0
            } else {
                layers.count()
            }
        };
        self.soles().map(layers).into_iter().max().unwrap_or(0)
    }

    fn under_rubber(&self, space: &Space) -> bool {
        let y = self.position.y() - self.size().y() * 0.5 - 2.;
        let edge = SIZE.x() * 0.35;
        [0., -edge, edge]
            .iter()
            .any(|dx| space.def_at(Vec2::new(self.position.x() + dx, y)).rubber)
    }

    /// Во сколько раз выше прыжок с того, на чём герой стоит.
    fn spring(&self, space: &Space, ground: &impl Ground) -> f64 {
        match self.rubber_layers(space, ground) {
            _ if !self.on_ground => 1.,
            0 if self.on_cap(space, ground) => CAP_JUMP_K,
            0 => 1.,
            layers => RUBBER_JUMP_K[layers - 1],
        }
    }

    fn swim(
        &mut self,
        space: &Space,
        traits: &Traits,
        up: bool,
        fresh: bool,
        down: bool,
        dt: f64,
    ) -> f64 {
        let dive = self.head_in_water(space);
        if up && !dive && fresh {
            // У поверхности — выпрыгнуть на берег.
            return -JUMP * 0.85;
        }
        let quick = if self.breathes_water() {
            PENGUIN_DIVE_K
        } else {
            traits.swim
        };
        let floats = self.is(Form::Penguin) && self.shape.left <= 0.;
        let target = if floats {
            // Срок вышел под водой: пингвин всплывает сам.
            if dive {
                -SWIM_UP * quick
            } else {
                0.
            }
        } else if !dive && !down {
            0.
        } else if up {
            -SWIM_UP * quick
        } else if down {
            SWIM_DOWN * quick
        } else {
            SWIM_SINK
        };
        move_toward(self.velocity.y(), target, SWIM_ACCEL * dt)
    }

    /// Саламандра в лаве плывёт, как котик в воде, а когда срок вышел — всплывает сама.
    fn swim_in_lava(&self, space: &Space, up: bool, fresh: bool, down: bool, dt: f64) -> f64 {
        let dive = self.head_in(space, Tile::LAVA);
        if up && !dive && fresh {
            return -JUMP * 0.85;
        }
        let floats = self.is(Form::Salamander) && self.shape.left <= 0.;
        let target = match dive {
            true if floats || up => -SWIM_UP,
            false if floats || !down => 0.,
            _ if up => -SWIM_UP,
            _ if down => SWIM_DOWN,
            _ => SWIM_SINK,
        };
        move_toward(self.velocity.y(), target, SWIM_ACCEL * dt)
    }

    /// Скорость прыжка на ступеньку перед носом. 0 — прыгать незачем или опасно. `floats` — котик плывёт у берега.
    fn hop_speed(&self, space: &Space, traits: &Traits, way: i32, floats: bool) -> f64 {
        use crate::body::SLOPE_STEP;
        let rests = self.on_ground || floats;
        if !traits.auto_step || !rests || self.on_liana || way == 0 {
            return 0.;
        }
        // Меряем телом: на горку и полублок котик шагает сам, прыгать незачем.
        let blocked = |dx: f64, up: f64| {
            let corner = self.position - self.size() * 0.5;
            let moved = corner.offset(dx, 0.).offset(0., -up);
            space.blocked_from(Walker::Hero, moved, self.size())
        };
        let ahead = f64::from(way);
        let step = blocked(ahead, 0.) && blocked(ahead, SLOPE_STEP);
        if !step || blocked(0., TILE + 1.) || blocked(ahead, TILE + 1.) {
            return 0.;
        }
        // За ступенькой должна быть земля или вода раньше лавы и опасного обрыва.
        let lands = |dx: i32| {
            (0..FALL_SAFE_TILES as i32 + 2)
                .map(|dy| space.neighbor(self.position, dx, dy - 1))
                .find(|&tile| {
                    let solid = space.catalog.tile(tile).solid;
                    solid || matches!(tile, Tile::LAVA | Tile::WATER)
                })
                .is_some_and(|tile| tile != Tile::LAVA)
        };
        let hop = sqrt(2. * GRAVITY * traits.world_gravity * AUTO_STEP_RISE);
        let able = JUMP * traits.world_jump >= hop;
        if able && (1..=AUTO_STEP_LAND).all(|k| lands(way * k)) {
            hop
        } else {
            0.
        }
    }

    /// Отскок от шляпки гриба и резины.
    fn bounce_up(
        &mut self,
        space: &Space,
        ground: &impl Ground,
        traits: &Traits,
        impact: f64,
        held: bool,
    ) {
        if !self.on_cap(space, ground) {
            return;
        }
        let layers = self.rubber_layers(space, ground);
        let push = impact.max(JUMP);
        let up = if layers > 0 {
            // С зажатым прыжком резина раскачивает до потолка своего слоя.
            let top = RUBBER_BOUNCE_MAX[layers - 1];
            if held {
                (push * RUBBER_PUMP_K[layers - 1]).clamp(JUMP, top)
            } else if impact >= RUBBER_BOUNCE_MIN {
                (impact * RUBBER_BOUNCE_K[layers - 1]).min(top)
            } else {
                return;
            }
        } else if held {
            (push + 60.).clamp(JUMP, CAP_BOUNCE_MAX)
        } else if impact >= CAP_BOUNCE_MIN {
            (impact * CAP_BOUNCE_K).min(CAP_BOUNCE_MAX)
        } else {
            return;
        };
        // Шляпка гасит падение целиком, резина только смягчает.
        if let Some(from) = self.fall_from.filter(|_| layers > 0) {
            self.land(space, ground, traits, self.position.y() - from);
            if self.is_dead() {
                return;
            }
        }
        self.velocity.y = -up as f32;
        self.on_ground = false;
        self.coyote = 0.;
        self.fall_from = None;
        self.bounce_air = true;
        if layers > 0 {
            // Сильнее всего бьёт самый толстый слой.
            let most = RUBBER_BOUNCE_MAX[RUBBER_BOUNCE_MAX.len() - 1];
            self.feats.bounced = Some(up / most);
            self.start_tramp(layers);
        } else {
            self.feats.sprang = true;
        }
    }

    /// Отскок или прыжок с резины в столько слоёв: серия батута идёт дальше или начинается отсюда, и прыжок
    /// меряют от этого места (`_tramp_start`).
    fn start_tramp(&mut self, layers: usize) {
        let y = self.position.y();
        let (best, thickest) = self
            .tramp
            .map_or((0., 0), |tramp| (tramp.best, tramp.layers));
        self.tramp = Some(Tramp {
            from: y,
            top: y,
            best,
            layers: thickest.max(layers as u8),
        });
    }

    /// Серия батута: самая высокая точка после каждого отскока. Полетел, раскрыл элитры, полез, ухватился
    /// за лиану, нырнул или сел в гондолу — серия кончилась тем, что было до этого (`_tramp_tick`).
    fn follow_tramp(&mut self, space: &Space) {
        if self.tramp.is_none() {
            return;
        }
        let away = self.flying || self.glide.is_some() || self.climbing || self.on_liana;
        if away || self.ride.is_some() || self.in_tile(space, Tile::WATER) {
            self.end_tramp();
            return;
        }
        let y = self.position.y();
        if let Some(tramp) = &mut self.tramp {
            tramp.top = tramp.top.min(y);
            tramp.best = tramp.best.max(tramp.from - tramp.top);
        }
    }

    /// Серия кончилась: лучший прыжок — в клетках, вниз до целой (`_tramp_end`).
    fn end_tramp(&mut self) {
        if let Some(tramp) = self.tramp.take() {
            let cells = floor(tramp.best / TILE);
            let thin = i32::from(tramp.layers) < RUBBER_LAYERS;
            self.feats.tramp = Some((cells, thin));
        }
    }

    /// Резиновая стена отбрасывает. С зажатым прыжком она ещё и подкидывает.
    fn bounce_off_wall(&mut self, side: i32, held: bool) {
        let mut back = self.velocity.x().abs() * RUBBER_WALL_K;
        if held && !self.on_ground {
            back = back.max(RUBBER_WALL_KICK);
            self.velocity.y = self.velocity.y().min(-RUBBER_WALL_UP) as f32;
            self.facing = -side;
            self.fall_from = None;
            self.coyote = 0.;
        }
        self.velocity.x = (-f64::from(side) * back) as f32;
        self.wall_fly = RUBBER_WALL_FLY;
        self.wall_side = side;
        self.wall_pause = RUBBER_WALL_GAP;
        self.feats.off_wall = true;
    }

    fn hit(&mut self, amount: f64, cause: Hurt) {
        if self.safe || self.invuln > 0. || self.is_dead() {
            return;
        }
        self.hp -= amount;
        self.invuln = HIT_INVULN;
        self.hurt = Some(cause);
        self.startled |= self.nap.take().is_some();
        // Ушиб при приземлении ход не прерывает.
        if cause != Hurt::Fall {
            self.stun = HIT_STUN;
            self.feats.struck = true;
        }
    }

    /// Героя засыпало или застроило — через полторы секунды он окажется рядом.
    fn dig_out(&mut self, space: &Space, ground: &impl Ground, dt: f64) {
        self.buried_check -= dt;
        if self.buried_check > 0. {
            return;
        }
        self.buried_check = BURIED_CHECK;
        let size = self.size();
        let core = Vec2::new(size.x() - BURIED_INSET * 2., size.y() - BURIED_INSET * 2.);
        let settled = self.nap.is_some() || self.ride.is_some() || self.indoors;
        // Песок ящерице не могила.
        let walker = if self.is(Form::Lizard) {
            Walker::Lizard
        } else {
            Walker::Hero
        };
        if settled || !space.blocked(walker, self.position, core) {
            self.buried = 0.;
            return;
        }
        self.buried += BURIED_CHECK;
        if self.buried >= BURIED_WAIT {
            self.buried = 0.;
            let taken = |x, y| ground.is_occupied(x, y);
            if let Some(spot) = space.free_spot(self.position, size, BURIED_RADIUS, taken) {
                self.teleport(spot);
            }
        }
    }

    fn breathe(&mut self, space: &Space, traits: &Traits, dt: f64) {
        let full = MAX_AIR * traits.air;
        if self.breathes_water() {
            (self.air, self.drown) = (full, 0.);
            return;
        }
        // Комната может стоять и над прудом, и над лавой.
        if self.indoors || !self.head_in_water(space) {
            self.air = (self.air + AIR_REFILL * traits.air * dt).min(full);
            self.drown = 0.;
            return;
        }
        self.air = (self.air - dt).max(0.);
        if self.air <= 0. {
            self.drown += dt;
            if self.drown >= 1. {
                self.drown = 0.;
                self.hit(DROWN_DMG, Hurt::Drown);
            }
        }
    }

    /// Высоту падения считаем с места, где герой полетел камнем.
    fn fall(&mut self, space: &Space, ground: &impl Ground, traits: &Traits) {
        let y = self.position.y();
        if let Some(from) = self.slid_from.filter(|_| self.on_ground) {
            let tiles = round((y - from) / TILE);
            if f64::from(tiles) > traits.safe_fall {
                self.feats.landed = Some(Landing::Shaft(tiles));
            }
        }
        let falling = self.velocity.y() > FALL_FREE_SPEED;
        let floats = self.flying || self.glide.is_some() || self.climbing || self.indoors;
        if floats || self.in_tile(space, Tile::WATER) || self.swims_in_sand(space) {
            self.fall_from = None;
        } else if self.on_ground {
            if let Some(from) = self.fall_from.take() {
                self.land(space, ground, traits, y - from);
            }
        } else if !falling {
            self.fall_from = None;
        } else if self.fall_from.is_none() {
            // Скорость FALL_FREE_SPEED набирается за v² / 2g от вершины, их и добавляем.
            self.fall_from = Some(y - FALL_FREE_SPEED * FALL_FREE_SPEED / (2. * GRAVITY));
        }
        // Сел без падения камнем — мягкость после зелья больше ни к чему.
        self.soft &= !self.on_ground;
        // Встал на лапы: отскоки кончились, а с ними и серия батута.
        if self.on_ground {
            self.bounce_air = false;
            self.end_tramp();
        }
    }

    /// Урон тот же, что и в Godot, а `feats.landed` говорит, почему его нет или сколько его было.
    fn land(&mut self, space: &Space, ground: &impl Ground, traits: &Traits, height: f64) {
        if self.lands_softly() {
            self.soft = false;
            return;
        }
        let tiles = f64::from(round(height / TILE));
        if self.cushion > 0. {
            if tiles > floor(traits.safe_fall).into() && self.invuln <= 0. {
                self.feats.cushioned = Some(tiles as i32);
            }
            return;
        }
        let whole = tiles as i32;
        // С такой высоты котик не ушибся бы ни на чём, а удары и так не проходят. Без подарка «Мягкие
        // подушечки» было бы больно — об этом и скажем.
        if tiles <= traits.safe_fall || self.invuln > 0. {
            if tiles > FALL_SAFE_TILES && self.invuln <= 0. {
                self.feats.landed = Some(Landing::Pads(whole));
            }
            return;
        }
        let layers = self.rubber_layers(space, ground);
        let (safe, softness) = if layers > 0 {
            let soft = RUBBER_SAFE_TILES[layers - 1].max(traits.safe_fall);
            (soft, RUBBER_FALL_K)
        } else if self.on_cap(space, ground) {
            self.feats.landed = Some(Landing::Cap);
            return;
        } else {
            (traits.safe_fall, 1.)
        };
        let hurt = (tiles - safe) * FALL_DMG_PER_TILE * softness * traits.world_fall_damage;
        let (x, y) = cell_of(self.feet(0.));
        if layers > 0 && tiles <= safe {
            // Резину хвалим за настоящее падение, а не за каждый отскок подряд.
            if !self.bounce_air && traits.world_fall_damage > 0. {
                self.feats.landed = Some(Landing::Rubber(whole));
            }
            return;
        }
        if let Some(kind) = ground.softness(x, y).filter(|_| layers == 0) {
            self.feats.landed = Some(Landing::Soft(kind));
            return;
        }
        if layers == 0 && self.lands_on_slope(space, traits.gear) {
            self.feats.eased = Some(whole);
        } else if hurt > 0. {
            self.feats.fell = Some(layers > 0);
            let hp = self.hp;
            self.hit(hurt, Hurt::Fall);
            if self.hp < hp && !self.is_dead() {
                self.feats.landed = Some(if layers > 0 {
                    let plain = (tiles - traits.safe_fall) * FALL_DMG_PER_TILE;
                    let without = plain * traits.world_fall_damage;
                    Landing::Softened(whole, hurt as i32, without as i32)
                } else {
                    Landing::Hurt(whole, hurt as i32)
                });
            }
        }
    }

    fn touch_lava(&mut self, space: &Space, traits: &Traits, dt: f64) {
        let is_safe = self.indoors || self.is_fireproof();
        if self.is_dead() || is_safe || !self.in_tile(space, Tile::LAVA) {
            self.burn = LAVA_BITE_GAP;
            return;
        }
        self.feats.scorched = true;
        self.burn = (self.burn + dt).min(LAVA_BITE_GAP);
        // Пока удары не проходят, ожог ждёт.
        if self.burn >= LAVA_BITE_GAP && self.invuln <= 0. {
            self.burn = 0.;
            self.hit(LAVA_BITE * traits.lava, Hurt::Lava);
        }
    }
}
