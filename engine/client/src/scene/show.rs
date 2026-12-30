//! Показ в Мурграде. Впечатления зрителей относятся к местному игроку.
//! Реплика о наряде не попадает в состояние, которое получают другие гости.
use super::{Cue, Scene, Sound};
use crate::{worlds, App};
use mur_glitch_core::{
    atelier::{
        guides::WorldGuides,
        show::{self, Score, Show},
    },
    world::{Speech, Walker, NPCS, STEP},
};

#[derive(Default)]
pub(super) struct Audience {
    shown: Show,
    praise: [Option<Speech>; NPCS.len()],
    gain: Score,
}

impl Audience {
    pub(super) fn arrive(&mut self) {
        // При перелёте смена продолжается, но облачка остаются в старом краю.
        self.praise.fill(None);
    }

    pub(super) fn speech<'a>(&'a self, npc: usize, body: &'a Walker) -> Option<&'a Speech> {
        self.praise
            .get(npc)
            .and_then(Option::as_ref)
            .or(body.speech.as_ref())
    }

    fn step(&mut self, npc: usize, body: &Walker) {
        let Some(line) = &mut self.praise[npc] else {
            return;
        };
        line.age += STEP;
        line.left -= STEP;
        // Новая реплика, например ответ на E, вытесняет похвалу.
        if line.left <= 0.
            || body
                .speech
                .as_ref()
                .is_some_and(|other| other.age < line.age)
        {
            self.praise[npc] = None;
        }
    }
}

impl Scene {
    pub(super) fn hear_show(&mut self) {
        if self.world.is_workshop() || !self.has_local_hero() {
            return;
        }
        // Где рисунки скрыты у всех, хвалить нечего.
        let Some(cells) = self.own_sewn().chest else {
            return;
        };
        let hero = self.world.hero.position;
        let day = self.world.clock.day;
        let all = self.world.villagers.len();
        for npc in 0..all.min(NPCS.len()) {
            let cat = &self.world.villagers[npc];
            self.show.step(npc, &cat.body);
            if !cat.checks_outfit()
                || !self.show.shown.notice(
                    npc,
                    &cells,
                    day,
                    hero.distance_to(cat.body.at),
                    false,
                    false,
                )
            {
                continue;
            }
            self.show.praise[npc] = Some(Speech {
                text: show::praise(npc as i64).into(),
                age: 0.,
                left: 7.,
            });
            self.show.gain.add(1);
            let count = self.show.shown.seen_on(day);
            self.say_with_ink(
                &show::thanks_note(show::shown_name(npc as i64), count, all),
                Some(0xffd9f2),
            );
            if count >= all {
                self.show.gain.award(self.world.land.biome.id());
            }
        }
    }

    fn show_awards(&mut self, received: WorldGuides, fresh: WorldGuides) {
        for biome in received.biomes() {
            let first = fresh.biomes().any(|id| id == biome);
            self.say_with_ink(&show::world_note(biome, first), Some(0xffe699));
            if first {
                self.cues.push(Cue {
                    sound: Sound::Fanfare,
                    at: None,
                    volume: -6.,
                    pitch: 1.0.into(),
                });
            }
        }
    }
}

impl App {
    pub(crate) fn finish_show(&mut self, scene: &mut Scene) {
        let gain = std::mem::take(&mut scene.show.gain);
        if gain.thanks == 0 {
            return;
        }
        self.pending_show.add(gain.thanks);
        for id in gain.guides.biomes() {
            self.pending_show.award(id);
        }
        let outstanding = self.pending_show.guides;
        if let Some(fresh) = self.store_show() {
            scene.show_awards(outstanding, fresh);
        } else {
            scene.say("Счёт показа не записался. При сохранении попробую ещё раз.");
        }
    }

    fn store_show(&mut self) -> Option<WorldGuides> {
        let fresh =
            worlds::show::record(&self.worlds, self.saves.as_deref(), self.pending_show).ok()?;
        self.pending_show = Score::default();
        Some(fresh)
    }

    pub(crate) fn retry_show(&mut self) {
        if self.pending_show.thanks == 0 {
            return;
        }
        let rewards = self.pending_show.guides;
        if let Some(fresh) = self.store_show() {
            if let Some(scene) = &mut self.scene {
                scene.show_awards(rewards, fresh);
            }
        }
    }
}
