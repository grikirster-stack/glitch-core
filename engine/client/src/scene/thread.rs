//! Профиль принадлежит устройству. По сети хозяин мира не может покупать нитки за гостя.
use super::{Input, Scene};
use mur_glitch_core::{paws::Event, world::LightThread};

impl Scene {
    pub(super) fn thread_hint(&self) -> Option<String> {
        if self.party.is_some() {
            return None;
        }
        let bag = &self.world.bag;
        let item = bag.selected_stack().item;
        let thread = LightThread::from_petal(item)?;
        let have = bag.count_of(item);
        self.sewing
            .repeat_hint(thread, have, self.by_touch())
            .or_else(|| thread.hint(self.light_threads, have, self.by_touch()))
    }

    pub(super) fn play_solo(&mut self, input: Input, save: impl FnOnce(u8) -> std::io::Result<u8>) {
        if let Some(thread) = self.sewing.expire(self.world.clock.seconds) {
            self.notes.dismiss(&thread.ask());
            self.arrange_notes();
        }
        if !input.hands.place {
            return self.world.play(input);
        }
        let previous = self.sewing.question();
        let mut reply = None;
        self.world.play_with_paws(input, |world| {
            let item = world.bag.selected_stack().item;
            if LightThread::from_petal(item).is_none() {
                return;
            }
            // Поворот машины, превращение и зажатая кнопка не подтверждают покупку.
            let fresh = world
                .paws
                .events
                .iter()
                .any(|e| matches!(*e, Event::Foreign { item: held, .. } if held == item));
            if fresh {
                let creative = world.is_workshop();
                reply = Some(self.sewing.press(
                    &mut world.bag,
                    &mut self.light_threads,
                    self.chest_patch.as_ref(),
                    creative,
                    world.clock.seconds,
                    save,
                ));
            }
        });
        if let (Some((thread, _)), Some(_)) = (previous, &reply) {
            self.notes.dismiss(&thread.ask());
        }
        match reply {
            Some(Ok(Some(answer))) => {
                self.cues.extend(answer.fanfare);
                // Окна ателье в этом клиенте пока нет. Нашивку можно перенести с профилем.
                let text = answer
                    .words
                    .replace("в ателье (главное меню)", "в ателье версии на Godot");
                self.say(&text);
            }
            Some(Err(_)) => {
                self.say("Не удалось сохранить нитку света. Лепестки остались в рюкзаке.")
            }
            _ => {}
        }
    }
}
