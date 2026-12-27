//! Из выделенной области в свой альбом. До успешной записи на диск
//! палитра и открытые миры видят прежний список.
use super::{area::Choice, icons::Icons, Canvas, Device, Scene};
use crate::{worlds, App, Button};
use mur_glitch_core::editor::{
    palette::{Palette, Tool},
    sketches::Album,
};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

mod name;
pub(super) use name::Name;

#[derive(Clone, Copy)]
pub(crate) enum AlbumAction {
    Rename,
    Delete,
}

impl Scene {
    pub(crate) fn album_pad(&self, button: Button) -> Option<AlbumAction> {
        self.editor.as_ref()?.panel.album_selection()?;
        match button {
            Button::Y => Some(AlbumAction::Rename),
            Button::X => Some(AlbumAction::Delete),
            _ => None,
        }
    }

    pub(crate) fn naming_sketch(&self) -> bool {
        self.editor.as_ref().is_some_and(|e| e.name.is_some())
    }

    pub(in crate::scene) fn draw_sketch_name(&self, canvas: &mut Canvas) {
        if let Some(name) = self.editor.as_ref().and_then(|e| e.name.as_ref()) {
            name.draw(self, canvas);
        }
    }

    pub(crate) fn on_copy_button(&self, at: (i32, i32)) -> bool {
        self.area_button(at) == Some(Choice::Copy)
    }

    pub(crate) fn pad_can_copy(&self) -> bool {
        self.editor
            .as_ref()
            .is_some_and(|e| !e.panel.open && e.panel.tools.tool() == Tool::Area && e.area.ready())
    }

    fn show_album(&mut self, next: Album) {
        let palette = Palette::new(&self.world.catalog, next.sketches());
        let icons = Icons::new(self, &next);
        self.sketches = next;
        let editor = self.editor.as_mut().unwrap();
        editor.release_all(&self.world);
        editor.panel.update_album(palette, icons);
    }
}

impl App {
    pub(crate) fn album_action(&mut self, action: AlbumAction) {
        let Some(scene) = self.scene.as_mut().filter(|s| !s.has_window()) else {
            return;
        };
        let Some(e) = scene.editor.as_mut() else {
            return;
        };
        let Some(id) = e.panel.album_selection() else {
            return;
        };
        let Some(sketch) = scene.sketches.find(id) else {
            return;
        };
        let title = sketch.text("title", "");
        match action {
            AlbumAction::Rename => {
                let mut name = Name::new(id, title);
                name.fresh = false;
                e.release_all(&scene.world);
                e.name = Some(name);
            }
            AlbumAction::Delete if !e.panel.armed(id) => {
                e.panel.delete = Some((id, Instant::now()));
                scene.say(&format!(
                    "Нажми «Удалить» ещё раз — набросок «{title}» уйдёт из альбома."
                ));
            }
            AlbumAction::Delete => {
                e.panel.delete = None;
                let mut next = scene.sketches.clone();
                if !next.remove(id)
                    || worlds::write_album(&self.worlds, &scene.sketches, &next).is_err()
                {
                    scene.say("Альбом не записался. Набросок остался на месте.");
                    return;
                }
                let message = format!("Набросок «{title}» убран из альбома.");
                scene.show_album(next);
                scene.say(&message);
            }
        }
    }

    pub(crate) fn sketch_dialog(&self) -> bool {
        self.scene.as_ref().is_some_and(|s| s.naming_sketch())
    }

    pub(crate) fn copy_sketch(&mut self) {
        let Some(scene) = self.scene.as_mut().filter(|s| !s.has_window()) else {
            return;
        };
        let Some(editor) = &scene.editor else { return };
        let Some(rect) = editor
            .area
            .rect()
            .filter(|_| editor.panel.tools.tool() == Tool::Area)
        else {
            scene.say("Сначала выдели кусок карты рамкой: инструмент «Область» (G).");
            return;
        };
        let Some(sketch) = scene.world.capture_sketch(rect) else {
            scene.say("В рамке пусто — запоминать нечего.");
            return;
        };
        // Идентификатор нужен быстрому ряду даже после перестановки записей.
        let mut next = scene.sketches.clone();
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default();
        let mut id = (now.as_micros() % i32::MAX as u128) as i64 + 1;
        while next.find(id).is_some() {
            id = id % i64::from(i32::MAX) + 1;
        }
        if !next.add(sketch, id, worlds::unix_now())
            || worlds::write_album(&self.worlds, &scene.sketches, &next).is_err()
        {
            scene.say("Альбом не записался. Рамка осталась на карте.");
            return;
        }
        let full = next.entries().len() == scene.sketches.entries().len();
        let title = next.find(id).unwrap().text("title", "");
        let name = Name::new(id, title);
        scene.show_album(next);
        if full {
            scene.say("В альбоме 40 набросков: самый старый ушёл, чтобы влез новый.");
        }
        scene.editor.as_mut().unwrap().name = Some(name);
    }

    pub(crate) fn finish_sketch_name(&mut self, save: bool) {
        let Some(scene) = self.scene.as_mut() else {
            return;
        };
        let Some(name) = scene.editor.as_mut().and_then(|e| e.name.take()) else {
            return;
        };
        if save {
            let mut next = scene.sketches.clone();
            if next.rename(name.id, &name.text) {
                if worlds::write_album(&self.worlds, &scene.sketches, &next).is_err() {
                    scene.say("Имя не записалось. В альбоме осталось прежнее.");
                    return;
                }
                scene.show_album(next);
            }
        }
        if let Some(sketch) = scene.sketches.find(name.id) {
            let title = sketch.text("title", "");
            if name.fresh {
                let hint = match scene.device {
                    Device::Touch => "Тапни его и отпусти палец на карте — встанет.",
                    Device::Keys => "Выбери его и кликни по карте — встанет.",
                    Device::Gamepad => "Выбери его и нажми RT — встанет.",
                };
                scene.say(&format!(
                    "Набросок «{title}» — в палитре, во вкладке «Наброски». {hint}"
                ));
            } else {
                scene.say(&format!("Набросок теперь называется «{title}»."));
            }
        }
    }

    pub(crate) fn sketch_char(&mut self, ch: char) {
        match ch {
            '\r' | '\n' => self.finish_sketch_name(true),
            '\u{1b}' => self.finish_sketch_name(false),
            _ => {
                let Some(name) = self
                    .scene
                    .as_mut()
                    .and_then(|s| s.editor.as_mut())
                    .and_then(|e| e.name.as_mut())
                else {
                    return;
                };
                if ch == '\u{8}' {
                    name.erase();
                } else {
                    name.text(ch);
                }
            }
        }
    }

    pub(crate) fn sketch_press(&mut self, at: (i32, i32)) {
        let Some(scene) = self.scene.as_mut() else {
            return;
        };
        let Some(name) = scene.editor.as_mut().and_then(|e| e.name.as_mut()) else {
            return;
        };
        if let Some(save) = name.press(scene.shape, scene.device, at) {
            self.finish_sketch_name(save);
        }
    }

    pub(crate) fn sketch_pad(&mut self, button: Button) {
        let Some(scene) = self.scene.as_mut() else {
            return;
        };
        let Some(name) = scene.editor.as_mut().and_then(|e| e.name.as_mut()) else {
            return;
        };
        if let Some(save) = name.pad(button) {
            self.finish_sketch_name(save);
        }
    }
}
