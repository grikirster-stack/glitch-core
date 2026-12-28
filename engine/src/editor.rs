//! Редактор мастерской (scripts/world/map_editor.gd, ADR-011).
//! Центр и якоря — координаты Vector2, масштаб и время — числа GDScript.
//! Размер окна и все события указателя задаются в одних экранных координатах.

pub mod map;
pub mod palette;
mod picker;
pub mod sketches;
pub mod stroke;

use crate::{
    body::{cell_of, TILE},
    godot::Variant,
    math::{exp, pow, Vec2},
    terrain::{Biome, HEIGHT, WIDTH},
    world::{Clock, GameWorld, Pace},
};

/// Номер карты из поля мастерской (`CreativeSlots.seed_from`).
/// Пустая строка просит у клиента случайный номер от 1 до 99999.
pub fn workshop_seed(text: &str) -> Option<i64> {
    let line = text.trim_matches(|c| c <= ' ');
    if line.is_empty() {
        return None;
    }
    Some(
        line.parse::<i64>()
            .ok()
            .filter(|n| *n >= 0)
            .unwrap_or_else(|| i64::from(crate::hash::text(line))),
    )
}

/// В мастерской все края доступны с самого начала.
pub fn next_workshop_biome(biome: Biome) -> Biome {
    let index = Biome::ALL.iter().position(|&b| b == biome).unwrap();
    Biome::ALL[(index + 1) % Biome::ALL.len()]
}

const ZOOM_START: f64 = 1.6;
const ZOOM_MIN: f64 = 0.55;
const ZOOM_MAX: f64 = 4.4;
const ZOOM_STEP: f64 = 1.2;
const ZOOM_SMOOTH: f64 = 16.;
const PAN_SPEED: f64 = 720.;
const PAN_FAST: f64 = 2.5;
const PAN_GESTURE: f64 = 32.;
const DRAG_PX: f64 = 6.;

#[derive(Clone, Copy, Debug)]
struct Pinch {
    distance: f64,
    middle: Vec2,
    zoom: f64,
}

#[derive(Clone, Debug)]
pub struct Camera {
    size: Vec2,
    center: Vec2,
    zoom: f64,
    target: f64,
    /// Экранная точка и та часть мира, которую надо удержать под ней.
    anchor: Vec2,
    fixed: Vec2,
    pinch: Option<Pinch>,
}

impl Camera {
    /// Если часы идут, при первом входе редактор включает постоянный день.
    /// Выбранное игроком освещение сохраняется.
    pub fn open(size: Vec2, home: Vec2, saved: &Variant, clock: &mut Clock) -> Self {
        let fresh = saved.as_dictionary().is_none_or(|d| d.0.is_empty());
        if fresh && clock.pace == Pace::Workshop {
            clock.set_clock(2);
        }
        let number = |name, fallback| {
            let value = saved.float(name, fallback);
            if value.is_finite() {
                value
            } else {
                fallback
            }
        };
        let center = Vec2::new(number("x", home.x()), number("y", home.y()));
        let zoom = number("zoom", ZOOM_START).clamp(ZOOM_MIN, ZOOM_MAX);
        let mut camera = Self {
            size,
            center,
            zoom,
            target: zoom,
            anchor: size * 0.5,
            fixed: center,
            pinch: None,
        };
        camera.limit();
        camera
    }

    /// Положение уже текущее, масштаб — заказанный колесом, даже посреди доводки.
    /// Кисти и быстрый ряд принадлежат тому же словарю.
    pub fn write(&self, saved: &mut Variant) {
        saved.set("x", self.center.x());
        saved.set("y", self.center.y());
        saved.set("zoom", self.target);
    }

    pub fn size(&self) -> Vec2 {
        self.size
    }
    pub fn center(&self) -> Vec2 {
        self.center
    }
    pub fn zoom(&self) -> f64 {
        self.zoom
    }
    pub fn target(&self) -> f64 {
        self.target
    }
    pub fn resize(&mut self, size: Vec2) {
        self.size = size;
    }

    pub fn screen_to_world(&self, at: Vec2) -> Vec2 {
        self.center + (at - self.size * 0.5) / self.zoom
    }

    pub fn world_to_screen(&self, point: Vec2) -> Vec2 {
        (point - self.center) * self.zoom + self.size * 0.5
    }

    /// Может оказаться за краем. Проверка возможности рисовать остаётся у кисти.
    pub fn cell_at(&self, at: Vec2) -> (i32, i32) {
        cell_of(self.screen_to_world(at))
    }

    /// Левый верхний угол и размер видимого прямоугольника в мире.
    pub fn view_rect(&self) -> (Vec2, Vec2) {
        let half = self.size * 0.5 / self.zoom;
        (self.center - half, half * 2.)
    }

    fn limit(&mut self) {
        self.center.x = self.center.x.clamp(0., (WIDTH as f64 * TILE) as f32);
        self.center.y = self.center.y.clamp(0., (HEIGHT as f64 * TILE) as f32);
    }

    /// Прыжок по миникарте переносит якорь в середину нового вида.
    pub fn jump_to(&mut self, point: Vec2) {
        self.center = point;
        self.limit();
        self.anchor = self.size * 0.5;
        self.fixed = self.center;
    }

    /// Колесо меняет цель. Следующая отметка может прийти до окончания движения.
    pub fn zoom_by(&mut self, steps: f64, at: Option<Vec2>) {
        self.anchor = at
            .filter(|p| p.x.is_finite() && p.y.is_finite())
            .unwrap_or(self.size * 0.5);
        self.fixed = self.screen_to_world(self.anchor);
        // Уже за 12 отметок проходим весь диапазон. Не возводим в чрезмерную степень.
        let factor = pow(ZOOM_STEP, steps.clamp(-12., 12.));
        self.target = (self.target * factor).clamp(ZOOM_MIN, ZOOM_MAX);
    }

    /// Один кадр. Пока открыта панель или зажат Ctrl, масштаб всё равно доводится.
    pub fn tick(&mut self, dt: f64, direction: Vec2, fast: bool, blocked: bool) {
        if self.zoom != self.target {
            self.zoom = self.target + (self.zoom - self.target) * exp(-ZOOM_SMOOTH * dt);
            if (self.zoom - self.target).abs() < 0.002 {
                self.zoom = self.target;
            }
            self.center = self.fixed - (self.anchor - self.size * 0.5) / self.zoom;
        }
        if !blocked && direction != Vec2::default() {
            let speed = if fast { PAN_FAST } else { 1. };
            self.center = self.center + direction.normalized() * PAN_SPEED * speed / self.zoom * dt;
            self.target = self.zoom;
        }
        // Границы ограничивают только центр. Края кадра могут выходить за них.
        self.limit();
    }

    /// Сдвиг мышью или инструментом «Рука» после прохождения порога.
    /// Как у событий Godot, ограничение по краям применяется в конце кадра.
    pub fn drag(&mut self, delta: Vec2) {
        self.center = self.center - delta / self.zoom;
        self.target = self.zoom;
    }

    /// Два пальца на тачпаде.
    pub fn pan(&mut self, delta: Vec2) {
        self.center = self.center + delta * PAN_GESTURE / self.zoom;
        self.target = self.zoom;
    }

    pub fn begin_pinch(&mut self, a: Vec2, b: Vec2) {
        self.pinch = Some(Pinch {
            distance: a.distance_to(b).max(8.),
            middle: (a + b) * 0.5,
            zoom: self.zoom,
        });
        self.target = self.zoom;
    }

    /// Щипок меняет масштаб от исходного расстояния. Точку мира берём под
    /// предыдущей серединой пальцев: их можно сдвигать и разводить одновременно.
    pub fn pinch(&mut self, a: Vec2, b: Vec2) {
        let Some(mut pinch) = self.pinch else { return };
        let middle = (a + b) * 0.5;
        let under = self.screen_to_world(pinch.middle);
        self.zoom =
            (pinch.zoom * a.distance_to(b).max(8.) / pinch.distance).clamp(ZOOM_MIN, ZOOM_MAX);
        self.target = self.zoom;
        self.center = under - (middle - self.size * 0.5) / self.zoom;
        pinch.middle = middle;
        self.pinch = Some(pinch);
    }

    pub fn end_pinch(&mut self) {
        self.pinch = None;
    }
}

/// Средняя кнопка или «Рука». Пока указатель рядом с началом, это ещё нажатие.
#[derive(Clone, Copy, Debug)]
pub struct Drag {
    start: Vec2,
    last: Vec2,
    moved: bool,
}

impl Drag {
    pub fn start(at: Vec2) -> Self {
        Self {
            start: at,
            last: at,
            moved: false,
        }
    }

    pub fn update(&mut self, camera: &mut Camera, at: Vec2) {
        self.moved |= at.distance_to(self.start) > DRAG_PX;
        if self.moved {
            camera.drag(at - self.last);
        }
        self.last = at;
    }

    /// Пипетка или действие в исходной точке, если перетаскивание не началось.
    pub fn click(self) -> Option<Vec2> {
        (!self.moved).then_some(self.start)
    }

    /// Пипетка берёт клетку под кнопкой в момент отпускания. Система
    /// может объединить последнее движение с отпусканием.
    pub fn released_at(self, at: Vec2) -> Option<Vec2> {
        (!self.moved && at.distance_to(self.start) <= DRAG_PX).then_some(at)
    }
}

impl GameWorld {
    /// Состояние вида хранится в game.editor рядом с палитрой и кистями.
    pub fn open_editor_camera(&mut self, size: Vec2) -> Option<Camera> {
        if !self.is_workshop() {
            return None;
        }
        let saved = self
            .rest
            .get("game")
            .and_then(|game| game.get("editor"))
            .unwrap_or(&Variant::Nil);
        let camera = Camera::open(size, self.hero.position, saved, &mut self.clock);
        if saved.as_dictionary().is_none_or(|d| d.0.is_empty()) {
            self.save_editor_camera(&camera);
        }
        Some(camera)
    }

    pub fn save_editor_camera(&mut self, camera: &Camera) {
        if self.is_workshop() {
            let mut game = self.rest.take("game");
            let mut editor = game.take("editor");
            camera.write(&mut editor);
            game.set("editor", editor);
            self.rest.set("game", game);
        }
    }
}
