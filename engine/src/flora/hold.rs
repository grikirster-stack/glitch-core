//! Дерево, с которого свисает лиана. В Godot она начинается на одной высоте у любого дерева, а достаёт до неё крона
//! только у сакуры и широкого гриба: у пальмы и ели лиана висит в воздухе. Здесь пальма наклоняется к лиане, ель тянет
//! к ней лапу, а сама лиана доходит до кроны.

use super::{
    tree::{self, Tree, PAW},
    Flora, Plant,
};
use crate::{
    canvas::Canvas,
    catalog::Rgba,
    math::{round, Vec2},
    pixels::Image,
    world::Stage,
    worldgen::PlantKind,
};
use alloc::rc::Rc;

/// Настолько выше лианы ищем крону, точек. У колодца на ступеньке лиана торчит над низкой кроной — тогда ниже.
const FAR: i32 = 40;
const LOW: i32 = 16;
/// Лапа ели длиннее, чем до лианы, и нижним краем лежит на ней.
const TIP: i32 = 7;
const LAP: i32 = 2;

impl Flora {
    /// Рисует дерево, которое держит лиану. `hook` — где она начинается, от корня. Возвращает, на сколько точек выше
    /// её начать, чтобы она вышла из кроны. Меньше нуля — ниже.
    pub fn hold(&self, canvas: &mut Canvas, plant: &Plant, hook: Vec2) -> f64 {
        let is_left = hook.x < 0.;
        if plant.stage != Stage::Grown {
            self.draw(canvas, plant);
            return 0.;
        }
        let (corner, crown) = match plant.kind {
            PlantKind::Palm => {
                self.palm.draw(canvas, plant, is_left);
                let (corner, _, crown) = self.palm.parts(plant.dna, is_left);
                (corner, crown.clone())
            }
            PlantKind::Spruce => {
                let away = round(hook.x());
                let paw = self.paw(Tree::of(plant), away);
                let side = if is_left { 1 - paw.width } else { 0 };
                let sag = tree::sag(away.abs() + TIP, away.abs());
                let top = round(hook.y()) + LAP - (PAW - 1) - sag;
                let at = Vec2::new(side.into(), top.into()).offset(plant.sway, 0.);
                canvas.picture(&paw, at, Rgba::WHITE);
                self.draw(canvas, plant);
                return 0.;
            }
            _ => {
                self.draw(canvas, plant);
                let corner = Vec2::new((-tree::ROOT.0).into(), (-tree::ROOT.1).into());
                (corner, self.wood(Tree::of(plant), plant.dna).crown)
            }
        };
        let (x, y) = (round(hook.x() - corner.x()), round(hook.y() - corner.y()));
        let is_leafy = |up: &i32| (x - 2..x + 2).any(|x| crown.get(x, y - up).a > 0.5);
        let mut near = (0..FAR).chain((-LOW..0).rev());
        near.find(is_leafy).map_or(0., f64::from)
    }

    /// Лапа до лианы, что висит в `x` точках от ствола.
    fn paw(&self, tree: Tree, x: i32) -> Rc<Image> {
        let mut paws = self.paws.borrow_mut();
        if let Some((.., paw)) = paws.iter().find(|(kind, at, _)| (*kind, *at) == (tree, x)) {
            return paw.clone();
        }
        let paw = Rc::new(tree.paw(x.abs() + TIP, x < 0));
        paws.push((tree, x, paw.clone()));
        paw
    }
}
