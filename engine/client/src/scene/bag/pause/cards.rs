//! Карточки меню паузы: навыки котика за рыбки и подарок рассвета (`show_skills`, `show_gift` из
//! scripts/ui/pause_menu.gd). Правила — engine/src/world/gift.rs.
use super::{Button, Page, Scene, Sheet, Wish};
use crate::{
    render::{blend, Canvas},
    scene::{
        bag::{
            board::{FISH, GOLD},
            draw::{CELL, DIM, HEAD, TEXT, TITLE, WARN},
            Area,
        },
        hud::VEIL,
    },
    screen::Device,
    text::{self, wrap},
};
use mur_glitch_core::{
    catalog::Item,
    godot::Variant,
    inventory::Stack,
    skills::{Perk, Skill},
    sound::{Cue, Sound},
    world::{work::words::plural, Command, GiftNews, Unready, GIFT_LIFE, STEP},
};

/// Столько секунд котик стоит спокойно, прежде чем окно подарка откроется само.
const CALM: f64 = 2.5;
/// И столько секунд оно ещё не слушает нажатий: палец, занятый игрой, подарок не выберет.
const GUARD: f64 = 0.75;
/// Карточек на листе телефона.
const ROWS: usize = 4;
/// Поля карточки.
const PAD: i32 = 7;
/// Больше подарков котик не носит, а лишние бывают только в старых мирах.
const WORN: usize = 3;
/// Цвет подарка, который ждёт (`Player.GIFT_COLOR`), и ленты на его коробочке.
pub(super) const GIFT: u32 = 0xffdb80;
const RIBBON: u32 = 0xe0503c;
/// Полоска подарков: значок, цифра срока и зазор до следующего. И её высота.
const STEP_ASIDE: i32 = 26;
const STRIP: i32 = 21;

/// Что на карточке, кроме кнопки под ней.
#[derive(Default)]
pub(super) struct Card {
    icon: Option<Item>,
    name: &'static str,
    /// Уровень навыка.
    stars: Option<u8>,
    /// Мелко: кто этому учит.
    aside: String,
    text: String,
    /// Справа вверху: сколько рыбок она стоит или слова.
    price: Option<u32>,
    side: String,
    /// Можно ли её взять.
    pub live: bool,
}

/// Подарок рассвета, пока его не видели.
#[derive(Default)]
pub(in crate::scene) struct Surprise {
    /// О подарке, который ждёт, уже сказали.
    told: bool,
    /// Пришёл на этом рассвете, а окно с ним ещё не открывалось.
    fresh: bool,
    /// Сколько секунд котик уже стоит спокойно.
    calm: f64,
    /// В какой день уже подсказали, что рыбок хватает на навык.
    hinted: i64,
    /// И сколько рейсов было у червей, когда сказали, что не хватает только их.
    trips: Option<i64>,
}

impl Scene {
    // ---------------------------------------------------------------- НАВЫКИ

    pub(super) fn lay_skills(&self, number: usize) -> Sheet {
        let (sizes, skills) = (self.sizes(), self.world.skills);
        let shown = if self.phone { ROWS } else { Skill::ALL.len() };
        let count = Skill::ALL.len().div_ceil(shown);
        let list = Skill::ALL.into_iter().skip(number * shown).take(shown);
        let lang = self.lang;
        let cards = list.map(|skill| {
            let level = skills.level(skill);
            let price = skills.price(skill);
            let mut text = self.skill_words(
                match price {
                    Some(_) => skill.step(level),
                    None => skill.effect(level),
                },
                skill,
            );
            // «Мастеру червей» мало рыбок, нужны и рейсы своих червей.
            let need = i64::from(skill.trips(level));
            if need > 0 {
                let done = self.world.worm_trips().min(need);
                let (done, need) = (done.to_string(), need.to_string());
                let trips = lang.fill(
                    "рейсов: {done} из {need}",
                    &[("done", &done), ("need", &need)],
                );
                text += &format!(" · {trips}");
            }
            let teacher = lang.text(self.world.npc_name(skill.teacher()));
            let card = Card {
                name: lang.text(skill.name()),
                stars: Some(level),
                aside: lang.fill("учит {teacher}", &[("teacher", teacher)]),
                text,
                price,
                side: price.map_or_else(|| lang.text("выучено").into(), |price| price.to_string()),
                live: self.world.can_learn(skill).is_ok(),
                ..Card::default()
            };
            (Button::Learn(skill), card)
        });
        let columns = if self.phone { 1 } else { 2 };
        let mut foot = Vec::new();
        if count > 1 {
            let next = (number + 1) % count;
            let words = if next == 0 {
                "К началу"
            } else {
                "Дальше"
            };
            foot.push((Button::Turn(Page::Skills(next)), words));
        }
        foot.push((self.way_back(), self.way_words()));
        let fish = self.world.purse.skill_fish().unwrap_or(0).to_string();
        let lead = lang.fill("Рыбок: {fish} — учи навыки у жителей", &[("fish", &fish)]);
        let wide = if self.phone { 612 } else { 262 };
        let size = (wide, sizes.card);
        self.lay_cards(
            "Навыки котика",
            lead,
            cards.collect(),
            (columns, size),
            "",
            foot,
        )
    }

    /// Что даёт навык, на языке игрока. `russian` — строка ядра ([`Skill::effect`], [`Skill::step`]): в
    /// ней на месте скобок число или «30 → 45». В словаре эти строки пришли из Godot: «копка быстрее на
    /// %d %%».
    pub(in crate::scene) fn skill_words(&self, russian: String, skill: Skill) -> String {
        let words = skill.words();
        let Some((head, tail)) = words.split_once("{}") else {
            return russian;
        };
        let value = russian
            .strip_prefix(head)
            .and_then(|rest| rest.strip_suffix(tail));
        let key = words.replace('%', "%%").replace("{}", "%d");
        let shown = self.lang.text(&key);
        match value {
            Some(value) if shown != key => shown.replacen("%d", value, 1).replace("%%", "%"),
            _ => russian,
        }
    }

    /// Выучить навык. Просьба к игре — запомнить его в настройках.
    pub(super) fn learn(&mut self, skill: Skill) -> Option<Wish> {
        self.ask(Command::Learn(skill));
        self.learnt.take()
    }

    pub(in crate::scene) fn tell_skill(&mut self, skill: Skill, answer: Result<(), Unready>) {
        let (words, good) = match answer {
            Ok(()) => {
                let level = self.world.skills.level(skill);
                let what = self.skill_words(skill.effect(level), skill);
                (self.lang.fill("Выучено: {what}!", &[("what", &what)]), true)
            }
            Err(why) => (refusal(why), false),
        };
        if let Some(pause) = &mut self.pause {
            pause.told = (words, good);
        }
        if good {
            self.ring(1.2);
            let levels = Variant::Int(self.world.skills.0);
            self.learnt = Some(Wish::Set("skills", "levels", levels));
        }
    }

    /// Рыбок прибавилось: раз в день напомнить, что их хватает на навык (`Game._skill_hint`). Всё остальное
    /// выучено — назвать тот, которому не хватает рейсов червей, и снова, когда рейсов прибавится.
    pub(in crate::scene) fn hint_skill(&mut self) {
        let world = &self.world;
        let day = world.clock.day;
        if self.surprise.hinted == day {
            return;
        }
        let ready = |skill| world.can_learn(skill).is_ok();
        let poor = |skill| matches!(world.can_learn(skill), Err(Unready::Poor { .. }));
        let mut skills = Skill::ALL.into_iter();
        let words = if skills.clone().any(ready) {
            "Рыбок хватает на навык котика!".to_owned()
        } else if skills.clone().any(poor) {
            return;
        } else {
            let fish = world.purse.skill_fish().unwrap_or(0);
            let far = skills.find_map(|skill| match world.can_learn(skill) {
                Err(Unready::Trips { need, done }) => {
                    let price = world.skills.price(skill)?;
                    (fish >= i64::from(price)).then_some((skill, need, done))
                }
                _ => None,
            });
            let Some((skill, need, done)) = far.filter(|far| self.surprise.trips != Some(far.2))
            else {
                return;
            };
            self.surprise.trips = Some(done);
            let name = skill.name();
            format!("Рыбок хватает на «{name}»! Рейсов ручного червя: {done} из {need}.")
        };
        self.surprise.hinted = day;
        let way = match self.device {
            Device::Keys => "K — навыки котика",
            Device::Touch => "Кнопка «меню», потом «Навыки»",
            Device::Gamepad => "Start, потом «Навыки котика»",
        };
        self.say(&format!("{words} {way}"));
    }

    // ---------------------------------------------------------------- ПОДАРОК РАССВЕТА

    /// Сколько значков в полоске подарков: те, что на котике, и коробочка, пока подарок ждёт.
    fn gifts_shown(&self) -> usize {
        let gifts = &self.world.gifts;
        if !self.world.has_gifts() {
            return 0;
        }
        gifts.worn.worn().count() + usize::from(gifts.waits)
    }

    /// Звать ли на страницу подарков из меню.
    pub(super) fn has_gift_page(&self) -> bool {
        self.gifts_shown() > 0
    }

    pub(super) fn lay_gift(&self) -> Sheet {
        let (gifts, lang) = (&self.world.gifts, self.lang);
        let card = |perk: Perk| Card {
            icon: Some(perk.icon()),
            name: lang.text(perk.name()),
            text: self.in_lang(perk.effect()),
            live: true,
            ..Card::default()
        };
        let (title, lead, words, mut note);
        let cards = if gifts.waits {
            title = "Подарок рассвета";
            lead = "Котик пережил ночь! Выбери одно из трёх.";
            words = "Потом";
            let life = GIFT_LIFE.to_string();
            note = lang.fill("Подарок приходит на {n} рассветов.", &[("n", &life)]);
            let names: Vec<_> = gifts
                .worn
                .worn()
                .map(|perk| lang.text(perk.name()))
                .collect();
            if let Some(old) = gifts.leaves() {
                let old = lang.text(old.name());
                let full = "С котиком не больше трёх подарков: новый заменит «{name}».";
                note = lang.fill(full, &[("name", old)]);
            } else if !names.is_empty() {
                let names = names.join(", ");
                let worn = lang.fill("Уже с котиком: {names}.", &[("names", &names)]);
                note = format!("{worn} {note}");
            }
            let cards = self.world.gift_cards().into_iter();
            cards.map(|perk| (Button::Take(perk), card(perk))).collect()
        } else {
            title = "Подарки рассвета";
            lead = "На рассвете три карточки, взять можно одну.";
            words = self.way_words();
            note = match self.world.next_gift() {
                1 => lang
                    .text("Следующий подарок — на ближайшем рассвете.")
                    .into(),
                count => {
                    let nights = lang.text(plural(count, ["ночь", "ночи", "ночей"]));
                    let count = count.to_string();
                    let next = "Следующий подарок — через {n} {nights}.";
                    lang.fill(next, &[("n", &count), ("nights", nights)])
                }
            };
            let more = gifts.worn.worn().count().saturating_sub(WORN);
            if more > 0 {
                let more = more.to_string();
                let strip = "С котиком ещё {more}: они видны в полоске вверху.";
                note = format!("{note} {}", lang.fill(strip, &[("more", &more)]));
            }
            let worn = gifts.worn.worn().take(WORN).map(|perk| {
                let left = gifts.left(perk).map(|left| {
                    let dawns = lang.text(plural(left, ["рассвет", "рассвета", "рассветов"]));
                    let left = left.to_string();
                    lang.fill("ещё {n} {dawns}", &[("n", &left), ("dawns", dawns)])
                });
                let side = left.unwrap_or_default();
                (Button::Nothing, Card { side, ..card(perk) })
            });
            worn.collect()
        };
        // Крупные буквы телефона кладут длинные слова в две строки.
        let (wide, spare) = if self.phone { (612, 8) } else { (420, 0) };
        let size = (wide, self.sizes().card + spare);
        let foot = vec![(self.way_back(), words)];
        self.lay_cards(title, lead.into(), cards, (1, size), &note, foot)
    }

    /// Подарок взят, `gone` уступил ему место.
    pub(in crate::scene) fn tell_gift(&mut self, perk: Perk, gone: Option<Perk>) {
        self.touched = true;
        self.turn_back();
        if let Some(gone) = gone {
            let name = gone.name();
            self.say(&format!(
                "Подарок «{name}» уступил место новому: с котиком их не больше трёх"
            ));
        }
        let (name, effect) = (perk.name(), perk.effect());
        self.say(&format!("Подарок рассвета: «{name}» — {effect}"));
        self.ring(1.25);
    }

    fn ring(&mut self, pitch: f64) {
        self.cues.push(Cue {
            sound: Sound::Craft,
            at: None,
            volume: -6.,
            pitch: pitch.into(),
        });
    }

    /// Рассказать, что на рассвете стало с подарками, а новый в спокойную минуту показать самим
    /// (`UI._tick_gift`).
    pub(in crate::scene) fn hear_gifts(&mut self) {
        let waits = self.world.has_gifts() && self.world.gifts.waits;
        // Подарок мог ждать и раньше, чем открыли мир.
        let told = std::mem::replace(&mut self.surprise.told, waits);
        let mut calls = waits && !told;
        for news in std::mem::take(&mut self.world.gift_news) {
            let words = match news {
                GiftNews::Came => {
                    self.surprise.fresh = true;
                    continue;
                }
                GiftNews::Waits => {
                    calls = true;
                    continue;
                }
                GiftNews::Last(perk) => {
                    format!("Подарок «{}» с котиком до следующего рассвета", perk.name())
                }
                GiftNews::Gone(perk) => {
                    format!("Подарок «{}» ушёл с рассветом: его срок вышел", perk.name())
                }
            };
            self.say(&words);
        }
        if calls {
            let way = match self.device {
                Device::Keys => "Нажми P и выбери одно из трёх",
                Device::Touch => "Коснись золотой коробочки вверху",
                Device::Gamepad => "Start, потом «Подарок рассвета»",
            };
            self.say(&format!("Подарок рассвета ждёт! {way}"));
        }
        let stands = self.world.hero.on_ground && !self.world.in_water();
        let calm = stands && self.is_up() && !self.has_window() && self.respite.is_none();
        if !self.surprise.fresh || !calm {
            self.surprise.calm = 0.;
            return;
        }
        self.surprise.calm += STEP;
        if self.surprise.calm >= CALM {
            self.open_page(Page::Gift);
            if let Some(pause) = &mut self.pause {
                pause.guard = GUARD;
            }
        }
    }

    /// Страницу открыли прямо из мира — клавишей, значком или она сама: «Назад» вернёт в мир.
    pub fn open_skills(&mut self) {
        if self.world.purse.fish.is_some() {
            self.open_page(Page::Skills(0));
        }
    }

    pub fn open_gift(&mut self) {
        if self.world.has_gifts() {
            self.open_page(Page::Gift);
        }
    }

    fn open_page(&mut self, page: Page) {
        if let Some(pause) = &self.pause {
            // Чем открыли, тем и закрывают.
            if pause.page == page {
                self.turn_back();
            }
            return;
        }
        self.open_pause();
        if let Some(pause) = &mut self.pause {
            pause.direct = true;
        }
        self.turn_pause(page);
    }

    /// Подарок увидели: само окно больше не откроется.
    pub(super) fn see_gift(&mut self, page: Page) {
        if page == Page::Gift {
            (self.surprise.fresh, self.surprise.calm) = (false, 0.);
        }
    }

    fn way_back(&self) -> Button {
        if self.pause.as_ref().is_some_and(|pause| pause.direct) {
            Button::Resume
        } else {
            Button::Turn(Page::Menu)
        }
    }

    fn way_words(&self) -> &'static str {
        match self.way_back() {
            Button::Resume => "Играть",
            _ => "Назад",
        }
    }

    // ---------------------------------------------------------------- РАСКЛАДКА И РИСУНОК

    /// Карточки в столько столбцов, под ними строка и ряд кнопок.
    fn lay_cards(
        &self,
        title: &'static str,
        lead: String,
        cards: Vec<(Button, Card)>,
        (columns, (wide, tall)): (usize, (i32, i32)),
        note: &str,
        foot: Vec<(Button, &str)>,
    ) -> Sheet {
        const GAP: i32 = 6;
        let sizes = self.sizes();
        let rows = cards.len().div_ceil(columns) as i32;
        let full = columns as i32 * (wide + GAP) - GAP;
        let notes = wrap(note, text::fit(full / sizes.big));
        let under = notes.len() as i32 * sizes.line();
        let high = rows * (tall + GAP) + under + sizes.gap / 2 + sizes.tall;
        let (frame, mut top) = self.lay((full, high));
        if self.phone {
            top = sizes.head();
        }
        let left = frame.0 + (frame.2 - full) / 2;
        let place = |i: usize| {
            let (column, row) = ((i % columns) as i32, (i / columns) as i32);
            let (x, y) = (left + column * (wide + GAP), top + row * (tall + GAP));
            Area(x, y, wide, tall)
        };
        let mut buttons: Vec<_> = cards
            .iter()
            .enumerate()
            .map(|(i, &(button, _))| (button, place(i), String::new()))
            .collect();
        let cards = cards.into_iter().enumerate();
        let cards = cards.map(|(i, (_, card))| (place(i), card)).collect();
        // Первой рамка встаёт на «Потом»: случайное нажатие ничего не выберет и не купит.
        buttons.splice(0..0, self.foot(frame, foot));
        let y = top + rows * (tall + GAP);
        let notes = (0..).zip(notes);
        let place = |i: i32| Area(frame.0, y + i * sizes.line(), frame.2, 7 * sizes.big);
        let notes = notes.map(|(i, line)| (place(i), line));
        Sheet {
            frame: Some(frame),
            title,
            lead,
            buttons,
            cards,
            notes: notes.collect(),
            ..Sheet::default()
        }
    }

    pub(super) fn draw_card(&self, canvas: &mut Canvas, area: Area, card: &Card) {
        let Area(x, y, wide, tall) = area;
        let big = self.sizes().big;
        let letter = 7 * big;
        let mut left = x + PAD;
        if let Some(icon) = card.icon {
            let size = 32;
            self.draw_icon(canvas, icon, (left, y + (tall - size) / 2), size);
            left += size + PAD;
        }
        let ink = |color: u32| if card.live { color } else { DIM };
        let lines = wrap(&card.text, text::fit((x + wide - PAD - left) / big));
        // Кто учит: на телефоне рядом со звёздами, под мышь — третьей строкой.
        let third = big == 1 && !card.aside.is_empty();
        let down = letter + 4;
        let rows = lines.len() as i32 + i32::from(third);
        let mut y = y + (tall - rows * down - letter) / 2;
        canvas.label(left, y, big, card.name, ink(TITLE));
        let mut right = left + text::width(card.name, big) + 4 * big;
        if let Some(level) = card.stars {
            for star in 0..Skill::TOP {
                let color = if star < level {
                    GOLD
                } else {
                    blend(CELL, DIM, 90)
                };
                canvas.label(right, y, big, "★", color);
                right += letter;
            }
        }
        let mut edge = x + wide - PAD;
        if card.price.is_some() {
            edge -= letter + 2 * big;
            canvas.symbol(edge + 2 * big, y + big, big, &FISH, 7, ink(GOLD));
        }
        edge -= text::width(&card.side, big) - big;
        canvas.label(edge, y, big, &card.side, ink(TEXT));
        if !third {
            canvas.label(right + 4, y + 4, 1, &card.aside, DIM);
        }
        for line in &lines {
            y += down;
            canvas.label(left, y, big, line, ink(HEAD));
        }
        if third {
            canvas.label(left, y + down, 1, &card.aside, DIM);
        }
    }

    /// Полоска подарков справа от заряда импульса: левый край, верх и ширина. `None` — их нет.
    pub(in crate::scene) fn gift_strip(&self) -> Option<(i32, i32, i32)> {
        let count = self.gifts_shown() as i32;
        let [left, top, ..] = self.shape.insets;
        (count > 0).then_some((left + 108, top + 6, count * STEP_ASIDE + 3))
    }

    /// Точка на полоске подарков. Под палец она чуть больше, чем видно.
    pub fn on_gifts(&self, (u, v): (i32, i32)) -> bool {
        let slop = if self.device == Device::Touch { 8 } else { 0 };
        self.gift_strip().is_some_and(|(x, y, wide)| {
            let area = Area(x - slop, y - slop, wide + 2 * slop, STRIP + 2 * slop);
            area.holds((u, v))
        })
    }

    /// Значки подарков и сколько рассветов им осталось, последний — красным. В конце золотая
    /// коробочка, если подарок ждёт (`HUD._draw_gift_btn`).
    pub(in crate::scene) fn draw_gifts(&self, canvas: &mut Canvas) {
        let Some((x, y, wide)) = self.gift_strip() else {
            return;
        };
        let gifts = &self.world.gifts;
        canvas.fill(Area(x, y, wide, STRIP).rect(), VEIL, (0, 0));
        let mut left = x + 3;
        for perk in gifts.worn.worn() {
            self.draw_item(canvas, Stack::new(perk.icon(), 1), (left, y + 2), 16);
            if let Some(dawns) = gifts.left(perk) {
                let color = if dawns == 1 { WARN } else { TEXT };
                canvas.outlined(left + 17, y + 12, &dawns.to_string(), color);
            }
            left += STEP_ASIDE;
        }
        if gifts.waits {
            canvas.rect(left + 2, y + 9, 12, 8, blend(GIFT, 0, 38));
            canvas.rect(left + 1, y + 6, 14, 4, GIFT);
            canvas.rect(left + 7, y + 6, 2, 11, RIBBON);
            canvas.rect(left + 4, y + 3, 3, 3, RIBBON);
            canvas.rect(left + 9, y + 3, 3, 3, RIBBON);
            canvas.outlined(left + 17, y + 12, "!", GIFT);
        }
    }
}

fn refusal(why: Unready) -> String {
    match why {
        Unready::Workshop => "В мастерской навыки не учат".into(),
        Unready::Known => "Уже выучено до конца".into(),
        Unready::Trips { need, done } => {
            format!("Сначала твои черви: рейсов {done} из {need}")
        }
        Unready::Poor { need, have } => format!("Не хватает рыбок: есть {have}, нужно {need}"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{scene::tests::terrace, screen::Screen};

    #[test]
    fn every_card_holds_its_words() {
        let phone = Screen {
            size: (2400, 1080),
            dpi: 420,
            ..Screen::default()
        };
        let russian = |line: &str| {
            line.chars()
                .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
        };
        let places = [(Screen::default(), Device::Keys), (phone, Device::Touch)];
        let languages = ["ru", "en", "es", "pt", "id", "tr"];
        for (code, (screen, device)) in languages
            .into_iter()
            .flat_map(|code| places.map(|place| (code, place)))
        {
            let mut scene = terrace();
            scene.lang = crate::tr::Lang::from_code(code);
            scene.fit(screen.frame(), device);
            scene.world.purse.fish = Some(0);
            let mut cards = Vec::new();
            for level in 0..=Skill::TOP {
                for skill in Skill::ALL {
                    scene.world.skills.set(skill, level);
                }
                let sheets = if scene.phone { 2 } else { 1 };
                cards.extend((0..sheets).flat_map(|sheet| scene.lay_skills(sheet).cards));
            }
            assert_eq!(cards.len(), 4 * Skill::ALL.len());
            let lang = scene.lang;
            let nine = lang.fill(
                "ещё {n} {dawns}",
                &[("n", "9"), ("dawns", lang.text("рассветов"))],
            );
            for perk in Perk::ALL {
                scene.world.gifts = Default::default();
                scene.world.gifts.worn.set(perk, true);
                let mut sheet = scene.lay_gift();
                sheet.cards[0].1.side.clone_from(&nine);
                cards.append(&mut sheet.cards);
            }
            for (Area(_, _, wide, tall), card) in cards {
                let words = [
                    card.name,
                    card.aside.as_str(),
                    card.text.as_str(),
                    card.side.as_str(),
                ];
                let left: Vec<_> = words.into_iter().filter(|words| russian(words)).collect();
                assert!(code == "ru" || left.is_empty(), "{code}: {left:?}");
                let big = scene.sizes().big;
                let icon = card.icon.map_or(0, |_| 32 + PAD);
                let room = wide - 2 * PAD - icon;
                let mut row = text::width(card.name, big) + text::width(&card.side, big);
                row += card.stars.map_or(0, |_| 25 * big) + card.price.map_or(0, |_| 9 * big);
                let mut lines = 1 + wrap(&card.text, text::fit(room / big)).len() as i32;
                if big > 1 {
                    row += text::width(&card.aside, 1);
                } else {
                    lines += i32::from(!card.aside.is_empty());
                }
                assert!(
                    row + 8 * big <= room,
                    "{code} {device:?} {}: {row} из {room}",
                    card.name
                );
                let high = lines * (7 * big + 4) - 4;
                assert!(
                    high + 6 <= tall,
                    "{code} {device:?} {}: {high} из {tall}, {}",
                    card.name,
                    card.text
                );
            }
        }
    }
}
