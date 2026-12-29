//! Из выделенной области в свой альбом. До успешной записи на диск
//! палитра и открытые миры видят прежний список.
use super::{area::Choice, icons::Icons, Device, Scene};
use crate::{scene::name::Name, tr::Lang, worlds, App, Button};
use mur_glitch_core::editor::{
    palette::{Palette, Tool},
    sketches::Album,
};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

/// Окошко имени, которое пишут наброску. Сам он уже в альбоме.
pub(in crate::scene) struct Naming {
    pub id: i64,
    /// Его только что вырезали с карты.
    fresh: bool,
    pub name: Name,
}

impl Naming {
    fn new(id: i64, title: &str, fresh: bool, lang: Lang) -> Self {
        let heading = if fresh {
            "Набросок в альбоме. Как его назвать?"
        } else {
            "Новое имя наброска"
        };
        Self {
            id,
            fresh,
            name: Name::new(title, [heading, "Имя наброска"], lang),
        }
    }
}

/// Имя, которое альбом даёт сам, на языке игрока: «Sketch 3» вместо «Набросок 3» (`Sketches.next_title`). Такое уже
/// есть — следующее по счёту. `None` — игрок говорит по-русски.
fn own_title(lang: Lang, album: &Album, id: i64) -> Option<String> {
    let title = album.find(id)?.text("title", "");
    let first: i64 = title.strip_prefix("Набросок ")?.parse().ok()?;
    for number in first.. {
        let own = lang.say(&format!("Набросок {number}"))?;
        let mut titles = album.entries().iter().map(|entry| entry.text("title", ""));
        if titles.all(|title| title != own) {
            return Some(own);
        }
    }
    None
}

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

    pub(in crate::scene) fn sketch_name(&self) -> Option<&Name> {
        let naming = self.editor.as_ref()?.name.as_ref()?;
        Some(&naming.name)
    }

    pub(in crate::scene) fn sketch_name_mut(&mut self) -> Option<&mut Name> {
        let naming = self.editor.as_mut()?.name.as_mut()?;
        Some(&mut naming.name)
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
                let naming = Naming::new(id, title, false, scene.lang);
                e.release_all(&scene.world);
                e.name = Some(naming);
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
        let is_added = next.add(sketch, id, worlds::unix_now());
        if let Some(title) = own_title(scene.lang, &next, id) {
            next.rename(id, &title);
        }
        if !is_added || worlds::write_album(&self.worlds, &scene.sketches, &next).is_err() {
            scene.say("Альбом не записался. Рамка осталась на карте.");
            return;
        }
        let full = next.entries().len() == scene.sketches.entries().len();
        let title = next.find(id).unwrap().text("title", "");
        let naming = Naming::new(id, title, true, scene.lang);
        scene.show_album(next);
        if full {
            scene.say("В альбоме 40 набросков: самый старый ушёл, чтобы влез новый.");
        }
        scene.editor.as_mut().unwrap().name = Some(naming);
    }

    pub(in crate::scene) fn finish_sketch_name(&mut self, save: bool) {
        let Some(scene) = self.scene.as_mut() else {
            return;
        };
        let Some(naming) = scene.editor.as_mut().and_then(|e| e.name.take()) else {
            return;
        };
        if save {
            let mut next = scene.sketches.clone();
            if next.rename(naming.id, &naming.name.text) {
                if worlds::write_album(&self.worlds, &scene.sketches, &next).is_err() {
                    scene.say("Имя не записалось. В альбоме осталось прежнее.");
                    return;
                }
                scene.show_album(next);
            }
        }
        if let Some(sketch) = scene.sketches.find(naming.id) {
            let title = sketch.text("title", "");
            if naming.fresh {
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
}
