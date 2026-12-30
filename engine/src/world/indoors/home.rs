//! Что бывает от вещей домика (`HouseInterior.interact` из scripts/entities/house_interior.gd): кто-то
//! расскажет байку, на лежанке можно выспаться, под подушкой спрятаны рыбки, а у прилавка — купить
//! товар дня.

use super::{Deed, GameWorld};
use crate::{
    brew,
    catalog::{balance::FLOUR_WHEAT, Item},
    hero::SIZE,
    math::Vec2,
    room::{home_shop, Fixture, Thing, Trade},
    sound::Sound,
    world::work::words::plural,
    worldgen::house::Kind,
};
use alloc::{borrow::ToOwned, format, string::String};

/// Ближе стольких пикселей вбок подсказка сначала о лесенке: вещь рядом подождёт.
const RUNG: f64 = 6.0;
const LADDER: &str = "W / S — лезть по лесенке";
/// Подушка выше середины лежанки, и котик ложится на неё.
const PILLOW: f64 = 9.0;
/// Карта разведчика открывает окрестности деревни на столько клеток.
const AROUND: i32 = 70;

const ELDER_TALES: [&str; 5] = [
    "Давным-давно Мурград был одной лежанкой под звёздами. Потом пришёл второй котик…",
    "Говорят, тени боятся света. Ставь фонари — и спи спокойно.",
    "Котики-летуны шили элитры из перьев ночных птиц. Соберёшь дюжину — сошьёшь и ты!",
    "Рыбки — котячьи монетки. За них в лавке героя новые окрасы и одёжка.",
    "Каждый домик в Мурграде свой. Двух одинаковых не бывает — как котиков.",
];
const SMITH_TIPS: [&str; 4] = [
    "Дзынь! Кирку не роняй в лаву — не вернётся.",
    "Дзынь-дзынь! Медь — в кузню, камень — на стены, стекло — на окна.",
    "Дзынь! Машину забирают обратно клавишей X — смело переставляй.",
    "Дзынь! Ночью стены из стали держат теней лучше камня.",
];
const GREENIE_LINES: [&str; 3] = [
    "Бип-буп! Связь с родной планетой… Там всё зелёное, даже облака.",
    "Бип! На Мурре восемь краёв: в одном всё в снегу, в другом грибы выше дома!",
    "Буп-бип-бип! Зелёнчик просит не трогать красную кнопку. Ой.",
];
const HALL_NOTES: [&str; 5] = [
    "Объявление: «В Городе праздник! Несите пироги: печь в пекарне всегда горячая».",
    "Объявление: «Канатка ходит от площади над крышами — до самого конца улицы».",
    "Объявление: «Потерялся красный клубок. Нашедшему — мур-спасибо от лавки игрушек».",
    "Объявление: «Часы на башне идут верно. Не веришь — поднимись и проверь».",
    "Объявление: «Колоски для муки растут в сквере у площади, там же гнездо пыхтунов».",
];

/// Что E сделает с вещью. О прилавках говорит их товар.
fn deed(thing: Fixture) -> &'static str {
    use Fixture::*;
    match thing {
        Bed => "вздремнуть на лежанке",
        Bowl => "заглянуть в миску",
        Secret => "что-то блестит… поискать",
        Shelf => "почитать книжку",
        Chair => "послушать историю",
        Yarn => "поиграть с клубком",
        Anvil => "постучать по наковальне",
        Forge => "погреться у горна",
        Chest => "открыть сундучок",
        Easel => "посмотреть рисунок",
        Pots => "полить цветы",
        Console => "нажать кнопки пульта",
        Chart => "посмотреть карту",
        Backpack => "заглянуть в рюкзак",
        Telescope => "посмотреть в телескоп: куда летит котолёт",
        Globe => "покрутить глобус",
        Oven => "испечь пирог: мука, яйцо, вишни и уголь",
        Stove => "погреться у печки",
        Picks => "посмотреть кирки горняков",
        Fan => "включить вентилятор",
        LavaLamp => "посмотреть на лавовую лампу",
        Glowcaps => "погладить грибочки-ночники",
        Clock => "посмотреть на часы",
        Picture => "посмотреть картину",
        Aquarium => "посмотреть на рыбок в аквариуме",
        Barrel => "заглянуть в бочку",
        Teller => "спросить в окошке про свои рыбки",
        Safe => "покрутить ручку сейфа",
        Coins => "пересчитать монетки",
        ToyShelf => "потрогать игрушки на полке",
        Flour => "потрогать мешок с мукой",
        Desk => "поставить печать ратуши",
        Board => "почитать объявления",
        Flagpole => "помахать флагом города",
        Gears => "посмотреть, как идут часы на башне",
        Seat | Map | Gauge | Button | Hold | Counter(_) | Crates => "посмотреть",
    }
}

impl GameWorld {
    /// Куда войдёт E у двери, перед которой стоит котик (`HUD._hint_for`, `HUD.town_door_hint`).
    pub fn door_words(&self) -> String {
        let Some(number) = self.house_near() else {
            return "[E] — сесть в котолёт".into();
        };
        let house = &self.land.houses[number].house;
        if let Some(owner) = house.kind.owner() {
            let shop = if home_shop(house, self.land.biome).is_some() {
                ", у него лавка"
            } else {
                ""
            };
            return format!("[E] — в гости: {}{shop}", self.npc_name(owner));
        }
        let place = match Trade::of(house) {
            None => "домой",
            Some(Trade::Hall) => match self.wanted() {
                Some(ask) => return format!("[E] — в ратушу: поручение города — {ask}"),
                None => "в ратушу: зал, кабинет и часы в башне",
            },
            Some(Trade::Bank) => "в банк: кассир пересчитает твои рыбки",
            Some(Trade::Fish) => "в рыбную лавку",
            Some(Trade::Green) => "в зелёную лавку",
            Some(Trade::Toys) => "в лавку игрушек",
            Some(Trade::Bakery) => "в пекарню: испечь вишнёвый пирог",
            Some(Trade::Home) => "в гости к горожанину",
        };
        format!("[E] — {place}")
    }

    /// Где хозяин, если E достаёт до него и он ближе вещи.
    pub(super) fn host_first(&self, thing: Option<Vec2>) -> Option<Vec2> {
        let host = self.villagers[self.talker()?].body.at;
        let away = |at: Vec2| at.distance_to(self.hero.position);
        let nearer = thing.is_none_or(|thing| away(host) < away(thing));
        nearer.then_some(host)
    }

    /// Номер хозяина, у которого котик в гостях.
    pub fn host(&self) -> Option<usize> {
        let owner = self.visited()?.kind.owner()?;
        (owner < self.villagers.len()).then_some(owner)
    }

    /// Подсказка в домике (`HouseInterior.hint_at`). `shown` — что сделает E с тем, на что показывают мышью.
    pub(super) fn home_words(&self, shown: Option<Deed>) -> Option<String> {
        let (room, at) = (self.room()?, self.hero.position);
        let leaves = || room.leads_out(at).then_some(Deed::Leave);
        let thing = match shown.or_else(leaves) {
            Some(Deed::Leave) => return Some("[E] — выйти из домика".into()),
            Some(Deed::Handle(thing)) => thing,
            Some(_) => return None,
            None => {
                let rung = room.ladder_at(at, SIZE.y()).map(|x| (at.x() - x).abs());
                if rung.is_some_and(|gap| gap < RUNG) {
                    return Some(LADDER.into());
                }
                let called = self.called_thing(room);
                let Some((thing, place)) = called.or_else(|| room.thing_near(at)) else {
                    return rung.map(|_| LADDER.into());
                };
                if called.is_none() && self.host_first(Some(place)).is_some() {
                    return None;
                }
                thing
            }
        };
        let trade = self.offer_words(thing.kind);
        let trade = trade.or_else(|| self.hall_words(thing.kind));
        Some(trade.unwrap_or_else(|| format!("[E] — {}", deed(thing.kind))))
    }

    /// Подсказка у доски и стола ратуши, пока у города есть поручение.
    fn hall_words(&self, thing: Fixture) -> Option<String> {
        match thing {
            Fixture::Board => {
                self.errand()?;
                Some("[E] — почитать, что просит город".into())
            }
            Fixture::Desk => {
                let ask = self.wanted()?;
                Some(format!("[E] — сдать поручение города: {ask}"))
            }
            _ => None,
        }
    }

    /// Тронуть вещь домика. Пустая строка — о том, что вышло, уже сказано.
    pub(super) fn handle_home(&mut self, thing: Thing) -> String {
        use Fixture::*;
        let words = match thing.kind {
            Counter(_) | Crates => {
                self.buy(thing.kind, self.doorstep());
                return String::new();
            }
            Bed => {
                let bed = self.room().map(|room| room.corner + room.middle(&thing));
                let bed = bed.unwrap_or(self.hero.position);
                self.lie_down(bed.offset(0.0, -PILLOW));
                return String::new();
            }
            Oven => return self.bake_in_bakery(),
            Secret => {
                if self.find_secret() {
                    "Секретик! Под подушкой спрятаны рыбки: +2"
                } else {
                    "Тут пусто — этот секретик уже найден."
                }
            }
            Shelf => {
                return self.recipe_book().unwrap_or_else(|| self.open_book());
            }
            Bowl => return self.bowl_words(),
            Chair => self.next_tale(&ELDER_TALES),
            Anvil => self.next_tale(&SMITH_TIPS),
            Console => self.next_tale(&GREENIE_LINES),
            Board => return self.next_page(),
            Desk => {
                if let Some(errand) = self.errand() {
                    return self.hand_in(errand, self.doorstep());
                }
                "Шлёп! На листке — печать ратуши: кошачья лапка."
            }
            Chart => {
                if let Some(village) = &self.land.village {
                    let (x, y) = (village.cell.x, village.cell.y);
                    self.reveal_around(x, y, AROUND);
                }
                "Уголёк показал тебе карту: окрестности Мурграда открыты на миникарте!"
            }
            Clock => {
                let now = if self.clock.is_night() {
                    "ночь — пора спать"
                } else {
                    "день — пора строить"
                };
                let day = self.clock.day;
                return format!("Тик-так! На часах день {day}, сейчас {now}.");
            }
            Teller => {
                self.hear(Sound::Coin, -10.0, 1.0);
                let count = self.purse.fish.unwrap_or(0);
                let fish = plural(count, ["рыбка", "рыбки", "рыбок"]);
                return format!(
                    "Банк Города котиков. Кассир пересчитал: у тебя {count} {fish}. Всё сходится!"
                );
            }
            Coins => {
                self.hear(Sound::Coin, -12.0, 1.2);
                "Раз монетка, два монетка… Мяу, сбился! Монетки тут — золотые рыбки."
            }
            Gears => {
                self.hear(Sound::GondolaBell, -8.0, 0.55);
                "Бом! Ты внутри часов ратуши: шестерёнки крутят стрелки, маятник считает секунды."
            }
            Flour => {
                return format!(
                    "Мешки с мукой. Мука — из колосков: из {FLOUR_WHEAT} колосков — мешочек. Апчхи!"
                );
            }
            Yarn => "Клубок покатился — котик за ним! Мяу!",
            Forge => "У горна тепло-тепло. Лапки согрелись!",
            Chest => "Твой сундучок: камушки, фантики и рисунки. Всё на месте!",
            Easel => "Это твой рисунок: розовый домик с трубой, окошком и кустом!",
            Pots => "Цветы политы — и расцвели!",
            Backpack => "Рюкзак разведчика: верёвка, фонарик и сухарик в форме рыбки.",
            Globe => "Глобус Мурры крутится: вот горы, вот снег, вот грибной лес…",
            Stove => "У печки тепло-тепло! Лапки отогрелись — на морозе без печки никуда.",
            Picks => "Кирки горняков: эта — для меди, эта — для железа. В Горах руды больше!",
            Fan => "Вжжж! Вентилятор гонит прохладу — в Адском краю без него жарко.",
            LavaLamp => "Лавовая лампа: пузыри всплывают и тонут. Красиво — и совсем не обжигает!",
            Glowcaps => "Грибочки-ночники светятся мягко. Тсс, они спят.",
            Picture => "Картина: фонтан Мурграда с крылатой кошкой и радугой.",
            Aquarium => "Буль-буль! Рыбки пускают пузыри. Эти не на продажу — это друзья.",
            Barrel => "Бочка с селёдкой. Одна машет хвостиком — свежая!",
            Safe => {
                "Щёлк-щёлк… Не открывается: сейф закрыт на лапку-замок. Тут рыбки всего города!"
            }
            ToyShelf => "На полке кубики, мишка и маленький котолёт. Вжух — полетел!",
            Flagpole => "Флаг Города котиков: золотая рыбка на синем. Мяу-ура!",
            Seat | Map | Gauge | Button | Hold | Telescope => "",
        };
        words.to_owned()
    }

    /// Следующая байка этой вещи. Первой идёт вторая из списка, как в игре.
    fn next_tale(&mut self, tales: &[&'static str]) -> &'static str {
        let Some(visit) = &mut self.visit else {
            return "";
        };
        visit.tales += 1;
        tales[visit.tales % tales.len()]
    }

    /// За дверью дома: туда ложится то, чему не нашлось места в рюкзаке.
    fn doorstep(&self) -> Vec2 {
        let door = self.porch().map(|porch| porch.offset(0.0, -super::PORCH));
        door.unwrap_or(self.hero.position)
    }

    /// Следующий листок доски ратуши. Первым висит поручение города.
    fn next_page(&mut self) -> String {
        let errand = self.errand();
        let Some(visit) = &mut self.visit else {
            return String::new();
        };
        let page = visit.pages % (HALL_NOTES.len() + usize::from(errand.is_some()));
        visit.pages += 1;
        match errand {
            Some(errand) if page == 0 => self.errand_words(errand),
            Some(_) => HALL_NOTES[page - 1].to_owned(),
            None => HALL_NOTES[page].to_owned(),
        }
    }

    /// Чужая миска. Имя хозяина игра ставит как есть.
    fn bowl_words(&self) -> String {
        let kind = self.visited().map(|house| house.kind);
        let owner = kind.and_then(Kind::owner);
        let host = match (owner, kind) {
            (Some(owner), _) => self.npc_name(owner),
            (_, Some(Kind::Bakery)) => "пекарни",
            (_, Some(Kind::Town | Kind::Hall)) => "горожанина",
            _ => "героя",
        };
        format!("Миска: {host}. Пахнет рыбкой, но чужое не едим!")
    }

    /// Рыбки под подушкой: одни на дом в каждом мире. У домов Города секретик свой у каждого дела, а
    /// в жилых он общий. `false` — их уже нашли.
    fn find_secret(&mut self) -> bool {
        let Some(house) = self.visited() else {
            return false;
        };
        let seed = self.land.seed;
        let place = match Trade::of(house) {
            Some(trade) => format!("{seed}_{}", trade.id()),
            None => format!("{seed}_{}", house.style),
        };
        self.purse.find(&place)
    }

    /// Старая книжка на полке одного из жителей называет второй дар рецепта тому, у кого котёл уже
    /// был в лапах.
    fn recipe_book(&self) -> Option<String> {
        let (seed, biome) = (self.land.seed, self.land.biome);
        let is_library = self.host()? == brew::librarian(seed, biome);
        if !is_library || !self.bag.seen.contains(Item::CAULDRON) {
            return None;
        }
        let potion = match brew::potion(biome) {
            Item::FIRE_POTION => "Огненное",
            Item::ICE_POTION => "Ледяное",
            Item::MOUNTAIN_POTION => "Горное",
            Item::MUSHROOM_POTION => "Грибное",
            Item::CITY_POTION => "Городское",
            Item::FOREST_POTION => "Лесное",
            Item::SAND_POTION => "Песчаное",
            _ => "Мышиное",
        };
        let gift = self.catalog.item_name(self.recipe()[1]);
        Some(format!(
            "Старая книжка с рецептами: «{potion} зелье нашего края. Один из трёх даров — {}. \
             Остальные знают садовница и котёл».",
            gift.to_lowercase()
        ))
    }

    /// Книжка с полки открылась на случайной записке Первой семёрки.
    fn open_book(&mut self) -> String {
        let tales = self.tales();
        let Some(visit) = &mut self.visit else {
            return String::new();
        };
        format!("Книжка: «{}»", tales.note(&mut visit.dice))
    }
}
