//! Окно склада у доски: куда летим, список груза и большая кнопка, как в
//! scripts/ui/storage_panel.gd. Правила и слова — engine/src/world/voyage.rs. Здесь же котолёт
//! на площадке и пар вокруг него.
use super::{
    bag::{Area, BIG, TALL},
    Scene, FRAME,
};
use crate::{
    render::{blend, Canvas},
    text::{self, wrap},
    PHONE,
};
use mur_glitch_core::{
    art::SIZE,
    body::center,
    canvas,
    math::Vec2,
    rocket::{self, Look, Steam},
    sound::{Cue, Sound},
    terrain::Biome,
    world::{Answer, Line, VoyageEvent, STEP},
    worldgen::Cell,
};

/// Дальше стольких пикселей от доски окно закрывается само.
const REACH: f64 = 90.;
/// Сколько секунд держится ответ доски.
const TOLD: f64 = 4.;
/// Кнопка только что сложила груз и сменила надпись: второй щелчок подряд построил бы котолёт.
const PAUSE: f64 = 0.7;

const PAPER: u32 = 0x12141c;
const EDGE: u32 = 0xf29e52;
const TEXT: u32 = 0xf5edd9;
const DIM: u32 = 0x9ea3b3;
const GOOD: u32 = 0x73e680;
const BAR: u32 = 0xf2bf4d;
const BUTTON: u32 = 0xd9523d;
const OFF: u32 = 0x4d4d57;
const NOTE: u32 = 0xffd98c;
/// Мир за окном гаснет.
const DUSK: [u8; 4] = [0x05, 0x08, 0x0d, 0x99];

/// Раскладка: где что стоит.
struct Plan {
    frame: Area,
    title: (i32, i32),
    close: Area,
    /// Первая строка груза и шаг строк.
    line: Area,
    step: i32,
    back: Area,
    next: Area,
    /// Что там, куда летим, и что ответила доска.
    story: (i32, i32),
    button: Area,
}

const PLAN: Plan = if PHONE {
    Plan {
        frame: Area(0, 0, FRAME.0, FRAME.1),
        title: (8, 14),
        close: Area(542, 4, 90, 34),
        line: Area(8, 46, 372, 38),
        step: 41,
        back: Area(392, 46, 40, 40),
        next: Area(592, 46, 40, 40),
        story: (392, 96),
        button: Area(392, 304, 240, 44),
    }
} else {
    Plan {
        frame: Area(54, 40, 532, 280),
        title: (64, 51),
        close: Area(563, 47, 15, 15),
        line: Area(64, 72, 290, 26),
        step: 29,
        back: Area(370, 72, 22, 22),
        next: Area(554, 72, 22, 22),
        story: (370, 104),
        button: Area(370, 268, 206, 28),
    }
};

/// Окно, пока оно открыто.
#[derive(Default)]
pub(super) struct Board {
    told: (String, f64),
    pause: f64,
}

/// Цвет кружка края на карте (`Biomes.COLORS`).
fn color(land: Biome) -> u32 {
    match land {
        Biome::Meadow => 0x7ed957,
        Biome::Snow => 0xe8f4ff,
        Biome::Mushroom => 0xc78cf0,
        Biome::City => 0xf2b866,
        Biome::Mountains => 0x9aa4b4,
        Biome::Hell => 0xf0603a,
        Biome::Forest => 0x3e8a5a,
        Biome::Bones => 0xe2b878,
    }
}

/// Клавиши на телефоне нет: доску нажимают пальцем.
fn spoken(words: &str) -> String {
    words.replace("[E]", if PHONE { "коснись её" } else { "E" })
}

impl Scene {
    pub(super) fn open_board(&mut self) {
        self.board = Some(Board::default());
        self.cue(-12., 1.1);
    }

    fn cue(&mut self, volume: f32, pitch: f64) {
        self.cues.push(Cue {
            sound: Sound::Pickup,
            at: None,
            volume,
            pitch: pitch.into(),
        });
    }

    /// Отошёл от доски или её забрали — окно закрывается.
    pub(super) fn step_board(&mut self) {
        let hero = self.world.hero.position;
        let near = |Cell { x, y }: Cell| center((x, y)).distance_to(hero) <= REACH;
        if !self.world.voyage.board.is_some_and(near) {
            self.board = None;
        }
        if let Some(board) = &mut self.board {
            board.told.1 -= STEP;
            board.pause -= STEP;
        }
    }

    pub(super) fn press_board(&mut self, at: (i32, i32)) {
        self.pointer = at;
        let turns = [(PLAN.back, -1), (PLAN.next, 1)];
        let turn = turns.into_iter().find(|(area, _)| area.holds(at));
        if PLAN.close.holds(at) || !PLAN.frame.holds(at) {
            self.board = None;
        } else if let Some((_, step)) = turn {
            if let Some(to) = self.world.turn_course(step) {
                let answer = self.world.set_course(to);
                self.tell_board(Some(answer));
            }
            self.cue(-12., 1.2);
        } else if PLAN.button.holds(at) {
            self.push_button();
        }
    }

    /// Большая кнопка: сложить груз из рюкзака, а когда он собран — построить котолёт.
    fn push_button(&mut self) {
        if self.board.as_ref().is_none_or(|board| board.pause > 0.) {
            return;
        }
        if self.world.packed_words(None).is_empty() {
            let answer = self.world.build_rocket();
            if answer.is_none() {
                self.board = None;
            }
            self.tell_board(answer);
        } else {
            let answer = self.world.store_cargo(false);
            self.tell_board(answer);
            if let Some(board) = &mut self.board {
                board.pause = PAUSE;
            }
        }
    }

    /// Показать ответ доски и рассказать, что случилось со складом.
    fn tell_board(&mut self, answer: Option<Answer>) {
        self.touched = true;
        if let (Some(board), Some(answer)) = (&mut self.board, answer) {
            board.told = (spoken(&answer.words(&self.world)), TOLD);
        }
        self.hear_store();
    }

    /// Отправить груз на склад из открытого сундука и рюкзака. Возвращает, чем окно ответит.
    pub(super) fn send_cargo(&mut self) -> Option<String> {
        let answer = self.world.store_cargo(true)?;
        let words = answer.words(&self.world);
        self.touched = true;
        self.hear_store();
        Some(words)
    }

    /// Что случилось со складом и котолётом, вслух и словами.
    pub(super) fn hear_store(&mut self) {
        self.cues.append(&mut self.world.ear.cues);
        for event in std::mem::take(&mut self.world.voyage.events) {
            self.touched |= !matches!(event, VoyageEvent::Enough(..));
            self.announce(spoken(&event.words(&self.world)));
        }
    }

    // ---------------------------------------------------------------- РИСУНОК

    pub(super) fn draw_board(&self, canvas: &mut Canvas) {
        let whole = canvas::Rect::new(0., 0., FRAME.0 as f32, FRAME.1 as f32);
        canvas.fill(whole, DUSK, (0, 0));
        let Area(x, y, wide, tall) = PLAN.frame;
        canvas.rect(x, y, wide, tall, PAPER);
        canvas.border(x, y, wide, tall, EDGE);
        let title = if PHONE {
            "Склад"
        } else {
            "Склад - груз для котолёта"
        };
        canvas.label(PLAN.title.0, PLAN.title.1, BIG, title, TEXT);
        let close = if PHONE { "Закрыть" } else { "×" };
        self.draw_push(canvas, PLAN.close, close, true);
        self.draw_cargo(canvas);
        self.draw_course(canvas);
        if !PHONE {
            let way = "ЛКМ по стрелкам - куда летим. E - закрыть";
            canvas.label(x + 10, y + tall - 13, 1, way, DIM);
        }
    }

    /// Строки груза: картинка, имя, полоска и счёт. Собранная — зелёная.
    fn draw_cargo(&self, canvas: &mut Canvas) {
        const ICON: i32 = SIZE * BIG;
        let world = &self.world;
        let loaded = world.is_loaded();
        for (row, &Line { item, need, have }) in world.voyage.cargo.iter().enumerate() {
            let Area(x, top, wide, tall) = PLAN.line;
            let y = top + row as i32 * PLAN.step;
            // Груз уже в трюме: сундук к этому мигу пуст, и ноль сбил бы с толку.
            let have = if loaded { need } else { have.min(need) };
            let done = have == need;
            let ink = if done { GOOD } else { TEXT };
            let count = if loaded {
                "в трюме".into()
            } else {
                format!("{have}/{need}")
            };
            self.draw_icon(canvas, item, (x, y + (tall - ICON) / 2), ICON);
            let name = world.catalog.item_name(item);
            let left = x + ICON + 6;
            canvas.label(left, y + (tall - TALL) / 2 - 3, BIG, name, ink);
            let right = x + wide - text::width(&count, BIG) + BIG;
            canvas.label(right, y + (tall - TALL) / 2 - 3, BIG, &count, ink);
            let (under, long) = (y + tall - 5, wide - ICON - 6);
            canvas.rect(left, under, long, 3, blend(PAPER, 0xffffff, 26));
            let share = long * have as i32 / need.max(1) as i32;
            canvas.rect(left, under, share, 3, if done { GOOD } else { BAR });
        }
    }

    /// Куда летим, что там и большая кнопка. Ответ доски важнее рассказа о крае.
    fn draw_course(&self, canvas: &mut Canvas) {
        let world = &self.world;
        self.draw_push(canvas, PLAN.back, "←", true);
        self.draw_push(canvas, PLAN.next, "→", true);
        let [head, blurb] = world.course_words();
        let Area(left, y, side, tall) = PLAN.back;
        let room = PLAN.next.0 - left - side;
        // Крупными буквами между стрелками на телефоне помещается только название.
        let (to, name) = match head.split_once(" «") {
            Some((to, name)) if PHONE => (to, Some(name.trim_end_matches('»'))),
            _ => (head.as_str(), None),
        };
        let start = left + side + (room - text::width(to, 1) - 14) / 2;
        let first = y + if name.is_some() { 5 } else { tall / 2 - 3 };
        if let Some(land) = world.destination() {
            canvas.rect(start, first - 2, 10, 10, color(land));
        }
        canvas.label(start + 14, first, 1, to, TEXT);
        if let Some(name) = name {
            let start = left + side + (room - text::width(name, BIG)) / 2;
            canvas.label(start, first + 16, BIG, name, TEXT);
        }

        let (caption, hint, live) = world.board_button();
        let (x, y) = PLAN.story;
        let columns = (PLAN.button.2 / text::width("О", BIG)) as usize;
        let row = TALL + 4;
        let told = self.board.as_ref().map(|board| &board.told);
        if let Some((told, _)) = told.filter(|(_, left)| *left > 0.) {
            canvas.rows(x, y, &wrap(told, columns), NOTE);
        } else {
            canvas.rows(x, y, &wrap(&blurb, columns), DIM);
            let hint = wrap(&spoken(&hint), columns);
            let under = PLAN.button.1 - 6 - hint.len() as i32 * row;
            canvas.rows(x, under, &hint, DIM);
        }
        self.draw_push(canvas, PLAN.button, caption.trim_end_matches('!'), live);
    }

    fn draw_push(&self, canvas: &mut Canvas, area: Area, words: &str, live: bool) {
        let Area(x, y, wide, tall) = area;
        let big = area == PLAN.button;
        let hot = !PHONE && live && area.holds(self.pointer);
        let paper = match (big, live) {
            (true, true) => BUTTON,
            (true, false) => OFF,
            _ => 0x2e2e38,
        };
        let paper = blend(paper, 0xffffff, if hot { 30 } else { 0 });
        canvas.rect(x, y, wide, tall, paper);
        let edge = if big { 0xffffff } else { EDGE };
        canvas.border(x, y, wide, tall, blend(paper, edge, 120));
        canvas.centred(area, words, if live { TEXT } else { DIM });
    }

    /// Каким котолёт стоит на площадке. `None` — его нет.
    fn rocket_look(&self) -> Option<Look> {
        let rocket = self.world.voyage.rocket.as_ref()?;
        Some(Look {
            build: rocket.build,
            countdown: None,
            flight: None,
            time: self.world.clock.seconds,
        })
    }

    pub(super) fn step_rocket(&mut self) {
        match self.rocket_look() {
            Some(look) => self.steam.step(&look),
            None => self.steam = Steam::new(0),
        }
    }

    pub(super) fn draw_rocket(&self, sketch: &mut canvas::Canvas) {
        let (Some(look), Some(rocket)) = (self.rocket_look(), &self.world.voyage.rocket) else {
            return;
        };
        let Cell { x, y } = rocket.cell;
        sketch.move_to(center((x, y)).offset(0., f64::from(SIZE / 2)));
        rocket::draw(sketch, &look, &self.steam);
        sketch.move_to(Vec2::default());
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::{paint::Gallery, Press},
        *,
    };
    use crate::Action;
    use mur_glitch_core::{
        cat,
        catalog::{Item, Machine},
        inventory::Stack,
        paws::Hands,
        skills::Skills,
        world::{GameWorld, Input, Player},
    };
    use std::rc::Rc;

    const PLAYER: Player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    /// Доска стоит в этой клетке, рядом сундук склада, а поодаль — обычный.
    const DESK: i32 = 300;
    const FAR: i32 = DESK - 12;
    /// Самая длинная подсказка доски.
    const LOADED: &str =
        "Заправь котолёт (Радужное ядро рядом), потом все на борт — и красная кнопка.";

    /// Котик у клетки `at` на ровном дворе, курсор — на ней же.
    fn yard(at: i32) -> Scene {
        let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
        let floor = i32::from(world.land.surface[DESK as usize]);
        for x in DESK - 20..=DESK + 20 {
            for y in 0..floor {
                world.set_tile(x, y, 0);
            }
            world.set_tile(x, floor, 1);
        }
        let row = floor - 1;
        let things = [
            (DESK, Machine::Storage),
            (DESK + 2, Machine::Chest),
            (FAR, Machine::Chest),
        ];
        for (x, kind) in things {
            world.build(kind, Cell { x, y: row }).unwrap();
        }
        let place = Some((at + 1, row));
        let mut scene = Scene::new(Rc::new(Gallery::new()), world, cat::Look(0), place);
        live(&mut scene, 0.6);
        point(&mut scene, at);
        scene
    }

    /// Навести курсор на постройку в этом столбце.
    fn point(scene: &mut Scene, x: i32) {
        let mut built = scene.world.buildings.iter();
        let Cell { x, y } = built.find(|building| building.cell.x == x).unwrap().cell;
        let (left, top) = scene.corner();
        scene.pointer = (x * SIZE + 8 - left, y * SIZE + 8 - top);
    }

    fn live(scene: &mut Scene, seconds: f64) {
        let press = Press {
            at: scene.pointer,
            ..Press::default()
        };
        for _ in 0..(seconds / STEP) as usize {
            scene.step(|_| false, press);
        }
    }

    /// Нажать и отпустить E.
    fn push(scene: &mut Scene) {
        let press = Press {
            at: scene.pointer,
            ..Press::default()
        };
        scene.step(|action| action == Action::Use, press);
        live(scene, 0.05);
    }

    fn click(scene: &mut Scene, Area(x, y, wide, tall): Area) {
        scene.press_window((x + wide / 2, y + tall / 2), false, false);
    }

    fn told(scene: &Scene) -> &str {
        &scene.board.as_ref().unwrap().told.0
    }

    /// Весь груз — в рюкзак.
    fn pack(scene: &mut Scene) {
        let lines = scene.world.voyage.cargo.clone();
        assert_eq!(lines.len(), 7);
        for line in lines {
            let left = scene
                .world
                .bag
                .add(&scene.world.catalog, Stack::new(line.item, line.need));
            assert!(left.is_empty());
        }
    }

    #[test]
    fn board_opens_by_key_and_closes_when_the_cat_walks_away() {
        let mut scene = yard(DESK);
        let words = scene.plate_words().unwrap().0;
        assert!(words[0].starts_with("Склад: груз для котолёта 0/7"));
        if !PHONE {
            assert_eq!(words[1], "E - открыть, X - забрать");
        }
        push(&mut scene);
        assert!(scene.has_window() && scene.board.is_some() && !scene.window.open);
        // Доска открылась молча: окно говорит само за себя.
        assert!(!scene
            .notes
            .notes()
            .iter()
            .any(|note| note.original().contains("не работает")));
        scene.choose(Action::Use);
        assert!(!scene.has_window());

        live(&mut scene, 0.05);
        push(&mut scene);
        assert!(scene.has_window());
        scene.world.hero.position.x -= 2. * REACH as f32;
        live(&mut scene, 0.05);
        assert!(!scene.has_window(), "далеко от доски");

        // Доску разобрали — смотреть не на что.
        scene.world.hero.position.x += 2. * REACH as f32;
        point(&mut scene, DESK);
        push(&mut scene);
        assert!(scene.has_window());
        let Cell { x, y } = scene.world.voyage.board.unwrap();
        let hands = Hands {
            at: center((x, y)),
            ..Hands::default()
        };
        scene.world.play(Input {
            hands,
            take: true,
            ..Input::default()
        });
        live(&mut scene, 0.5);
        assert!(!scene.has_window());
    }

    #[test]
    fn button_stores_the_cargo_and_then_builds_the_rocket() {
        let mut scene = yard(DESK);
        pack(&mut scene);
        push(&mut scene);
        click(&mut scene, PLAN.button);
        assert!(
            told(&scene).starts_with("Сложено на склад: Бревно ×30, "),
            "{}",
            told(&scene)
        );
        assert!(told(&scene).ends_with(" Груз 7/7."));
        // Второй щелчок подряд ничего не строит: надпись только что сменилась.
        click(&mut scene, PLAN.button);
        assert!(scene.world.voyage.rocket.is_none() && scene.board.is_some());
        live(&mut scene, PAUSE + 0.1);
        click(&mut scene, PLAN.button);
        assert!(scene.world.voyage.rocket.is_some() && scene.board.is_none());
        assert!(scene.touched);
        let ready = spoken("Груз готов! Подойди к доске склада — [E] и «Построить котолёт».");
        let built = "Котолёт собран! Для заправки зажги дуги Радужного ядра рядом с ним.";
        scene.check_news(&ready, built);

        // Котолёт растёт на площадке, вокруг него пар.
        let commands = |scene: &mut Scene| {
            scene.settle();
            scene.sketch.list.len()
        };
        let whole = commands(&mut scene);
        let rocket = scene.world.voyage.rocket.take();
        assert!(commands(&mut scene) + 40 < whole, "котолёт не нарисован");
        scene.world.voyage.rocket = rocket;
        push(&mut scene);
        click(&mut scene, PLAN.button);
        assert_eq!(told(&scene), "Котолёт загружен — садись в него!");
    }

    #[test]
    fn arrows_choose_the_land_among_the_open_ones() {
        let mut scene = yard(DESK);
        scene.world.voyage.visited = vec![Biome::Meadow, Biome::Snow, Biome::Mushroom];
        live(&mut scene, 0.3);
        push(&mut scene);
        let mut seen = Vec::new();
        for _ in 0..2 {
            click(&mut scene, PLAN.next);
            seen.push(scene.world.destination().unwrap());
            assert!(told(&scene).starts_with("Летим в «"), "{}", told(&scene));
        }
        assert_ne!(seen[0], seen[1]);
        click(&mut scene, PLAN.back);
        assert_eq!(scene.world.destination(), Some(seen[0]));
        click(&mut scene, PLAN.close);
        assert!(!scene.has_window());
    }

    #[test]
    fn chest_sends_the_missing_cargo_home() {
        let mut scene = yard(FAR);
        push(&mut scene);
        let i = scene.world.opened().unwrap();
        assert!(scene.window.open);
        assert!(scene.world.packed_words(Some(i)).is_empty());
        let chest = scene.world.buildings[i].chest.as_mut().unwrap();
        chest.slots[0] = Stack::new(Item::LOG, 40);
        assert_eq!(scene.world.packed_words(Some(i)), "Бревно ×30");
        let words = scene.send_cargo().unwrap();
        assert_eq!(words, "Сложено на склад: Бревно ×30. Груз 1/7.");
        let chest = scene.world.buildings[i].chest.as_ref().unwrap();
        assert_eq!(chest.slots[0].count, 10);
        // Отсюда больше везти нечего.
        assert!(scene.world.packed_words(Some(i)).is_empty());
    }

    /// Рассказ о крае и подсказка над кнопкой не налезают друг на друга ни в одном краю.
    #[test]
    fn words_of_every_land_fit_the_board() {
        let columns = (PLAN.button.2 / text::width("О", BIG)) as usize;
        let rows = |words: &str| wrap(&spoken(words), columns).len() as i32 * (TALL + 4);
        let room = PLAN.button.1 - 6 - PLAN.story.1;
        let between = PLAN.next.0 - PLAN.back.0 - PLAN.back.2;
        let Area(_, top, _, tall) = PLAN.frame;

        let mut world = yard(DESK).world;
        world.voyage.visited = Biome::ALL.to_vec();
        for here in [Biome::Meadow, Biome::Snow] {
            world.land.biome = here;
            for _ in 1..Biome::ALL.len() {
                let to = world.turn_course(1).unwrap();
                let answer = world.set_course(to);
                let [head, blurb] = world.course_words();
                let name = head.trim_end_matches('»').rsplit('«').next().unwrap();
                let wide = if PHONE {
                    text::width(name, BIG)
                } else {
                    14 + text::width(&head, 1)
                };
                assert!(wide <= between, "{head}");
                let lines = world.voyage.cargo.len() as i32;
                assert!(PLAN.line.1 + lines * PLAN.step <= top + tall, "{head}");
                assert!(rows(&answer.words(&world)) <= room, "{head}");

                // Подсказка бывает о рюкзаке и о заправке, а без груза — о сундуках.
                let empty = world.board_button().1;
                let line = world.voyage.cargo[0];
                world.bag.slots[0] = Stack::new(line.item, line.need);
                let packed = world.board_button().1;
                world.bag.slots[0] = Stack::default();
                for hint in [empty, packed, LOADED.into()] {
                    assert!(rows(&blurb) + rows(&hint) <= room, "{head}: {hint}");
                }
            }
        }
    }
}
