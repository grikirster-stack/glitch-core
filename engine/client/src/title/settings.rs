//! «Настройки» в главном меню (`_build_settings_screen` в scripts/ui/main_menu.gd): то же, что в паузе, но до
//! входа в мир — взрослый выбирает чат, пока ребёнок ещё не в сети. Каждая настройка запоминается сразу.
//!
//! «Размера надписей» здесь нет: окна в этой версии сами крупнеют на телефоне. Язык меняют кнопкой в углу
//! меню: по слову «Language» его найдёт и тот, кто попал в чужой.
use super::{centered, page, panel, shade, wide_button, Rect, BORDER, GOLD, LIGHT, MINT, TEXT};
use crate::{render::Canvas, screen::Device, text, tr::Lang, Action};
use mur_glitch_core::{
    catalog::balance::RENTALS_CHOICES, chat::Mode, godot::Variant, inventory::Inventory,
    profile::Profile,
};

/// Уровни «Звука» и режимы «Чата», как их называет и пауза.
pub(crate) const LOUDNESS: [&str; 4] = ["выключен", "тихо", "средне", "громко"];
pub(crate) const CHATS: [&str; 3] = ["выключен", "только фразы", "фразы и свой текст"];

/// Кнопка «Колесо мыши» целиком: слово после двоеточия в других языках согласуется иначе.
pub(crate) fn wheel_words(zooms: bool) -> &'static str {
    if zooms {
        "Колесо мыши: зум"
    } else {
        "Колесо мыши: вещи"
    }
}

/// Кнопка «Рисунки других котиков» целиком: в паузе общей игры и на странице «Взрослым».
pub(crate) fn drawings_words(are_seen: bool) -> &'static str {
    if are_seen {
        "Рисунки других котиков: видны"
    } else {
        "Рисунки других котиков: скрыты"
    }
}

/// Строка под названием. А кто играет без геймпада, сам не догадается, что его можно просто подключить.
const KEPT: &str = "Запоминается сразу";
const PLUG: &str = "Запоминается сразу. Есть геймпад? Подключи: игра увидит его сама.";

/// Первая строка кнопок и ширина колонки.
const TOP: i32 = 56;
const WIDE: i32 = 284;
const LEFT: [i32; 2] = [30, 326];
/// Высота кнопки, строка пояснения и просвет до следующей пары.
const TALL: i32 = 24;
const LINE: i32 = 9;
const GAP: i32 = 6;
/// Поля у названия и у значения.
const PAD: i32 = 8;
const BACK: Rect = (450, 312, 160, 34);
/// Нижний ряд, рядом с «Назад»: пятой паре настроек во всю ширину места нет. Слева «Читать вслух», а справа на телефоне
/// «Звать на телефон», как и в игре на Godot, с клавиатурой — «Ступеньки».
const LOW: [Rect; 2] = [(30, 312, 202, TALL), (238, 312, 202, TALL)];
/// Короткой настройке хватает края чужого места: хозяину места остаётся столько.
const MOST: i32 = 168;

/// Что настраивают.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Spot {
    Sound,
    Buzz,
    Music,
    Aloud,
    Calm,
    Fatigue,
    Marks,
    Hotbar,
    Chat,
    Rentals,
    Steps,
    Wheel,
    Calls,
    Back,
}
use Spot::*;

impl Spot {
    /// Все настройки, без «Назад».
    #[cfg(test)]
    pub const ALL: [Self; 13] = [
        Sound, Buzz, Music, Aloud, Calm, Fatigue, Marks, Hotbar, Chat, Rentals, Steps, Wheel, Calls,
    ];
}

/// О чём страница просит игру.
#[derive(Debug, PartialEq)]
pub(super) enum Plea {
    Close,
    /// Запомнить в профиле: раздел, поле и значение.
    Set(&'static str, &'static str, Variant),
    /// Звать ли уведомлением.
    Call(bool),
}

pub(super) struct Page {
    lang: Lang,
    /// Чем играют: с мышью есть ещё и «Колесо».
    device: Device,
    /// Включён ли зов уведомлением. `None` — это устройство звать не умеет.
    pub calls: Option<bool>,
    focus: Spot,
    /// Ответ на последнее нажатие.
    pub told: &'static str,
}

/// Кнопка настройки: где она, что на ней и пояснение под ней.
struct Cell {
    spot: Spot,
    rect: Rect,
    label: String,
    note: Vec<String>,
}

impl Cell {
    fn holds(&self, size: i32) -> bool {
        holds(self.rect, &self.label, size)
    }
}

/// «Звук: громко» — название и то, что выбрано. В каждом языке между ними двоеточие.
fn halves(label: &str) -> (&str, &str) {
    label.split_once(": ").unwrap_or((label, ""))
}

/// Влезут ли название и значение в кнопку такими буквами.
pub(super) fn holds((_, _, wide, _): Rect, label: &str, size: i32) -> bool {
    let (name, value) = halves(label);
    text::width(name, size) + text::width(value, size) + 4 * PAD <= wide
}

/// Кнопка настройки: название слева, то, что выбрано, — справа.
pub(super) fn draw_setting(
    c: &mut Canvas<'_>,
    rect: Rect,
    label: &str,
    size: i32,
    (on, held): (bool, bool),
) {
    let (x, y, wide, tall) = rect;
    panel(c, rect, if on { MINT } else { BORDER }, shade(on, held));
    let (name, value) = halves(label);
    let low = y + (tall - 7 * size) / 2;
    c.label(x + PAD, low, size, name, TEXT);
    let left = x + wide - PAD - text::width(value, size) + size;
    c.label(left, low, size, value, MINT);
}

/// Сколько ячеек в хотбаре, если игрок не выбирал сам: на телефоне меньше и крупнее.
fn hotbar(profile: &Profile, device: Device) -> usize {
    let [phone, desktop] = Inventory::HOTBARS;
    match profile.hotbar {
        0 if device == Device::Touch => phone,
        0 => desktop,
        chosen => chosen.into(),
    }
}

impl Page {
    pub fn new(lang: Lang, device: Device, calls: Option<bool>) -> Self {
        Self {
            lang,
            device,
            calls,
            focus: Sound,
            told: "",
        }
    }

    /// Что показывает кнопка сейчас, по-русски.
    fn label(&self, spot: Spot, profile: &Profile) -> String {
        let yes = |on: bool| if on { "да" } else { "нет" };
        match spot {
            Sound => format!("Звук: {}", LOUDNESS[usize::from(profile.sound.min(3))]),
            Buzz => format!("Вибрация: {}", yes(profile.vibration)),
            Music => format!("Музыка: {}", yes(profile.music)),
            Aloud => format!("Читать вслух: {}", yes(profile.aloud)),
            Calm => format!("Меньше глитча и мерцания: {}", yes(profile.less_glitch)),
            Fatigue => format!("Усталость и сон: {}", yes(profile.fatigue)),
            Marks => format!("Знаки цвета на лучах: {}", yes(profile.color_marks)),
            Hotbar => format!("Ячеек в хотбаре: {}", hotbar(profile, self.device)),
            Chat => format!("Чат по сети: {}", CHATS[profile.chat as usize]),
            Rentals => format!("Прокатов на карте: {}", profile.rentals),
            Steps if profile.auto_step => "Ступеньки: сам".into(),
            Steps => "Ступеньки: кнопкой".into(),
            Wheel => wheel_words(profile.wheel_zoom).into(),
            Calls => format!("Звать на телефон: {}", yes(self.calls == Some(true))),
            Back => "Назад".into(),
        }
    }

    fn note(&self, spot: Spot) -> &'static str {
        match spot {
            Sound => "Громкость всей игры",
            Buzz => "Стук чувствуется в ладонях",
            Music => "Её сложат имена, которые ты дашь",
            Aloud => "Письма, облачка и карточку читает голос устройства.",
            Calm => "Без экранных глитч-эффектов; тени не мерцают",
            Fatigue if self.device == Device::Touch => "Котик устаёт и хочет спать",
            Fatigue => "Котик устаёт и хочет спать: лежанка, домик или прямо на земле.",
            Hotbar => "Хотбар — ряд вещей внизу экрана. 6 — крупнее (удобно на телефоне), 10 — для клавиатуры.",
            Chat => "Для взрослого: что ребёнок видит и пишет в игре по сети. Грубые слова, телефоны и ссылки фильтр заменяет на «мяу».",
            Rentals => "Сколько прокатов курорта можно поставить в своей игре. Прокат один — кто первый занял, тому и рыбки. На сервере решает сервер.",
            Steps => "На ступеньку котик заходит сам или только прыжком.",
            Wheel => "Что делает колесо мыши: листает вещи внизу экрана или приближает и отдаляет",
            Calls => "Позовёт раз в день, если хозяйство встало без тебя.",
            Marks | Back => "",
        }
    }

    fn lead(&self) -> &'static str {
        match self.device {
            Device::Gamepad => KEPT,
            Device::Keys | Device::Touch => PLUG,
        }
    }

    /// Пары настроек, сверху вниз.
    fn pairs(&self) -> Vec<Vec<Spot>> {
        let mut pairs = vec![vec![Sound, Calm], vec![Fatigue, Marks], vec![Hotbar, Chat]];
        let own = if self.has_steps_low() { Wheel } else { Steps };
        pairs.push(vec![Rentals, own]);
        pairs
    }

    /// Стоят ли «Ступеньки» в нижнем ряду, а их место в паре занимает «Колесо».
    fn has_steps_low(&self) -> bool {
        self.device != Device::Touch && self.calls.is_none()
    }

    /// Какая короткая настройка делит место с этой. Рядом со «Звуком» на телефоне — «Вибрация», и «Музыка» стоит под ней.
    fn lodger(&self, host: Spot) -> Option<Spot> {
        match (host, self.device == Device::Touch) {
            (Sound, true) => Some(Buzz),
            (Sound, false) | (Fatigue, true) => Some(Music),
            _ => None,
        }
    }

    fn cells(&self, profile: &Profile) -> Vec<Cell> {
        let cell = |spot, rect: Rect| {
            let note = self.lang.text(self.note(spot));
            Cell {
                spot,
                rect,
                label: self.lang.shown(&self.label(spot, profile)).into_owned(),
                note: text::wrap(note, text::fit(rect.2 - 8)),
            }
        };
        let mut cells = Vec::new();
        let mut y = TOP;
        for pair in self.pairs() {
            let row = pair.into_iter().zip(LEFT);
            let mut row: Vec<_> = row.map(|(spot, x)| (spot, (x, y, WIDE, TALL))).collect();
            if let Some(guest) = self.lodger(row[0].0) {
                row[0].1 .2 = MOST;
                let rest = (LEFT[0] + MOST + GAP, y, WIDE - MOST - GAP, TALL);
                row.insert(1, (guest, rest));
            }
            let row: Vec<_> = row
                .into_iter()
                .map(|(spot, rect)| cell(spot, rect))
                .collect();
            let most = row.iter().map(|cell| cell.note.len()).max().unwrap_or(0);
            y += TALL + 4 + most as i32 * LINE + GAP;
            cells.extend(row);
        }
        let low = if self.has_steps_low() {
            Some(Steps)
        } else {
            self.calls.map(|_| Calls)
        };
        let low = [Some(Aloud), low].into_iter().zip(LOW);
        cells.extend(low.filter_map(|(spot, rect)| Some(cell(spot?, rect))));
        cells.push(cell(Back, BACK));
        cells
    }

    pub fn hit(&self, profile: &Profile, x: i32, y: i32) -> Option<Spot> {
        let mut cells = self.cells(profile).into_iter();
        let hit = cells.find(|cell| {
            let (left, top, wide, tall) = cell.rect;
            (left..left + wide).contains(&x) && (top..top + tall).contains(&y)
        });
        hit.map(|cell| cell.spot)
    }

    pub fn press(&mut self, spot: Spot, profile: &Profile) -> Option<Plea> {
        self.focus = spot;
        self.told = "";
        let set = |key, value| Some(Plea::Set("access", key, value));
        match spot {
            Back => Some(Plea::Close),
            Sound => {
                let next = profile.sound.min(3).checked_sub(1).unwrap_or(3);
                set("sound", Variant::Int(next.into()))
            }
            Buzz => set("vibration", Variant::Bool(!profile.vibration)),
            Music => set("music", Variant::Bool(!profile.music)),
            Aloud => set("aloud", Variant::Bool(!profile.aloud)),
            Calm => set("less_glitch", Variant::Bool(!profile.less_glitch)),
            Fatigue => set("fatigue", Variant::Bool(!profile.fatigue)),
            Marks => set("color_marks", Variant::Bool(!profile.color_marks)),
            Hotbar => {
                let [phone, desktop] = Inventory::HOTBARS;
                let next = if hotbar(profile, self.device) <= phone {
                    desktop
                } else {
                    phone
                };
                set("hotbar", Variant::Int(next as i64))
            }
            Chat => {
                // От полного к пустому и снова по кругу, как в паузе.
                let less = (profile.chat as usize).checked_sub(1);
                let next = less.map_or(Mode::Text, |less| Mode::ALL[less]);
                set("chat", next.key().into())
            }
            Rentals => {
                let at = RENTALS_CHOICES.iter().position(|&n| n == profile.rentals);
                let next = at.map_or(0, |at| (at + 1) % RENTALS_CHOICES.len());
                let next = Variant::Int(RENTALS_CHOICES[next].into());
                Some(Plea::Set("world", "rentals", next))
            }
            Steps => set("auto_step", Variant::Bool(!profile.auto_step)),
            Wheel => set("wheel_zoom", Variant::Bool(!profile.wheel_zoom)),
            Calls => Some(Plea::Call(self.calls != Some(true))),
        }
    }

    /// Клавиши и геймпад: рамка ходит по кнопкам.
    pub fn key(&mut self, action: Action, profile: &Profile) -> Option<Plea> {
        let cells = self.cells(profile);
        let now = cells.iter().position(|cell| cell.spot == self.focus);
        let now = now.unwrap_or(0);
        let (x, y, ..) = cells[now].rect;
        let (across, along) = match action {
            Action::Close => return self.press(Back, profile),
            Action::Enter | Action::Jump | Action::Use => return self.press(self.focus, profile),
            Action::Left => (-1, 0),
            Action::Right => (1, 0),
            Action::Up => (0, -1),
            Action::Down | Action::Save => (0, 1),
            _ => return None,
        };
        // Ближайшая кнопка в той стороне: сначала по ней, потом вбок.
        let next = cells
            .iter()
            .filter(|cell| {
                let (u, v, ..) = cell.rect;
                (u - x) * across + (v - y) * along > 0
            })
            .min_by_key(|cell| {
                let (u, v, ..) = cell.rect;
                let (side, ahead) = if across == 0 {
                    ((u - x).abs(), (v - y).abs())
                } else {
                    // Вбок рамка идёт по своему ряду, хотя в соседнем кнопка может стоять ближе.
                    (4 * (v - y).abs(), (u - x).abs())
                };
                ahead + 2 * side
            });
        if let Some(cell) = next {
            self.focus = cell.spot;
        }
        None
    }

    pub fn draw(
        &self,
        c: &mut Canvas<'_>,
        profile: &Profile,
        steered: bool,
        pointed: Option<Spot>,
        held: bool,
    ) {
        page(c, self.lang.text("Настройки"), 3);
        // Не записалось — вместо обещания.
        let (words, ink) = match self.told {
            "" => (self.lead(), LIGHT),
            told => (told, GOLD),
        };
        centered(c, 320, 43, 1, self.lang.text(words), ink);
        let cells = self.cells(profile);
        // Одинаковые буквы на всей странице: крупные, только если влезают на каждую кнопку.
        let settings = || cells.iter().filter(|cell| cell.spot != Back);
        let size = if settings().all(|cell| cell.holds(2)) {
            2
        } else {
            1
        };
        for cell in &cells {
            let on = if steered {
                cell.spot == self.focus
            } else {
                pointed == Some(cell.spot)
            };
            if cell.spot == Back {
                wide_button(c, cell.rect, &cell.label, on, shade(on, held));
                continue;
            }
            draw_setting(c, cell.rect, &cell.label, size, (on, held));
            let (x, y, _, tall) = cell.rect;
            for (row, words) in (0..).zip(&cell.note) {
                c.label(x + PAD, y + tall + 4 + row * LINE, 1, words, LIGHT);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::HEIGHT;
    use mur_glitch_core::godot::ConfigFile;

    /// Ниже пояснения не заходят: там «Назад».
    const BOTTOM: i32 = 308;

    /// Кнопки не накрывают ни друг друга, ни «Назад», слова в них влезают и переведены, пояснения не
    /// заходят на нижнюю строку — на каждом языке, с клавиатурой и с телефона.
    #[test]
    fn every_setting_fits_and_speaks_the_language() {
        let mut profile = Profile::read(&ConfigFile::default());
        let russian = |words: &str| words.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
        for code in ["ru", "en", "es", "pt", "id", "tr"] {
            for device in [Device::Keys, Device::Touch] {
                for on in [false, true] {
                    (profile.color_marks, profile.wheel_zoom) = (on, on);
                    let calls = (device == Device::Touch).then_some(on);
                    let page = Page::new(Lang::from_code(code), device, calls);
                    let cells = page.cells(&profile);
                    let count = 12 + usize::from(device == Device::Touch);
                    assert_eq!(cells.len(), count, "{code} {device:?}");
                    for (i, cell) in cells.iter().enumerate() {
                        let (x, y, wide, tall) = cell.rect;
                        let words = &cell.label;
                        let (_, value) = halves(words);
                        let halves = cell.spot == Back || !value.is_empty();
                        assert!(cell.holds(1) && halves, "{code}: {words}");
                        let shown = std::iter::once(words).chain(&cell.note);
                        for words in shown {
                            assert!(code == "ru" || !russian(words), "{code}: {words}");
                        }
                        let low = y + tall + 4 + cell.note.len() as i32 * LINE;
                        let is_low = cell.spot == Back || LOW.contains(&cell.rect);
                        let most = if is_low { HEIGHT as i32 } else { BOTTOM };
                        assert!(low <= most, "{code}: {:?} до {low}", cell.spot);
                        for other in &cells[i + 1..] {
                            let (u, v, across, down) = other.rect;
                            let apart =
                                x + wide <= u || u + across <= x || y + tall <= v || v + down <= y;
                            assert!(apart, "{code}: {:?} и {:?}", cell.spot, other.spot);
                        }
                    }
                }
            }
        }
    }

    /// О геймпаде говорят тому, кто играет без него, и строка влезает на любом языке.
    #[test]
    fn a_gamepad_is_offered_until_it_is_here() {
        for code in ["ru", "en", "es", "pt", "id", "tr"] {
            let lang = Lang::from_code(code);
            let lead = |device| Page::new(lang, device, None).lead();
            assert_eq!(lead(Device::Keys), lead(Device::Touch));
            assert_eq!(lead(Device::Gamepad), KEPT);
            let words = lang.text(lead(Device::Keys));
            assert!(text::width(words, 1) <= 600, "{code}: {words}");
            assert!(code == "ru" || words != PLUG, "{code}");
        }
    }

    /// Рамка с клавиатуры доходит до каждой кнопки.
    #[test]
    fn the_frame_reaches_every_setting() {
        let profile = Profile::read(&ConfigFile::default());
        for (device, calls, hidden) in [
            (Device::Touch, Some(false), vec![Wheel]),
            (Device::Keys, None, vec![Calls, Buzz]),
        ] {
            let mut page = Page::new(Lang::default(), device, calls);
            let mut seen = vec![page.focus];
            // «Музыка» на телефоне стоит рядом ниже: по дороге от «Знаков цвета» обратно.
            let more = (device == Device::Touch).then_some(Action::Left);
            let first = [Action::Right, Action::Right, Action::Down, Action::Left];
            let way = [
                Action::Down,
                Action::Right,
                Action::Down,
                Action::Left,
                Action::Down,
                Action::Right,
                Action::Right,
            ];
            for action in first.into_iter().chain(more).chain(way) {
                assert_eq!(page.key(action, &profile), None);
                seen.push(page.focus);
            }
            for spot in Spot::ALL.into_iter().chain([Back]) {
                let is_shown = !hidden.contains(&spot);
                assert_eq!(seen.contains(&spot), is_shown, "{spot:?}: {seen:?}");
            }
        }
    }
}
