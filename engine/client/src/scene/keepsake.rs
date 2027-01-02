//! Альбом истории складывает сама игра (docs/adr/0039-answer-me.md, пятьдесят четвёртый проход). Случилась важная минута
//! ([`Moment`]) — и чуть погодя, когда видно, что вышло, снимок ложится в [альбом](crate::album). Игра при этом не стоит, и
//! нажимать ничего не надо. Листают альбом в журнале, на странице «История».
//!
//! Что было раньше, чем мир открыли, уже прошло: сфотографировать это нельзя, и снимков таких нет.
//!
//! Главы кампании кончаются сразу итогом, и мир под ним стоит. Поэтому их снимают в тот же миг, а листать можно и в главном меню
//! ([`crate::title::album`]).
#[cfg(test)]
mod tests;

use super::{Scene, STEP};
use crate::{album::Snap, leaflet::SNAPSHOT};
use mur_glitch_core::{
    campaign::Chapter,
    world::{GameWorld, Moment, Port},
};
use std::collections::VecDeque;

/// Как часто спрашиваем мир, не случилось ли чего.
const LOOK: f64 = 0.25;
/// Дольше стольких секунд минуту не ждут: котик улетел или его свалили тени.
const WAITS: f64 = 15.;
/// Столько нового разом бывает, только когда мир переехал или друзья прожили это без котика. Такое не снимают.
const CROWD: usize = 3;
const FIRST: &str = "Снимок лёг в альбом! Он в журнале, на странице «История»";

/// Через сколько секунд минуту хорошо видно.
fn ripens(moment: Moment) -> f64 {
    match moment {
        Moment::Chapter(_) => 0.,
        Moment::Gift | Moment::Bloom | Moment::Meeting => 0.4,
        Moment::Luminara(_) | Moment::Word => 0.4,
        Moment::Tale(_) | Moment::OwnTale(_) => 0.8,
        // Хозяева домика договаривают последние слова.
        Moment::Hosts(_) | Moment::Deed(_) | Moment::Planet => 0.8,
        Moment::Letter(_) | Moment::RollCall | Moment::Evening => 1.,
        Moment::Answer | Moment::Home | Moment::Reply | Moment::Friend(_) | Moment::Sung => 1.6,
        // На крыше котик усаживается, а ракеты взлетают не сразу.
        Moment::Party => 1.6,
        // Роща и острова за озером ещё растут, а над новым миром гаснут звёзды полёта.
        Moment::Named(_) | Moment::Cradle => 4.,
        // Поют уже последний из миров, и над табличкой рвётся салют.
        Moment::Round => 7.,
    }
}

/// Минута, которую пора снять: через сколько секунд и сколько она уже ждёт.
struct Shot {
    moment: Moment,
    left: f64,
    waits: f64,
}

pub(super) struct Keepsakes {
    /// Что уже было. В каждом краю помнят своё, поэтому отсюда ничего не пропадает.
    known: Vec<Moment>,
    port: Port,
    look: f64,
    queue: VecDeque<Shot>,
}

impl Keepsakes {
    pub fn new(world: &GameWorld) -> Self {
        Self {
            known: world.moments(),
            port: world.harbour(),
            look: 0.,
            queue: VecDeque::new(),
        }
    }
}

impl Scene {
    pub(super) fn step_keepsakes(&mut self) {
        self.keepsakes.look -= STEP;
        if self.keepsakes.look <= 0. {
            self.keepsakes.look = LOOK;
            self.watch_moments();
        }
        let is_hidden = self.stars_over() > 0. || self.world.hero.is_dead();
        let Some(shot) = self.keepsakes.queue.front_mut() else {
            return;
        };
        shot.left -= STEP;
        if shot.left > 0. {
            return;
        }
        shot.waits += STEP;
        if is_hidden && shot.waits < WAITS {
            return;
        }
        let moment = shot.moment;
        self.keepsakes.queue.pop_front();
        if !is_hidden {
            self.take_photo(moment);
        }
    }

    /// Новые минуты — в очередь. Прилетел котик — здешнее прошлое не новость, новость — только сам новый мир.
    fn watch_moments(&mut self) {
        let own = &mut self.keepsakes;
        let is_moved = std::mem::replace(&mut own.port, self.world.harbour());
        let is_moved = is_moved != own.port;
        let mut fresh = self.world.moments();
        fresh.retain(|moment| !own.known.contains(moment));
        own.known.extend(&fresh);
        let world = &self.world;
        fresh.retain(|&moment| !is_moved || moment == Moment::Cradle);
        fresh.retain(|&moment| world.has_in_view(moment));
        if fresh.len() > CROWD {
            return;
        }
        let shots = fresh.into_iter().map(|moment| Shot {
            moment,
            left: ripens(moment),
            waits: 0.,
        });
        own.queue.extend(shots);
    }

    /// Глава пройдена, и вышло лучше прежнего: на память — то, чем она кончилась.
    pub(super) fn keep_chapter(&mut self, chapter: Chapter) {
        // Последнее дело сделано только что, а в прежнем кадре над ним ещё качается стрелка «иди сюда».
        self.settle();
        self.take_photo(Moment::Chapter(chapter));
    }

    /// Письмо прожито. В него входят сколько угодно раз, а снимок на память нужен один.
    pub(super) fn keep_letter(&mut self, letter: Chapter) {
        let caption = Moment::Chapter(letter).words(&self.world);
        if !self.album.borrow_mut().has(&caption) {
            self.keep_chapter(letter);
        }
    }

    /// Щёлк. О первом снимке истории говорит лента, об остальных — альбом сам.
    fn take_photo(&mut self, moment: Moment) {
        let dots = match moment {
            // Семерых видно только в телескоп. Семечко посадил друг — у его телескопа и снимок.
            Moment::Meeting => self.meeting_shot(),
            _ => Some(self.snapshot()),
        };
        let Some(dots) = dots else {
            return;
        };
        let snap = Snap {
            words: moment.words(&self.world),
            day: self.world.clock.day,
            seed: self.postcard_seed(),
            wide: SNAPSHOT.0 as usize,
            dots,
        };
        // Итог главы ленту закрывает, а альбом после него ждёт в меню: о журнале скажут, когда начнётся сама история.
        let chapters = Chapter::every().map(|chapter| Moment::Chapter(chapter).words(&self.world));
        let chapters: Vec<String> = chapters.collect();
        let is_story = !matches!(moment, Moment::Chapter(_));
        let is_first = is_story && self.album.borrow_mut().has_only(&chapters);
        self.album.borrow_mut().add(snap);
        if is_first {
            self.say(FIRST);
        }
    }
}
