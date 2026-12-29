//! Подсказки кнопок под мышью (EditorPanel.tip_text и _draw_tip).
use super::{inside, panel::Layout, text, toolbar::Command, Action, Area, Canvas, Device, Scene};
use crate::title;

impl Scene {
    fn editor_tip(&self) -> Option<(Area, &'static str)> {
        if self.device != Device::Keys || self.has_window() || self.editor.is_none() {
            return None;
        }
        let hot = |r| inside(r, self.pointer);
        for (r, action) in self.editor_bar() {
            if hot(r) {
                let tip = match action {
                    Action::Editor => "Пройтись котиком (C)",
                    Action::ZoomOut => "Отдалить (-)",
                    Action::ZoomIn => "Приблизить (+)",
                    Action::WorkshopClock => "Сменить время суток (T)",
                    Action::Close => "Открыть меню (Esc)",
                    _ => return None,
                };
                return Some((r, tip));
            }
        }
        for (cmd, r) in self.toolbar().into_iter().flatten() {
            if hot(r) {
                let tip = match cmd {
                    Command::Brush => "Кисть (B)",
                    Command::Eraser => "Ластик (X)",
                    Command::Hand => "Рука (H)",
                    Command::Frame => "Выделить область (G)",
                    Command::Seed => "Сеятель (V) · Ещё раз для смены густоты",
                    Command::Smaller => "Уменьшить кисть ( [ )",
                    Command::Larger => "Увеличить кисть ( ] )",
                    Command::Undo => "Отменить мазок (Ctrl+Z)",
                    Command::Redo => "Вернуть мазок (Ctrl+Y)",
                    Command::Flip => "Набросок зеркально (F)",
                    Command::Latest => "Взять последний набросок (Ctrl+V)",
                };
                return Some((r, tip));
            }
        }
        let layout = Layout::new(self);
        if hot(layout.show) {
            return Some((layout.show, "Показать или свернуть палитру (P)"));
        }
        if hot(layout.pipette) {
            return Some((layout.pipette, "Взять кисть с карты (Q)"));
        }
        if let Some([name, remove]) = layout.actions {
            // Под этими кнопками стоит имя выбранного наброска.
            // Оставляем его видимым и при подтверждении удаления.
            if hot(name) {
                return Some((layout.plate, "Дать наброску другое имя"));
            }
            if hot(remove) {
                return Some((layout.plate, "Убрать набросок из альбома"));
            }
        }
        let tips = [
            "Заполнить рамку выбранной кистью (Enter)",
            "Стереть всё внутри рамки (Delete)",
            "Скопировать область в наброски (Ctrl+C)",
            "Снять рамку (Esc)",
        ];
        self.area_buttons()?
            .into_iter()
            .zip(tips)
            .find(|&(r, _)| hot(r))
    }

    pub(super) fn draw_editor_tip(&self, canvas: &mut Canvas) {
        let Some(([x, y, _, h], tip)) = self.editor_tip() else {
            return;
        };
        let [left, top, right, bottom] = self.shape.insets;
        let (wide, tall) = self.shape.size;
        let lines = text::wrap(&self.tell(tip), text::fit(wide - left - right - 24));
        let width = lines.iter().map(|s| text::width(s, 1)).max().unwrap_or(0) + 12;
        let height = lines.len() as i32 * 10 + 7;
        let x = x.clamp(left + 6, (wide - right - width - 6).max(left + 6));
        // У быстрого ряда снизу места уже нет. Показываем над кнопкой.
        let below = y + h + 6;
        let y = if below + height <= tall - bottom {
            below
        } else {
            (y - height - 6).max(top)
        };
        title::panel(
            canvas,
            (x, y, width, height),
            title::BORDER,
            title::BACKGROUND,
        );
        for (i, line) in lines.iter().enumerate() {
            canvas.label(x + 6, y + 5 + i as i32 * 10, 1, line, title::TEXT);
        }
    }
}

#[test]
fn hover_explains_seed_density_only_for_the_mouse() {
    use crate::scene::tests::terrace;
    use mur_glitch_core::world::Pace;

    let mut scene = terrace();
    scene.world.clock.pace = Pace::Workshop;
    scene.world.hero.safe = true;
    assert!(scene.toggle_editor());
    scene.play_with(Device::Keys);
    let (_, button @ [x, y, w, h]) = scene
        .toolbar()
        .unwrap()
        .into_iter()
        .find(|&(cmd, _)| cmd == Command::Seed)
        .unwrap();
    scene.pointer = (x + w / 2, y + h / 2);
    assert_eq!(
        scene.editor_tip(),
        Some((button, "Сеятель (V) · Ещё раз для смены густоты"))
    );
    let (wide, tall) = scene.shape.size;
    let mut pixels = vec![0; (wide * tall) as usize];
    scene.draw_editor_tip(&mut Canvas::new(&mut pixels, (wide, tall)));
    for color in [title::TEXT, title::BORDER, title::BACKGROUND] {
        assert!(pixels.contains(&(0xff000000 | color)));
    }
    for device in [Device::Touch, Device::Gamepad] {
        scene.play_with(device);
        assert!(scene.editor_tip().is_none());
    }
    scene.play_with(Device::Keys);
    scene.open_pause();
    assert!(scene.editor_tip().is_none());
}
