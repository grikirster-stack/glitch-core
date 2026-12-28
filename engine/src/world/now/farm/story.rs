//! История «Кто стучит?» (scripts/world/knock.gd): ответить на стук, прочитать дневник, взять подарок, посадить
//! росток света и довести его до цветка, а пока он растёт — спросить, кто стучит, в Мурграде.

use super::{
    super::{
        light::{Miss, BEHIND},
        Card,
    },
    apart, middle, Step,
};
use crate::{
    beams::RED,
    catalog::{balance::COAL_BURN, Item},
    math::Vec2,
    words::capital,
    world::{farm::flower::Bud, knock::Stage, quests::ELDER, GameWorld, Work},
    worldgen::Cell,
    yard,
};
use alloc::{format, string::String, vec::Vec};

const TITLE: &str = "Кто стучит?";
/// Горелка дальше стольких клеток от ростка — чужая этому делу.
const NEAR: i32 = 8;
/// Дальше стольких клеток от лагеря карточка сундук не вспоминает: о тайнике далёкой руины котик ещё не
/// знает.
const CHEST: i32 = 40;
/// Столько угля просят для начала. Всё, чего не хватает до цветка, — когда росток уже потянулся к лучу.
const FIRST_COAL: i32 = 3;
/// Письма вожака и рудокопа прямо говорят, кто стучит.
const WHO_KNOCKS: [u8; 2] = [5, 6];
const IN_ROW: &str = "Луч идёт прямо или наискосок — поставь её в один ряд с ростком";
const GROWS: &str = "Луч горелки растит росток света";

/// К какой части истории ведёт шаг. Счёт зовов у каждой свой: на «ответь» не уйдут зовы к подарку и ростку.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Part {
    /// Ответить на стук.
    Call,
    /// Прочитать, что про него знала Первая семёрка.
    Diary,
    /// Взять подарок и вырастить цветок.
    Gift,
    /// Починить росток.
    Mend,
    /// Спросить Бабушку Мурлыку.
    Ask,
}

impl Part {
    pub const COUNT: usize = 5;
}

/// К каким частям звали уже сколько можно: мимо них — к следующей.
pub(super) type Tired = [bool; Part::COUNT];

fn step(text: &str, icon: Item, at: Option<Vec2>, done: i32, detail: impl Into<String>) -> Step {
    Step::new(Card::new(text, icon, at).told(detail).titled(TITLE), done)
}

impl GameWorld {
    /// Вечер, снизу стучат: до рассвета карточка зовёт к колокольчику, а ответил — к терминалу, где про этот
    /// стук написано.
    pub(super) fn knock_card(&self) -> Option<Card> {
        let (knock, day) = (&self.knock, self.clock.day);
        if !self.has_prologue() || self.is_far_below(&self.hero) || !self.yard_stands() {
            return None;
        }
        let is_called = knock.stage == Stage::Called && knock.said == day;
        let is_answered = knock.stage == Stage::Answered && knock.answered == day;
        let step = if is_called || knock.is_first_reply() {
            Some(self.answer_step())
        } else if is_answered && self.is_awake_below() {
            self.diary_step()
        } else {
            None
        };
        step.map(|step| step.card)
    }

    /// Следующий шаг истории. `None` — пока звать некуда.
    pub(super) fn story_step(&self, tired: &Tired) -> Option<(Part, Step)> {
        let stage = self.knock.stage;
        if stage < Stage::Called || !self.has_prologue() || !self.yard_stands() {
            return None;
        }
        let answer = || Some((Part::Call, self.answer_step()));
        let diary = || Some((Part::Diary, self.diary_step()?));
        let ask = || Some((Part::Ask, self.ask_step()?));
        // В день ответа дневник первый: туда послал Пушок. Потом — после Бабушки.
        let next: [&dyn Fn() -> Option<(Part, Step)>; 3] = match stage {
            Stage::Called => [&|| self.gift_step(), &answer, &|| None],
            Stage::Answered => [&|| self.gift_step(), &diary, &ask],
            _ => [&|| self.gift_step(), &ask, &diary],
        };
        let mut steps = next.iter().filter_map(|step| step());
        steps.find(|(part, _)| !tired[*part as usize])
    }

    fn answer_step(&self) -> Step {
        let bell = Some(yard::bell_center(self.land.camp));
        let detail = "Позвони в колокольчик под Большим деревом";
        step("Ответь на стук", Item::GARLAND, bell, 0, detail)
    }

    fn diary_step(&self) -> Option<Step> {
        let at = Some(middle(self.diary_terminal()?));
        let is_today = self.knock.stage == Stage::Answered;
        let detail = "Там дневник Первой семёрки: они тоже слышали этот стук";
        let done = if is_today { 90 } else { 110 };
        Some(step("Прочитай терминал", Item::GARLAND, at, done, detail))
    }

    /// Письма семёрки уже сказали сами — спрашивать не о чем.
    fn ask_step(&self) -> Option<Step> {
        let is_known = WHO_KNOCKS.iter().any(|&land| self.diary.is_whole(land));
        if is_known || !self.can_ask_elder() {
            return None;
        }
        let home = Some(self.villagers[ELDER].home);
        let detail = "Бабушка Мурлыка живёт в Мурграде давно и слышала этот стук";
        Some(step("Спроси, кто стучит", Item::GARLAND, home, 100, detail))
    }

    /// Подарок под колокольчиком, а взял — росток: пока в мире не раскрылся первый цветок.
    fn gift_step(&self) -> Option<(Part, Step)> {
        let item = Item::LIGHT_BUD;
        match self.knock.stage {
            Stage::Gift => {
                let bell = Some(yard::bell_center(self.land.camp));
                let words = "Загляни под колокольчик";
                Some((
                    Part::Gift,
                    step(words, item, bell, 10, "Там что-то светится"),
                ))
            }
            Stage::Done if !self.has_bloomed() => self.light_step(),
            _ => None,
        }
    }

    /// Раскрывался ли в этой игре хоть один цветок света. Роща за озером помнит о нём и в другом краю.
    fn has_bloomed(&self) -> bool {
        let grove = self.rest.get("game").and_then(|game| game.get("star_echo"));
        self.blooms > 0 || grove.is_some_and(|grove| grove.flag("awake", false))
    }

    /// Посадить росток, посветить на него и донести топлива до самого цветка. Горелка с углём — самый
    /// простой луч: четыре камня, две глины. `None` — растёт, и топлива хватит, или ростка больше нет.
    fn light_step(&self) -> Option<(Part, Step)> {
        let gift = |step| Some((Part::Gift, step));
        let item = Item::LIGHT_BUD;
        let Some((i, bud)) = self.own_bud() else {
            if self.bag.count_of(item) > 0 {
                let detail = "На траву или землю, над ростком — пустая клетка";
                return gift(step("Посади росток света", item, None, 20, detail));
            }
            let found = self.lost(item).or_else(|| self.stored(item, GROWS))?;
            return gift(Step::new(found.titled(TITLE), 15));
        };
        let Cell { x, y } = self.buildings[i].cell;
        let at = middle(Cell { x, y });
        if self.buildings[i].broken {
            let detail = "Почини камнем или хламом";
            let mend = step("Почини росток света", item, Some(at), 25, detail);
            return Some((Part::Mend, mend));
        }
        if bud.lit != 0 {
            // Под коллектором, двумя горелками или другим цветом котик растит его по-своему: углём не
            // помогаем.
            let [burner] = *self.bud_feeders(i) else {
                return None;
            };
            let is_red = bud.lit == RED;
            return is_red
                .then(|| self.fuel_step(burner, bud))
                .flatten()
                .and_then(gift);
        }
        let burners = (0..self.buildings.len()).filter(|&i| self.burner(i).is_some());
        let far = |i: usize| apart(self.buildings[i].cell, Cell { x, y });
        let mut beside: Vec<usize> = burners
            .filter(|&i| !self.buildings[i].permanent && far(i) <= NEAR)
            .collect();
        crate::sort::sort_custom(&mut beside, |&a, &b| far(a) < far(b));
        let is_free = |&&i: &&usize| self.bud_of(i).is_none() && !self.serves_core(i);
        let own = self
            .grower(i)
            .or_else(|| beside.iter().find(is_free).copied());
        let Some(burner) = own else {
            let is_taken = beside.iter().any(|&i| self.serves_core(i));
            return gift(self.burner_step(at, is_taken));
        };
        if self.color_in(burner) == 0 {
            return self.fuel_step(burner, bud).and_then(gift);
        }
        let place = Some(middle(self.buildings[burner].cell));
        if self.burner(burner).is_some_and(|burner| !burner.enabled) {
            let detail = "нажми E у горелки пустой лапой";
            return gift(step("Включи горелку", Item::BURNER, place, 54, detail));
        }
        let (words, done, detail) = match self.miss(Cell { x, y }, burner)? {
            Miss::Row => ("Переставь горелку", 55, IN_ROW),
            Miss::Turn => (
                "Поверни горелку к ростку",
                56,
                "Щёлкай по горелке правой кнопкой мыши, пока луч не попадёт в росток",
            ),
            Miss::Building => ("Переставь горелку", 55, BEHIND),
            Miss::Blocks => (
                "Убери блоки перед лучом",
                57,
                "Между горелкой и ростком должно быть пусто",
            ),
        };
        gift(step(words, Item::BURNER, place, done, detail))
    }

    /// Росток котика, который ещё не раскрылся: первым — под лучом, потом со своей горелкой, потом тот, что
    /// вырос больше.
    fn own_bud(&self) -> Option<(usize, &Bud)> {
        let mut best = None;
        let mut top = -1.0;
        for (i, building) in self.buildings.iter().enumerate() {
            let Work::Bud(bud) = &building.work else {
                continue;
            };
            let is_mine = self.owner(i).is_none_or(|owner| owner == self.uid);
            if bud.bloom != 0 || !is_mine {
                continue;
            }
            let is_lit = if bud.lit != 0 { 2.0 } else { 0.0 };
            let has_burner = if self.grower(i).is_some() { 1.0 } else { 0.0 };
            let rank = bud.grow + is_lit + has_burner;
            if rank > top {
                (best, top) = (Some((i, bud)), rank);
            }
        }
        best
    }

    /// Горелка, которая служит этому ростку. Из двух — та, что с топливом.
    fn grower(&self, bud: usize) -> Option<usize> {
        let burners = (0..self.buildings.len()).filter(|&i| self.burner(i).is_some());
        let serving = burners.filter(|&i| self.bud_of(i) == Some(bud));
        serving.reduce(
            |best, next| {
                if self.color_in(best) == 0 {
                    next
                } else {
                    best
                }
            },
        )
    }

    /// Горелки у ростка нет. `is_taken` — рядом стоит та, что зажигает дуги ядра.
    fn burner_step(&self, bud: Vec2, is_taken: bool) -> Step {
        let (item, count) = (Item::BURNER, |item| self.bag.count_of(item) as i32);
        if count(item) > 0 {
            return step("Поставь горелку у ростка", item, Some(bud), 40, IN_ROW);
        }
        let why = if is_taken {
            "Горелка рядом — для ядра, ростку нужна своя"
        } else {
            GROWS
        };
        if let Some(card) = self.lost(item).or_else(|| self.stored(item, why)) {
            return Step::new(card.titled(TITLE), 30);
        }
        let card = Card {
            at: None,
            ..self.burner_card().told(why).titled(TITLE)
        };
        let done = 30 + count(Item::STONE).min(4) + count(Item::CLAY).min(2);
        Step::new(card, done)
    }

    /// Уголь горит недолго, а первому ростку нужно четыре минуты красного луча. Сначала просят немного —
    /// увидеть, как он тянется к свету, а дальше сразу всё до цветка: одна ходка в шахту вместо восьми.
    /// `None` — хватит того, что уже горит, лежит в топке и в сундуке вплотную.
    fn fuel_step(&self, burner: usize, bud: &Bud) -> Option<Step> {
        let item = Item::COAL;
        let is_first = bud.grow <= 0.0 && bud.lit == 0;
        let left = (self.red_needs(bud) - self.burns_in_all(burner)) / COAL_BURN;
        let need = crate::math::ceil(left);
        let need = if is_first { need.min(FIRST_COAL) } else { need };
        if need <= 0 {
            return None;
        }
        let have = self.bag.count_of(item) as i32;
        let least = if is_first { 52 } else { 69 };
        let done = least - (need - have).clamp(0, 11);
        let why = "Столько угля хватит до самого цветка";
        let place = self.buildings[burner].cell;
        if have >= need {
            let detail = if is_first {
                "Красный луч — будет красный цветок"
            } else {
                why
            };
            let at = Some(middle(place));
            return Some(step("Положи уголь в горелку", item, at, done, detail));
        }
        let counted = |card: Card| {
            let card = card.titled(TITLE).counted(have as u32, need as u32);
            Some(Step::new(card, done))
        };
        // Из сундука вплотную горелка берёт сама, и этот уголь уже посчитан.
        let detail = if is_first {
            "Топливо для горелки"
        } else {
            why
        };
        let is_apart = |card: &Card| {
            let chest = card.at.map(super::super::cell_at);
            chest.is_some_and(|Cell { x, y }| (x - place.x).abs() + (y - place.y).abs() > 1)
        };
        if let Some(card) = self.stored(item, detail).filter(is_apart) {
            return counted(card);
        }
        let why = if is_first || !self.sees_vein(item) {
            capital(&self.ore_words(item))
        } else {
            why.into()
        };
        counted(Card::new("Накопай уголь", item, self.ore_at(item)).told(why))
    }

    /// Вещь лежит в сундуке у дома — взять оттуда.
    fn stored(&self, item: Item, why: &str) -> Option<Card> {
        let chest = self.chest_with(item, yard::bell_center(self.land.camp))?;
        let cell = self.buildings[chest].cell;
        let text = format!("Возьми из сундука · {}", self.catalog.item_name(item));
        let card = Card::new(text, item, Some(middle(cell))).told(why);
        (apart(cell, self.land.camp) <= CHEST).then_some(card)
    }
}
