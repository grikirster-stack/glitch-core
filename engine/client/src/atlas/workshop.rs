//! Мастерские в атласе. Край и сид нужны только пустому слоту.
use super::Canvas;
use crate::{
    keys::Labels,
    title::name::{Editor, Result as Entry},
    worlds, Action, App, Device, Touch, SEEDS,
};
use crate::{
    text,
    title::{
        centered, page, panel, shade, wide_button, BACKGROUND, BORDER, CONFIRM, GOLD, INK, LIGHT,
        MINT, PLAY_FILL, PLAY_HOVER, TEXT,
    },
};
use mur_glitch_core::{
    editor::{next_workshop_biome, workshop_seed},
    terrain::Biome,
    world::GameWorld,
};
use std::{
    hash::{BuildHasher, RandomState},
    path::PathBuf,
};

pub(super) const OPEN: [i32; 4] = [6, 3, 82, 81];
const BIOME: [i32; 4] = [60, 218, 182, 44];
const NUMBER: [i32; 4] = [248, 218, 216, 44];
const ANOTHER: [i32; 4] = [470, 218, 110, 44];
const CANVAS: [i32; 4] = [60, 268, 344, 44];
const SLOTS: [[i32; 4]; 3] = [[60, 64, 520, 44], [60, 114, 520, 44], [60, 164, 520, 44]];

fn play_area(index: usize) -> [i32; 4] {
    [352, SLOTS[index][1], 108, 44]
}

fn reset_area(index: usize) -> [i32; 4] {
    [466, SLOTS[index][1], 114, 44]
}

pub(crate) struct Card {
    from_menu: bool,
    reset: Option<worlds::Reset>,
    slots: [Option<PathBuf>; 3],
    info: [Option<(Biome, i64)>; 3],
    entry: Option<Editor>,
    text: String,
    selected: usize,
    error: Option<&'static str>,
    seed: i64,
    biome: Biome,
    flat: bool,
}

impl Card {
    fn refresh(&mut self, slots: [Option<PathBuf>; 3]) {
        self.info = slots
            .each_ref()
            .map(|s| s.as_deref().and_then(worlds::workshop_info));
        self.slots = slots;
    }

    fn roll(&mut self) {
        self.seed = 1 + (RandomState::new().hash_one(self.seed) % 99_999) as i64;
        self.text = self.seed.to_string();
        self.error = None;
    }

    fn edit(&mut self, result: Entry) {
        match result {
            Entry::Stay => return,
            Entry::Cancel => (),
            Entry::Save(text) => {
                if let Some(seed) = workshop_seed(&text) {
                    self.seed = seed;
                    self.text = text;
                } else {
                    self.roll();
                }
            }
        }
        self.entry = None;
    }

    fn can_create(&self) -> bool {
        self.slots.iter().any(Option::is_none)
    }

    fn slot_area(&self, index: usize) -> [i32; 4] {
        let mut area = SLOTS[index];
        if self.slots[index].is_some() {
            area[2] = 286;
        }
        area
    }

    fn back(&self) -> [i32; 4] {
        let x = if self.can_create() { 410 } else { 235 };
        [x, 268, 170, 44]
    }
}

impl App {
    pub(crate) fn workshop_typing(&self) -> bool {
        self.workshop
            .as_ref()
            .is_some_and(|card| card.entry.is_some())
    }

    pub(crate) fn workshop_char(&mut self, ch: char) -> bool {
        let Some(card) = &mut self.workshop else {
            return false;
        };
        let Some(entry) = &mut card.entry else {
            return false;
        };
        // В Windows автоповтор клавиши, открывшей поле, уже приходит как текст.
        if self.keys[Action::Save as usize] {
            return true;
        }
        let result = entry.type_char(ch);
        card.edit(result);
        true
    }

    fn reset_workshop(&mut self) {
        let Some(card) = &mut self.workshop else {
            return;
        };
        let index = card.selected;
        let number = index + 1;
        let pending = card.reset.take().filter(|reset| reset.number() == number);
        let Some(path) = &card.slots[index] else {
            return;
        };
        let godot = self.saves.as_deref();
        if let Some(reset) = pending {
            let result = reset.confirm(&self.worlds, godot, path);
            card.refresh(worlds::workshop_slots(&self.worlds, godot));
            card.error = Some(match result {
                Ok(()) => "Место свободно. Прежняя карта в отдельной папке",
                Err(why) => why,
            });
            // В атласе могло измениться и само превью, и номер другой карты.
            let showing = if let Some(super::Page::Own(old)) = &self.page {
                self.own.get(old.number).cloned()
            } else {
                None
            };
            self.find_worlds();
            if let Some(old) = showing {
                let next = self.own.iter().position(|path| *path == old);
                self.page = Some(next.map_or_else(|| self.first_page(), |n| self.own_page(n)));
            }
        } else {
            let player = worlds::player(&self.profile, self.home);
            match worlds::Reset::ask(&self.worlds, godot, number, path, player) {
                Ok(reset) => {
                    card.error = None;
                    card.reset = Some(reset);
                }
                Err(why) => {
                    card.refresh(worlds::workshop_slots(&self.worlds, godot));
                    card.error = Some(why);
                }
            }
        }
    }

    pub(crate) fn open_workshop(&mut self, from_menu: bool) {
        let Some(page) = &self.page else { return };
        let (seed, biome) = page
            .map()
            .map(|map| (map.land.seed, map.land.biome))
            .unwrap_or((SEEDS[0], Biome::Meadow));
        // Сняли палец с карты, но ждём отпускания клавиши, открывшей окно.
        self.controller.mute_all();
        self.touches
            .values_mut()
            .for_each(|touch| *touch = Touch::Blocked);
        self.refusal = None;
        let mut card = Card {
            from_menu,
            slots: Default::default(),
            reset: None,
            info: [None; 3],
            entry: None,
            text: seed.to_string(),
            selected: 0,
            error: None,
            seed,
            biome,
            flat: false,
        };
        card.refresh(worlds::workshop_slots(&self.worlds, self.saves.as_deref()));
        if from_menu {
            card.roll();
        }
        self.workshop = Some(card);
    }

    pub(crate) fn choose_workshop(&mut self, action: Action) {
        let Some(card) = &mut self.workshop else {
            return self.open_workshop(false);
        };
        if let Some(entry) = &mut card.entry {
            let result = entry.key(action);
            card.edit(result);
            return;
        }
        if action == Action::Take {
            self.reset_workshop();
            return;
        }
        // Windows сообщает о модификаторе до назначенного на Shift действия.
        if action == Action::Shift {
            return;
        }
        // Первый возврат снимает вопрос, второй закрывает мастерскую.
        if card.reset.take().is_some()
            && matches!(
                action,
                Action::Close | Action::Atlas | Action::Jump | Action::WorkshopClock
            )
        {
            return;
        }
        match action {
            Action::Up if card.can_create() => {
                card.biome = next_workshop_biome(card.biome);
                card.error = None;
            }
            Action::Save | Action::Down if card.can_create() => {
                card.error = None;
                let lang = crate::tr::Lang::from_code(&self.profile.language);
                card.entry = Some(Editor::workshop(&card.text, lang));
            }
            Action::Bag if card.can_create() => card.roll(),
            Action::Close | Action::Atlas | Action::Jump | Action::WorkshopClock => {
                if card.from_menu {
                    self.page = None;
                }
                self.workshop = None;
            }
            Action::Left | Action::Right => {
                let step = if action == Action::Left { 2 } else { 1 };
                card.selected = (card.selected + step) % SLOTS.len();
                card.error = None;
            }
            Action::Use if card.can_create() => {
                card.flat = !card.flat;
                card.error = None;
            }
            Action::Enter | Action::Place => {
                let index = card.selected;
                let play = action == Action::Place;
                // «Играть» не создаёт новую мастерскую вместо пустой.
                if play && card.slots[index].is_none() {
                    return;
                }
                let player = worlds::player(&self.profile, self.home);
                let godot = self.saves.as_deref();
                let opened = match &card.slots[index] {
                    Some(path) => {
                        worlds::open_workshop(&self.worlds, godot, index + 1, path, player, !play)
                    }
                    None => {
                        let world = if card.flat {
                            GameWorld::new_flat_workshop(card.seed, card.biome, player, index + 1)
                        } else {
                            GameWorld::new_workshop(card.seed, card.biome, player, index + 1)
                        };
                        worlds::create_workshop(&self.worlds, godot, index + 1, &world)
                            .map(|file| (file, world))
                            .map_err(|e| match e.kind() {
                                std::io::ErrorKind::AlreadyExists => "Место уже занято",
                                _ => "Мир не записался",
                            })
                    }
                };
                match opened {
                    Ok((file, world)) => {
                        self.file = file.path().to_owned();
                        self.version = Some(file);
                        self.first_write = false;
                        self.start_world(world, None);
                        if play {
                            if let Err(why) = self.play_map() {
                                if let Some(scene) = &mut self.scene {
                                    scene.say_with_ink(
                                        &format!("Играть не вышло: {why}. Открыт редактор."),
                                        Some(0xff9966),
                                    );
                                }
                            }
                        } else {
                            self.welcome_to_workshop();
                        }
                    }
                    Err(why) => {
                        card.refresh(worlds::workshop_slots(&self.worlds, godot));
                        card.error = Some(why);
                    }
                }
            }
            _ => {}
        }
    }

    pub(crate) fn welcome_to_workshop(&mut self) {
        let Some(scene) = self.scene.as_mut().filter(|s| s.editing()) else {
            return;
        };
        match self.device {
            Device::Keys => {
                scene.say("Редактор карты: выбери блок слева и рисуй.");
                scene.say("Колесо — масштаб, W A S D — камера.");
            }
            Device::Touch => {
                scene.say("Редактор карты: выбери блок и рисуй.");
                scene.say("Два пальца — двигать и масштаб.");
            }
            Device::Gamepad => {
                scene.say("Редактор карты: A — палитра, RT — рисовать.");
                scene.say("Левый стик — камера, LB и RB — масштаб.");
            }
        }
        scene.say("«Играть» — обычная игра на этой карте.");
        let land = &scene.world().land;
        let biome = crate::title::land_key(land.biome);
        scene.say(&format!("Край: {biome} · мир № {}", land.seed));
    }

    /// Есть ли здесь клавиша с буквой: место у них своё, и среди кнопок страницы их нет.
    pub(crate) fn on_workshop_key(&self, x: i32, y: i32) -> bool {
        let entry = self.workshop.as_ref().and_then(|card| card.entry.as_ref());
        entry.is_some_and(|entry| entry.hit(x, y).is_some())
    }

    pub(crate) fn tap_workshop(&mut self, x: i32, y: i32, fresh: bool) -> bool {
        let hit = |[u, v, w, h]: [i32; 4]| (u..u + w).contains(&x) && (v..v + h).contains(&y);
        if let Some(card) = &mut self.workshop {
            if fresh {
                if let Some(entry) = &mut card.entry {
                    if let Some((row, col)) = entry.hit(x, y) {
                        let result = entry.tap(row, col);
                        card.edit(result);
                    }
                } else if card.can_create() && hit(BIOME) {
                    self.choose_workshop(Action::Up);
                } else if card.can_create() && hit(NUMBER) {
                    self.choose_workshop(Action::Down);
                } else if card.can_create() && hit(ANOTHER) {
                    self.choose_workshop(Action::Bag);
                } else if hit(card.back()) {
                    self.choose_workshop(Action::Close);
                } else if card.can_create() && hit(CANVAS) {
                    self.choose_workshop(Action::Use);
                } else if let Some(i) =
                    (0..SLOTS.len()).find(|&i| card.slots[i].is_some() && hit(play_area(i)))
                {
                    card.selected = i;
                    self.choose_workshop(Action::Place);
                } else if let Some(i) =
                    (0..SLOTS.len()).find(|&i| card.slots[i].is_some() && hit(reset_area(i)))
                {
                    card.selected = i;
                    self.choose_workshop(Action::Take);
                } else if let Some(i) = (0..SLOTS.len()).find(|&i| hit(card.slot_area(i))) {
                    card.selected = i;
                    self.choose_workshop(Action::Enter);
                }
            }
            true
        } else if fresh && hit(OPEN) {
            self.choose_workshop(Action::WorkshopClock);
            true
        } else {
            false
        }
    }

    pub(crate) fn draw_workshop(&self, c: &mut Canvas) {
        if self.marks.open() {
            return;
        }
        let labels = Labels {
            device: self.device,
            keys: self.profile.keys,
        };
        let lang = c.lang;
        let Some(card) = &self.workshop else {
            centered(c, 47, 72, 1, lang.text("Мастерская"), LIGHT);
            let key = match self.device {
                Device::Keys => labels.key("T"),
                Device::Gamepad => "L3",
                Device::Touch => "",
            };
            if !key.is_empty() {
                let w = text::width(key, 1) + 6;
                c.rect(84 - w, 7, w, 11, INK);
                c.label(87 - w, 9, 1, key, TEXT);
            }
            return;
        };
        let pointer = self.atlas_pointer();
        pointer.cover();
        if let Some(entry) = &card.entry {
            let pressed = self.lights.at();
            let at = pressed.or(pointer.at);
            let at = at.and_then(|(x, y)| entry.hit(x, y));
            let is_framed = at.is_none() && self.device != Device::Touch;
            entry.draw(c, is_framed, at, pressed.is_some());
            return;
        }
        let over = |[x, y, w, h]: [i32; 4]| pointer.over((x, y, w, h));
        page(c, lang.text("Мастерская"), 3);
        centered(
            c,
            320,
            49,
            1,
            lang.text("Строй без опасностей. «Играть» запускает игру на копии карты"),
            LIGHT,
        );
        for i in 0..SLOTS.len() {
            let area = card.slot_area(i);
            let [x, y, w, _] = area;
            let selected = card.selected == i;
            crate::title::toggle(c, area.into(), selected, over(area));
            let number = (i + 1).to_string();
            if card.slots[i].is_some() {
                let title = lang.fill("Мастерская {n}", &[("n", &number)]);
                c.label(x + 12, y + 7, 2, &title, TEXT);
                if let Some((biome, seed)) = card.info[i] {
                    let land = crate::title::land_name(lang, biome);
                    let seed = seed.to_string();
                    let info = lang.fill("{land} · № {seed}", &[("land", &land), ("seed", &seed)]);
                    c.label(x + 12, y + 29, 1, &info, LIGHT);
                    c.emblem(x + w - 37, y + 8, 4, biome);
                } else {
                    c.label(x + 12, y + 29, 1, lang.text("Проверь файл"), GOLD);
                }
                let play = play_area(i);
                panel(
                    c,
                    play.into(),
                    MINT,
                    if over(play) { PLAY_HOVER } else { PLAY_FILL },
                );
                c.symbol(
                    play[0] + 10,
                    y + 15,
                    2,
                    &[16, 24, 28, 31, 28, 24, 16],
                    5,
                    TEXT,
                );
                c.label(play[0] + 26, y + 15, 2, lang.text("Играть"), TEXT);
                let reset = reset_area(i);
                let asking = card.reset.as_ref().is_some_and(|r| r.number() == i + 1);
                let label = lang.text(if asking {
                    "Убрать?"
                } else {
                    "Заново"
                });
                wide_button(
                    c,
                    reset.into(),
                    label,
                    over(reset),
                    if asking {
                        CONFIRM
                    } else {
                        shade(over(reset), false)
                    },
                );
            } else {
                let create = lang.fill("Создать мастерскую {n}", &[("n", &number)]);
                c.label(x + 12, y + 15, 2, &create, TEXT);
                c.symbol(
                    x + w - 29,
                    y + 15,
                    2,
                    &[8, 8, 8, 127, 8, 8, 8],
                    7,
                    if selected { MINT } else { LIGHT },
                );
            }
        }
        let keys = match self.device {
            Device::Keys => [
                labels.key("W"),
                labels.key("S"),
                labels.key("I"),
                labels.key("E"),
                "Esc",
            ],
            Device::Gamepad => ["↑", "↓", "R3", "X", "B"],
            Device::Touch => ["", "", "", "", ""],
        };
        let caption = |key: &str, s: &str| {
            if key.is_empty() {
                s.to_owned()
            } else {
                format!("{key}  {s}")
            }
        };
        if card.can_create() {
            let seed = card.seed.to_string();
            let land = crate::title::land_name(lang, card.biome);
            for (area, key, label, value) in [
                (BIOME, keys[0], "Край", land.as_str()),
                (NUMBER, keys[1], "Номер мира", seed.as_str()),
                (ANOTHER, keys[2], "Случайный", "Другой"),
                (
                    CANVAS,
                    keys[3],
                    if card.flat {
                        "Без пещер и руды"
                    } else {
                        "С холмами, пещерами и рудой"
                    },
                    if card.flat {
                        "Ровный холст"
                    } else {
                        "Обычный холст"
                    },
                ),
            ] {
                let on = over(area);
                let field = area == NUMBER;
                let [x, y, w, _] = area;
                if field {
                    panel(c, area.into(), if on { MINT } else { BORDER }, BACKGROUND);
                } else {
                    crate::title::toggle(c, area.into(), area == CANVAS && card.flat, on);
                }
                centered(
                    c,
                    x + w / 2,
                    y + 7,
                    1,
                    &caption(key, lang.text(label)),
                    LIGHT,
                );
                let value = lang.text(value);
                let scale = if text::width(value, 2) <= w - 8 { 2 } else { 1 };
                centered(
                    c,
                    x + w / 2,
                    y + 29 - scale * 3,
                    scale,
                    value,
                    if field { GOLD } else { TEXT },
                );
            }
        }
        let back = card.back();
        wide_button(
            c,
            back.into(),
            &caption(keys[4], lang.text("Назад")),
            over(back),
            shade(over(back), false),
        );
        let hint = match self.device {
            Device::Keys => {
                let said = "A D выбор · Enter вход · Q играть · X заново";
                labels.line_in(lang, said, lang.text(said))
            }
            Device::Gamepad => lang
                .text("← → выбор · A вход · Y играть · View заново")
                .into(),
            Device::Touch => lang.text("Коснись строки, чтобы открыть редактор").into(),
        };
        let (line, color) = if card.reset.is_some() {
            (lang.text("Прежняя карта останется в отдельной папке"), GOLD)
        } else {
            card.error
                .map_or((hint.as_str(), LIGHT), |why| (lang.text(why), GOLD))
        };
        let scale = if text::width(line, 2) <= 560 { 2 } else { 1 };
        centered(c, 320, 334 - 3 * scale, scale, line, color);
    }
}
