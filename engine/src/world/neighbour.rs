//! Знакомство с Пушком и одно угощение на весь мир (Game.neighbour_talk).
use super::{
    folk::{READING, TALK},
    spell::Cat,
    GameWorld, Memo, STEP,
};
use crate::{
    catalog::Item,
    hero::Ground,
    sound::Sound,
    worldgen::Place,
    yard::{self, SAY_TIME},
};
use alloc::{format, string::String, vec::Vec};

const ASKED: i64 = 1;
const DONE: i64 = 2;
const HELLO: &str = "Мур-р… Ой, проснулся! Я Пушок, твой сосед. Угостишь яблочком? Яблоня — внизу у лагеря, слева: потряси её [E].";
const WAIT: &str = "Яблочко! Потряси яблоню у лагеря [E] — или загляни в сундук у меня в домике.";
const TIPS: [&str; 4] = [
    "В луже у лагеря плавает рыбка — подойди и лови лапкой [E]!",
    TRAMPOLINE,
    "Залезь на макушку дерева — оттуда видно далеко, карта откроется сама.",
    "В домике сундук с гостинцами — бери, это тебе!",
];
/// Пока на батуте стоит котолёт, с него не прыгнешь, и о нём молчат.
const TRAMPOLINE: &str = "Видишь батут слева от лагеря? Держи прыжок — улетишь выше домика!";
/// Ещё одна в тот же круг, когда у озера ждёт лапа.
const GLINT: &str = "Увижу солнечного зайчика — лапы сами прыгают! А большая лапа в озере так умеет? Посвети лучом на воду рядом с ней!";
/// Реплики идут по кругу, а в нём их то четыре, то пять, то шесть: счёт годится для любого.
const ROUNDS: u8 = 60;

impl GameWorld {
    /// Состояние задания остаётся в разделе game вместе с остальной историей двора.
    pub fn neighbour_state(&self) -> i64 {
        self.rest
            .get("game")
            .map_or(0, |game| game.int("neighbour_state", 0).clamp(0, DONE))
    }

    pub fn neighbour_marker(&self) -> &'static str {
        match self.neighbour_state() {
            DONE => "",
            ASKED if self.bag.count_of(Item::APPLE) > 0 => "?",
            _ => "!",
        }
    }

    /// В Godot дочерние чары идут сразу после шага Пушка. Их таймер работает,
    /// даже когда от Большого дерева почти ничего не осталось.
    pub fn move_neighbour(&mut self) {
        self.step_neighbour(STEP);
        self.tend_spell(Cat::Neighbour);
    }

    /// Раз в полсекунды проверяем крыльцо, в первый видимый кадр тоже.
    pub fn step_neighbour(&mut self, dt: f64) {
        let stands = yard::visible(self);
        let home = yard::home(self.land.camp);
        let cells = &self.cells;
        self.neighbour.step(dt, self.hero.position, stands, || {
            yard::perch(home, |cell| cells.solid(cells.tile(cell.x, cell.y)))
        });
    }

    /// Дверь дома важнее, а при равном расстоянии житель Мурграда отвечает первым.
    pub(super) fn closer_neighbour(&self, npc: Option<usize>) -> bool {
        let hero = self.hero.position;
        let away = hero.distance_to(self.neighbour.pos);
        away < TALK
            && !self.hero.indoors
            && self.house_near().is_none()
            && npc.is_none_or(|i| away < hero.distance_to(self.villagers[i].body.at))
            && yard::visible(self)
    }

    fn direction(&self) -> &'static str {
        let village = self.land.village.as_ref();
        let left = village.is_some_and(|v| v.cell.x >= 0 && v.cell.x < self.land.camp.x);
        match (village.map_or(Place::Surface, |v| v.place), left) {
            (Place::Surface, true) => "налево, по табличкам «← Мурград».",
            (Place::Surface, false) => "направо, по табличкам «Мурград →».",
            (Place::Sky, true) => "налево по табличкам, а там — на остров в небе, по лиане.",
            (Place::Sky, false) => "направо по табличкам, а там — на остров в небе, по лиане.",
            (Place::Deep, true) => "налево по табличкам, а там — глубоко под землю.",
            (Place::Deep, false) => "направо по табличкам, а там — глубоко под землю.",
        }
    }

    /// Ответ хозяина мира. При знакомстве яблоко остаётся в рюкзаке.
    pub fn ask_neighbour(&mut self) -> Option<String> {
        if !yard::visible(self) {
            return None;
        }
        Some(match self.neighbour_state() {
            0 => {
                self.set_game("neighbour_state", ASKED.into());
                HELLO.into()
            }
            ASKED => {
                if !self.bag.remove(Item::APPLE, 1) {
                    return Some(WAIT.into());
                }
                self.set_game("neighbour_state", DONE.into());
                self.pay_neighbour();
                format!("Ням! Вкуснотища! Держи рыбки за угощение. А теперь — в Мурград: {} Там Бабушка Мурлыка ждёт помощников!", self.direction())
            }
            _ => {
                let glint = self.has_paw().then_some(GLINT);
                let trampoline = yard::trampoline(self.land.camp);
                let is_pressed = self.is_pressed(trampoline.x, trampoline.y);
                let tips = TIPS
                    .into_iter()
                    .filter(|&tip| tip != TRAMPOLINE || !is_pressed);
                let tips: Vec<&str> = tips.chain(glint).collect();
                let i = usize::from(self.neighbour.tip) % (tips.len() + 1);
                self.neighbour.tip = (self.neighbour.tip + 1) % ROUNDS;
                if let Some(text) = tips.get(i) {
                    (*text).into()
                } else {
                    format!("Мурград — {}", self.direction())
                }
            }
        })
    }

    /// Дать дочитать реплику. Принесённым яблоком можно угостить сразу.
    pub fn press_neighbour(&mut self) -> Option<String> {
        self.hear(Sound::CatMeow, -10., 1.1..=1.35);
        if self.neighbour.answers == Some(self.uid)
            && SAY_TIME - self.neighbour.say_t < READING
            && self.neighbour_marker() != "?"
        {
            return None;
        }
        let line = self.ask_neighbour()?;
        self.end_conversation();
        self.neighbour.speak(line.clone(), Some(self.uid));
        self.jot(Memo::Talked(None));
        Some(line)
    }
}
