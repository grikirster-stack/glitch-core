//! Задания жителей Мурграда (scripts/world/village.gd, разговор — из scripts/autoload/game.gd):
//! что принести, что за это дадут и что при этом скажут. Отдельно — кодовый замок звездочёта
//! (scripts/world/code_lock.gd) и подсказка садовницы о зелье.

use super::GameWorld;
use crate::{
    beams::{leaf, Beams, Device},
    body::cell_of,
    brew,
    catalog::{Item, Machine as Kind, Tile},
    daily::Goal,
    godot::Variant,
    inventory::Stack,
    state::State,
    terrain::{Biome, HEIGHT, WIDTH},
    worldgen::{house, Cell, Lot, PlantKind},
};
use alloc::{borrow::ToOwned, collections::BTreeMap, format, string::String, vec, vec::Vec};

/// Что и сколько.
pub(super) type Parcel = (Item, u32);

/// Житель: как зовут, как выглядит, о чём просит по кругу и чем за это благодарит.
pub struct Npc {
    pub name: &'static str,
    /// Вид котика, как в профиле.
    pub(super) look: u16,
    pub(super) hello: &'static str,
    pub(super) quests: [Parcel; 4],
    pub(super) rewards: [Parcel; 4],
    thanks: &'static str,
    /// Навыки, которым он учит за рыбки.
    lessons: &'static [&'static str],
}

pub(super) const ELDER: usize = 0;
pub(super) const SMITH: usize = 1;
pub(super) const SCOUT: usize = 2;
pub(super) const GARDENER: usize = 3;
const STARGAZER: usize = 4;
const GREENIE: usize = 5;

pub const NPCS: [Npc; 6] = [
    Npc {
        name: "Бабушка Мурлыка",
        look: 0x2344,
        hello: "Мур-р, внучек! Ядро опять глючит — тени лезут по ночам.",
        quests: [
            (Item::STONE, 20),
            (Item::CHERRY, 10),
            (Item::GLASS, 8),
            (Item::LOG, 12),
        ],
        rewards: [
            (Item::LAMP, 4),
            (Item::COPPER_INGOT, 4),
            (Item::COLLECTOR, 2),
            (Item::CRYSTAL, 5),
        ],
        thanks: "Вот это котёнок! Держи гостинец.",
        lessons: &["Крепкий котик"],
    },
    Npc {
        name: "Рыжик-кузнец",
        look: 0x1342,
        hello: "Клац-клац! В кузне кончилась руда.",
        quests: [
            (Item::COPPER_ORE, 8),
            (Item::COAL, 10),
            (Item::IRON_ORE, 8),
            (Item::COPPER_INGOT, 5),
        ],
        rewards: [
            (Item::IRON_INGOT, 4),
            (Item::STEEL_WALL, 8),
            (Item::MIRROR, 2),
            (Item::CHEST, 2),
        ],
        thanks: "Отличная руда! Вот, сковал тебе.",
        lessons: &["Острые коготки"],
    },
    Npc {
        name: "Уголёк-разведчик",
        look: 0x0043,
        hello: "Тс-с! Я хожу в пещеры, где светятся кристаллы.",
        quests: [
            (Item::CRYSTAL, 3),
            (Item::SCRAP, 10),
            (Item::CRYSTAL, 4),
            (Item::IRON_ORE, 10),
        ],
        rewards: [
            (Item::LAMP, 3),
            (Item::COAL, 12),
            (Item::SIREN, 1),
            (Item::ELYTRA, 1),
        ],
        thanks: "Вот это разведка! Держи находку.",
        lessons: &["Быстрые лапки", "Большой рюкзак", "Мастер червей"],
    },
    Npc {
        name: "Мятка-садовница",
        look: 0x114a,
        hello: "Мяу! Собери мне цветов с кустов — сплету венок.",
        quests: [
            (Item::FLOWER, 5),
            (Item::APPLE, 4),
            (Item::LOG, 10),
            (Item::SPORE_FIBER, 6),
        ],
        rewards: [
            (Item::SPORE_FIBER, 8),
            (Item::SPORE_BED, 1),
            (Item::PANEL, 24),
            (Item::DOOR, 4),
        ],
        thanks: "Мур-мур, умница! Вот тебе из сада.",
        lessons: &["Бодрый котик"],
    },
    Npc {
        name: "Звёздочка-звездочёт",
        look: 0x226c,
        hello:
            "Мур! В мой телескоп видно всю Мурру и края, куда летает котолёт. Загляни ко мне в обсерваторию!",
        quests: [
            (Item::GLASS, 5),
            (Item::CRYSTAL, 4),
            (Item::IRON_INGOT, 4),
            (Item::COPPER_ORE, 12),
        ],
        rewards: [
            (Item::PRISM, 2),
            (Item::MIRROR, 3),
            (Item::LENS, 2),
            (Item::ACCUMULATOR, 2),
        ],
        thanks: "Звёзды говорят: ты молодец! Держи.",
        lessons: &["Котячья удача"],
    },
    Npc {
        name: "Зелёнчик",
        look: 0x0251,
        hello: "Бип-мяу! Я прилетел со звезды. Хочу послать сигнал домой — через Радужное ядро.",
        quests: [
            (Item::CRYSTAL, 2),
            (Item::COPPER_INGOT, 4),
            (Item::GLASS, 10),
            (Item::IRON_INGOT, 6),
        ],
        rewards: [
            (Item::BURNER, 2),
            (Item::PHAROS, 1),
            (Item::ACCUMULATOR, 1),
            (Item::RAINBOW_CORE, 1),
        ],
        thanks: "Бип! Спасибо, друг! Это поможет моему маяку.",
        lessons: &["Заряд Зелёнчика"],
    },
];

/// Сигнал ушёл к звёздам: что об этом скажет каждый житель, по разу за игру.
const CHEERS: [&str; NPCS.len()] = [
    "Этот сигнал, внучек, я записала в книгу легенд — рядом с первой лежанкой под звёздами.",
    "Клац! Такой радуги и в горне не раздуть! Вся деревня выбежала смотреть — даже молоко убежало.",
    "Тс-с! Когда ударил радужный свет, двойник с красными глазами перестал дразниться и замурлыкал. Сам слышал!",
    "Мяу! Как вспыхнула радуга, мои цветы раскрылись все разом — даже те, что ещё спали.",
    "Мур! Шесть цветов сразу — и прямо к звёздам! Смотрю в телескоп, а они подмигивают.",
    "Бип-мяу! Сигнал ушёл к моей звезде! Теперь думаю, что сказать ей в следующий раз.",
];
/// Так Зелёнчик здоровается после сигнала: просить о нём больше не нужно.
const SENT_HELLO: &str = "Бип-мяу! Я прилетел со звезды. Сигнал домой уже ушёл — спасибо тебе!";

/// Чем первое задание круга отличается в этом краю.
struct Custom {
    npc: usize,
    quest: Option<Parcel>,
    hello: &'static str,
    reward: Option<Parcel>,
    thanks: Option<&'static str>,
}

impl Custom {
    const fn new(npc: usize, quest: Option<Parcel>, hello: &'static str) -> Self {
        Self {
            npc,
            quest,
            hello,
            reward: None,
            thanks: None,
        }
    }

    const fn elder(quest: Parcel, hello: &'static str) -> Self {
        Self::new(0, Some(quest), hello)
    }
}

const CUSTOMS: [(Biome, Custom); 9] = [
    (Biome::Snow, Custom::elder((Item::LOG, 15), "Брр, внучек! Печка остывает — принеси дров, согреемся!")),
    (Biome::Mushroom, Custom::elder((Item::MUSHROOM, 10), "Ох, внучек, сварим грибной суп! Грибочки растут у ножек больших грибов — потряси их.")),
    (Biome::Mushroom, Custom { thanks: Some("Ура, споры! Сажаю их рядом с домом — скоро тут вырастет грибной сад."), ..Custom::new(GARDENER, Some((Item::SPORE, 6)), "Мур-мяу! Давай вырастим грибной сад у моего дома! Споры падают, когда рубишь гигантский гриб.") }),
    (Biome::City, Custom { reward: Some((Item::LAMP, 6)), ..Custom::elder((Item::PIE, 3), "Мур, внучек! В Городе праздник — испеки вишнёвые пироги! Мука — из колосков, яйца — в гнёздах пыхтунов, вишни — на сакурах, печку топят углём.") }),
    (Biome::Mountains, Custom { reward: Some((Item::CHEST, 3)), ..Custom::elder((Item::IRON_ORE, 12), "Ох, внучек, в горах руды — хоть отбавляй! Кузне нужно железо.") }),
    (Biome::Mountains, Custom::new(SCOUT, None, "Мур! На самых высоких вершинах растут кристаллы глитча — ночью они светятся. Залезешь за ними?")),
    (Biome::Hell, Custom { reward: Some((Item::GLASS, 16)), ..Custom::elder((Item::OBSIDIAN, 4), "Кхе-кхе, внучек! У лавы застывает обсидиан — чёрный, как ночь, и крепче стали. Принеси четыре — выложим очаг, что не прогорит!") }),
    (Biome::Forest, Custom::elder((Item::MUSHROOM, 8), "Ох, внучек, в лесу грибная пора! Принеси боровиков — они прячутся под ёлками.")),
    (Biome::Bones, Custom { reward: Some((Item::LAMP, 4)), thanks: Some("Ну и кости! А самый большой скелет — мурозавра, древнего кота-великана, — спит в пещере под уступами. Ищи, где из земли торчат огромные рёбра!"), ..Custom::elder((Item::BONE, 6), "Ох, внучек, в обрывах кости древних зверей! Принеси шесть — сложим из них скелет на площади.") }),
];

fn custom(biome: Biome, npc: usize) -> Option<&'static Custom> {
    let mut customs = CUSTOMS.iter();
    let found = customs.find(|(land, custom)| (*land, custom.npc) == (biome, npc));
    found.map(|(_, custom)| custom)
}

/// Больше одно задание не просит, сколько бы кругов ни прошло.
const MOST: i64 = 60;
/// Садовница за споры сажает у своего дома столько грибов, не дальше стольких столбцов.
const GARDEN: (usize, i32) = (3, 40);

/// Как житель и котик ладят.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Favor {
    /// Сколько заданий выполнено.
    pub level: i64,
    /// Сколько уже принесли для нынешнего.
    pub brought: i64,
}

impl Favor {
    /// Состояние деревни из файла: чужое и битое — с нуля.
    pub(super) fn read(saved: &[Variant]) -> [Self; NPCS.len()] {
        let number = |favor: &[Variant], i: usize| favor.get(i)?.as_int();
        core::array::from_fn(|npc| {
            let favor = saved.get(npc).and_then(Variant::as_array).unwrap_or(&[]);
            let (level, brought) = (number(favor, 0), number(favor, 1));
            level
                .zip(brought)
                .map_or(Self::default(), |(level, brought)| Self {
                    level: level.max(0),
                    brought: brought.max(0),
                })
        })
    }
}

/// Метка над головой жителя.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Mark {
    /// Есть задание.
    #[default]
    Asks,
    /// У котика хватит, чтобы сдать.
    Ready,
    /// Часть уже принесли.
    Started,
}

/// Чем кончился разговор. Сами слова — в облачке над жителем, `Villager::speech`.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Talk {
    pub npc: usize,
    /// Подарок сверх награды.
    pub gift: Option<Item>,
    /// Это первое задание в мире: котика узнали, и открылся рецепт прилавка.
    pub welcomed: bool,
}

/// Первое задание в этом мире выполнено. Об этом слышат все: рецепт открылся каждому.
pub const WELCOMED: &str = "Жители теперь знают тебя! В рюкзаке появился рецепт прилавка";

/// Задание звездочёта: 0 — ещё не просил, 1 — просил, 2 — замок готов.
const ASKED: i64 = 1;
const LOCKED: i64 = 2;
const LOCK_OFFER: &str = "Мур! По ночам к телескопу лезут тени. Собери у входа в обсерваторию кодовый замок: дверь на луче, которая открывается, только когда включены два рычага. Схема — в тетради схем (J → «Тетрадь схем»). Будет готово — открой дверь своим кодом и позови меня!";
const LOCK_GIFTS: [Parcel; 3] = [(Item::BLINKER, 1), (Item::DELAY, 4), (Item::NEURON, 1)];
/// Дверь ищем не дальше стольких клеток от звездочёта, рычаги — от двери.
const DOOR_NEAR: i32 = 16;
const LEVER_NEAR: i32 = 14;

impl GameWorld {
    /// О чём житель просит по кругу: своё или то, что назвал автор мира.
    fn wishes(&self, npc: usize) -> &[Parcel] {
        match &self.tale.locals[npc].wishes[..] {
            [] => &NPCS[npc].quests,
            own => own,
        }
    }

    /// Чем в этом краю отличается задание этого уровня. Просьбы автора мира край не меняет.
    fn custom(&self, npc: usize, level: i64) -> Option<&'static Custom> {
        let is_first = level % self.wishes(npc).len() as i64 == 0;
        let is_own = !self.tale.locals[npc].wishes.is_empty();
        custom(self.land.biome, npc).filter(|_| is_first && !is_own)
    }

    /// Задание этого уровня. На каждом круге просят на половину первого раза больше.
    pub fn quest(&self, npc: usize, level: i64) -> (Item, i64) {
        let wishes = self.wishes(npc);
        let circle = wishes.len() as i64;
        let own = self.custom(npc, level).and_then(|custom| custom.quest);
        let (item, count) = own.unwrap_or(wishes[(level % circle) as usize]);
        let need = (i64::from(count) * (2 + level / circle) + 1) / 2;
        (self.fruits().local(item), need.min(MOST))
    }

    /// Награда за задание этого уровня.
    fn reward(&self, npc: usize, level: i64) -> Parcel {
        let own = &self.tale.locals[npc].rewards[..];
        if let [_, ..] = own {
            return own[(level % own.len() as i64) as usize];
        }
        let custom = custom(self.land.biome, npc).filter(|_| level % 4 == 0);
        let custom = custom.and_then(|custom| custom.reward);
        custom.unwrap_or(NPCS[npc].rewards[(level % 4) as usize])
    }

    fn thanks(&self, npc: usize, level: i64) -> &str {
        let custom = self.custom(npc, level).and_then(|custom| custom.thanks);
        let own = self.tale.locals[npc].thanks.as_deref();
        custom.or(own).unwrap_or(NPCS[npc].thanks)
    }

    /// Метка над жителем для рюкзака этого котика.
    pub(super) fn mark(&self, npc: usize) -> Mark {
        let Favor { level, brought } = self.favors[npc];
        let (item, need) = self.quest(npc, level);
        if i64::from(self.bag.count_of(item)) >= need - brought {
            Mark::Ready
        } else if brought > 0 {
            Mark::Started
        } else {
            Mark::Asks
        }
    }

    /// Принёс ли котик хоть что-то из того, о чём житель просит.
    pub(super) fn brings(&self, npc: usize) -> bool {
        let (item, _) = self.quest(npc, self.favors[npc].level);
        self.bag.count_of(item) > 0
    }

    /// Что житель скажет и что из этого выйдет.
    pub(super) fn hear_out(&mut self, npc: usize) -> (String, Talk) {
        let talk = Talk {
            npc,
            ..Talk::default()
        };
        if let Some(words) = self.hand_letter(npc).or_else(|| self.guess(npc)) {
            return (words.into(), talk);
        }
        let special = self.cheer(npc).or_else(|| match npc {
            STARGAZER => self.ask_for_lock(),
            GARDENER => self.hint_brew(),
            _ => None,
        });
        if let Some(words) = special {
            return (words, talk);
        }
        let Favor { level, brought } = self.favors[npc];
        let (item, need) = self.quest(npc, level);
        let have = i64::from(self.bag.count_of(item));
        if have == 0 {
            let omen = self.omen(npc).map(String::from);
            let words =
                omen.unwrap_or_else(|| format!("{} {}", self.villager_hello(npc), self.ask(npc)));
            return (words, talk);
        }
        // С кем ещё не говорили, тот сначала здоровается: в Godot первым его словом бывало «Спасибо!».
        let is_met = level > 0 || brought > 0 || self.bell_only;
        let hello = if is_met {
            None
        } else {
            Some(self.villager_hello(npc))
        };
        let give = have.min((need - brought).max(0));
        self.bag.remove(item, give as u32);
        let brought = brought + give;
        if brought < need {
            self.favors[npc].brought = brought;
            let thanks = format!("Спасибо! {}", self.ask(npc));
            let words = match hello {
                Some(hello) => format!("{hello} {thanks}"),
                None => thanks,
            };
            return (words, talk);
        }
        self.favors[npc] = Favor {
            level: level + 1,
            brought: 0,
        };
        self.note_task(Goal::Quest);
        let (item, count) = self.reward(npc, level);
        let words = format!(
            "{} {} × {count}. Новое задание — {}",
            self.thanks(npc, level),
            self.catalog.item_name(item),
            self.ask(npc)
        );
        self.hand_over(Stack::new(item, count));
        // У садовницы со своими просьбами и подарки свои.
        let is_usual = self.tale.locals[npc].wishes.is_empty();
        let gift = npc == GARDENER && level == 0 && is_usual;
        let gift = gift.then_some(Item::LIGHT_BUD);
        if let Some(gift) = gift {
            self.hand_over(Stack::new(gift, 1));
        }
        let is_first = self.custom(npc, level).is_some();
        if npc == GARDENER && self.land.biome == Biome::Mushroom && is_first {
            self.plant_garden();
        }
        let lap = level / self.wishes(npc).len() as i64;
        self.pay_quest(npc, level + 1, Self::quest_price(lap));
        self.hero.feats.cheered = true;
        self.share_quest(npc, level + 1);
        let welcomed = !core::mem::replace(&mut self.team.helped_village, true);
        if welcomed {
            self.tell_friends(WELCOMED);
        }
        let talk = Talk {
            npc,
            gift,
            welcomed,
        };
        (words, talk)
    }

    /// Каждый житель радуется сигналу один раз. Принесли, что он просил, — сначала задание. Житель, которого описал автор
    /// мира, чужих слов не говорит.
    fn cheer(&mut self, npc: usize) -> Option<String> {
        let told = self.cheered & (1 << npc) != 0;
        if !self.rainbow.sent || told || self.brings(npc) || self.tale.locals[npc].is_own {
            return None;
        }
        self.cheered |= 1 << npc;
        Some(CHEERS[npc].to_owned())
    }

    /// «Принеси: Камень × 20».
    fn ask(&self, npc: usize) -> String {
        let Favor { level, brought } = self.favors[npc];
        let (item, need) = self.quest(npc, level);
        let name = self.catalog.item_name(item);
        if brought > 0 {
            let left = (need - brought).max(0);
            format!("Принеси ещё: {name} × {left} (из {need})")
        } else {
            format!("Принеси: {name} × {need}")
        }
    }

    /// О чём житель просит этими словами: вещь и сколько её ещё нести. `None` — говорит он о другом.
    pub fn asked_for(&self, npc: usize, words: &str) -> Option<(Item, u32)> {
        let Favor { level, brought } = self.favors[npc];
        let (item, need) = self.quest(npc, level);
        let left = u32::try_from(need - brought).unwrap_or(0);
        words.ends_with(&self.ask(npc)).then_some((item, left))
    }

    /// Грибной сад у дома садовницы: ростки встают по обе стороны, где есть место.
    fn plant_garden(&mut self) {
        let lots = &self.land.houses;
        let sides = |lot: &Lot| (lot.cell.x, lot.cell.x + lot.house.cols - 1);
        let mut homes = lots.iter();
        let Some(home) = homes.find(|lot| lot.house.kind == house::Kind::Garden) else {
            return;
        };
        let ((left, right), floor) = (sides(home), home.cell.y);
        let built: Vec<_> = lots.iter().map(sides).collect();
        let under = |x: i32| {
            let mut built = built.iter();
            built.any(|&(left, right)| (left - 1..=right + 1).contains(&x))
        };
        let (most, reach) = GARDEN;
        let mut planted = 0;
        for x in (2..=reach).flat_map(|step| [left - step, right + step]) {
            if planted == most {
                break;
            } else if !(2..WIDTH as i32 - 2).contains(&x) || under(x) {
                continue;
            }
            let firm = |y| self.cells.solid(self.cells.tile(x, y));
            let ground = (floor - 4..floor + 5).find(|&y| firm(y) && !firm(y - 1));
            let cell = ground.map(|y| Cell { x, y: y - 1 });
            let kind = PlantKind::Mushroom;
            if let Some(cell) = cell.filter(|&cell| self.check_meadow(kind, cell).is_ok()) {
                self.sprout(kind, cell, 0, "");
                planted += 1;
            }
        }
    }

    /// Садовница один раз называет первый дар рецепта — тому, у кого уже был котёл и кому нечего
    /// ей сдать.
    fn hint_brew(&mut self) -> Option<String> {
        let ready = self.mark(GARDENER) == Mark::Ready;
        if self.secret.known
            || self.secret.hinted
            || ready
            || !self.bag.seen.contains(Item::CAULDRON)
        {
            return None;
        }
        self.secret.hinted = true;
        let (seed, biome) = (self.land.seed, self.land.biome);
        let gift = self.catalog.item(self.recipe()[0]).name;
        let who = self.npc_name(brew::librarian(seed, biome));
        let words = "Мяу! Варишь зелье? Один дар рецепта нашего края я знаю точно: {gift}. Второй записан в старой книжке — она на полке в доме, где живёт {who}. Третий подскажет котёл: считай искорки над ним!";
        let words = words.replace("{gift}", &gift.to_lowercase());
        Some(words.replace("{who}", who))
    }

    /// Просил ли Звездочёт собрать кодовый замок: `Some(true)` — уже и принял его.
    pub fn lock_order(&self) -> Option<bool> {
        (self.lock_quest >= ASKED).then_some(self.lock_quest >= LOCKED)
    }

    /// Звездочёт просит кодовый замок у обсерватории, когда котик уже знает логику, а потом
    /// принимает его.
    fn ask_for_lock(&mut self) -> Option<String> {
        let ready = self.mark(STARGAZER) == Mark::Ready;
        if self.lock_quest >= LOCKED {
            return None;
        } else if self.lock_quest < ASKED {
            let lever = self.catalog.recipe_for(Item::LEVER)?;
            if ready || !self.catalog.unlocked(lever, &self.known()) {
                return None;
            }
            self.lock_quest = ASKED;
            return Some(LOCK_OFFER.to_owned());
        }
        let (keys, traps) = match self.check_lock() {
            Ok(found) => found,
            Err(why) => return (!ready).then(|| why.to_owned()),
        };
        self.lock_quest = LOCKED;
        for (item, count) in LOCK_GIFTS {
            self.hand_over(Stack::new(item, count));
        }
        self.pay_lock();
        let trap = if traps > 0 {
            " И ловушка для чужих — хитро!"
        } else {
            ""
        };
        Some(format!(
            "Замок работает: {keys} рычага держат дверь, без кода не войти!{trap} Держи мигалку и \
             четыре задержки — собери мелодию, что играет сама (в тетради — «Мелодия»). А это чип \
             «Нейрон»: перцептрон в одной клетке, он сам учится на примерах!"
        ))
    }

    /// Сколько рычагов держат открытую дверь у обсерватории и сколько её, наоборот, запирают.
    /// Проверка честная: каждый рычаг рядом переключаем на пробу и смотрим, горит ли дверь.
    fn check_lock(&self) -> Result<(usize, usize), &'static str> {
        let (x, y) = cell_of(self.villagers[STARGAZER].home);
        let tiles = self.cells.tiles();
        let rows = (y - DOOR_NEAR).max(0)..=(y + DOOR_NEAR).min(HEIGHT as i32 - 1);
        let around = rows.flat_map(|y| {
            let columns = (x - DOOR_NEAR).max(0)..=(x + DOOR_NEAR).min(WIDTH as i32 - 1);
            columns.map(move |x| y as usize * WIDTH + x as usize)
        });
        let is_door = |cell: &usize| Tile(tiles[*cell]).is_beam_door();
        // Створку узнаём по её первой клетке.
        let mut doors = BTreeMap::new();
        for cell in around.filter(is_door) {
            if !doors.contains_key(&cell) {
                let leaf = leaf(cell, tiles);
                let name = leaf.iter().copied().min().unwrap_or(cell);
                doors.extend(leaf.into_iter().map(|cell| (cell, name)));
            }
        }
        if doors.is_empty() {
            return Err("Я не вижу двери на луче у обсерватории. Поставь её у входа — как в тетради схем (J → «Тетрадь схем», «Кодовый замок»).");
        }
        let mut trial = self.beams.sketch();
        let lit = |trial: &mut Beams| {
            trial.rebuild(tiles, self.cells.solids());
            let mut lit: Vec<usize> = Vec::new();
            for name in trial.lit_doors().iter().filter_map(|cell| doors.get(cell)) {
                if !lit.contains(name) {
                    lit.push(*name);
                }
            }
            lit
        };
        let open = lit(&mut trial);
        if open.is_empty() {
            return Err("Дверь закрыта. Набери свой код — включи нужные рычаги, чтобы она открылась, — и позови меня.");
        }
        let near = |cell: Cell| {
            open.iter().any(|&door| {
                let (x, y) = ((door % WIDTH) as i32, (door / WIDTH) as i32);
                (cell.x - x).abs() <= LEVER_NEAR && (cell.y - y).abs() <= LEVER_NEAR
            })
        };
        let mut counts = vec![(0, 0); open.len()];
        for (i, building) in self.buildings.iter().enumerate() {
            let Device::Gate { open: on, .. } = self.beams.placed()[i].device else {
                continue;
            };
            if building.kind != Kind::Lever || !near(building.cell) {
                continue;
            }
            trial.flip(i);
            let still = lit(&mut trial);
            trial.flip(i);
            for (door, (keys, traps)) in open.iter().zip(&mut counts) {
                let shut = !still.contains(door);
                *keys += usize::from(shut && on);
                *traps += usize::from(shut && !on);
            }
        }
        let best = counts.iter().rev().max_by_key(|(keys, _)| *keys);
        match best.copied().unwrap_or_default() {
            (0, _) => Err("Дверь открыта, но рычаги тут ни при чём. Пусти луч к двери через две заслонки «ДА», а над каждой — огонёк и рычаг."),
            (1, _) => Err("Это выключатель, а не замок: держит один рычаг. Нужны два — чтобы дверь открывалась, только когда включены оба."),
            found => Ok(found),
        }
    }
}

impl GameWorld {
    /// Как житель здоровается с тем, кто ничего не принёс.
    fn villager_hello(&self, npc: usize) -> String {
        let Npc { hello, lessons, .. } = NPCS[npc];
        match self.favors[npc] {
            Favor {
                level: 0,
                brought: 0,
            } => {
                let custom = custom(self.land.biome, npc).map(|custom| custom.hello);
                let sent = (self.rainbow.sent && npc == GREENIE).then_some(SENT_HELLO);
                let own = self.tale.locals[npc].hello.as_deref();
                own.or(custom).or(sent).unwrap_or(hello).to_owned()
            }
            Favor { brought: 0, .. } => {
                let skill = if lessons.len() > 1 {
                    "навыкам"
                } else {
                    "навыку"
                };
                let lessons = lessons.join("» и «");
                format!("Мяу! А ещё я учу {skill} «{lessons}» — загляни в «Навыки котика».")
            }
            _ => "Мяу!".to_owned(),
        }
    }
}
