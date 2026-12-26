//! Прогулка котиком и возврат в редактор карты (MapEditor, Player.set_editing).
use super::{inside, GameWorld, Input};
use crate::{
    body::{cell_of, center, Walker, TILE},
    catalog::Slope,
    hero::{Hero, MAX_AIR, SIZE},
    math::Vec2,
    terrain::WIDTH,
};

/// Пока работает редактор, котик вне досягаемости плиток и датчиков.
const GHOST_Y: f64 = -480.;

impl GameWorld {
    /// Как MapEditor.stand_near: первое кольцо с полом, шаг по высоте стоит двух
    /// по горизонтали. Если пола нет, годится первая свободная клетка, даже в воде.
    pub fn stand_near(&self, point: Vec2) -> Vec2 {
        let (cx, cy) = cell_of(point);
        let space = self.space();
        let mut loose = None;
        for r in 0..=13_i32 {
            let mut best = None;
            let mut cost = i32::MAX;
            for dy in -r..=r {
                let step = if dy.abs() == r { 1 } else { 2 * r };
                let y = i64::from(cy) + i64::from(dy);
                for dx in (-r..=r).step_by(step as usize) {
                    let Some(cell) = inside(i64::from(cx) + i64::from(dx), y) else {
                        continue;
                    };
                    let at = center((cell.x, cell.y)).offset(0., -4.);
                    if self.building_at(cell).is_some() || space.blocked(Walker::Thing, at, SIZE) {
                        continue;
                    }
                    loose.get_or_insert(at);
                    let floor = space.def(cell.x, cell.y + 1);
                    let distance = dx.abs() + 2 * dy.abs();
                    if floor.solid && floor.slope == Slope::Full && distance < cost {
                        best = Some(at);
                        cost = distance;
                    }
                }
            }
            if let Some(at) = best {
                return at;
            }
        }
        loose.unwrap_or(point)
    }

    /// Выходим из кабины и гондолы, заканчиваем сон, полёт и движение. Положение
    /// на улице остаётся у героя: в файл должно попасть именно оно.
    pub fn begin_editing(&mut self) {
        if self.room().is_some() {
            self.leave_room();
        }
        let mut old = self.hero;
        let cabin = old.ride.and_then(|id| self.cable.cabin(id));
        if let Some(cabin) = cabin.filter(|cabin| !cabin.is_moving) {
            old.alight(&self.space(), cabin.floor());
        }
        // У нового движения нет зажатого прыжка, второго нажатия для полёта
        // и высоты падения. Время до следующего удара в редакторе не идёт.
        let mut hero = Hero::new(old.position);
        hero.safe = old.safe;
        hero.facing = old.facing;
        hero.hp = self.traits.max_hp;
        hero.air = MAX_AIR * self.traits.air;
        hero.invuln = old.invuln;
        hero.regen = old.regen;
        hero.claws = old.claws;
        hero.pulse = old.pulse;
        self.hero = hero;
        self.clear_editor_input();
    }

    /// Мир живёт, пока котик висит над ним. Между шагами его можно сохранять.
    pub fn step_editing(&mut self, center: Vec2) {
        let home = self.hero.position;
        self.hero.position = Vec2::new(center.x().clamp(0., WIDTH as f64 * TILE), GHOST_Y);
        let input = Input {
            busy: true,
            ..Input::default()
        };
        self.play_step(input, true);
        self.hero.position = home;
    }

    /// На прогулке котик появляется возле середины вида редактора.
    pub fn walk_from_editor(&mut self, point: Vec2) {
        self.clear_editor_input();
        let at = self.stand_near(point);
        self.hero.teleport(at);
        self.hero.on_ground = false;
        self.distracted = false;
    }

    fn clear_editor_input(&mut self) {
        self.close_bag();
        self.paws = Default::default();
        self.key = Default::default();
        self.taking = false;
        self.chopping = None;
        self.reply = None;
        self.handled = None;
        self.lift = None;
        self.plight = None;
    }
}
