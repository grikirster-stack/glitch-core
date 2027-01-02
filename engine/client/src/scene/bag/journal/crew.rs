//! Страница «Кто есть кто» (docs/adr/0039-answer-me.md, шестьдесят девятый проход): семёрка в полный рост, а рядом имя, позывной и кем кто
//! был. Тронул котика — он подпрыгнет, помашет и звякнет: у каждого свой звоночек, тот же, что на перекличке.
#[cfg(test)]
mod tests;

use super::{Area, Journal, Leaf, Line, Scene, Spot, GOLD, TEXT, WHOLE};
use crate::{atlas, render::Canvas, text::wrap};
use mur_glitch_core::{
    canvas,
    lore::{Tales, ROLES},
    math::Vec2,
    seven::{Act, Friend, CALLED},
    sound::{Cue, Sound},
};
use std::f64::consts::TAU;

/// Место котика слева от слов: сами слова начинаются отсюда, а соседи стоят ближе к краю и дальше от него по очереди, чтобы шапки
/// не задевали чужих лапок.
const INSET: i32 = 46;
const STANDS: [i32; 2] = [12, 31];
/// Столько точек нужно котику вместе с шапкой.
const TALL: i32 = 33;

impl Scene {
    pub(super) fn lay_crew(&self, leaf: &mut Leaf, tales: &Tales) {
        leaf.say("Кто есть кто", GOLD);
        leaf.gap();
        let (lang, plan) = (self.lang, self.shelves());
        let block = (TALL + plan.line() - 1) / plan.line();
        for (role, cat) in tales.crew().iter().enumerate() {
            let name = cat.full_name_in(lang.tongue());
            let callsign = lang.quote(lang.text(cat.callsign));
            let who = format!("{callsign} — {}", lang.text(ROLES[role]));
            // Вслух это одна строка.
            if leaf.letters == WHOLE {
                leaf.say(&format!("{name} {who}"), TEXT);
                continue;
            }
            let letters = leaf.letters - (INSET as usize).div_ceil(6 * plan.big as usize);
            let hue = atlas::ink(Friend::with_role(self.world.home, role).hue());
            let rows = wrap(&name, letters).into_iter().map(|row| (row, hue));
            let rows = rows.chain(wrap(&who, letters).into_iter().map(|row| (row, TEXT)));
            let first = leaf.lines.len();
            leaf.lines.extend(rows.map(|(words, ink)| Line {
                words,
                ink,
                inset: INSET,
                ..Line::default()
            }));
            while leaf.lines.len() < first + block as usize {
                leaf.gap();
            }
            leaf.lines[first].friend = Some(role);
        }
    }

    /// Каждый, кого видно целиком: кто это и его место на странице.
    fn friends_shown(&self, journal: &Journal) -> Vec<(usize, Area)> {
        let (Area(x, y, wide, _), lines, shown) = self.journal_page(journal);
        let (first, visible) = journal.visible(&lines, shown);
        let line = self.shelves().line();
        let starts: Vec<(usize, usize)> = (lines.iter().enumerate())
            .filter_map(|(row, line)| Some((row, line.friend?)))
            .collect();
        let ends = starts
            .iter()
            .skip(1)
            .map(|&(row, _)| row)
            .chain([lines.len()]);
        let blocks = starts.iter().zip(ends);
        let whole = blocks.filter(|&(&(from, _), to)| from >= visible.start && to <= visible.end);
        whole
            .map(|(&(from, role), to)| {
                let top = y + (from - first) as i32 * line;
                (role, Area(x, top, wide, (to - from) as i32 * line - 1))
            })
            .collect()
    }

    pub(super) fn crew_spots(&self, journal: &Journal) -> impl Iterator<Item = (Spot, Area)> {
        let shown = self.friends_shown(journal).into_iter();
        shown.map(|(role, area)| (Spot::Friend(role), area))
    }

    pub(super) fn draw_crew(&self, canvas: &mut Canvas, journal: &Journal) {
        let mut sketch = canvas::Canvas::default();
        for (role, area) in self.friends_shown(journal) {
            let Area(x, y, _, tall) = area;
            let feet = Vec2::new((x + STANDS[role % 2]).into(), (y + tall - 1).into());
            let called = journal.called.filter(|&(called, _)| called == role);
            let rung = called.map(|(_, at)| journal.age - at);
            let rung = rung.filter(|age| *age < CALLED);
            // Навели мышь — он уже машет, но молчит.
            let is_hot = self.is_hot() && area.holds(self.cursor());
            let called = rung.or_else(|| is_hot.then_some(CALLED / 2.));
            let act = called.map_or(Act::Stands, Act::Called);
            let friend = Friend::with_role(self.world.home, role);
            let hue = friend.hue();
            sketch.aside(feet, |sketch| {
                // Огонёк его цвета: на тёмной странице котика видно лучше.
                sketch.disk(Vec2::new(0., -12.), 15., hue.alpha(0.16));
                if let Some(age) = rung {
                    // Звук расходится кругом.
                    let (radius, light) = (12. + 12. * age, 0.8 * (1. - age / CALLED));
                    let center = Vec2::new(0., -12.);
                    sketch.arc(center, radius, (0., TAU), 24, 1.5, hue.alpha(light));
                }
                friend.draw(sketch, journal.age, act, self.less_glitch);
            });
        }
        canvas.sketch(&sketch.list);
    }

    /// Тронули котика: он звенит своей ноткой.
    pub(super) fn ring_friend(&mut self, role: usize) {
        if let Some(journal) = &mut self.journal {
            journal.called = Some((role, journal.age));
        }
        let friend = Friend::with_role(self.world.home, role);
        self.cues.push(Cue {
            sound: Sound::KnockDing,
            at: None,
            volume: -8.,
            pitch: friend.bell().into(),
        });
    }
}
