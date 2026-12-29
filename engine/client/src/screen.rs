//! Экран устройства и чем на нём играют. Кадр занимает экран целиком: по короткой стороне точек в
//! нём столько же, сколько всегда, по длинной — сколько поместится.
use crate::{HEIGHT, WIDTH};

/// Кадр не длиннее стольких точек. Шире — по краям останутся поля.
pub(crate) const LONGEST: (i32, i32) = (1120, 640);
/// А столько точек мира помещается в него по ширине, когда камера дальше всего.
pub(crate) const FARTHEST: usize = 2 * LONGEST.0 as usize;
/// Кнопка под палец не меньше стольких миллиметров (`TouchControls.MIN_MM`) и в кадре занимает
/// столько точек, пока она обычного размера.
const THUMB: f64 = 10.;
const BUTTON: f64 = 48.;

/// Чем сейчас играют. От этого зависят кнопки на экране и слова подсказок.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Device {
    /// Пальцы на экране телефона.
    Touch,
    /// Клавиатура и мышь.
    Keys,
    Gamepad,
}

/// Экран или окно, в точках устройства.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Screen {
    pub size: (i32, i32),
    /// Точек на дюйм. Ноль — неизвестно.
    pub dpi: i32,
    /// Поля, которые закрыл вырез: слева, сверху, справа и снизу.
    pub insets: [i32; 4],
}

/// Кадр под экран, в своих точках.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Frame {
    pub size: (i32, i32),
    pub insets: [i32; 4],
    /// Масштаб слоя интерфейса Godot. На камеру мира он не влияет.
    pub ui_scale: f32,
    /// Во сколько раз кнопки крупнее обычных: под палец их мерят в миллиметрах.
    pub thumb: f64,
}

/// Кадр, под который нарисованы шлюз, атлас и окна.
pub(crate) const STAGE: Frame = Frame {
    size: (WIDTH as i32, HEIGHT as i32),
    insets: [0; 4],
    ui_scale: 1.,
    thumb: 1.,
};

impl Screen {
    /// UI._initial_scale: настройка профиля или наименьший размер,
    /// при котором основной шрифт (18 точек) занимает хотя бы 4 мм.
    pub(crate) fn ui_scale(self, saved: f64) -> f32 {
        const SCALES: [f64; 4] = [1., 1.5, 2., 2.5];
        if saved > 0. {
            // UI.snap_scale при равном расстоянии оставляет меньшую ступень.
            let mut best = SCALES[0];
            for scale in SCALES {
                if (scale - saved).abs() < (best - saved).abs() {
                    best = scale;
                }
            }
            return best as f32;
        }
        let (wide, tall) = self.size;
        if self.dpi <= 110 || wide <= 0 || tall <= 0 {
            return 1.;
        }
        // Холст Godot 1280×720 с растяжением expand, до ограничения LONGEST.
        let dot = f64::min(
            f64::from(wide) / (2 * WIDTH) as f64,
            f64::from(tall) / (2 * HEIGHT) as f64,
        );
        let ppm = f64::from(self.dpi) / 25.4 / dot;
        for scale in SCALES {
            if 18. * scale / ppm >= 4. {
                return scale as f32;
            }
        }
        2.5
    }

    pub(crate) fn frame(self) -> Frame {
        let (wide, tall) = self.size;
        if wide <= 0 || tall <= 0 {
            return STAGE;
        }
        // Сколько точек экрана в точке кадра.
        let dot = f64::min(
            f64::from(wide) / WIDTH as f64,
            f64::from(tall) / HEIGHT as f64,
        );
        let side = |side: i32, most: i32| ((f64::from(side) / dot).round() as i32).min(most);
        let [left, top, right, bottom] = self
            .insets
            .map(|inset| (f64::from(inset.max(0)) / dot).ceil() as i32);
        let size = (side(wide, LONGEST.0), side(tall, LONGEST.1));
        // Вырез больше кадра — ошибка системы, а не вырез.
        let across = if left + right < size.0 {
            [left, right]
        } else {
            [0; 2]
        };
        let down = if top + bottom < size.1 {
            [top, bottom]
        } else {
            [0; 2]
        };
        let thumb = THUMB * f64::from(self.dpi) / 25.4 / dot / BUTTON;
        Frame {
            size,
            insets: [across[0], down[0], across[1], down[1]],
            ui_scale: self.ui_scale(0.),
            thumb: thumb.clamp(1., 1.6),
        }
    }
}

impl Frame {
    /// Где в этом кадре начинается обычный: он стоит посередине.
    pub fn stage(self) -> (i32, i32) {
        let (wide, tall) = self.size;
        ((wide - STAGE.size.0) / 2, (tall - STAGE.size.1) / 2)
    }

    pub fn holds(self, (x, y): (i32, i32)) -> bool {
        (0..self.size.0).contains(&x) && (0..self.size.1).contains(&y)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn body_text_uses_the_expanded_canvas_before_the_frame_is_clipped() {
        let screen = |size, dpi| Screen {
            size,
            dpi,
            insets: [0; 4],
        };
        assert_eq!(screen((1920, 1080), 92).ui_scale(0.), 1.);
        assert_eq!(screen((720, 405), 110).ui_scale(0.), 1.);
        assert_eq!(screen((720, 405), 111).ui_scale(0.), 2.);
        assert_eq!(screen((1280, 720), 171).ui_scale(0.), 1.5);
        assert_eq!(screen((1280, 720), 172).ui_scale(0.), 2.);
        assert_eq!(screen((2340, 1080), 420).frame().ui_scale, 2.5);
        let portrait = screen((1080, 2400), 165).frame();
        assert_eq!(portrait.size.1, LONGEST.1);
        assert_eq!(portrait.ui_scale, 2.);
        assert_eq!(screen((0, 720), 420).ui_scale(0.), 1.);
    }

    #[test]
    fn a_saved_size_overrides_dpi_and_snaps_to_the_nearest_step() {
        let phone = Screen {
            size: (2340, 1080),
            dpi: 420,
            insets: [96, 0, 0, 0],
        };
        let saved = [-1., 0., 1.25, 1.26, 1.75, 2.25, 9.];
        assert_eq!(
            saved.map(|s| phone.ui_scale(s)),
            [2.5, 2.5, 1., 1.5, 1.5, 2., 2.5]
        );
        assert_eq!(Screen::default().ui_scale(2.), 2.);
    }

    #[test]
    fn the_frame_fills_any_screen_and_keeps_buttons_under_a_thumb() {
        let screen = |size, dpi, insets| Screen { size, dpi, insets }.frame();
        assert_eq!(Screen::default().frame(), STAGE);
        assert_eq!(screen((1280, 720), 0, [0; 4]), STAGE);
        // Обычный телефон 20:9 с вырезом слева.
        let phone = screen((2400, 1080), 420, [96, 0, 0, 0]);
        assert_eq!((phone.size, phone.insets), ((800, 360), [32, 0, 0, 0]));
        assert!((phone.thumb - 1.148).abs() < 0.001);
        assert_eq!(phone.stage(), (80, 0));
        assert!(phone.holds((799, 359)) && !phone.holds((800, 0)));
        // Планшет выше обычного кадра.
        assert_eq!(screen((2048, 1536), 0, [0; 4]).size, (640, 480));
        // Очень плотный экран не раздувает кнопки, а полоска окна не растягивает кадр.
        assert_eq!(screen((1280, 720), 640, [0; 4]).thumb, 1.6);
        assert_eq!(screen((4000, 360), 0, [0; 4]).size, (LONGEST.0, 360));
        assert_eq!(screen((720, 405), 0, [900, 0, 0, 0]).insets, [0; 4]);
    }
}
