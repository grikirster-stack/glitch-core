//! «В прошлый раз» (docs/adr/0039-answer-me.md, шестьдесят третий проход). Ребёнок вернулся в свой мир назавтра и не помнит, на чём
//! остановился. Поэтому история начинается, как серия мультфильма: два последних снимка из его альбома и то, что дальше.
//!
//! Снимков истории с прошлого раза не прибавилось — показывать нечего. В чужом мире этого нет: там снимают, но не помнят, чей он.
#[cfg(test)]
mod tests;

use super::{opening::EDGE, Scene};
use crate::render::Canvas;
use mur_glitch_core::{
    campaign::comic::{draw_next, SIZE},
    canvas,
    terrain::Biome,
    world::{Moment, Token},
};
use std::collections::BTreeSet;

/// Столько снимков показывают. И на столько страниц альбома назад ради них листают: каждая — файл.
const PHOTOS: usize = 2;
const PAGES: usize = 24;

pub(super) struct Lately {
    /// Номер последнего снимка: до него игрок и досмотрит.
    pub last: u32,
    /// Снимок размером с картинку и его подпись.
    photos: Vec<(Vec<u32>, String)>,
    /// Дело, на котором остановились: его картинка, та же, что на карточке «Сейчас», и слова.
    next: (Token, String),
}

impl Lately {
    pub fn frames(&self) -> usize {
        self.photos.len() + 1
    }

    /// Строки под картинками, по-русски.
    pub fn words(&self) -> impl Iterator<Item = &str> {
        let photos = self.photos.iter().map(|(_, words)| words.as_str());
        photos.chain([self.next.1.as_str()])
    }

    pub fn draw(&self, scene: &Scene, canvas: &mut Canvas, frame: usize, time: f64) {
        let Some((dots, _)) = self.photos.get(frame) else {
            let mut sketch = canvas::Canvas::default();
            let (corner, side) = draw_next(&mut sketch, time);
            let mut sky = canvas.part((EDGE, EDGE), SIZE);
            sky.sketch(&sketch.list);
            return scene.draw_token(&mut sky, self.next.0, corner, side);
        };
        for (y, row) in (EDGE..).zip(dots.chunks_exact(SIZE.0 as usize)) {
            canvas.row(y)[EDGE as usize..][..row.len()].copy_from_slice(row);
        }
    }
}

impl Scene {
    /// Показать «В прошлый раз». `seen` — до какого снимка игрок его уже досмотрел: нового нет — показывать нечего.
    pub(crate) fn open_lately(&mut self, seen: u32) {
        if let Some(lately) = self.gather_lately(seen) {
            self.show_lately(lately);
        }
    }

    fn gather_lately(&self, seen: u32) -> Option<Lately> {
        let seed = self.postcard_seed()?;
        let newest = self.album.borrow().last_number();
        // Альбом начали заново — и номера в нём тоже. А не прибавилось ни снимка — и листать его незачем.
        let seen = if seen > newest { 0 } else { seen };
        if newest == seen {
            return None;
        }
        let world = &self.world;
        // Последняя из частей, где ещё есть дело: она и есть «что дальше».
        let mut acts = world.story_page().into_iter().rev();
        let next = acts.find_map(|act| act.todos.into_iter().next())?;
        // С тем же номером мог быть и другой мир: чужие минуты ему не припишем. А о домиках остальных краёв этот край не знает.
        let hosts = Biome::ALL
            .into_iter()
            .flat_map(|land| [Moment::Hosts(land), Moment::Deed(land)]);
        let hosts = hosts.chain([Moment::Planet, Moment::Party]);
        let known: BTreeSet<String> = world
            .moments()
            .into_iter()
            .chain(hosts)
            .map(|moment| moment.words(world))
            .collect();
        let today = world.clock.day;
        let found = self.album.borrow_mut().latest(PHOTOS, PAGES, |snap| {
            snap.seed == Some(seed) && snap.day <= today && known.contains(&snap.words)
        });
        let &(last, _) = found.last().filter(|(number, _)| *number > seen)?;
        let size = (SIZE.0 as usize, SIZE.1 as usize);
        let photos = found
            .iter()
            .map(|(_, snap)| (snap.middle(size), snap.words.clone()));
        Some(Lately {
            last,
            photos: photos.collect(),
            next: (next.token, next.text),
        })
    }
}
