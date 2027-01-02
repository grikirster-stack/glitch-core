//! Приближение камеры (scripts/ui/view_zoom.gd): ближе — рассмотреть, дальше — увидеть картину целиком.
//!
//! Ступеней четыре, и на каждой точка мира занимает целое число точек экрана: рисунок остаётся ровным. Между ними
//! камера бывает, только пока едет или пока игрок держит щипок.
//!
//! Дважды камера отъезжает сама: в начале новой игры, чтобы показать двор у Большого дерева или Город котиков, и на
//! атомном взрыве, когда воронка шире экрана.
use super::Scene;
use mur_glitch_core::{
    art::SIZE,
    body::center,
    math::{smoothstep, Vec2},
    profile::Profile,
    terrain,
    worldgen::house::Kind,
};

/// Во сколько раз мир крупнее обычного: от вдвое дальше до вдвое ближе, как в Godot.
const STEPS: [f64; 4] = [FAR, 1., 1.5, 2.];
const FAR: f64 = 0.5;
/// Обычный вид в числах Godot (`ViewZoom.DEFAULT`): поле профиля у нас общее.
const USUAL: f64 = 2.2;
/// Скорость, с которой камера едет к ступени, 1/с: за 0,2 с проходит 95 % пути.
const SMOOTH: f64 = 14.;
/// Ближе этого ступень уже достигнута.
const CLOSE: f64 = 0.004;
/// Столько секунд виден общий план, и за столько камера подъезжает от него к котику.
const HOLDS: f64 = 1.4;
const COMES: f64 = 2.6;
/// На столько клеток выше лагеря середина Большого дерева (`HomeYard.INTRO_H`).
const TREE: i32 = 11;
/// На столько клеток выше улицы смотрят, чтобы ратуша поместилась в кадр.
const ROOFS: i32 = 8;

/// Щипок: расстояние между пальцами и приближение в его начале.
#[derive(Clone, Copy)]
struct Pinch {
    apart: f64,
    from: f64,
}

/// Общий план: сколько его уже видно и насколько от котика до того места, куда смотрит камера.
#[derive(Clone, Copy)]
struct Intro {
    age: f64,
    aside: Vec2,
}

impl Intro {
    /// Какую часть пути к котику камера уже проехала.
    fn share(&self) -> f64 {
        smoothstep(0., COMES, self.age - HOLDS)
    }
}

pub(super) struct Zoom {
    /// Приближение, которое сейчас в кадре.
    shown: f64,
    /// Приближение игрока и ступень, к которой оно едет. Общий план и взрыв их не меняют.
    now: f64,
    target: f64,
    pinch: Option<Pinch>,
    intro: Option<Intro>,
    /// Котик прилетел, но из кабины ещё не вышел: край за ней он пока не видел.
    pub is_landing: bool,
    /// Недокрученная доля ступени: точное колесо и тачпад присылают деления по частям.
    turned: f64,
    /// «Колесо мыши: зум»: колесо приближает, а ячейки листает вместе с Ctrl.
    pub by_wheel: bool,
    /// Игрок выбрал ступень, и профиль о ней ещё не знает.
    is_new: bool,
}

impl Default for Zoom {
    fn default() -> Self {
        Self {
            shown: 1.,
            now: 1.,
            target: 1.,
            pinch: None,
            intro: None,
            is_landing: false,
            turned: 0.,
            by_wheel: false,
            is_new: false,
        }
    }
}

/// Номер ступени, к которой это приближение ближе всего. Вдвое дальше и вдвое ближе — одинаково далеко.
fn nearest(zoom: f64) -> usize {
    let gap = |step: f64| (zoom / step).ln().abs();
    let mut best = 0;
    for (i, &step) in STEPS.iter().enumerate() {
        if gap(step) < gap(STEPS[best]) {
            best = i;
        }
    }
    best
}

/// Путь от одного приближения к другому, на глаз ровный.
fn between(from: f64, to: f64, share: f64) -> f64 {
    if share >= 1. {
        to
    } else {
        from * (to / from).powf(share)
    }
}

impl Zoom {
    /// Приближение из профиля. Ноль — игрок его не менял. `true` — камера встала на другую ступень.
    fn recall(&mut self, saved: f64) -> bool {
        let step = if saved > 0. {
            STEPS[nearest(saved / USUAL)]
        } else {
            1.
        };
        if step == self.target || self.is_new {
            return false;
        }
        (self.shown, self.now, self.target) = (step, step, step);
        true
    }

    /// Игрок взялся за камеру сам: общий план окончен.
    fn take_over(&mut self) {
        if self.intro.take().is_some() {
            self.now = self.shown;
        }
    }

    fn aim(&mut self, step: f64) {
        self.take_over();
        self.is_new |= step != self.target;
        self.target = step;
    }

    /// На столько ступеней ближе, а меньше нуля — дальше.
    fn turn(&mut self, steps: f64) {
        // Повернули обратно — недокрученное в ту сторону забываем.
        if self.turned * steps < 0. {
            self.turned = 0.;
        }
        self.turned += steps;
        let whole = self.turned.trunc();
        self.turned -= whole;
        let last = STEPS.len() as i64 - 1;
        let next = nearest(self.target) as i64 + whole as i64;
        if whole != 0. {
            self.aim(STEPS[next.clamp(0, last) as usize]);
        }
    }

    /// Прошёл кадр. Ответ — приближение, которое в нём будет. `blast` — насколько взгляд занят широким взрывом.
    fn step(&mut self, seconds: f64, blast: f64) -> f64 {
        if let Some(intro) = &mut self.intro {
            intro.age += seconds;
            if intro.share() < 1. {
                return between(FAR, self.target, intro.share());
            }
            (self.intro, self.now) = (None, self.target);
        }
        if self.pinch.is_none() && self.now != self.target {
            self.now = self.target + (self.now - self.target) * (-SMOOTH * seconds).exp();
            if (self.now - self.target).abs() < CLOSE {
                self.now = self.target;
            }
        }
        between(self.now, FAR, blast)
    }
}

impl Scene {
    /// Сколько точек мира видно в кадре по ширине и по высоте.
    pub(super) fn field(&self) -> (i32, i32) {
        let scale = self.scale();
        let side = |side: i32| (f64::from(side) / scale).ceil() as i32;
        let (wide, tall) = self.shape.size;
        (side(wide), side(tall))
    }

    /// Ширина видимого мира: по ней слышно, насколько звук сбоку.
    pub fn breadth(&self) -> f64 {
        self.field().0.into()
    }

    /// Во сколько раз мир в кадре крупнее обычного. У обзора мастерской камера своя.
    pub(super) fn scale(&self) -> f64 {
        if self.editor.is_some() {
            1.
        } else {
            self.zoom.shown
        }
    }

    /// Во сколько раз рисунок подробнее кадра. Издалека точка мира меньше точки кадра, и без этого он терял бы каждую
    /// вторую.
    pub fn grain(&self) -> i32 {
        if self.scale().fract() == 0. {
            1
        } else {
            2
        }
    }

    /// Сколько точек кадра занимает такой отрезок мира.
    pub(super) fn grown(&self, side: i32) -> i32 {
        (f64::from(side) * self.scale()).round() as i32
    }

    /// Где в кадре эта точка мира.
    pub(super) fn onto(&self, (x, y): (i32, i32)) -> (i32, i32) {
        let (left, top) = self.corner();
        (self.grown(x - left), self.grown(y - top))
    }

    /// Точка мира под точкой кадра.
    pub(super) fn under(&self, (x, y): (i32, i32)) -> Vec2 {
        let ((left, top), scale) = (self.corner(), self.scale());
        let place = |corner: i32, at: i32| f64::from(corner) + f64::from(at) / scale;
        Vec2::new(place(left, x), place(top, y))
    }

    pub(super) fn obey_zoom(&mut self, profile: &Profile) {
        self.zoom.by_wheel = profile.wheel_zoom;
        if self.zoom.recall(profile.zoom) {
            self.refit();
            self.camera = self.aim();
        }
    }

    /// Небо нарисовано под размер кадра в точках мира, а он стал другим.
    pub(super) fn refit(&mut self) {
        self.sky.resize(self.field(), &self.world.clock);
    }

    /// Слушается ли сейчас камера: окно, пауза и редактор забирают колесо себе.
    fn can_zoom(&self) -> bool {
        !self.has_window() && self.editor.is_none() && !self.has_finale() && self.respite.is_none()
    }

    /// Колесо на столько делений от себя. `true` — его забрала камера, `false` — оно листает ячейки.
    pub fn wheel_zoom(&mut self, turns: f64, ctrl: bool) -> bool {
        let zooms = self.can_zoom() && ctrl != self.zoom.by_wheel;
        if zooms {
            self.zoom.turn(turns);
        }
        zooms
    }

    /// Ближе или дальше на ступень: клавиши + и −.
    pub(super) fn zoom_by(&mut self, steps: f64) {
        if self.can_zoom() {
            self.zoom.turn(steps);
        }
    }

    /// Обычный вид: средняя кнопка мыши.
    pub fn reset_zoom(&mut self) {
        if self.can_zoom() {
            self.zoom.aim(1.);
        }
    }

    pub(super) fn begin_pinch(&mut self, apart: f64) {
        self.zoom.take_over();
        self.zoom.pinch = Some(Pinch {
            apart: apart.max(1.),
            from: self.zoom.now,
        });
    }

    /// Пальцы щипка теперь на таком расстоянии: мир растёт вместе с ним.
    pub(super) fn pinch(&mut self, apart: f64) {
        if let Some(Pinch { apart: was, from }) = self.zoom.pinch {
            self.zoom.now = (from * apart / was).clamp(FAR, STEPS[STEPS.len() - 1]);
        }
    }

    /// Пальцы отпустили: камера доедет до ближайшей ступени.
    pub(super) fn end_pinch(&mut self) {
        if self.zoom.pinch.take().is_some() {
            self.zoom.aim(STEPS[nearest(self.zoom.now)]);
        }
    }

    /// Показать двор, где начинается своя новая игра: дерево с домиком и лагерь целиком.
    pub fn show_yard(&mut self) {
        if self.world.yard_stands() && !self.world.is_workshop() {
            let camp = self.world.land.camp;
            self.show_whole(center((camp.x, camp.y - TREE)));
        }
    }

    /// Показать город, в который прилетел котолёт: ратушу и пекарню. Зовём, когда котик вышел из кабины.
    pub(super) fn show_city(&mut self) {
        self.zoom.is_landing = false;
        let land = &self.world.land;
        let middle = |kind: Kind| {
            let lot = land.houses.iter().find(|lot| lot.house.kind == kind)?;
            Some(f64::from(lot.cell.x * SIZE + lot.house.cols * SIZE / 2))
        };
        let street = i32::from(land.surface[terrain::WIDTH / 2]) - ROOFS;
        let look = middle(Kind::Hall).zip(middle(Kind::Bakery));
        if let Some((hall, bakery)) = look.filter(|_| land.city.is_some()) {
            self.show_whole(Vec2::new(
                ((hall + bakery) * 0.5).round(),
                f64::from(street * SIZE),
            ));
        }
    }

    /// Общий план: камера стоит, а потом подъезжает к котику. Игрок уже смотрит издалека — показывать нечего.
    fn show_whole(&mut self, look: Vec2) {
        if self.zoom.target > FAR {
            self.zoom.intro = Some(Intro {
                age: 0.,
                aside: look - self.world.hero.position,
            });
            self.zoom.shown = FAR;
            self.refit();
            self.camera = self.aim();
        }
    }

    /// Куда смотрит камера, пока показывает общий план.
    pub(super) fn shown_whole(&self) -> Option<Vec2> {
        let intro = self.zoom.intro.as_ref()?;
        Some(self.world.hero.position + intro.aside * (1. - intro.share()))
    }

    pub(super) fn step_zoom(&mut self, seconds: f64) {
        // Щипок мог прервать не игрок: открылось окно, игру свернули.
        if self.fingers.apart().is_none() {
            self.end_pinch();
        }
        let shown = self.zoom.step(seconds, self.atoms.away());
        if shown != self.zoom.shown {
            self.look_with(shown);
        }
        if self.zoom.intro.is_some() {
            self.camera = self.aim();
        }
    }

    /// Приблизиться так, чтобы середина кадра осталась на месте, если это не край мира.
    fn look_with(&mut self, zoom: f64) {
        let middle = self.middle();
        self.zoom.shown = zoom;
        let ((wide, tall), edge) = (self.field(), self.edge());
        let place = |at: f64, side: i32, low: i32, high: i32| {
            (at - f64::from(side / 2)).clamp(low.into(), high.into())
        };
        self.camera = (
            place(middle.x(), wide, 0, edge.0),
            place(middle.y(), tall, self.roof(), edge.1),
        );
        self.refit();
    }

    /// Приближение, которое пора записать в профиль. Пока камера едет, ждём.
    pub fn zoom_to_keep(&mut self) -> Option<f64> {
        let is_calm = self.zoom.pinch.is_none() && self.zoom.now == self.zoom.target;
        if !is_calm || !std::mem::take(&mut self.zoom.is_new) {
            return None;
        }
        Some(self.zoom.target * USUAL)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        render::Canvas,
        scene::{
            paint::Gallery,
            tests::{live, terrace},
            Press,
        },
        screen::{Device, Screen, LONGEST},
        worlds, Action, App,
    };
    use mur_glitch_core::{
        body::cell_of, cat::Look, godot::ConfigFile, sky::FARTHEST, terrain::Biome,
        world::GameWorld,
    };
    use std::rc::Rc;

    /// Столько секунд камера точно успеет доехать.
    const ENOUGH: f64 = 1.;

    fn settle(scene: &mut Scene, seconds: f64) {
        for _ in 0..(seconds * 60.).ceil() as usize {
            scene.step_zoom(1. / 60.);
        }
    }

    /// Кадр, каким его увидит игрок.
    fn picture(scene: &Scene) -> Vec<u32> {
        let (wide, tall) = scene.shape.size;
        let grain = scene.grain();
        let size = (wide * grain, tall * grain);
        let mut dots = vec![0; (size.0 * size.1) as usize];
        scene.draw_land(&mut Canvas::new(&mut dots, size));
        dots
    }

    #[test]
    fn four_steps_there_and_back_and_the_picture_stays_even() {
        let mut scene = terrace();
        live(&mut scene, 0.2);
        let mut seen = Vec::new();
        for steps in [-1., -1., 1., 1., 1., 1., 0.] {
            seen.push((scene.scale(), scene.grain(), scene.field()));
            scene.zoom_by(steps);
            settle(&mut scene, ENOUGH);
        }
        assert_eq!(seen[0], (1., 1, (640, 360)));
        assert_eq!(seen[1], (0.5, 2, (1280, 720)));
        assert_eq!(seen[2], seen[1], "дальше некуда");
        assert_eq!(seen[3], seen[0]);
        assert_eq!(seen[4], (1.5, 2, (427, 240)));
        assert_eq!(seen[5], (2., 1, (320, 180)));
        assert_eq!(seen[6], seen[5], "ближе некуда");
        // На каждой ступени точка мира — целый квадрат точек рисунка.
        for steps in [0., -1., -1., -1.] {
            scene.zoom_by(steps);
            settle(&mut scene, ENOUGH);
            scene.settle();
            let side = (scene.scale() * f64::from(scene.grain())) as usize;
            let dots = picture(&scene);
            let wide = (scene.shape.size.0 * scene.grain()) as usize;
            for (y, row) in dots.chunks_exact(wide).enumerate() {
                for (x, dot) in row.iter().enumerate() {
                    let corner = dots[y / side * side * wide + x / side * side];
                    assert_eq!(*dot, corner, "{side}: {x} {y}");
                }
            }
        }
    }

    #[test]
    fn the_wheel_zooms_with_ctrl_or_alone_as_the_player_likes() {
        let mut scene = terrace();
        let mut profile = Profile::read(&ConfigFile::default());
        assert!(!scene.wheel_zoom(1., false), "колесо листает ячейки");
        assert!(scene.wheel_zoom(1., true));
        assert_eq!(scene.zoom.target, 1.5);
        profile.wheel_zoom = true;
        profile.zoom = 1.5 * USUAL;
        scene.obey(&profile);
        assert!(!scene.wheel_zoom(-1., true) && scene.wheel_zoom(-1., false));
        assert_eq!(scene.zoom.target, 1.);
        // Точное колесо присылает доли деления, и обратный ход их не вспоминает.
        for _ in 0..3 {
            assert!(scene.wheel_zoom(0.3, false));
        }
        assert_eq!(scene.zoom.target, 1.);
        scene.wheel_zoom(-0.3, false);
        scene.wheel_zoom(0.3, false);
        assert_eq!(scene.zoom.target, 1.);
        scene.wheel_zoom(0.8, false);
        assert_eq!(scene.zoom.target, 1.5);
        scene.reset_zoom();
        assert_eq!(scene.zoom.target, 1.);
        // В окне колесо листает список.
        scene.open_pause();
        assert!(!scene.wheel_zoom(1., false));
        scene.zoom_by(1.);
        scene.reset_zoom();
        assert_eq!(scene.zoom.target, 1.);
    }

    #[test]
    fn the_middle_of_the_view_stays_and_the_edge_of_the_world_holds() {
        let mut scene = terrace();
        scene.world.hero.position = Vec2::new(5000., 1500.);
        scene.camera = scene.aim();
        let near = |a: Vec2, b: Vec2| a.distance_to(b) < 2.;
        let middle = scene.middle();
        for steps in [1., 1., -1., -1., -1.] {
            scene.zoom_by(steps);
            settle(&mut scene, ENOUGH);
            assert!(near(scene.middle(), middle), "{}", scene.scale());
        }
        // Котик у самого края: издалека кадр упирается в него и не показывает пустоту.
        scene.world.hero.position = Vec2::new(40., 40.);
        scene.camera = scene.aim();
        assert_eq!(scene.corner(), (0, 0));
        let (wide, tall) = (terrain::WIDTH as i32 * SIZE, terrain::HEIGHT as i32 * SIZE);
        scene.world.hero.position = Vec2::new(f64::from(wide - 40), f64::from(tall - 40));
        scene.camera = scene.aim();
        let ((left, top), field) = (scene.corner(), scene.field());
        assert_eq!((left + field.0, top + field.1), (wide, tall));
    }

    #[test]
    fn a_dot_of_the_frame_and_a_place_in_the_world_are_each_others_reverse() {
        let mut scene = terrace();
        live(&mut scene, 0.2);
        for steps in [0., -1., 1., 1., 1.] {
            scene.zoom_by(steps);
            settle(&mut scene, ENOUGH);
            scene.camera = scene.aim();
            let (x, y) = cell_of(scene.world.hero.position);
            for cell in [(x, y), (x + 5, y - 3), (x - 7, y + 2)] {
                let (u, v) = scene.place_of(cell);
                let half = scene.grown(SIZE) / 2;
                let under = scene.under((u + half, v + half));
                assert_eq!(cell_of(under), cell);
            }
            // Котик целится туда же, где клетка на рисунке.
            let press = Press {
                at: scene.onto((x * SIZE + 24, y * SIZE + 24)),
                ..Press::default()
            };
            scene.step(|_| false, press);
            assert_eq!(cell_of(scene.aimed()), (x + 1, y + 1));
        }
    }

    #[test]
    fn the_choice_lives_in_the_profile_and_godot_understands_it() {
        let dir = std::env::temp_dir().join(format!("mur-zoom-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let mut app = App::open(&dir).unwrap();
        app.scene = Some(Box::new(terrace()));
        app.key(Action::ZoomOut, true);
        app.key(Action::ZoomOut, false);
        app.advance(16);
        let saved = |app: &App| worlds::profile(&app.worlds, None).zoom;
        assert_eq!(saved(&app), 0., "камера ещё едет");
        for _ in 0..40 {
            app.advance(16);
        }
        assert!((saved(&app) - 1.1).abs() < 1e-9);
        // Рисунок подробнее кадра, а щелчки по-прежнему в точках кадра.
        assert_eq!(app.canvas(), (1280, 720));
        let mut dots = vec![0; 1280 * 720];
        app.render(&mut dots);
        assert!(dots.iter().all(|dot| dot >> 24 == 0xff));

        // Следующий мир открывается с тем же видом. Чужие числа из Godot встают на ближайшую ступень.
        let mut scene = terrace();
        let mut profile = worlds::profile(&app.worlds, None);
        scene.obey(&profile);
        assert_eq!((scene.scale(), scene.field()), (0.5, (1280, 720)));
        assert_eq!(scene.zoom_to_keep(), None, "сама игра ничего не выбирала");
        for (godot, step) in [(2.2, 1.), (3.1, 1.5), (4.4, 2.), (1.4, 0.5), (0., 1.)] {
            profile.zoom = godot;
            scene.obey(&profile);
            assert_eq!(scene.scale(), step, "{godot}");
        }
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn a_new_game_shows_the_whole_yard_and_then_comes_to_the_cat() {
        let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
        let world = GameWorld::new(31337, Biome::Meadow, player);
        let gallery = Rc::new(Gallery::new());
        let mut scene = Scene::new(gallery, world, Look(0), None);
        let calm = scene.camera;
        scene.show_yard();
        settle(&mut scene, HOLDS - 0.1);
        assert_eq!((scene.scale(), scene.field()), (FAR, (1280, 720)));
        // Дерево с домиком видно целиком: над лагерем не меньше двадцати клеток.
        let camp = scene.world.land.camp;
        let (_, top) = scene.corner();
        assert!(camp.y * SIZE - top > 20 * SIZE);
        settle(&mut scene, COMES);
        assert!(scene.scale() > FAR && scene.zoom.intro.is_some());
        settle(&mut scene, 0.2);
        let (dx, dy) = (scene.camera.0 - calm.0, scene.camera.1 - calm.1);
        assert!(scene.scale() == 1. && dx.hypot(dy) < 0.5);
        assert_eq!(scene.zoom_to_keep(), None, "профиль помнит выбор игрока");

        // Игрок сам взялся за камеру — показ окончен, и рывка нет.
        scene.show_yard();
        settle(&mut scene, HOLDS + COMES / 2.);
        let shown = scene.scale();
        scene.zoom_by(1.);
        scene.step_zoom(0.);
        assert!((scene.scale() - shown).abs() < 1e-9);
        settle(&mut scene, ENOUGH);
        assert_eq!(scene.scale(), 1.5);

        // Смотрит издалека — показывать нечего.
        scene.zoom.target = FAR;
        scene.show_yard();
        assert!(scene.zoom.intro.is_none());
    }

    #[test]
    fn a_new_game_from_the_menu_opens_with_the_yard_and_a_place_on_the_map_does_not() {
        let dir = std::env::temp_dir().join(format!("mur-yard-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let mut app = App::game(&dir).unwrap().at_menu();
        app.has_overture = true;
        for (cell, canvas) in [(None, (1280, 720)), (Some((500, 80)), (640, 360))] {
            let player = worlds::player(&app.profile, app.home);
            app.begin(GameWorld::new(31337, Biome::Meadow, player), cell);
            // Сперва картинки: первый мир, как и глава, с них и начинается.
            assert!(app.scene.as_ref().unwrap().has_opening() && app.back());
            assert_eq!(app.canvas(), canvas);
            let mut dots = vec![0; canvas.0 * canvas.1];
            app.render(&mut dots);
            assert!(dots.iter().all(|dot| dot >> 24 == 0xff));
        }
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn a_landing_in_the_city_shows_its_roofs_when_the_cat_steps_out() {
        let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
        let gallery = Rc::new(Gallery::new());
        for (biome, has_city) in [(Biome::City, true), (Biome::Snow, false)] {
            let world = GameWorld::new(31337, biome, player);
            let mut scene = Scene::new(gallery.clone(), world, Look(0), None);
            scene.arrive();
            assert_eq!(scene.scale(), 1., "из кабины города не видно");
            scene.step_room();
            assert_eq!(scene.zoom.intro.is_some(), has_city);
            assert!(!scene.zoom.is_landing);
            if has_city {
                let frame = scene.frame();
                let hall = |kind| {
                    let mut lots = scene.world.land.houses.iter();
                    lots.find(|lot| lot.house.kind == kind).unwrap().cell
                };
                for kind in [Kind::Hall, Kind::Bakery] {
                    let at = center((hall(kind).x, hall(kind).y));
                    assert!(frame.contains(at.x, at.y), "{kind:?}");
                }
            }
        }
    }

    #[test]
    fn the_sky_has_stars_for_the_farthest_view_of_the_longest_phone() {
        let mut scene = terrace();
        for size in [(4000, 360), (360, 4000)] {
            let screen = Screen {
                size,
                ..Screen::default()
            };
            scene.fit(screen.frame(), Device::Touch);
            scene.zoom_by(-1.);
            settle(&mut scene, ENOUGH);
            let (wide, tall) = scene.field();
            assert!(wide <= FARTHEST.0 && tall <= FARTHEST.1);
            scene.settle();
            assert!(picture(&scene).iter().all(|dot| dot >> 24 == 0xff));
        }
        assert_eq!(scene.field().1, 2 * LONGEST.1);
    }
}
