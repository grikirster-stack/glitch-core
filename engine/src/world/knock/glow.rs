//! Светящаяся земля в шахте (docs/adr/0039-answer-me.md, «Первый час глазами новичка»). Первый стук приходит вечером, а новичок в
//! это время обычно копает, и тени валили его за восемь секунд, пока он искал, откуда стучат. Поэтому свет у того места
//! настоящий: в темноте видно, куда ступать, а тени и Большой червь держатся поодаль. Наверху у котика двор и лампы, и там земля
//! светится, как раньше.

use super::{Knock, Stage, DEEP};
use crate::{
    body::center,
    light::{Light, LightId, RADIUS, RADIUS_PER_POWER},
    math::Vec2,
    world::GameWorld,
    worldgen::Cell,
};
use alloc::vec::Vec;
use core::mem::take;

/// Сила света: такого боятся и копатели, и Большой червь.
const POWER: f64 = 0.9;
const REACH: f64 = RADIUS + RADIUS_PER_POWER * POWER;

/// Место, которое светит, и его свет.
pub(super) type Glow = (Cell, LightId);

impl Knock {
    /// Светло ли здесь от такого места: тень, которой велели идти прямо к котику, сквозь этот свет не пойдёт.
    pub(in crate::world) fn shelters(&self, at: Vec2) -> bool {
        let is_near = |&(Cell { x, y }, _): &Glow| at.distance_to(center((x, y))) < REACH;
        self.glows.iter().any(is_near)
    }
}

impl GameWorld {
    /// Такт: зажечь свет там, где в шахте ждут ответа, и погасить, где больше не ждут. Взяли подарок под колокольчиком —
    /// шахта снова тёмная.
    pub(super) fn tend_glows(&mut self) {
        let is_new = self.knock.stage < Stage::Done;
        let spots = self.knock.witnesses.iter();
        let spots = spots.filter_map(|witness| witness.spot);
        let spots = spots.filter(|&spot| is_new && self.is_in_mine(spot, DEEP));
        let wanted: Vec<Cell> = spots.collect();
        let glows = take(&mut self.knock.glows).into_iter();
        let (mut glows, gone): (Vec<Glow>, Vec<Glow>) =
            glows.partition(|(cell, _)| wanted.contains(cell));
        for (_, light) in gone {
            self.lights.remove(light);
        }
        for cell in wanted {
            if glows.iter().all(|&(lit, _)| lit != cell) {
                let light = Light::in_cell(cell.x, cell.y, REACH, POWER);
                glows.push((cell, self.lights.add(light)));
            }
        }
        self.knock.glows = glows;
    }
}
