//! Вычитка окон: на языке игрока в кадре не осталось русских слов, а надписи окна целиком видны и не налезают друг на
//! друга. С `MUR_PROOF=папка` каждый прочитанный кадр, и русский тоже, ложится на диск — для глаз человека.
use super::{
    language::{is_russian, LANGUAGES},
    Paper, Scene,
};
use crate::{
    screen::{Device, Screen},
    text::{self, Label},
    tr::Lang,
};
use std::path::Path;

/// За чем играют: экран, чем играют у него обычно и что в руках сейчас. Монитор с мышью и с геймпадом, телефон с
/// вырезом, телефон покороче и планшет.
pub(in crate::scene) fn seats() -> [(Screen, Device, Device); 5] {
    let phone = |size, insets| Screen {
        size,
        dpi: 420,
        insets,
    };
    [
        (Screen::default(), Device::Keys, Device::Keys),
        (Screen::default(), Device::Keys, Device::Gamepad),
        (
            phone((2400, 1080), [96, 0, 0, 0]),
            Device::Touch,
            Device::Touch,
        ),
        (phone((1920, 1080), [0; 4]), Device::Touch, Device::Touch),
        (phone((2048, 1536), [0; 4]), Device::Touch, Device::Touch),
    ]
}

/// Убрать из ленты всё, что в ней уже сказано.
pub(in crate::scene) fn hush(scene: &mut Scene) {
    scene.notes.clear();
    scene.arrange_notes();
}

/// Положить кадр в папку из `MUR_PROOF`. Без неё ничего не делает.
pub(in crate::scene) fn keep(place: &str, dots: &[u32], (wide, tall): (i32, i32)) {
    if let Some(folder) = std::env::var_os("MUR_PROOF") {
        let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
        let file = format!("{place}-{wide}x{tall}.bgra");
        std::fs::write(Path::new(&folder).join(file), bytes).unwrap();
    }
}

/// Замечания к одному окну. Собираем все сразу, чтобы не чинить по одному.
pub(in crate::scene) struct Proof {
    window: &'static str,
    /// Это написал сам игрок: такое и на чужом языке остаётся как есть.
    typed: &'static [&'static str],
    wrong: Vec<String>,
}

impl Proof {
    pub fn new(window: &'static str) -> Self {
        Self {
            window,
            typed: &[],
            wrong: Vec::new(),
        }
    }

    /// Слова, которые набрал игрок: имена котиков, миров и набросков.
    pub fn typed(window: &'static str, typed: &'static [&'static str]) -> Self {
        Self {
            typed,
            ..Self::new(window)
        }
    }

    /// Русское слово, которого никто не набирал. Буквы на клавишах — не слова.
    fn is_left(&self, words: &str) -> bool {
        let mut words = words.to_lowercase().replace("абв", "");
        for typed in self.typed {
            words = words.replace(&typed.to_lowercase(), "");
        }
        let letters = words.chars().filter(|letter| letter.is_alphabetic());
        is_russian(&words) && letters.count() > 1
    }

    /// Прочитать, что нарисовано сейчас.
    pub fn read(&mut self, scene: &mut Scene, step: &str) {
        let (lang, keeps) = (scene.lang, std::env::var_os("MUR_PROOF").is_some());
        let is_ours = lang == Lang::default();
        if is_ours && !keeps {
            return;
        }
        let place = format!("{}-{}-{:?}-{step}", self.window, lang.code(), scene.device);
        scene.settle();
        let size @ (wide, tall) = scene.shape.size;
        let mut dots = vec![0; (wide * tall) as usize];
        let start = dots.as_ptr() as usize;
        let mut canvas = Paper::new(&mut dots, size);
        canvas.lang = lang;
        if keeps {
            scene.draw(&mut canvas);
            keep(&place, &dots, size);
            if is_ours {
                return;
            }
            canvas = Paper::new(&mut dots, size);
            canvas.lang = lang;
        }
        let place = format!("{place}, {wide}×{tall}");
        for Label { words, .. } in text::labels(|| scene.draw_front(&mut canvas)) {
            if self.is_left(&words) {
                self.wrong.push(format!("{place}: по-русски «{words}»"));
            }
        }
        // Под окном просвечивает остальной кадр: места сравниваем у надписей самого окна.
        let labels = text::labels(|| {
            if scene.is_naming() {
                scene.draw_name(&mut canvas);
            } else if scene.has_window() {
                scene.draw_window(&mut canvas, &mut scene.light.borrow_mut());
            } else if scene.editing() {
                scene.draw_editor(&mut canvas);
            }
        });
        let clashes = text::clashes(&labels, start, size).into_iter();
        self.wrong
            .extend(clashes.map(|clash| format!("{place}: {clash}")));
    }

    pub fn done(mut self) {
        self.wrong.dedup();
        assert!(self.wrong.is_empty(), "\n{}", self.wrong.join("\n"));
    }
}

/// Пройти окно на каждом языке за каждым экраном. `begin` готовит котика, а `walk` открывает окно, нажимает в нём и
/// после каждого шага зовёт `look`.
pub(in crate::scene) fn proofread(
    mut proof: Proof,
    begin: impl Fn() -> Scene,
    walk: impl Fn(&mut Scene, &mut dyn FnMut(&mut Scene, &str)),
) {
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        for (screen, home, device) in seats() {
            let mut scene = begin();
            scene.fit(screen.frame(), home);
            scene.play_with(device);
            scene.lang = Lang::from_code(code);
            hush(&mut scene);
            walk(&mut scene, &mut |scene, step| proof.read(scene, step));
        }
    }
    proof.done();
}
